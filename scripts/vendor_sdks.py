#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Refresh reviewed SDK snapshots from local checkouts, or verify the complete vendor tree."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
TARGET = ROOT / 'vendor'
LIBS = {
    'ai-providers-sdk': ('src', 'include'),
    'agents-sdk': ('src', 'include'),
    'mcp-tools-sdk': ('src', 'include'),
    'app-ui-sdk': ('Sources/AppUI',),
    'im-gateway-sdk': ('src', 'include'),
}
SUFFIXES = {'.h', '.hpp', '.c', '.cc', '.cpp', '.swift'}
JSON_SHA256 = 'aaf127c04cb31c406e5b04a63f1ae89369fccde6d8fa7cdda1ed4f32dfc5de63'


def digest(data):
    return hashlib.sha256(data).hexdigest()


def files(folder):
    if folder.is_symlink() or not folder.is_dir():
        raise SystemExit(f'Expected a regular directory: {folder}')
    for path in folder.rglob('*'):
        if path.is_symlink() or not (path.is_dir() or path.is_file()):
            raise SystemExit(f'Unexpected link or special file: {path}')
        if path.is_file() and path.name != '.DS_Store':
            yield path


def git(repo, *args, optional=False):
    result = subprocess.run(
        ['git', '--no-optional-locks', '--no-replace-objects', '-C', str(repo), *args],
        env={**os.environ, 'GIT_NO_LAZY_FETCH': '1', 'GIT_ALLOW_PROTOCOL': ''},
        capture_output=True)
    if result.returncode:
        if optional:
            return None
        raise SystemExit(f'Cannot read {repo.name} with git {args[0]}')
    return result.stdout


def snapshot(name, base, local):
    repo = base / name
    if repo.is_symlink() or not repo.is_dir():
        raise SystemExit(f'Missing or linked checkout: {repo}')
    roots = LIBS[name]
    paths = ('--', 'LICENSE', *roots)
    # Do not let a plain integration directory inherit its parent's Git HEAD.
    head = None
    if (repo / '.git').exists():
        head = git(repo, 'rev-parse', '--verify', 'HEAD^{commit}', optional=True)
    clean = head and not git(repo, 'status', '--porcelain', '--untracked-files=all', *paths)
    data = {}
    if clean:
        # Read both the inventory and each blob from this immutable commit.
        # Worktree filters, ignored files and later edits cannot change its bytes.
        commit = head.strip().decode('ascii')
        tree = git(repo, 'ls-tree', '-r', '-z', commit, *paths)
        for row in tree.split(b'\0'):
            if not row:
                continue
            meta, raw = row.split(b'\t', 1)
            mode, kind, oid = meta.split()
            item = raw.decode('utf-8')
            if mode not in (b'100644', b'100755') or kind != b'blob':
                raise SystemExit(f'Unsupported SDK entry: {name}/{item}')
            if item == 'LICENSE' or Path(item).suffix in SUFFIXES:
                data[item] = git(repo, 'cat-file', 'blob', oid.decode('ascii'))
    elif local:
        commit = 'working-tree'
        license_file = repo / 'LICENSE'
        if license_file.is_symlink() or not license_file.is_file():
            raise SystemExit(f'Expected a regular LICENSE in {name}')
        data['LICENSE'] = license_file.read_bytes()
        for root in roots:
            folder = repo / root
            if folder.resolve() != repo.resolve() / root:
                raise SystemExit(f'Linked SDK directory: {folder}')
            for path in files(folder):
                if path.suffix in SUFFIXES:
                    data[path.relative_to(repo).as_posix()] = path.read_bytes()
    else:
        raise SystemExit(f'{name} has uncommitted changes or no commit')

    if not data.get('LICENSE'):
        raise SystemExit(f'Missing LICENSE in {name}')
    for root in roots:
        if not any(item.startswith(root + '/') for item in data):
            raise SystemExit(f'Missing sources in {name}/{root}')
    for item in data:
        if '\\' in item or ':' in item or '..' in Path(item).parts or Path(item).is_absolute():
            raise SystemExit(f'Invalid SDK path: {name}/{item}')
    if len({item.casefold() for item in data}) != len(data):
        raise SystemExit(f'Case-conflicting source names in {name}')
    return commit, data


def read_manifest(lock, allow_local, initial=False):
    if initial:
        # A first full import may populate an empty tree. A missing manifest
        # must never be used to adopt or overwrite unidentified local files.
        if any((TARGET / name).exists() or (TARGET / name).is_symlink() for name in LIBS):
            raise SystemExit('Restore sources.json before updating an existing vendor tree')
        records = {'nlohmann': {'url': 'https://github.com/nlohmann/json', 'tag': 'v3.12.0'}}
    else:
        records = json.loads(lock.read_bytes())
        if not isinstance(records, dict) or set(records) != set(LIBS) | {'nlohmann'}:
            raise SystemExit('Expected all SDK records in sources.json')
    for name, record in records.items():
        if not isinstance(record, dict):
            raise SystemExit(f'Invalid record for {name}')
        if name in LIBS:
            commit = record.get('commit')
            pinned = isinstance(commit, str) and re.fullmatch(r'(?:[a-f0-9]{40}|[a-f0-9]{64})', commit)
            if not pinned and not (allow_local and commit == 'working-tree'):
                raise SystemExit(f'Unpinned SDK: {name}')
        folder = TARGET / name
        actual = {path.relative_to(folder).as_posix(): digest(path.read_bytes()) for path in files(folder)}
        if name == 'nlohmann' and (set(actual) != {'json.hpp', 'LICENSE.MIT'} or
                                    actual.get('json.hpp') != JSON_SHA256):
            raise SystemExit('Unexpected nlohmann/json source')
        if initial:
            record['files'] = actual
        elif not actual or actual != record.get('files'):
            raise SystemExit(f'{name} differs from sources.json. Review local vendor changes first.')
    return records


def publish(changes):
    # Complete validation and staging before the first replacement. Publish
    # the manifest last and restore earlier replacements on a write error.
    with tempfile.TemporaryDirectory(prefix='.sdk-sync-', dir=TARGET) as temporary:
        staged = []
        for index, (path, content) in enumerate(changes.items()):
            new = Path(temporary) / f'{index}.new'
            old = Path(temporary) / f'{index}.old'
            new.write_bytes(content)
            if path.exists():
                shutil.copy2(path, old)
                shutil.copymode(path, new)
            staged.append((path, new, old))
        done, created = [], set()
        try:
            for path, new, old in staged:
                if not path.parent.exists():
                    created.update(parent for parent in path.parents if not parent.exists())
                    path.parent.mkdir(parents=True)
                new.replace(path)
                done.append((path, old))
        except BaseException:
            for path, old in reversed(done):
                if old.exists():
                    old.replace(path)
                else:
                    path.unlink()
            for folder in sorted(created, key=lambda p: len(p.parts), reverse=True):
                folder.rmdir()
            raise


def main():
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--check', action='store_true', help='verify all vendored snapshots without reading checkouts')
    mode.add_argument('--only', action='append', choices=LIBS, metavar='NAME',
                      help='refresh only this SDK, repeat for several: ' + ', '.join(LIBS))
    parser.add_argument('--workspace', type=Path, default=ROOT.parent / 'SDK')
    parser.add_argument('--local', action='store_true', help='allow uncommitted changes during integration only')
    args = parser.parse_args()
    lock = TARGET / 'sources.json'
    if TARGET.is_symlink() or lock.is_symlink():
        raise SystemExit('Expected a regular vendor directory and manifest')
    if args.check:
        read_manifest(lock, args.local)
        print('Verified all vendored source snapshots')
        return

    names = list(dict.fromkeys(args.only or LIBS))
    if args.local and not args.only:
        names = [name for name in names if all((args.workspace / name / root).is_dir() for root in LIBS[name])]
    if not names:
        raise SystemExit('No SDK checkouts found')
    selected = {name: snapshot(name, args.workspace, args.local) for name in names}
    # Validate after reading all source commits so a local edit during
    # collection cannot be silently overwritten. A refresh may repin a local SDK.
    initial = not args.only and len(names) == len(LIBS) and not lock.exists()
    records = read_manifest(lock, allow_local=True, initial=initial)
    original = records.copy()
    changes = {}
    for name, (commit, data) in selected.items():
        previous = records[name]['files'] if not initial else {}
        obsolete = previous.keys() - data.keys()
        if obsolete:
            raise SystemExit(f'Check obsolete file manually before release: vendor/{name}/{min(obsolete)}')
        wanted = {item: digest(content) for item, content in data.items()}
        for item, content in data.items():
            if previous.get(item) != wanted[item]:
                changes[TARGET / name / item] = content
        records[name] = {'url': f'https://github.com/wxen/{name}', 'commit': commit, 'files': wanted}
    if records == original:
        print('Already current:', ', '.join(names))
        return
    changes[lock] = (json.dumps(records, indent=2, sort_keys=True) + '\n').encode('utf-8')
    publish(changes)
    print('Updated', ', '.join(names))


if __name__ == '__main__':
    try:
        main()
    except (OSError, ValueError) as error:
        raise SystemExit(str(error)) from None

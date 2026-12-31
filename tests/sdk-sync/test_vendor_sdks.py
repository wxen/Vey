#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Exercise the public sync command against disposable Git and vendor fixtures."""
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

SCRIPT = Path(__file__).resolve().parents[2] / 'scripts/vendor_sdks.py'
NAMES = ('agents-sdk', 'mcp-tools-sdk', 'ai-providers-sdk', 'app-ui-sdk', 'im-gateway-sdk')
AGENTS, TOOLS = NAMES[:2]


def digest(data):
    return hashlib.sha256(data).hexdigest()


def write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)


def tree(folder):
    return {p.relative_to(folder).as_posix(): p.read_bytes() for p in folder.rglob('*') if p.is_file()}


class Sync(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name).resolve()
        self.workspace = self.root / 'workspace'
        self.vendor = self.root / 'vendor'
        self.lock = self.vendor / 'sources.json'
        self.cli = self.root / 'scripts/vendor_sdks.py'
        self.env = {k: v for k, v in os.environ.items() if not k.startswith('GIT_')}
        self.env.update(GIT_CONFIG_NOSYSTEM='1', GIT_CONFIG_GLOBAL=os.devnull, GIT_ALLOW_PROTOCOL='')
        # Only the expected checksum changes in this isolated script copy.
        # The test never needs any original vendored files or external SDKs.
        header = b'fixture header'
        source = SCRIPT.read_bytes()
        checksum = b'aaf127c04cb31c406e5b04a63f1ae89369fccde6d8fa7cdda1ed4f32dfc5de63'
        self.assertEqual(source.count(checksum), 1)
        write(self.cli, source.replace(checksum, digest(header).encode()))
        records = {}
        for name in NAMES:
            write(self.vendor / name / 'LICENSE', b'example license')
            if name == 'app-ui-sdk':
                write(self.vendor / name / 'Sources/AppUI/View.swift', b'old')
            else:
                write(self.vendor / name / 'src/main.cpp', b'old')
                write(self.vendor / name / 'include/main.h', b'old')
            records[name] = {'commit': '0' * 40, 'url': f'https://example.invalid/{name}'}
        write(self.vendor / 'nlohmann/json.hpp', header)
        write(self.vendor / 'nlohmann/LICENSE.MIT', b'fixture license')
        records['nlohmann'] = {'tag': 'v3.12.0', 'url': 'https://example.invalid/json'}
        for name, entry in records.items():
            entry['files'] = {path: digest(data) for path, data in tree(self.vendor / name).items()}
        self.lock.write_text(json.dumps(records, indent=2, sort_keys=True) + '\n', encoding='utf-8')

    def git(self, name, *args):
        return subprocess.check_output(['git', '-C', str(self.workspace / name), *args],
                                       env=self.env, text=True).strip()

    def commit(self, name):
        self.git(name, 'add', '-A')
        self.git(name, '-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid',
                 'commit', '-qm', 'Synthetic sources')
        return self.git(name, 'rev-parse', 'HEAD')

    def checkout(self, name):
        repo = self.workspace / name
        shutil.copytree(self.vendor / name, repo)
        write(repo / ('Sources/AppUI/View.swift' if name == 'app-ui-sdk' else 'src/main.cpp'), b'updated\n')
        write(repo / '.gitignore', b'ignored.hpp\n')
        self.git(name, 'init', '-q')
        return self.commit(name)

    def run_cli(self, *args, error=None):
        before = tree(self.vendor)
        result = subprocess.run([sys.executable, '-IB', str(self.cli), '--workspace', str(self.workspace), *args],
                                capture_output=True, text=True, env=self.env)
        if error is None:
            self.assertEqual(result.returncode, 0, result.stderr)
        else:
            self.assertNotEqual(result.returncode, 0)
            self.assertIn(error, result.stderr)
        if error is not None or '--check' in args:
            self.assertEqual(tree(self.vendor), before, 'verification or a failed update changed vendor bytes')
        if error is None:
            return json.loads(self.lock.read_bytes())

    def test_two_pins_ignore_absent_and_dirty_siblings(self):
        a, b, dirty = AGENTS, TOOLS, NAMES[2]
        expected = {name: self.checkout(name) for name in (a, b)}
        self.checkout(dirty)
        write(self.workspace / dirty / 'src/main.cpp', b'uncommitted')
        write(self.workspace / a / 'src/ignored.hpp', b'not in the pinned tree')
        self.git(a, 'update-index', '--assume-unchanged', 'src/main.cpp')
        write(self.workspace / a / 'src/main.cpp', b'working file differs from the Git blob')
        self.assertEqual(self.git(a, 'status', '--porcelain'), '')
        before = self.run_cli('--check')
        untouched = {name: tree(self.vendor / name) for name in before if name not in expected}
        result = self.run_cli('--only', a, '--only', b, '--only', a)
        for name, pin in expected.items():
            self.assertEqual(result[name]['commit'], pin)
            self.assertEqual((self.vendor / name / 'src/main.cpp').read_bytes(), b'updated\n')
            self.assertFalse((self.vendor / name / 'src/ignored.hpp').exists())
        for name, files in untouched.items():
            self.assertEqual(result[name], before[name])
            self.assertEqual(tree(self.vendor / name), files)
        self.assertEqual(self.run_cli('--only', a, '--only', b), result)
        shutil.rmtree(self.workspace)
        self.run_cli('--check')

    def test_all_checkouts_and_selection_errors(self):
        for selection in ('unknown', '../agents-sdk', 'nlohmann'):
            self.run_cli('--only', selection, error='invalid choice')
        self.run_cli('--only', AGENTS, '--check', error='not allowed')
        self.run_cli('--only', AGENTS, '--local', error='checkout')
        expected = {name: self.checkout(name) for name in NAMES}
        records = self.run_cli()
        self.assertEqual({name: records[name]['commit'] for name in NAMES}, expected)
        self.run_cli('--check')

    def test_first_import_requires_a_fresh_tree_and_all_checkouts(self):
        for name in NAMES:
            self.checkout(name)
        self.lock.unlink()
        self.run_cli(error='Restore sources.json')
        for name in NAMES:
            shutil.rmtree(self.vendor / name)
        self.run_cli('--only', AGENTS, error='sources.json')
        self.run_cli()
        self.run_cli('--check')

    def test_local_is_explicit_and_reversible(self):
        self.checkout(AGENTS)
        write(self.workspace / AGENTS / 'src/main.cpp', b'uncommitted')
        self.run_cli('--only', AGENTS, error='uncommitted')
        before = self.run_cli('--check')
        records = self.run_cli('--local')
        self.assertEqual(records[AGENTS]['commit'], 'working-tree')
        self.assertEqual(records[TOOLS], before[TOOLS])
        self.assertEqual((self.vendor / AGENTS / 'src/main.cpp').read_bytes(), b'uncommitted')
        self.run_cli('--check', error='Unpinned')
        self.run_cli('--check', '--local')
        pin = self.commit(AGENTS)
        self.assertEqual(self.run_cli('--only', AGENTS)[AGENTS]['commit'], pin)
        self.run_cli('--check')

    def test_plain_local_sources_need_explicit_opt_in(self):
        repo = self.workspace / AGENTS
        shutil.copytree(self.vendor / AGENTS, repo)
        write(repo / 'src/main.cpp', b'plain local source')
        self.run_cli('--only', AGENTS, error='no commit')
        records = self.run_cli('--only', AGENTS, '--local')
        self.assertEqual(records[AGENTS]['commit'], 'working-tree')
        self.assertEqual((self.vendor / AGENTS / 'src/main.cpp').read_bytes(), b'plain local source')
        self.run_cli('--check', '--local')

    def test_local_vendor_edits_are_never_overwritten(self):
        self.checkout(AGENTS)
        for name in (AGENTS, TOOLS):
            target = self.vendor / name / 'src/main.cpp'
            original = target.read_bytes()
            target.write_bytes(b'local edit')
            self.run_cli('--check', error='differs')
            self.run_cli('--only', AGENTS, '--local', error='differs')
            target.unlink()
            self.run_cli('--only', AGENTS, error='differs')
            target.write_bytes(original)
        write(self.vendor / TOOLS / 'src/new.cpp', b'untracked')
        self.run_cli('--only', AGENTS, error='differs')

    def test_late_failures_keep_earlier_sdk_and_lock(self):
        self.checkout(AGENTS)
        options = ('--only', AGENTS, '--only', TOOLS)
        self.run_cli(*options, error='checkout')
        self.checkout(TOOLS)
        repo = self.workspace / TOOLS
        write(repo / 'src/next.cpp', b'extra')
        self.run_cli(*options, error='uncommitted')
        (repo / 'src/main.cpp').unlink()
        self.commit(TOOLS)
        self.run_cli(*options, error='obsolete')
        (repo / 'LICENSE').unlink()
        self.commit(TOOLS)
        self.run_cli(*options, error='LICENSE')

    def test_linked_sources_and_destinations_are_rejected(self):
        self.checkout(AGENTS)
        link = self.workspace / AGENTS / 'src/link.h'
        try:
            link.symlink_to('../LICENSE')
        except OSError as error:
            self.skipTest(f'Symlinks unavailable: {error}')
        self.run_cli('--local', '--only', AGENTS, error='link')
        self.commit(AGENTS)
        self.run_cli('--only', AGENTS, error='Unsupported')
        (self.vendor / TOOLS / 'src/link.h').symlink_to('../LICENSE')
        self.run_cli('--check', error='link')

    def test_invalid_lock_or_header_prevents_publication(self):
        self.checkout(AGENTS)
        records = json.loads(self.lock.read_bytes())
        header = self.vendor / 'nlohmann/json.hpp'
        header.write_bytes(b'wrong header')
        records['nlohmann']['files']['json.hpp'] = digest(header.read_bytes())
        self.lock.write_text(json.dumps(records), encoding='utf-8')
        self.run_cli('--only', AGENTS, error='Unexpected nlohmann')
        del records[TOOLS]
        self.lock.write_text(json.dumps(records), encoding='utf-8')
        self.run_cli('--only', AGENTS, error='Expected all SDK')

    def imported_cli(self):
        spec = importlib.util.spec_from_file_location('sync_fixture', self.cli)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        return module

    def test_vendor_change_during_source_collection(self):
        self.checkout(AGENTS)
        module = self.imported_cli()
        original = tree(self.vendor)
        snapshot = module.snapshot
        key = f'{AGENTS}/src/main.cpp'

        def edit(*args):
            value = snapshot(*args)
            write(self.vendor / key, b'concurrent edit')
            return value

        argv = [str(self.cli), '--workspace', str(self.workspace), '--only', AGENTS]
        with patch.dict(os.environ, self.env, clear=True), patch.object(sys, 'argv', argv), \
                patch.object(module, 'snapshot', edit), self.assertRaisesRegex(SystemExit, 'differs'):
            module.main()
        original[key] = b'concurrent edit'
        self.assertEqual(tree(self.vendor), original)

    def test_failed_manifest_replace_restores_changed_and_new_files(self):
        self.checkout(AGENTS)
        write(self.workspace / AGENTS / 'src/sub/extra.cpp', b'new')
        self.commit(AGENTS)
        module = self.imported_cli()
        original = tree(self.vendor)
        replace = Path.replace

        def interrupt(source, target):
            if target == self.lock:
                self.assertEqual((self.vendor / AGENTS / 'src/sub/extra.cpp').read_bytes(), b'new')
                self.assertEqual((self.vendor / AGENTS / 'src/main.cpp').read_bytes(), b'updated\n')
                raise OSError('simulated manifest failure')
            return replace(source, target)

        argv = [str(self.cli), '--workspace', str(self.workspace), '--only', AGENTS]
        with patch.dict(os.environ, self.env, clear=True), patch.object(sys, 'argv', argv), \
                patch.object(Path, 'replace', interrupt), self.assertRaisesRegex(OSError, 'manifest failure'):
            module.main()
        self.assertEqual(tree(self.vendor), original)
        self.assertFalse((self.vendor / AGENTS / 'src/sub').exists())
        self.run_cli('--check')


if __name__ == '__main__':
    unittest.main()

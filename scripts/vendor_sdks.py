#!/usr/bin/env python3
"""Copy reviewed code only. No runtime fetching or build-time network dependencies."""
import argparse, hashlib, json, shutil, subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TARGET = ROOT / 'vendor'
LIBS = {
    'ai-providers-sdk': ('src', 'include'),
    'agents-sdk': ('src', 'include'),
    'mcp-tools-sdk': ('src', 'include'),
    'app-ui-sdk': ('Sources/AppUI',),
    'im-gateway-sdk': ('src', 'include'),
}

def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def copy_sdk(name, base, local):
    repo = base / name
    dest = TARGET / name
    assert not dest.is_symlink() and not repo.is_symlink()
    def git(*args):
        return subprocess.run(['git', '-C', str(repo), *args], capture_output=True, text=True)
    rev = git('rev-parse','--verify','HEAD')
    clean = not rev.returncode and not git('status','--porcelain','--','LICENSE',*LIBS[name]).stdout
    if not clean and not local:
        raise SystemExit(f'{name} has uncommitted changes or no commit')
    sources = [repo / 'LICENSE']
    for relative in LIBS[name]:
        folder = repo / relative
        if not folder.is_dir():
            raise SystemExit(f'{folder.name} missing in {name}')
        sources.extend(p for p in folder.rglob('*') if p.suffix in {'.h','.hpp','.c','.cc','.cpp','.swift'})
    wanted = {}
    for source in sorted(sources):
        assert not source.is_symlink() and source.resolve().is_relative_to(repo.resolve())
        item = source.relative_to(repo)
        (dest / item).parent.mkdir(parents=True, exist_ok=True)
        if not (dest/item).is_file() or digest(dest/item) != digest(source):
            shutil.copyfile(source,dest / item)
        wanted[item.as_posix()] = digest(source)
    for old in dest.rglob('*'):
        if old.is_file() and old.relative_to(dest).as_posix() not in wanted:
            raise SystemExit(f'Check obsolete file manually before release: {old.relative_to(ROOT)}')
    return {'url':f'https://github.com/wxen/{name}', 'commit':rev.stdout.strip() if clean else 'working-tree','files':wanted}


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check',action='store_true')
    parser.add_argument('--workspace',type=Path,default=ROOT.parent/'SDK')
    parser.add_argument('--local',action='store_true',help='allow uncommitted changes during integration only')
    args=parser.parse_args()
    lock=TARGET/'sources.json'
    if args.check:
        deps=json.loads(lock.read_text())
        if set(deps)!=set(LIBS)|{'nlohmann'}:
            raise SystemExit('missing SDK')
        for name, record in deps.items():
            if not args.local and record.get('commit')=='working-tree':
                raise SystemExit(f'unpinned SDK: {name}')
            actual={p.relative_to(TARGET/name).as_posix():digest(p) for p in (TARGET/name).rglob('*') if p.is_file() and p.name!='.DS_Store'}
            if actual!=record['files']:
                raise SystemExit(f'{name} differs from sources.json')
        print('Verified all vendored source snapshots')
        return
    deps={name:copy_sdk(name,args.workspace,args.local) for name in LIBS if not args.local or all((args.workspace/name/q).is_dir() for q in LIBS[name])}
    if digest(TARGET/'nlohmann/json.hpp')!='aaf127c04cb31c406e5b04a63f1ae89369fccde6d8fa7cdda1ed4f32dfc5de63':
        raise SystemExit('Unexpected nlohmann/json source')
    deps['nlohmann']={'url':'https://github.com/nlohmann/json','tag':'v3.12.0','files':{p:digest(TARGET/'nlohmann'/p) for p in ['json.hpp','LICENSE.MIT']}}
    lock.write_text(json.dumps(deps,indent=2,sort_keys=True)+'\n')
    print('Updated',', '.join(deps))

if __name__=='__main__':
    main()

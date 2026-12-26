"""Relocate the compiled Apple Silicon runtime into a staged macOS bundle."""
import pathlib as P,subprocess as S,shutil,sys
app=P.Path(sys.argv[1])/'Contents'
lib=app/'Frameworks'
lib.mkdir(exist_ok=True)
exe=app/'MacOS/Ember'
def run(*a): S.run(a,check=True)
def deps(f):
    return [l.strip().split(' (')[0] for l in S.check_output(['otool','-L',f],text=True).splitlines()[1:]]
sources=sorted(P.Path('.runtime/build/bin').glob('*.1.dylib'))
assert len(sources)>=6
names={p.name for p in sources}
for src in sources:
    shutil.copyfile(src,lib/src.name)
for f in [*(lib/s.name for s in sources),exe]:
    args=[]
    for dep in deps(f):
        if dep.startswith(('/usr/lib/','/System/')): continue
        name=P.Path(dep).name
        if name==f.name:args+=['-id','@loader_path/'+name];continue
        if name not in names:raise RuntimeError(dep)
        args+=['-change',dep,('@executable_path/../Frameworks/' if f==exe else '@loader_path/')+name]
    if args:run('install_name_tool',*args,f)
    if f!=exe:run('codesign','-fs','-',f)
shutil.copyfile('.runtime/LICENSE',app/'Resources/llama-LICENSE.txt')
for file in ['LICENSE','THIRD-PARTY-NOTICES.md']:
    shutil.copyfile(P.Path('.blood/default')/file,app/'Resources'/('Blood-'+file))
run('codesign','-fs','-',app.parent)
run('codesign','--verify','--deep','--strict',app.parent)

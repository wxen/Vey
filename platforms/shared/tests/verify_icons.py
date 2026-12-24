#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Read only Vey delivery artifacts. Android XML/resource checks need no installed SDK."""
from __future__ import annotations
import argparse, hashlib, json, struct, xml.etree.ElementTree as ET
from pathlib import Path
from zipfile import ZipFile

ROOT=Path(__file__).resolve().parents[3]
SLOTS={"Script":"ic_launcher","Fold":"fold","Bloom":"bloom"}

def u16(b,p):return struct.unpack_from("<H",b,p)[0]
def u32(b,p):return struct.unpack_from("<I",b,p)[0]

def chunks(b,begin,end):
    pos=begin
    while pos+8<=end:
        kind,size,length=struct.unpack_from("<HHI",b,pos)
        assert 8<=size<=length<=end-pos
        yield kind,pos,size,length
        pos+=length
    assert pos==end

def strings(b,start):
    assert u16(b,start)==1
    n,flags,offset=u32(b,start+8),u32(b,start+16),u32(b,start+20)
    raw=[]
    for i in range(n):
        p=start+offset+u32(b,start+u16(b,start+2)+i*4)
        if flags&0x100:
            if b[p]&128:p+=1
            p+=1
            length=b[p];p+=1
            if length&128:length=((length&127)<<8)+b[p];p+=1
            raw.append(b[p:p+length].decode("utf-8"))
        else:
            length=u16(b,p);p+=2
            if length&32768:length=((length&32767)<<16)+u16(b,p);p+=2
            raw.append(b[p:p+2*length].decode("utf-16-le"))
    return raw

def axml(b):
    assert u16(b,0)==3 and u32(b,4)==len(b)
    stack=[]
    for kind,p,header,length in chunks(b,u16(b,2),len(b)):
        if kind==1:pool=strings(b,p)
        if kind==0x102:
            data=p+header
            name=pool[u32(b,data+4)]
            offset,stride,count=struct.unpack_from("<HHH",b,data+8)
            node={"tag":name,"children":[]}
            for i in range(count):
                a=data+offset+i*stride
                attr=pool[u32(b,a+4)]
                tag=b[a+15]; value=u32(b,a+16)
                if tag==3:value=pool[value]
                elif tag==0x12:value=bool(value)
                elif tag==5:
                    radix=[1,128,32768,8388608][(value>>4)&3]
                    value=f"{(value>>8)/radix:g}"+{0:"px",1:"dp",2:"sp"}.get(value&15,"u")
                node[attr]=value
            if stack:stack[-1]["children"].append(node)
            else:root=node
            stack.append(node)
        if kind==0x103:stack.pop()
    assert not stack
    return root

def resources(b):
    assert u16(b,0)==2 and u32(b,4)==len(b)
    out={}
    for kind,p,header,length in chunks(b,u16(b,2),len(b)):
        if kind==1:g=strings(b,p)
        if kind!=0x200:continue
        pkg=u32(b,p+8)
        types=strings(b,p+u32(b,p+268))
        keys=strings(b,p+u32(b,p+276))
        extra=u32(b,p+284) if header>=288 else 0
        for sub,o,h,n in chunks(b,p+header,p+length):
            if sub!=0x201:continue
            t,flags,count,start=b[o+8],b[o+9],u32(b,o+12),u32(b,o+16)
            for i in range(count):
                if flags&1:
                    index=u16(b,o+h+i*4)
                    offset=u16(b,o+h+i*4+2)*4
                elif flags&2:
                    index=i
                    offset=u16(b,o+h+i*2)
                    if offset==0xffff:continue
                    offset*=4
                else:
                    index=i;offset=u32(b,o+h+i*4)
                    if offset==0xffffffff:continue
                entry=o+start+offset
                size,eflags,key=struct.unpack_from("<HHI",b,entry)
                if eflags&1:continue
                if eflags&8:tag,data,key=eflags>>8,key,size
                else:tag,data=b[entry+size+3],u32(b,entry+size+4)
                rid=(pkg<<24)|((t+extra)<<16)|index
                out[rid]=(types[t-1],keys[key],g[data] if tag==3 else data)
    return out

def node(x,name):return next(c for c in x['children'] if c["tag"]==name)
def launcher(x):
    return any(f["tag"]=="intent-filter" and
        any(c["tag"]=="action" and c["name"]=="android.intent.action.MAIN" for c in f["children"]) and
        any(c["tag"]=="category" and c["name"]=="android.intent.category.LAUNCHER" for c in f["children"])
        for f in x["children"])

def digest(data):return hashlib.sha256(data).hexdigest()
def apk(file:Path):
    report={}
    with ZipFile(file) as z:
        xml=axml(z.read("AndroidManifest.xml"))
        rows=resources(z.read("resources.arsc"))
        assert xml["package"]=="app.wxen.vey"
        report["version"]=xml["versionName"]
        app=node(xml,"application")
        assert app["allowBackup"]==False and app["usesCleartextTraffic"]==False
        main=node(app,"activity")
        assert not launcher(main)
        visible=[e for e in app["children"] if launcher(e)]
        assert len(visible)==3 and all(e["tag"]=="activity-alias" for e in visible)
        names={e['name'].rsplit('.',1)[-1]:e for e in visible}
        assert set(names)==set(SLOTS)
        assert {n for n,a in names.items() if a.get('enabled',True)}=={"Script"}
        assert names['Script']['icon']==app['icon']==app['roundIcon']
        assert len({e["icon"] for e in visible})==3
        results={}
        for slot,resource in SLOTS.items():
            a=names[slot]
            assert a['exported'] and a['targetActivity']==main['name']
            assert app['children'].index(a)>app['children'].index(main)
            kind,key,path=rows[a["icon"]]
            assert (kind,key)==("mipmap",resource)
            adaptive=axml(z.read(path))
            assert adaptive["tag"]=="adaptive-icon"
            _,_,bg=rows[node(adaptive,"background")["drawable"]]
            _,_,inset=rows[node(adaptive,"foreground")["drawable"]]
            icon=axml(z.read(inset))
            assert icon["tag"]=="inset" and icon["inset"]=="14dp"
            _,_,bitmap=rows[icon["drawable"]]
            png=z.read(bitmap)
            assert png[:8]==b"\x89PNG\r\n\x1a\n"
            dimensions=struct.unpack_from(">II",png,16)
            assert dimensions==(320,320)
            results[slot]={"alias":a["name"],"target":a["targetActivity"],"enabled":a['enabled'],
                "adaptiveResource":path,"mark":bitmap,"background":f"#{bg:08x}",
                "nativePngSha256":digest(png),"dimensions":list(dimensions)}
        assert len({x["nativePngSha256"] for x in results.values()})==3
        js=z.read("assets/app.js")
        report["android"]={"min":node(xml,"uses-sdk")["minSdkVersion"],"target":node(xml,"uses-sdk")["targetSdkVersion"],
            "aliases":results,"launcherQuery":node(node(xml,"queries"),"intent")["children"][1]["name"],
            "alternativeThumbnails":sorted(p for p in z.namelist() if p in ('assets/fold.png','assets/bloom.png')),
            "releaseFixtureAbsent":b"app/wxen/vey/qa/" not in z.read("classes.dex")}
        assert report["android"]["launcherQuery"]=="android.intent.category.HOME"
        assert report["android"]["releaseFixtureAbsent"]
        assert len(report["android"]["alternativeThumbnails"])==2
    return report,js

def verify(archive:Path, windows:Path, previous=None):
    report,js=apk(archive)
    assert js==(ROOT/"platforms/shared/ui/app.js").read_bytes()
    if previous:
        old,_=apk(previous)
        prior=old["android"]["aliases"]
        current=report["android"]["aliases"]
        for key in SLOTS:
            for prop in ("target","alias","enabled"):
                assert prior[key][prop]==current[key][prop]
        report["upgradeFrom"]=old["version"]
        report["stableLauncherDeclarations"]=True
        report["identicalArtwork"]=prior==current
    report["windows"]={}
    name=report["version"]
    for arch in ["x64","arm64"]:
        with ZipFile(windows/f"Vey-{name}.0-{arch}.msix") as z:
            tree=ET.fromstring(z.read("AppxManifest.xml"))
            languages=[n.attrib["Language"] for n in tree.findall("{*}Resources/{*}Resource")]
            assert set(languages)=={"en-US","ja-JP","zh-CN"}
            assert z.read("ui/app.js")==js
            assert not any("fold." in k.lower() or "bloom." in k.lower() for k in z.namelist())
            assert not b'"launcher"' in z.read("Vey.exe")
            assert len(tree.findall("{*}Applications/{*}Application"))==1
            report["windows"][arch]={"languages":languages,
              "logos":sorted(p for p in z.namelist() if p.startswith('Assets/')),
              "sharedJsSha256":digest(js),"alternateFiles":[]}
    return report

if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apk",type=Path,required=True)
    parser.add_argument("--previous-apk",type=Path)
    parser.add_argument("--windows",type=Path,required=True)
    args=parser.parse_args()
    print(json.dumps(verify(args.apk,args.windows,args.previous_apk),indent=2))

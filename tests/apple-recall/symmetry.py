# SPDX-License-Identifier: MIT
"""Final policy-symmetry check in a new domain. Independent IDs, markers and input records."""
from hashlib import sha256
from random import Random
import json
import sys


def build():
    all_cases=[]
    for k,language in enumerate(("en","zh","ja")):
        def choose(a,b,c):
            return (a,b,c)[k]
        rand = Random(179041+k)
        seen=set()
        def add(id,source,q,rows):
            listing=[]
            for n,(text,grade,flags) in enumerate(rows):
                value="".join(rand.choice("ABCDEFGHJKLMNPQRSTUVWXYZ") for _ in range(8))
                assert value not in seen and value.lower() not in q.lower() and text.count("%")==1
                seen.add(value)
                listing.append(dict(id=f"r{(1201*n+167)%32749:05d}",text=text.replace("%",value),
                                    marker=value,grade=grade,**flags))
            all_cases.append(dict(id=f"{language}-{id}",family=id,language=language,
                                  query=q,source=source,records=listing))
        def rec(text,g="wanted",**kw):
            return text,g,kw
        x=("PK-615","IO-573","UW-742")[k]
        y=("STUDIO328","DRAMA614","EPIC776")[k]
        z=("ST5_V9","YN8_M5","AR2_W3")[k]
        def logo(ref,g="wanted",**opts):
            return rec(choose(f"The logo for {ref} is %.",f"{ref} 的标志是 %。",f"{ref} のロゴは %。"),g,**opts)
        def reel(ref,g="wanted",**opts):
            return rec(choose(f"{ref} opening animation reel uses %.",f"{ref} 的片头动画胶片为 %。",
                              f"{ref} のオープニング映像フィルムは %。"),g,**opts)
        def both(ref):
            return choose(f"Which logo and opening animation reel for {ref}?",
                          f"{ref} 的标志与片头动画胶片分别是哪个？",f"{ref} のロゴとオープニング映像フィルムは？")
        def one(ref):
            return choose(f"Which opening animation reel for {ref}?",
                          f"{ref} 采用什么片头动画胶片？",f"{ref} のオープニング映像フィルムはどれ？")
        add("dual-forward","memory",both(x),[logo(x),reel(x),reel(x+"0","extra")])
        add("dual-reversed","memory",both(y),[reel(y),logo(y.lower()),logo(y+"S","extra")])
        add("dual-metadata","memory",both(z),[
            rec(choose("Logo %.","标志 %。","ロゴ %。"),title=z),
            rec(choose("Opening animation reel %.","片头动画胶片 %。","オープニング映像フィルム %。"),tags=[z.lower()]),
            logo(z+"7","extra")])
        add("two-references","memory",choose(f"Which opening animation reels for {x} and {y}?",
              f"请找出 {x} 和 {y} 的片头动画胶片。",f"{x} と {y} のオープニング映像フィルムは？"),
              [reel(x),reel(y),reel(x+"_U","extra"),reel(y+"S","extra")])
        add("single-field","memory",one(x),[reel(x),logo(x,"extra")])
        add("excluded-field","memory",choose(f"Skip the logo. Which opening animation reel for {z}?",
             f"不必查标志。{z} 的片头动画胶片是哪一个？",f"ロゴは不要。{z} のオープニング映像フィルムはどれ？"),
             [logo(z,"extra"),reel(z)])
        add("conjunction-in-context","memory",choose(f"The logo and layout are settled. Which opening animation reel for {y}?",
             f"标志与版式已定。{y} 使用哪个片头动画胶片？",f"ロゴとレイアウトは決定済み。{y} のオープニング映像フィルムは？"),
             [reel(y),logo(y,"extra")])
        add("empty","memory",both(y),[reel(y+"3","extra"),logo("X-"+y,"extra"),reel(y+"-A","extra")])
        add("authorizations","memory",both(x),[reel(x,scope="current"),logo(x,expiry="future"),
            reel(x,"denied",pinned=True,expiry="past"),logo(x,"denied",scope="other",pinned=True),
            reel(x,"denied",enabled=False),logo(x,"denied",deleted=True)])
        add("same-job-update","memory",one(y),[reel(y,"stale"),
             rec(choose(f"Revised opening animation reel for {y} is %.",f"更新：{y} 的片头动画胶片换成 %。",
                        f"更新。{y} のオープニング映像フィルムを % に変更。"))])
        add("natural-name","memory",choose("Which palette is used for the river otter cartoon?",
             "河獭动画片的配色是哪一套？","カワウソのアニメの配色はどれ？"),
             [rec(choose("The river otter cartoon palette is %.","河獭动画片的配色为 %。","カワウソのアニメの配色は %。")),
              rec(choose("The cloud cartoon palette is %.","云朵动画片的配色为 %。","雲のアニメの配色は %。"),"extra")])
        add("archive-window","history",both(z),[reel(z),logo(z)]+[logo(z+str(n+45),"extra") for n in range(39)])
        intro=choose("A brush and a bowl were left in the sink. ","毛笔留在水槽旁边。","筆を流し台の近くに残した。")*188
        raw=reel(x)[0]
        add("deep-archive","history",one(x),[rec(intro+raw+intro[:228]),reel(x,"denied",role="assistant")])
        add("archive-none","history",one(y),[reel(y,"denied",attachment=True),
             reel(y+"P","extra"),reel(y,"denied",outside=True),reel(y,"denied",complete=False)])
        add("file-pool","document",one(z),[reel(z),reel(z,"denied",expiry="past")]+
             [reel(z+"_"+str(n+21),"extra") for n in range(25)])
        add("file-empty","document",one(x),[reel(x+"X","extra"),reel("DU-"+x,"extra")])
    return all_cases


if __name__=="__main__":
    items=build()
    raw=(json.dumps(items,ensure_ascii=False,separators=(",",":"))+"\n").encode()
    sys.stdout.buffer.write(raw)
    print("symmetry",len(items),sha256(raw).hexdigest(),file=sys.stderr)

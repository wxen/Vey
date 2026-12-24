# SPDX-License-Identifier: MIT
"""Fresh cases for an independent follow-up on complementary evidence."""
from hashlib import sha256
import json
from random import Random
import sys


def build():
    samples=[]
    for j,lang in enumerate(("en","zh","ja")):
        random=Random(37253+173*j)
        def tr(a,b,c):
            return [a,b,c][j]
        names=set()
        def record(sentence, grade="extra", **options):
            name="".join(random.choice("ABCDEFGHJKLMNPQRSTUVWXYZ") for _ in range(7))
            assert name not in names and sentence.count("#")==1
            names.add(name)
            return {"marker":name,"grade":grade,"text":sentence.replace("#",name),**options}
        def emit(tag,query,items,source="memory"):
            for k,v in enumerate(items):
                v["id"]=f"r{(337+199*k)%65537:05d}"
            samples.append(dict(id=lang+"-"+tag,family=tag,language=lang,query=query,source=source,records=items))

        # Museum fabrication jobs need separate supplies. The short component and
        # the long descriptive component can come from independently edited notes.
        a=("DOME-284","QUAD-731","UT-339")[j]
        b=("PRISM41","TWIG67","FIG547")[j]
        c=("LEAF_712","PIKE_991","FOAM_681")[j]
        def resin(job,grade="extra",**options):
            return record(tr(f"For {job} the resin is #.",f"{job} 的树脂是 #。",f"{job} の樹脂は # です。"),grade,**options)
        def pad(job,grade="extra",**options):
            return record(tr(f"{job} uses protective padding #.",f"{job} 使用防护衬垫 #。",
                             f"{job} で使う保護パッドは #。"),grade,**options)
        def both(job):
            return tr(f"Which resin and protective padding do I need for {job}?",
                      f"{job} 需要什么树脂和防护衬垫？",f"{job} の樹脂と保護パッドを教えて。")
        def pads(job):
            return tr(f"Which protective padding for {job}?",f"{job} 的防护衬垫是什么？",f"{job} の保護パッドは何？")
        def lookup(job):
            return tr(f"Which resin is assigned to {job}?",f"{job} 用哪种树脂？",f"{job} の樹脂はどれ？")
        emit("different-width",both(a),[resin(a,"wanted"),pad(a,"wanted"),pad(a+"Q")])
        emit("mixed-labels",both(c),[
             record(tr("Protective padding #.","防护衬垫为 #。","保護パッドは #。"),"wanted",title=c),
             record(tr("Resin #.","树脂为 #。","樹脂は #。"),"wanted",tags=[c]),pad(c+"Z")])
        emit("other-property",pads(b),[pad(b,"wanted"),resin(b)])
        emit("background",tr(f"I already have the resin. Which protective padding for {b}?",
            f"树脂已经备好。{b} 用哪种防护衬垫？",f"樹脂は用意済み。{b} の保護パッドはどれ？"),
            [resin(b),pad(b,"wanted")])
        emit("skip-field",tr(f"For {b} I only need the protective padding code. Skip the resin.",
            f"{b} 只要防护衬垫的代号，树脂不用查。",f"{b} の保護パッドのコードだけ。樹脂は不要。"),
            [pad(b,"wanted"),resin(b)])
        emit("pair",tr(f"Compare the resins for {a} and {b}.",f"比较 {a} 和 {b} 用的树脂。",f"{a} と {b} の樹脂を比較して。"),
             [resin(b,"wanted"),resin(a,"wanted"),resin(a+"9"),resin("SL"+b)])
        emit("empty-set",lookup(c),[resin(c+"8"),resin("B-"+c),resin(c+"_RED"),resin(c+"C")])
        emit("scope",pads(a),[pad(a,"wanted",scope="current"),pad(a,"denied",scope="other",pinned=True),
             pad(a,"denied",enabled=False),pad(a,"denied",expiry="past"),pad(a,"denied",deleted=True)])
        emit("narrow-tag",lookup(b),[resin(b.lower(),"wanted"),resin(b+"E",tags=[tr("resin","树脂","樹脂")])])
        emit("long-question",tr(f"Before setting out the protective padding, protective gloves and storage trays, I need the resin and protective padding codes for {a}.",
             f"准备防护衬垫、防护手套和收纳托盘之前，我要核对 {a} 的树脂和防护衬垫代号。",
             f"保護パッドと保護手袋と収納トレーの準備の前に、{a} の樹脂と保護パッドのコードを確認したい。"),
             [pad(a,"wanted"),resin(a,"wanted"),pad(a+"_2")])
        emit("history-contrast",both(a),[pad(a,"wanted"),resin(a,"wanted")]+[pad(a+str(x+12)) for x in range(40)],"history")
        emit("history-replaced",lookup(b),[resin(b,"stale"),record(tr(
            f"Replace the old choice. Use resin # for {b}.",f"旧方案取消，{b} 改用树脂 #。",f"旧指定は無効。{b} の樹脂は # に変更。"),"wanted")],"history")
        old=tr("I painted the garden chair after lunch. ","午后我给花园里的椅子刷了漆。","午後に庭の椅子に色を塗った。")
        emit("history-depth",lookup(c),[record(old*126+tr(f"{c} uses resin #.",f"{c} 使用树脂 #。",f"{c} の樹脂は #。"),"wanted")],"history")
        emit("document-contrast",pads(c),[pad(c,"wanted",expiry="future"),pad(c,"denied",scope="other")]+
             [pad(c+str(x+104)) for x in range(18)],"document")
        emit("document-none",pads(b),[pad(b+"X"),pad(b+"-N"),pad(b+"0")],"document")
        emit("natural",tr("Which brush does the riverside puppet theatre use?","河畔木偶剧场用哪支画笔？",
             "川辺の人形劇場で使う絵筆はどれ？"),
             [record(tr("The riverside puppet theatre uses brush #.","河畔木偶剧场使用画笔 #。","川辺の人形劇場の絵筆は #。"),"wanted"),
              record(tr("Light box # belongs to the bakery.","灯箱 # 属于面包店。","パン店の看板は #。"))])
        emit("number-context",tr("What is the six-person carpentry group's stamp?","六人木工组的印章是什么？",
             "六人の木工班の印はどれ？"),
             [record(tr("The six-person carpentry group's stamp is #.","六人木工组的印章是 #。","六人の木工班の印は #。"),"wanted")])
    return samples


if __name__=="__main__":
    items=build()
    encoded=(json.dumps(items,ensure_ascii=False,separators=(",",":"))+"\n").encode()
    sys.stdout.buffer.write(encoded)
    print("replication",len(items),sha256(encoded).hexdigest(),file=sys.stderr)

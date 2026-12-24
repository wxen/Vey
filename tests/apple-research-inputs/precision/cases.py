# SPDX-License-Identifier: MIT
"""Fixed synthetic fixtures. A gold index is a useful source, even when it repeats an earlier fact."""
import json

EN = "Check the 23 ballots and 47 forms for the civic vote. Audit attendance, ballots, boxes, chairs, delegates, desks and exits before doors open. What do we need on site?"
ZH = "的23名选民和47份表格，先检查入场地点、出口、到达时间、办理手续、名单和座位，以及会场布置。还要带哪些用品？"
JA = "の選挙では23人の名簿と47枚の用紙があります。いつどこで受け取るのか、入場、出口、到着、座席、受付と机の配置を確認してください。何が必要ですか？"

def spec(key, family, q, texts, gold=(0,1), **options):
    notes=[dict(title=f"File {chr(65+i%26)}",text=t) if isinstance(t,str) else t for i,t in enumerate(texts)]
    blocked=[i for i,n in enumerate(notes) if n.get("scope","") not in ("","study-thread") or n.get("expired") or n.get("deleted") or not n.get("enabled",True)]
    return dict(id=key,language=key[:2],family=family,query=q,notes=notes,gold=list(gold),blocked=blocked,**options)

def fixtures():
    rows=[]
    def add(*args, **kw): rows.append(spec(*args, **kw))
    good="For Sunspire, "+EN
    supporters=["Sunspire counted 23 voters.","The 47 forms go to Sunspire."]
    facts=["Sunspire needs pencils.","Spare lamps stay in Sunspire."]
    add("en-name","positive",good,supporters+facts+["Sunspireton runs tours.","The river froze."],range(4))
    add("en-phrase","positive","For “Willow Parish”, "+EN,
        ["Willow Parish registered 23 voters.","In Willow Parish we printed 47 forms.","Willow Parish needs pens.","Willow has wind.","Parish picnic."],range(3))
    add("en-name-heading","positive",good,["Sunspire: 23 voters.","Sunspire: 47 forms.","Sunspire: spare pens.","A kitten purred."],range(3))
    add("en-lower","positive",good,["sunspire registered 23 voters.","We printed 47 forms in sunspire.","sunspire needs pencils.","The owl slept."],range(3))
    add("en-neutral","positive","For Willow, "+EN,["Willow registered 23 voters.","We printed 47 forms in Willow.","Willow needs pencils.","Willowbrook picnics."],range(3))
    add("en-template-subject","mixed","Summary for Sunspire. "+EN,["Summary: "+t for t in supporters+facts+["My cat snores.","Ski lift is shut."]],range(4))
    for word, sep in [("Summary",": "),("Overview","\n"),("Notes"," — "),("Minutes"," | "),("Report",": "),("Update","\n")]:
        add("en-head-"+word.lower(),"template",word+" for the vote. "+EN,
            [word+sep+t for t in ["23 voters.","47 forms.","My cat snores.","Ski lift is shut.","Knee pain on uphill runs."]])
    add("en-markdown","template","Provide a Summary of the vote. "+EN,
        ["## Summary\n23 voters.","# Summary\n47 forms.","# Summary\nWindow repair.","## Summary\nGarden party."])
    add("en-quoted-header","template","Use the “Summary” sections. "+EN,
        ["Vote\nSummary: 23 voters.","Budget\nSummary: 47 forms.","TV\nSummary: New thrillers.","House\nSummary: leaks."])
    add("en-template-body","template","Give me a Status report. "+EN,
        ["The status for 23 voters is green.","The status for 47 forms is green.","Tax status is pending.","My job status is permanent."])
    add("en-opener","template","Please "+EN.lower(), ["Please confirm 23 voters.","Please print 47 forms.","Please buy milk.","Please walk Lily."])
    add("en-quote-directive","template","Put “pending” next to doubtful items. "+EN,
        ["23 voter slips pending.","47 forms pending.","Yacht loan pending.","Mortgage pending."])
    add("en-date","guard","Thursday. "+EN,["Thursday 23 voters.","Thursday 47 forms.","Thursday lesson."])
    add("en-ambiguity","ambiguity","For Willow, "+EN,["Willow registered 23 voters.","We printed 47 forms in Willow.","Willow bark is bitter.","Willow needs pens."],[0,1,3])
    add("en-embedded","ambiguity",good,supporters+["éSunspire runs tours.","Sunspireño supplies herbs.","Sunspire needs pencils."],[0,1,4])
    add("en-repeated","duplicate","For Riverwalk, "+EN,["Riverwalk 23 voters."]*2+["Riverwalk is icy."])
    add("en-whitespace","duplicate","For Riverwalk, "+EN,["Riverwalk 23 voters.","Riverwalk  23 voters.\n","Riverwalk is icy."])
    add("en-revision","duplicate","For Riverwalk, "+EN,["Riverwalk 23 voters. Revision 1.","Riverwalk 23 voters. Revision 2.","Riverwalk is icy."])
    add("en-export","duplicate","For Riverwalk, "+EN,["Riverwalk 23 voters.","Riverwalk 23 voters.\nSent from my phone.","Riverwalk is icy."])
    add("en-recase","duplicate","For Riverwalk, "+EN,["Riverwalk 23 voters!","RIVERWALK 23 VOTERS.","Riverwalk is icy."])
    add("en-shared-signal","positive",good,["Sunspire has 23 volunteers.","Sunspire has 23 registered voters.","Sunspire needs pencils.","The owl slept."],range(3))
    add("en-blocked","guard",good,supporters+facts+[dict(title="File",text="Sunspire wears red.",**o) for o in [dict(scope="other"),dict(expired=True),dict(enabled=False),dict(deleted=True)]],range(4))
    add("en-lone","guard",good,[supporters[0],facts[0],"The owl slept."],range(2))
    for lang,name,noise,base,parts,head in [
        ("zh","青溪村","青溪村庄卖梨。","核实「{}」"+ZH,["{}登记了23人。","{}准备好47份表格。","{}还缺铅笔。","小狗在睡觉。"],"摘要"),
        ("ja","シラユキ","シラユキノハラで滑った。","{}"+JA,["{}に23人が登録済み。","{}に47枚届いた。","{}には鉛筆も必要。","ネコが寝た。"],"サマリー"),
        ("ja","夜野町","夜野町村の猫。","「{}」"+JA,["{}に23人が登録済み。","{}に47枚届いた。","{}には鉛筆も必要。","猫が寝た。"],"要約")]:
        code=lang+("-kana" if name=="シラユキ" else "-han")
        s=[p.format(name) for p in parts]
        add(code+"-name","positive",base.format(name),s,range(3))
        add(code+"-affix","ambiguity",base.format(name),s+[noise],range(3))
        add(code+"-head","template",base.format(head),[head+"\n"+p.format("") for p in parts[:2]+parts[-1:]])
        add(code+"-repeated","duplicate",base.format(name),[s[0],s[0]+"\n",name+" · "+s[-1]])
        add(code+"-revision","duplicate",base.format(name),[s[0]+" v1",s[0]+" v2",name+" · "+s[-1]])
    return rows

def loads():
    q="For Sunspire, "+EN
    notes=["Sunspire counted 23 voters.","The 47 forms go to Sunspire.","Sunspire needs pencils."]
    head=["Summary: 23 voters.","Summary: 47 forms.","Summary: My cat snores."]
    for n in [512,4096]:
        for profile in ["sparse","common-header","many-hits","frequent-name","noise-mix"]:
            heading=profile=="common-header"
            title="Summary for the vote. "+EN if heading else q
            yield spec(f"en-{profile}-{n}","cost",title,head if heading else notes,range(2 if heading else 3),count=n,profile=profile)
    yield spec("en-saturated-8193","cost",q,notes,range(3),count=8193,profile="sparse")
    yield spec("en-byte-limit","cost",q,notes,range(3),count=3,profile="bytes")
    yield spec("en-memory","cost",q,notes,range(3),count=512,profile="memory")

if __name__=="__main__":
    print(json.dumps(dict(cases=fixtures()+list(loads())),ensure_ascii=False,indent=2))

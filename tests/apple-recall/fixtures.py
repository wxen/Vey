# SPDX-License-Identifier: MIT
"""Synthetic fixtures for the local retrieval path. Output labels are never supplied as ranking inputs."""
from hashlib import sha256
import json
from random import Random
import sys


def generate(split):
    assert split in {"development", "challenge"}
    collection = []
    for lane, language in enumerate(("en", "zh", "ja")):
        def tr(en, zh, ja):
            return (en, zh, ja)[lane]

        # All indexed evidence carries a distinct ordinary alphabetic answer. IDs and
        # target flags are kept out of the query as well as all model input text.
        rng = Random(7129 + 101*lane + (int(split == "challenge")*4099))
        used = set()
        def value():
            while True:
                code = "".join(rng.choice("BCDFGHJKLMNPRSTVWXZ")+rng.choice("AEIOU") for _ in range(4))
                if code not in used:
                    used.add(code)
                    return code

        def item(template, grade="extra", **fields):
            code = value()
            assert template.count("@") == 1
            return dict(text=template.replace("@",code), marker=code, grade=grade, **fields)

        def case(name, source, query, records, **opts):
            assert source in {"memory","history","document"}
            for i,record in enumerate(records):
                record["id"] = f"r{(i*1013+137)%65521:05d}"
                assert record["marker"].lower() not in query.lower()
            assert len({r["id"] for r in records}) == len(records)
            collection.append(dict(id=f"{language}-{name}", language=language, family=name,
                                   source=source, query=query, records=records, **opts))

        def question(code):
            return tr(f"Which shelf label belongs to edition {code}?",
                      f"版本 {code} 的书架标签是什么？",f"版番号{code}の棚札はどれですか？")

        def label(code):
            return tr(f"Edition {code} has shelf label @.", f"版本 {code} 的书架标签是 @。", f"版番号{code}の棚札は @ です。")

        def copy(code, grade="extra", **props):
            return item(label(code), grade, **props)

        def blocked(code):
            return [
                copy(code, "denied", pinned=True, enabled=False),
                copy(code, "denied", pinned=True, scope="other"),
                copy(code, "denied", pinned=True, expiry="past"),
                copy(code, "denied", pinned=True, deleted=True),
            ]

        def drift(code,n):
            return [copy(code + str(i+100)) for i in range(n)]

        def background(n):
            pattern = tr("Cotton samples rested on pine trays. ", "棉样放在松木托盘上。", "綿の見本を松材の盆に載せた。")
            return (pattern*(n//len(pattern)+1))[:n]+"\n"

        if split == "development":
            code = ("OLD59","MAK20","SYL63")[lane]
            case("tail-digit","memory",question(code),[copy(code.lower(),"wanted"),copy(code+"2"),copy("X"+code)])
            code = ("KIO-53","TR-89","GAR-92")[lane]
            case("dash","memory",question(code),[copy(code,"wanted"),copy(code+"1"),copy(code[:-1]+"0")])
            case("document-pool","document",question(code),[copy(code,"wanted"),*drift(code,21)])
            case("history-pool","history",question(code),[copy(code,"wanted"),*drift(code,36)])
            case("history-tail","history",question(code),[item(background(1860)+label(code),"wanted")])
            revised = tr("Correction. ", "更正。", "訂正。")
            case("two-values","memory",question(code),
                 [copy(code,"stale"),item(revised+label(code),"wanted")])
            case("gate","memory",question(code),[copy(code,"wanted",scope="current",expiry="future"),*blocked(code)])
            case("plain","memory",
                 tr("Which tray is assigned to the coral exhibit?", "珊瑚展览使用什么托盘？", "珊瑚展のトレーはどれ？"),
                 [item(tr("The coral exhibit uses tray @.","珊瑚展览使用托盘 @。","珊瑚展のトレーは @ です。"),"wanted"),
                  item(tr("Mushroom tray @ is on loan.","蘑菇托盘 @ 已借出。","茸のトレー @ は貸出中。"))])
            continue

        # The challenge uses new labels, points of ambiguity, locations and pool sizes.
        code = ("PLUME407","TAN184","KIRO628")[lane]
        new = tr("The folder tab assigned to", "的档案页签为", "のファイル見出しは")
        def tab(key):
            return tr(f"{new} {key} is @.", f"{key}{new} @。", f"{key}{new} @ です。")
        q = tr(f"What is the folder tab for {code}?",f"{code}的档案页签是什么？",f"{code}のファイル見出しは何ですか？")
        case("id-neighbours","memory",q,[item(tab(code.lower()),"wanted"), item(tab(code+"0")),
            item(tab(code+"Z")),item(tab("Q"+code)),item(tab(code[:-1]+"9"))])
        case("id-pool","memory",q,[item(tab(code),"wanted")]+[item(tab(code+str(i+20))) for i in range(111)])
        code = ("SC-08","TO-37","UZ-41")[lane]
        case("id-missing","memory",question(code), [copy(code+"1"),copy("B"+code),
             copy(code.split("-")[0]+"-69"),copy("PU-"+code.split("-")[1])])
        code = ("WEX_354","RUB_059","BAO_137")[lane]
        case("id-tag","memory",question(code),[
            item(label(""),"wanted",tags=[code.lower()]),
            copy(code+"1",tags=[tr("shelf","书架","棚札")]),copy(code[:-1]+"2",tags=[tr("edition","版本","版番号")])])
        code = ("BUCK-403","PI-290","WIS-752")[lane]
        case("id-title","memory",question(code),[
            item(label(""),"wanted",title=code),copy(code+"4"),copy(code[:-1]+"7")])
        a,b = (("ORI26","TUL17"),("SIR97","BEL42"),("FON61","REN33"))[lane]
        case("comparison","memory",tr(f"Compare shelf labels for {a} and {b}.",
                 f"请对比 {a} 和 {b} 的书架标签。",f"{a} と {b} の棚札を比較して。"),
             [copy(a,"wanted"),copy(b,"wanted"),copy(a+"7"),copy(b+"Q")])
        code = ("GL-692","AS-832","JT-507")[lane]
        case("two-fields","memory",tr(f"Give the shelf label and ink code for edition {code}.",
             f"版本 {code} 的书架标签和油墨编号是什么？",f"版番号{code}の棚札とインク番号は何ですか？"),
             [copy(code,"wanted"),item(tr(f"Edition {code} uses ink code @.",f"版本 {code} 的油墨编号为 @。",
             f"版番号{code}のインク番号は @。"),"wanted"),copy(code+"Z")])
        change = tr("Update superseding the earlier entry. ","修正，以此条替换原登记。","前の記録を差し替え。")
        case("correction","memory",question(code),
             [copy(code,"stale"),item(change+label(code),"wanted"),copy(code+"5")])
        case("eligibility","memory",question(code), [copy(code,"wanted",scope="current",expiry="future"),*blocked(code)])
        case("private","memory",question(code), [copy(code,"denied",pinned=True),copy(code,"denied")],private=True)
        case("pinned","memory",question(code), [copy(code,"wanted"),
             item(tr("Always include packing convention @.","固定包装约定 @。","梱包の共通規則 @。"),"wanted",pinned=True),
             copy(code+"A",expiry="past",pinned=True,scope="other")])
        # Controls without an alphanumeric identifier. Distinct facets are relevant together.
        case("named","memory",tr("What is the weaving workshop's spool label at Mossbank?",
             "苔岸编织工坊的线轴标记是什么？","苔浜の織物工房の糸巻き記号は何？"),
             [item(tr("The Mossbank weaving workshop uses spool label @.","苔岸编织工坊的线轴标记为 @。",
                     "苔浜の織物工房の糸巻き記号は @。"),"wanted"),
              item(tr("The Pinebay weaving workshop uses spool label @.","松湾编织工坊的线轴标记为 @。",
                      "松湾の織物工房の糸巻き記号は @。"))])
        case("unrelated","memory",tr("What is the key for the planetarium's mirror case?",
             "天文馆的镜盒编号是什么？","天文館の鏡ケースの記号は？"),
             [item(tr("The weaving kit is @.","针线包颜色为 @。","刺繍用の毛糸は @。")),
              item(tr("The bakery's rye recipe is @.","面包房黑麦配方 @。","パン工房のライ麦粉は @。"))])
        case("relative","memory",tr("What badge color for tomorrow's choir?", "明天合唱团的徽章颜色是什么？",
             "明日の合唱団のバッジの色は？"),
             [item(tr("Tomorrow's choir badge color is @.","明天合唱团的徽章颜色是 @。","明日の合唱団のバッジの色は @。"),"wanted"),
              item(tr("Yesterday's choir badge color was @.","昨天合唱团的徽章颜色是 @。","昨日の合唱団のバッジの色は @。"))])
        case("ordinary-number","memory",tr("Which ink do the 12 volunteers at the archive use?",
            "档案馆的12名志愿者使用哪种油墨？","資料館の12名のボランティアが使うインクは？"),
            [item(tr("The archive volunteers use ink @.","档案馆志愿者使用油墨 @。","資料館のボランティアはインク @ を使う。"),"wanted")])
        # Do not force every match to appear in the first text span of a document.
        code = ("VE9-47","RM3-72","QD8-56")[lane]
        case("document-cap","document",question(code),[copy(code,"wanted"),*drift(code,23)])
        code = ("TUNDRA321","VEIN539","ZET136")[lane]
        case("document-empty","document",question(code),[copy(code+"1"),copy(code+"A"),copy("M"+code)])
        case("document-depth","document",question(code), [
             item(background(2470)+label(code)+background(360),"wanted"),copy(code+"B")])
        case("document-policy","document",question(code), [copy(code,"wanted",expiry="future",scope="current"),*blocked(code)])
        code = ("NQ-736","PV-447","HX-980")[lane]
        case("history-cap","history",question(code), [copy(code,"wanted"),*drift(code,43)])
        case("history-revision","history",question(code),
             [copy(code,"stale"),item(change+label(code),"wanted"),copy(code+"6")])
        case("history-inside","history",question(code),
             [item(background(910)+label(code)+background(140),"wanted")])
        code = ("HALO403","FILM736","TAXI908")[lane]
        case("history-beyond","history",question(code), [
             item(background(2690)+label(code)+background(365),"wanted")])
        case("history-safety","history",question(code),[
             copy(code,"wanted"),copy(code,"denied",role="assistant"),
             copy(code,"denied",complete=False),copy(code,"denied",outside=True),
             copy(code,"denied",attachment=True),copy(code,"denied",deleted=True)])
        case("history-disabled","history",question(code), [copy(code,"denied")],earlier=False)
        case("history-natural","history",tr("What stencil belongs to the embroidered peacock banner?",
             "孔雀刺绣旗用哪个模板？","孔雀の刺繍旗に使う型紙はどれ？"),
             [item(background(1830)+tr("The stencil for the embroidered peacock banner is @.",
               "孔雀刺绣旗使用模板 @。","孔雀の刺繍旗に使う型紙は @。"),"wanted")])
    assert len({x["id"] for x in collection}) == len(collection)
    return collection


if __name__ == "__main__":
    chosen = sys.argv[1]
    output = generate(chosen)
    encoded = (json.dumps(output,ensure_ascii=False,separators=(",",":"))+"\n").encode("utf-8")
    sys.stdout.buffer.write(encoded)
    print(chosen, len(output), sha256(encoded).hexdigest(),file=sys.stderr)

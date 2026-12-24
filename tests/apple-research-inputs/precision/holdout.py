# SPDX-License-Identifier: MIT
"""Unseen until the source patch is frozen. Families need not have comparable difficulty."""
import json
from cases import spec

def cases():
    rows=[]
    def add(*args, **kw): rows.append(spec(*args, **kw))
    q="I need to host 36 visitors in 59 square metres. Check accessibility, aisle width, alcoves, chairs, bins, coats, badges, entry doors and catering. What are my options for the exhibition?"
    zh="有36名参观者，场地有59平方米，请先查一下入口、出口、入场安排、座位、储物柜、到场时间和展示板，再说说还有哪些东西必须带上。"
    ja="で36人を案内する。59平米の会場にどうやって入るか、いつどこで出会うか、いす、入口、出口、通路、食事、名札、展示の順番と準備物をまとめて。"
    hits=["We can fit 36 guests.","We rented 59 square metres."]
    spill=["The pond is frozen.","Phone the dentist."]
    for k,t,s in [("stamp","Record","："),("section","Reference","\n"),("line","Highlights"," – "),("bullet","Reminder"," | ")]:
        add("en-"+k,"template",t+" for my exhibition. "+q,["* "+t+s+x for x in hits+spill])
    add("en-frontmatter","template","Give a Summary of the exhibition. "+q,
        ["Day one\n## Summary\n36 guests.","Day two\n## Summary\n59 square metres.","Annual\n## Summary\nPet food."])
    add("en-common","template","Mention the latest Version in each reply. "+q,
        ["Version 3: 36 guests.","Version 9: 59 square metres.","Version 5: lunar eclipse."])
    add("en-common-word","template","Please review all orders. "+q,["Please admit 36 people.","Please book 59 square metres.","Please buy milk."])
    add("en-filler","template","Give me a Status update. "+q,
        ["The latest status is 36 visitors.","Check-in status lists 59 square metres.","Current status is rainy."])
    add("en-alias","ambiguity","For Phoenix, "+q,
        ["Phoenix admitted 36 people.","Phoenix rented 59 square metres.","Phoenix needs fans.","Phoenix flew across the sea."],range(3))
    add("en-plain-name","positive","For Rosemead, "+q,["Rosemead admitted 36.","Rosemead rented 59 square metres.","Rosemead needs fans."]+spill,range(3))
    add("en-real-heading","positive","For Rosemead, "+q,["Rosemead:\n36 people.","Rosemead:\n59 square metres.","Rosemead:\nBring fans."]+spill,range(3))
    add("en-overlap","positive","For “Yellow Grove”, "+q,
        ["Yellow Grove allows 36 people.","We rented 59 square metres in Yellow Grove.","Yellow Grove needs fans.","Yellow Groves is a book."],range(3))
    add("en-multiple","mixed","Overview for Rosemead. "+q,
        ["Overview: Rosemead admitted 36 guests.","Overview: 59 square metres in Rosemead.","Rosemead needs fans.","Overview: winter sports."],range(3))
    add("en-number-only","positive","For Rosemead, "+q,
        ["Rosemead expected 36.","Rosemead expected 59.","Rosemead needs fans."],range(3))
    add("en-copied","duplicate","For Phoenix, "+q,
        ["Phoenix admitted 36. [rev. 13]","Phoenix admitted 36. [rev. 21]","Phoenix was my first pet."])
    add("en-case","duplicate","For Phoenix, "+q,
        ["Phoenix admitted 36!","PHOENIX admitted 36.","Phoenix was my first pet."])
    add("en-footer","duplicate","For Phoenix, "+q,
        ["Phoenix admitted 36.","Phoenix admitted 36.\nExported by Liv","Phoenix was my first pet."])
    add("en-edited-footer","duplicate","For Phoenix, "+q,
        ["Phoenix admitted 36.\nFrom Liv","Phoenix admitted 36.\nFrom Rory","Phoenix was my first pet."])
    add("en-short","ordinary","Which rooms in Rosemead have a ramp?",["Rosemead east has one ramp.","Rosemead north has stairs.","Jellyfish drift quietly."])
    add("en-unrelated","ordinary","Help me water the plants.",["Time to fry onions.","Get ready for bed."],[])
    add("en-late","guard","For Rosemead, "+q,
        ["Rosemead expected 36.","Rosemead rented 59 square metres.","Rosemead needs fans.",dict(title="Lease",text="Rosemead needs lamps.",scope="elsewhere"),dict(title="Design",text="Rosemead needs chairs.",expired=True)],range(3))
    add("zh-label","template","请查看「简报」。"+zh,["简报：有36人。","简报：共59平米。","简报：邻居养猫。"])
    add("zh-directory","template","请看「情况说明」。"+zh,["# 情况说明\n36人。","# 情况说明\n59平米。","# 情况说明\n新鲜梨。"])
    add("zh-project","positive","「蒲柳馆」"+zh,["蒲柳馆准备接待36人。","蒲柳馆租了59平米。","蒲柳馆还缺扇子。","小猫在睡觉。"],range(3))
    add("zh-affix","ambiguity","「蒲柳馆」"+zh,["蒲柳馆准备接待36人。","蒲柳馆租了59平米。","蒲柳馆还缺扇子。","蒲柳馆藏是老奶奶写的散文。"],range(3))
    add("zh-export","duplicate","「蒲柳馆」"+zh,["蒲柳馆接待36人。","蒲柳馆接待36人。\n新导出。","蒲柳馆藏是老奶奶写的散文。"])
    add("zh-short","ordinary","帮我找一下蒲柳馆的门票。",["蒲柳馆的门票十元。","蒲柳馆可以免费入场。","猫睡着了。"])
    add("ja-header","template","ガイド"+ja,["ガイド｜36人。","ガイド｜59平米。","ガイド｜野鳥の紹介。"])
    add("ja-section","template","「連絡事項」"+ja,["連絡事項\n36人。","連絡事項\n59平米。","連絡事項\n犬の散歩。"])
    add("ja-project","positive","トキハナ"+ja,["トキハナには36名の予約あり。","トキハナの床は59平米。","トキハナには扇風機も必要。","トキハナビという本。"],range(3))
    add("ja-revision","duplicate","トキハナ"+ja,["トキハナは36名。第2版","トキハナは36名。第4版","トキハナは昔の猫の名前。"])
    add("ja-phrase","positive","「秋ノ里」"+ja,["秋ノ里には36名の予約あり。","秋ノ里の床は59平米。","秋ノ里には扇風機も必要。","冬の雑誌。"],range(3))
    add("ja-short","ordinary","秋ノ里の床面積は？",["秋ノ里の床は59平米。","お茶を入れる。"],[0])
    return rows
if __name__=="__main__":
    print(json.dumps(dict(cases=cases()),ensure_ascii=False,indent=2))

"""Exercise the two independent local implementations using anonymous pipes."""
import json, subprocess, sys

web=["node",sys.argv[1]]
apple=[sys.argv[2]]
def call(cmd,action,payload,accept=True):
    data=payload if isinstance(payload,bytes) else json.dumps(payload,ensure_ascii=False,separators=(',',':')).encode('utf-8')
    proc=subprocess.run([*cmd,action],input=data,capture_output=True,timeout=20)
    if accept:
        assert proc.returncode==0, (action,'unexpected rejection')
        return json.loads(proc.stdout)
    assert proc.returncode==2 and not proc.stdout,(action,'invalid input accepted')

def interact(src,dest):
    samples=[
        {"version":1,"notes":[{"title":"航线","text":"North pier"}],"chat":{"title":"Trip","messages":[{"role":"user","text":"どこ？"},{"role":"assistant","text":"北港"}]},"appearance":{"theme":"light","glass":True,"size":17}},
        {"version":1,"notes":[],"appearance":{"theme":"system","glass":False,"size":14}},
        {"version":1,"notes":[{"title":"","text":"value\n{}: [{\\ \"三语\"}] 👩‍💻"}]},
        {"version":1,"notes":[{"title":"memo","text":"y"*8192} for _ in range(64)]},
        {"version":1,"notes":[],"chat":{"title":"自然","messages":[{"role":"user" if i%2==0 else "assistant","text":"一二三 "*170} for i in range(500)]}},
        {"version":1,"notes":[],"chat":{"title":"size","messages":[{"role":"user","text":"a"*131072} for _ in range(7)]}},
    ]
    for sample in samples:
        enc=call(src,'seal',sample)
        assert len(enc['key'])==43 and len(enc['compact'].split('.'))==5 and enc['key'] not in enc['compact']
        restored=call(dest,'open',enc)
        assert restored==sample
        other=call(dest,'seal',sample)
        assert other['key']!=enc['key'] and other['compact']!=enc['compact']
        call(dest,'open',dict(enc,key=other['key']),False)
        call(dest,'open',dict(enc,compact=enc['compact']+'='),False)
    for payload in [
        b'{"version":1,"version":1,"notes":[{"title":"","text":"abc"}]}',
        b'{"version":1.0,"notes":[{"title":"","text":"abc"}]}',
        {"version":1,"notes":[{"title":"","text":"密钥：禁止传输"}]},
        {"version":1,"notes":[{"title":"","text":"passphrase = secret"}]},
        {"version":1,"notes":[{"title":"","text":"n"*8193}]},
        {"version":1,"notes":[],"chat":{"title":"","messages":[{"role":"system","text":"hidden"}]}},
        {"version":1,"notes":[{"title":"","text":"approved"}],"services":[]},
        {"version":1,"notes":[],"appearance":{"theme":"light","glass":1,"size":15}},
        {"version":1,"notes":[],"appearance":{"theme":"light","glass":True,"size":13}},
        {"version":1,"notes":[],"appearance":{"theme":"light","glass":True,"size":22,"apiKey":None}},
    ]:
        call(src,'seal',payload,False)

interact(apple,web)
interact(web,apple)
print("CryptoKit and Web Crypto exchanged 12 packets. Both rejected 44 invalid cases.")

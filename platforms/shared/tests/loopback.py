#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Test a local-only model turn with the Windows libcurl path on the host."""
import http.server,json,os,secrets,subprocess,threading
from pathlib import Path
ROOT=Path(__file__).resolve().parents[3]
binary=Path(os.environ.get("VEY_TEST_DIR",ROOT/".build/client-tests"))/"loopback"
key=secrets.token_urlsafe(32)
trace=[]

class Test(http.server.BaseHTTPRequestHandler):
    def log_message(self,*args):pass
    def do_POST(self):
        assert self.client_address[0]=="127.0.0.1"
        assert self.path=="/v1/chat/completions" and self.headers.get("Authorization")=="Bearer "+key
        assert self.headers.get("Proxy-Authorization") is None
        body=json.loads(self.rfile.read(int(self.headers['Content-Length'])))
        last=body["messages"][-1]
        text=last["content"] if last["role"]=="user" else "tool"
        trace.append(text)
        code={"redirect":307,"forbidden":401,"upstream":502,"proxy-failure":407}.get(text,200)
        self.send_response(code)
        if code==307:self.send_header("Location","http://127.0.0.1:"+str(self.server.server_port)+"/must-not-follow")
        self.send_header("Connection","close")
        self.end_headers()
        if code!=200:return
        if text in ("stream","interrupted"):
            self.wfile.write(b'data: {"choices":[{"delta":{"content":"ok"}}]}\n\n')
            if text=="stream":
                self.wfile.write(b'data: {"choices":[{"delta":{},"finish_reason":"stop"}]}\n\ndata: [DONE]\n\n')
            return
        msg={"role":"assistant","content":"ok"}
        reason="stop"
        if text.startswith("Calculate") or text=="injected-tool":
            name="calculate" if text.startswith("Calculate") else "web_search"
            args={"a":6,"b":7,"operation":"multiply"} if name=="calculate" else {"query":"blocked"}
            msg={"role":"assistant","content":"","tool_calls":[{"id":"one","type":"function",
                "function":{"name":name,"arguments":json.dumps(args)}}]}
            reason="tool_calls"
        elif text=="tool":
            assert json.loads(last["content"])["result"]==42
            msg["content"]="42"
        self.wfile.write(json.dumps({"choices":[{"message":msg,"finish_reason":reason}]}).encode())

with http.server.HTTPServer(("127.0.0.1",0),Test) as server:
    thread=threading.Thread(target=server.serve_forever,daemon=True)
    thread.start()
    try:
        result=subprocess.run([binary],input=json.dumps({"port":server.server_port,"key":key})+"\n",
                              text=True,capture_output=True,timeout=25)
        assert key not in result.stdout and key not in result.stderr
        if result.returncode:
            print(result.stderr[:350])
            raise SystemExit("Native local request test did not pass")
        expected=["plain","redirect","forbidden","upstream","proxy-failure","injected-tool","Calculate 6 × 7",
                  "tool","independent review","synthesis","stream","interrupted"]
        assert trace==expected,(len(trace),len(expected))
        print(result.stdout.strip())
        print("No redirected, unauthorized, partial or proxy-failed call was replayed.")
    finally:
        server.shutdown();thread.join()

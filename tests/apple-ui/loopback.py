#!/usr/bin/env python3
"""An opt-in localhost fixture for the Apple UI tests. No keys and no persistent state."""
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
import json, time, threading

log_lock = threading.Lock()
def record(message, flush=True):
    with log_lock:
        print(message, flush=flush)

class Fixture(BaseHTTPRequestHandler):
    protocol_version="HTTP/1.1"
    def log_message(self,*args):
        pass

    def do_POST(self):
        record("POST attempt",flush=True)
        fixture_key = self.headers.get("Authorization") == "Bearer vey-device-fixture"
        if self.path!='/v1/chat/completions' or (self.headers.get("Authorization") and not fixture_key):
            self.send_error(403); return
        length=int(self.headers.get("Content-Length",0))
        if not 0 < length < 256*1024:
            self.send_error(400); return
        request=json.loads(self.rfile.read(length))
        messages=request["messages"]
        expected = "vey-local" if fixture_key else "local-fixture"
        if request.get("model")!=expected or not messages:
            self.send_error(422); return
        last=messages[-1]
        reply=last.get("role")=="tool"
        if fixture_key:
            if last.get("content") != "Run the private fixture" or request.get("tools") or not request.get("stream"):
                self.send_error(422); return
            if max(request.get("max_tokens", 0), request.get("max_completion_tokens", 0)) > 2048:
                self.send_error(422); return
            record("received isolated local turn", flush=True)
            deltas=([{"role":"assistant"}, {"content":"Local chat confirmed"}],"stop")
        elif last.get("role")=="user" and "Which door for Ember Theatre?" in last.get("content",""):
            content=last["content"]
            if request.get("tools") or "north service door" not in content or "east side annex" in content:
                self.send_error(422); return
            if not request.get("stream"):
                if "[S1] Ember Theatre" not in content:
                    self.send_error(422); return
                first="Check the doors" in content
                if not first and "independent alternatives" not in content:
                    self.send_error(422); return
                report="Verified entrance [S1]" if first else "OMITTED_PARTIAL_REPORT"
                record("received door check" if first else "received countercheck", flush=True)
                data=json.dumps({"id":"study","model":"local-fixture","object":"chat.completion",
                     "choices":[{"index":0,"message":{"role":"assistant","content":report},
                     "finish_reason":"stop" if first else "length"}]}).encode()
                self.send_response(200)
                self.send_header("Content-Type","application/json")
                self.send_header("Content-Length",str(len(data)))
                self.end_headers();self.wfile.write(data);return
            if not all(t in content for t in ("Verified entrance [S1]","Missing reports: 1",
                    "Original excerpts")) or "OMITTED_PARTIAL_REPORT" in content:
                self.send_error(422); return
            record("received checked synthesis",flush=True)
            deltas=([{"role":"assistant"},{"content":"Confirmed entrance [S1]"}],"stop")
        elif not request.get("stream"):
            self.send_error(422);return
        elif last.get("content")=="Show a sample page":
            record("received inline example")
            deltas=([{"role":"assistant"}, {"content":"Open this example in the editor.\n\n```HTML\n"},
                     {"content":"<main><h1>Morning garden</h1></main>\n```"}],"stop")
        elif last.get("content")=="Show two more examples":
            record("received multiple examples")
            deltas=([{"role":"assistant"},{"content":"Two separate trail signs.\n\n~~~html\n<h2>Western trail</h2>\n~~~\n"},
                     {"content":"\n<html><body><h2>Northern trail</h2></body></html>"}],"stop")
        elif last.get("content")=="Test a stopped turn":
            record("received stopped turn",flush=True)
            deltas=([{"role":"assistant"}],"content_filter")
        elif last.get("role")=="user" and "Which berth for vessel Solandra?" in last.get("content",""):
            if "Solandra has berth 312." not in last["content"]:
                self.send_error(422); return
            record("received verified initial note",flush=True)
            deltas=([{"role":"assistant"},{"content":"Checked the supplied note"}],"stop")
        elif not any(m.get("role")=="user" and m.get("content")=="Calculate 6 * 7" for m in messages):
            self.send_error(422);return
        elif reply:
            if str(last.get("content")).strip()!="42" or last.get("tool_call_id")!="local-turn":
                self.send_error(400);return
            deltas=([{"role":"assistant"},{"content":"Local result "},{"content":"42"}],"stop")
        else:
            if not any(e.get("function",{}).get("name")=="calculate" for e in request.get("tools",[])):
                self.send_error(400);return
            deltas=([{"role":"assistant","tool_calls":[{"index":0,"id":"local-turn","type":"function",
                            "function":{"name":"calculate","arguments":'{"expression":"6'}}]},
                     {"tool_calls":[{"index":0,"function":{"arguments":'*7"}'}}]}],"tool_calls")
        if reply or deltas[1]=="tool_calls":
            record("received checked tool result" if reply else "received first request",flush=True)
        self.send_response(200)
        self.send_header("Content-Type","text/event-stream")
        self.send_header("Cache-Control","no-store")
        self.send_header("Connection","close")
        self.end_headers()
        for value in [*deltas[0],None]:
            packet={"id":"apple-test","object":"chat.completion.chunk","model":"local-fixture",
                    "choices":[{"index":0,"delta":value or {},"finish_reason":None if value else deltas[1]}]}
            data=("data: "+json.dumps(packet)+"\n\n").encode()
            for i in range(0,len(data),17):
                self.wfile.write(data[i:i+17]);self.wfile.flush()
            time.sleep(0.04)
        self.wfile.write(b"data: [DONE]\n\n");self.close_connection=True

    def do_GET(self):
        if self.path!="/v1/models":self.send_error(404);return
        auth = self.headers.get("Authorization")
        if auth and auth != "Bearer vey-device-fixture": self.send_error(403); return
        if auth: record("received local model check", flush=True)
        data=json.dumps({"data":[{"id":"vey-local" if auth else "local-fixture"}]}).encode()
        self.send_response(200)
        self.send_header("Content-Type","application/json")
        self.send_header("Content-Length",str(len(data)))
        self.end_headers();self.wfile.write(data)

if __name__=="__main__":
    with ThreadingHTTPServer(("127.0.0.1",0),Fixture) as server:
        record(server.server_address[1],flush=True)
        server.serve_forever()

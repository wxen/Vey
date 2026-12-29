#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Local HTTP/1.1 fixture. It never opens an upstream connection or uses an account."""
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
import contextlib,json,socket,subprocess,sys,threading,time

def event(payload):
    return b'data: '+json.dumps(payload,separators=(',',':')).encode()+b'\r\n\r\n'
def choice(part,finish=None):
    return {'choices':[{'delta':part,'finish_reason':finish}]}
class Server(ThreadingHTTPServer):
    daemon_threads=True
    request_queue_size=32
    def __init__(self,penalty=0):
        self.counts={};self.total=0;self.connections=0;self.lock=threading.Lock();self.bad=[];self.penalty=penalty
        super().__init__(('127.0.0.1',0),Handler)
    def handle_error(self,request,address):
        if not isinstance(sys.exc_info()[1],(BrokenPipeError,ConnectionResetError)):self.bad.append('handler')
class Handler(BaseHTTPRequestHandler):
    protocol_version='HTTP/1.1'
    def log_message(self,*_):pass
    def setup(self):
        super().setup()
        self.request.setsockopt(socket.IPPROTO_TCP,socket.TCP_NODELAY,1)
        with self.server.lock:
            self.server.connections+=1
            self.index=self.server.connections
        if self.server.penalty:time.sleep(self.server.penalty)
    def do_GET(self):
        self.server.bad.append('unexpected-get');self.send_error(400)
    def do_POST(self):
        count=int(self.headers.get('Content-Length',0))
        body=self.rfile.read(count)
        text='benchmark'
        request={}
        if self.path=='/v1/chat/completions':
            request=json.loads(body)
            text=request['messages'][-1]['content']
            if 'stream_options' in request:self.server.bad.append('gateway-option')
        elif self.path!='/bench':self.server.bad.append('unexpected-path')
        if self.headers.get('Cookie') or self.headers.get('Proxy-Authorization'):
            self.server.bad.append('credential-leak')
        with self.server.lock:
            self.server.counts[text]=self.server.counts.get(text,0)+1
            self.server.total+=1
        if text=='must-not-send':self.server.bad.append('revoked-evidence')
        if text=='drop':
            self.connection.shutdown(socket.SHUT_RDWR);self.connection.close();self.close_connection=True;return
        if text=='redirect':
            self.send_response(307);self.send_header('Location','/forbidden');self.send_header('Content-Length','0');self.end_headers();return
        if text=='limit':
            self.send_response(200);self.send_header('Content-Length',str(20*1024*1024));self.end_headers();self.wfile.write(b'X'*4096);self.wfile.flush();time.sleep(.05);self.close_connection=True;return
        usage={'prompt_tokens':64,'completion_tokens':4}
        if text!='unknown':usage.update(prompt_cache_hit_tokens=0 if text=='zero' else 32,prompt_cache_miss_tokens=64 if text=='zero' else 32)
        message={'content':'visible' if text=='stages' else '  ' if text=='whitespace' else text}
        stop='stop'
        if text=='tool':
            stop='tool_calls'
            message={'tool_calls':[{'index':0,'id':'tool-1','type':'function','function':{'name':'test','arguments':'{}'}}]}
        if text=='format-only':
            message={'content':'\u200b\u200d\u2060\u2066\ufe0f\u2069\u034f\u3164\u115f\u180b\uffa0\U000e0100'}
        if text=='format-prefix':
            message={'content':'\u200b\u2066👩🏽‍💻\u2069 e\u0301 文字'}
        pieces=[]
        if text=='benchmark':
            pieces=[(0,b'ok')]
        elif request['stream']:
            if text in ('slow','delayed','sibling'):pieces.append((0,b': initial\r\n\r\n'))
            if text=='stages':
                pieces.extend([(0,b': heartbeat\r\n\r\n'),(.028,b'da'),(.004,b'ta: {"choices":[{"delta":{"reasoning_content":"PRIVATE"}}]}\r\n\r\n')])
            if text=='first-printable':
                pieces.append((0,event(choice({'content':'  '}))))
                message={'content':'First line'}
            terminal=choice({},stop)
            if text!='tail':terminal['usage']=usage
            delay={'slow':.7,'delayed':.15,'stages':.035,'sibling':.03,'first-printable':.013}.get(text,0)
            pieces.extend([(delay,event(choice(message))),({'stages':.012,'first-printable':.24}.get(text,0),event(terminal))])
            if text=='tail':pieces.append((0,event({'choices':[],'usage':usage})))
            pieces.append((0,b'data: [DONE]\r\n\r\n'))
        else:
            pieces=[(0,json.dumps({'choices':[{'message':message,'finish_reason':stop}],'usage':usage}).encode())]
        if text=='burst' and request['stream']:
            pieces=[(.0003,event(choice({'content':'a'})))]*1536 + pieces[-2:]
        self.send_response(200)
        self.send_header('Content-Type','text/event-stream' if request.get('stream') else 'application/json')
        self.send_header('X-Connection',str(self.index))
        self.send_header('Set-Cookie','fixture=must-never-be-sent')
        self.send_header('Content-Length',str(sum(len(data) for _,data in pieces)))
        self.end_headers()
        for delay,data in pieces:
            if delay:time.sleep(delay)
            self.wfile.write(data);self.wfile.flush()
@contextlib.contextmanager
def serving(penalty=0):
    server=Server(penalty)
    thread=threading.Thread(target=server.serve_forever,daemon=True);thread.start()
    try:yield server
    finally:
        server.shutdown();server.server_close();thread.join()
        if server.bad:raise AssertionError(server.bad)
if __name__=='__main__':
    with serving() as server:
        run = subprocess.run([sys.argv[1],str(server.server_port)],timeout=40)
        if run.returncode: print('Failure after', server.counts);run.check_returncode()
        assert server.counts.get('must-not-send') is None
        assert all(server.counts.get(key)==1 for key in ['drop','redirect','limit','healthy'])
        print('Local requests',server.total,'TCP sockets',server.connections)

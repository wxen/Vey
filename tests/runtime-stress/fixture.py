# SPDX-License-Identifier: MIT
"""A loopback-only SSE producer. It never connects to an upstream service."""
import functools, json, socket, sys, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

def encode(d):return json.dumps(d,ensure_ascii=False,separators=(',',':')).encode()
def event(text,finish=None,usage=None):
 part={'content':text}if isinstance(text,str)else text
 d={'choices':[{'index':0,'delta':part,'finish_reason':finish}]}
 if usage:d['usage']={'prompt_tokens':51,'completion_tokens':usage}
 return b'data: '+encode(d)+b'\r\n\r\n'
END=event({},'stop',17)+b'data: [DONE]\r\n\r\n'
CORE='😃数据あ⚓'*120
SMALL=b''.join(event(CORE[i:i+24])for i in range(0,len(CORE),24))+END
chunk=event("a")
@functools.lru_cache(maxsize=18)
def make(mode,stream=True):
 if mode in ('whole','small','tiny','one'):return SMALL
 if mode=='utf8':return event('🌊')+event('🌱🙂あ文' * 1900)+END
 if mode=='rapid':return chunk*1024+END
 if mode in ('long','large'):
  total=900*1024 if mode=='long' else 1100*1024
  if not stream:return encode({'choices':[{'index':0,'message':{'role':'assistant','content':'t'*total},'finish_reason':'stop'}],'usage':{'prompt_tokens':51,'completion_tokens':17}})
  return event('t'*16384)*(total//16384)+event('t'*(total%16384))+END
 if mode=='tools':
  head={'tool_calls':[{'id':'c1','type':'function','index':0,'function':{'name':'calculate','arguments':'{"expression":"21'}}]}
  tail={'tool_calls':[{'index':0,'function':{'arguments':'*2"}'}}]}
  return event(head)+event(tail)+event({},'tool_calls',32)+b'data: [DONE]\r\n\r\n'
 if mode=='pair':return event("first")+event("tail")+END
 if mode=='reset':return b''
 if mode=='cut':return event("number")+b'data: {"choices":[{"index":0,"delta":{"content":"par'
 if mode=='truncated':return event("short")+b'data: whatever\n\n'
 if mode=='quota':return b'{}'
 if mode=='fail':return b'{}'
 if mode=='ok-zero':return event('')+END
 if mode in ['warm','recover','cancel','quiet']:return chunk+END
 raise AssertionError('non-fixture mode')
class Server(ThreadingHTTPServer):
 daemon_threads=True
 def __init__(self):
  super().__init__(('127.0.0.1',0),Handler)
  self.sockets=0;self.total=0;self.invalid=0
 def handle_error(self,req,addr):
  if not isinstance(sys.exc_info()[1],(BrokenPipeError,ConnectionResetError)):self.invalid+=1
class Handler(BaseHTTPRequestHandler):
 protocol_version='HTTP/1.1'
 def log_message(self,*a):pass
 def setup(self):
  super().setup();self.server.sockets+=1
  self.request.setsockopt(socket.IPPROTO_TCP,socket.TCP_NODELAY,1)
 def do_POST(self):
  n=int(self.headers.get('Content-Length',0))
  assert self.path=='/v1/chat/completions' and 0<n<8192 and not self.headers.get('Authorization')
  self.server.total+=1
  req=json.loads(self.rfile.read(n));name=req['messages'][-1]['content'];stream=req['stream']
  assert req['model']=='fixture'
  if name=='reset':
   self.close_connection=True;self.connection.shutdown(socket.SHUT_RDWR);return
  if name=='quiet':time.sleep(.17)
  data=make(name,stream)
  self.send_response(429 if name=='quota'else 503 if name=='fail' else 200)
  self.send_header('Content-Type','text/event-stream' if stream else 'application/json')
  self.send_header('Content-Length',str(len(data)+(400 if name=='cut'else 0)))
  self.end_headers()
  if name=='rapid':
   for i in range(1024):
    self.wfile.write(chunk);time.sleep(.0003)
   self.wfile.write(END)
  elif name=='cancel':
   self.wfile.write(data[:len(chunk)]);time.sleep(.17);self.wfile.write(data[len(chunk):])
  elif name in ['small','tiny','one','tools','utf8','pair']:
   size={'small':129,'tiny':7,'one':1,'utf8':11,'tools':5,'pair':len(chunk)}[name]
   for offset in range(0,len(data),size):
    self.wfile.write(data[offset:offset+size])
    if name=='pair':time.sleep(.005)
  else:self.wfile.write(data)
  if name=='cut':
   self.close_connection=True;self.connection.shutdown(socket.SHUT_RDWR)

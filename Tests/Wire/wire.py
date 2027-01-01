from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
from threading import Thread
from collections import Counter
import base64,json,subprocess
seen=Counter()
errors=[]
class H(BaseHTTPRequestHandler):
 def log_message(self,*args):pass
 def do_GET(self):
  errors.append("unexpected GET")
  self.send_error(404)
 def do_POST(self):
  try:
   seen[self.path]+=1
   assert not any(i in self.headers for i in ('Authorization','x-api-key','Cookie'))
   _,case,route=self.path.split('/',2)
   assert route in ('chat/completions','messages')
   claude=route=='messages'
   payload=json.loads(self.rfile.read(int(self.headers['Content-Length'])))
   assert payload['model']=='local-test' and payload['stream']==False
   image,text=payload['messages'][0]['content']
   if claude:
    assert self.headers['anthropic-version']=='2023-06-01' and payload['max_tokens']==32
    b=image['source']['data']
    result={'content':[{'type':'text','text':'blue'}],'stop_reason':{'cut':'max_tokens','refusal':'refusal'}.get(case,'end_turn')}
   else:
    b=image['image_url']['url'].split(',',1)[1]
    result={'choices':[{'message':{'content':'blue'},'finish_reason':{'cut':'length','refusal':'content_filter'}.get(case,'stop')}]}
   assert base64.b64decode(b).startswith(b'\x89PNG') and 'square' in text['text']
   status={'auth':401,'timeout':504,'server':500,'limited':429,'redirect':307}.get(case,200)
   data=b'{' if case=='bad' else b' '*2000001 if case=='large' else json.dumps(result).encode()
   self.send_response(status)
   if case=='redirect':self.send_header('Location','/not-allowed')
   self.send_header("Content-Length",str(len(data)));self.send_header('Content-Type','application/json');self.end_headers()
   self.wfile.write(data)
  except (ConnectionResetError,BrokenPipeError):pass
  except Exception as e:errors.append(str(type(e)));self.send_error(400)
with ThreadingHTTPServer(('127.0.0.1',0),H) as server:
 t=Thread(target=server.serve_forever,daemon=True);t.start()
 try:subprocess.run(['./wire',str(server.server_port)],check=True,timeout=45)
 finally:server.shutdown()
print('tasks',sum(seen.values()),'unique',len(seen),'errors',errors)
assert not errors and sum(seen.values())==len(seen)==20 and not any('disabled' in k or 'not-allowed' in k for k in seen)
print('PASS both protocols, no redirect follow, no retries, disabled sends nothing')

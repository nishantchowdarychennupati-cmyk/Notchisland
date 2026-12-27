import http.server,wave,struct,math,urllib.parse,os
w=wave.open('t.wav','wb'); w.setnchannels(1); w.setsampwidth(2); w.setframerate(22050)
w.writeframes(b''.join(struct.pack('<h',int(6000*math.sin(i*2*math.pi*330/22050))) for i in range(22050*90))); w.close()
class H(http.server.SimpleHTTPRequestHandler):
    def do_GET(s):
        if s.path.startswith('/say?'):
            open('state.txt','w').write(s.path); s.send_response(200); s.send_header('Content-Length','0'); s.end_headers(); return
        super().do_GET()
    def log_message(s,*a): pass
http.server.ThreadingHTTPServer(('127.0.0.1',8123),H).serve_forever()

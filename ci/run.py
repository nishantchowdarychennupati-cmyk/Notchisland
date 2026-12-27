import subprocess,sys,time,os,re
part=sys.argv[1]; P=os.environ['NIPID']; ROOT=os.getcwd(); out=[]
def run(*a,**k): 
    try: return subprocess.run([str(x) for x in a],capture_output=True,text=True,timeout=k.get('timeout',25)).stdout
    except subprocess.TimeoutExpired: return 'TIMEOUT'
def say(*a): s=' '.join(map(str,a)); print(s,flush=True); out.append(s); open('shots/play.txt','a').write(s+'\n')
def shot(n): run('screencapture','-x','shots/%s-%s.png'%(part,n))
size=run('./mouse','size').split(); W=int(size[0]); H=int(size[1]); say('screen',size)
def away(): run('./mouse','move',W/2-60,H*0.75,0.2); time.sleep(1.2)
def island():
    run('./mouse','move',W/2,60,0.05); run('./mouse','move',W/2,6,0.3); time.sleep(1.3)
def buttons(pid=None):
    t=run('./ax',pid or P); open('shots/ax.txt','a').write(t+'\n---\n'); return [l.split('\t') for l in t.splitlines() if '\t' in l]
def clickapp(app,*names):
    pid=run('pgrep','-x',app).split()
    if not pid: return False
    for b in buttons(pid[0]):
        if any(n.lower() in b[3].lower() for n in names): run('./mouse','move',b[0],b[1],0.2); run('./mouse','click'); time.sleep(3); return b
    return False
def find(*names):
    for b in buttons():
        if any(re.search(r'\b'+n+r'\b',b[3],re.I) for n in names): return b
def press(label):
    island(); b=find('play','pause','play.fill','pause.fill')
    if not b: say('  no play button!',[x[3] for x in buttons()][:14]); shot('nobutton'); return False
    run('./mouse','move',b[0],b[1],0.25); time.sleep(0.2); run('./mouse','click'); time.sleep(1.6); return True
F='build/NotchIsland.app/Contents/Frameworks/MediaRemoteAdapter.framework'; PL='build/NotchIsland.app/Contents/Resources/mediaremote-adapter.pl'
def helper(*a):
    try: r=subprocess.run(['/usr/bin/perl',PL,F,*a],capture_output=True,text=True,timeout=12)
    except subprocess.TimeoutExpired: return 'timeout','',''
    return r.returncode,r.stdout,r.stderr.strip()
def remote():
    import json
    try: d=json.loads(helper('get','--no-artwork')[1]) or {}
    except Exception as e: return 'none'
    return {k:d.get(k) for k in('bundleIdentifier','parentApplicationBundleIdentifier','playing','playbackRate','title')}, {c.get('identifier'):c.get('enabled') for c in d.get('supportedCommands') or [] if c.get('identifier') in (0,1,2,4,5)}
def series(name,truth):
    """Pause and play from the island four times, and ask the player each time."""
    ok=0
    for i,wait in enumerate([0,0,0,12]):
        time.sleep(wait); before=truth()
        if i==2: away()
        if not press(name): break
        after=truth(); good=before!=after and None not in(before,after); ok+=good
        say(name,'click',i+1,'was',before,'now',after,'OK' if good else 'FAIL')
        if not good: shot(name+'-fail%d'%i); say('   ',remote())
    away(); return ok
def web():
    try: return 'playing=true' in open('web/state.txt').read()
    except OSError: return None
if part=='web':
    os.chdir('web'); srv=subprocess.Popen([sys.executable,'serve.py']); os.chdir(ROOT); time.sleep(4)
    for name,app,q in(('safari','Safari',''),('chrome','Google Chrome',''),('chrome-handlers','Google Chrome','h=1&')):
        try: os.remove('web/state.txt')
        except OSError: pass
        url='http://127.0.0.1:8123/page.html?%sn=%s'%(q,name)
        say('opening',name); r=run('open','-a',app,url,timeout=40); time.sleep(9); shot(name+'0')
        run('./mouse','move',W/2,H*0.6,0.2); run('./mouse','click'); time.sleep(3); shot(name)
        say(name,'page playing',web(),remote())
        if web(): series(name,web)
        for c in('2','1','0','2'):
            b=web(); r=helper('send',c); time.sleep(1.2); say('  direct send',c,'exit',r[0],r[2][:150],'was',b,'now',web())
        run('pkill','-x',app); time.sleep(2)
    srv.terminate()
else:
    import wave,struct,math
    w=wave.open('song.wav','wb'); w.setnchannels(1); w.setsampwidth(2); w.setframerate(22050); w.writeframes(b''.join(struct.pack('<h',int(5000*math.sin(i*.09))) for i in range(22050*90))); w.close()
    run('afconvert','-f','m4af','-d','aac','song.wav','song.m4a')
    def osa(s):
        try: return subprocess.run(['osascript','-e',s],capture_output=True,text=True,timeout=15)
        except subprocess.TimeoutExpired: return subprocess.CompletedProcess(s,1,'','TIMEOUT')
    def music():
        try: r=osa('tell application "Music" to player state as string')
        except subprocess.TimeoutExpired: return None
        return {'playing':True,'paused':False,'stopped':False}.get(r.stdout.strip())
    DB=os.path.expanduser('~/Library/Application Support/com.apple.TCC/TCC.db')
    def allow(value,req='NULL'):
        run('sudo','sqlite3',DB,"DELETE FROM access WHERE client='local.notchisland.app' AND service='kTCCServiceAppleEvents'")
        if value is not None:
            r=subprocess.run(['sudo','sqlite3',DB,"INSERT INTO access(service,client,client_type,auth_value,auth_reason,auth_version,csreq,indirect_object_identifier_type,indirect_object_identifier,flags) VALUES('kTCCServiceAppleEvents','local.notchisland.app',0,%d,3,1,%s,0,'com.apple.Music',0)"%(value,req)],capture_output=True,text=True); say('tcc',value,req[:12],r.stderr)
        run('sudo','pkill','-x','tccd'); run('pkill','-x','tccd'); time.sleep(1)
    run('open','-a','Music',timeout=40); time.sleep(8); say('welcome',clickapp('Music','Start Listening')); shot('music0'); time.sleep(3); run('open','-a','Music','song.m4a',timeout=40); time.sleep(6); shot('music1')
    r=osa('tell application "Music" to play'); say('music',music(),r.stderr.strip(),remote())
    A='build/NotchIsland.app/Contents/MacOS/NotchIsland'
    def again():
        global P
        run('pkill','-x','NotchIsland'); time.sleep(1.5); p=subprocess.Popen([A],stderr=open('shots/log.txt','a')); P=str(p.pid); time.sleep(7)
    # allowed; refused; allowed for the previous version of the app (what an update leaves behind); never asked
    open('old.txt','w').write('designated => cdhash H"0123456789abcdef0123456789abcdef01234567"'); subprocess.run('csreq -r- -b old.bin <<< \'cdhash H"0123456789abcdef0123456789abcdef01234567"\'',shell=True,executable='/bin/bash')
    old="X'"+open('old.bin','rb').read().hex()+"'" if os.path.exists('old.bin') else 'NULL'
    for name,v,req in(('allowed',2,'NULL'),('refused',0,'NULL'),('updated',2,old),('unasked',None,'')):
        open('shots/log.txt','a').write('---- %s\n'%name); allow(v,req); osa('tell application "Music" to play'); again(); shot('music-'+name); series('music-'+name,music)
        say('  left in the list:',run('sudo','sqlite3',DB,"SELECT auth_value,length(csreq) FROM access WHERE client='local.notchisland.app' AND service='kTCCServiceAppleEvents'").strip())
    for c in('2','1','0'):
        b=music(); r=helper('send',c); time.sleep(1.2); say('  direct send',c,'exit',r[0],r[2][:150],'was',b,'now',music())
    # Stopped, and closed: the button should still be able to start something.
    osa('tell application "Music" to stop'); time.sleep(3); island(); shot('stopped'); say('stopped: buttons',[b[3] for b in buttons()][:16]); away()
    run('pkill','-x','Music'); time.sleep(3); island(); shot('closed'); say('closed: buttons',[b[3] for b in buttons()][:16]); away()
print('done')

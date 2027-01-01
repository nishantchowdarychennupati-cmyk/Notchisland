import subprocess,sys,time,os,re
BIN='/Applications/NotchIsland.app/Contents/MacOS/NotchIsland'; D='local.notchisland.app'; log=open('shots/look.txt','a')
def run(*a,t=25):
    try: r=subprocess.run([str(x) for x in a],capture_output=True,text=True,timeout=t); return (r.stdout+r.stderr).strip()
    except subprocess.TimeoutExpired: return 'TIMEOUT'
def say(*a): s=' '.join(map(str,a)); print(s,flush=True); log.write(s+'\n'); log.flush()
W,H=[int(x) for x in run('./mouse','size').split()[:2]]; say('screen',W,H)
def shot(n,box=None): run('screencapture','-x',*(['-R%d,%d,%d,%d'%box] if box else []),'shots/%s.png'%n)
TOP=(W//2-520,0,1040,360)
def mouse(*a): return run('./mouse',*a)
def away(): mouse('move',W*0.5+30,H*0.8,0.15); time.sleep(0.9)
def alive(): return bool(run('pgrep','-x','NotchIsland'))
def start(**d):
    run('pkill','-x','NotchIsland'); time.sleep(1)
    for k,v in d.items(): run('defaults','write',D,k,*(['-bool','YES' if v else 'NO'] if isinstance(v,bool) else ['-int',v] if isinstance(v,int) else ['-string',v]))
    subprocess.Popen([BIN],stdout=open('shots/app.txt','a'),stderr=subprocess.STDOUT); time.sleep(6); say('running:',alive())
def url(u): run('open',u); 
def film(name,seconds,act,box=TOP):
    p=subprocess.Popen(['screencapture','-v','-x','-V',str(seconds),'-R%d,%d,%d,%d'%box,'shots/%s.mov'%name],stdout=subprocess.PIPE,stderr=subprocess.STDOUT); time.sleep(1.2); act()
    try: p.wait(seconds+15)
    except subprocess.TimeoutExpired: p.kill()
part=sys.argv[1]
if part=='first':
    # exactly what someone sees who opens it for the first time
    run('open','/Applications/NotchIsland.app'); time.sleep(9); say('starts:',alive()); shot('first'); run('pkill','-x','NotchIsland'); time.sleep(1)
    start(hasLaunchedBefore=True,whatsNewSeen='10.3',floatingPill=False,visualizerReactive=False); time.sleep(2); shot('whatsnew'); run('pkill','-x','NotchIsland')
if part=='tabs':
    start(hasLaunchedBefore=True,whatsNewSeen='10.4',floatingPill=False,visualizerReactive=False,weatherUseLocation=False,weatherCity='Paris',weatherEnabled=True); away(); shot('closed',TOP)
    for tab in 'home dashboard controls timer world agenda notes shelf clipboard system teleprompter mirror actions screenTime bluetooth translate code capture terminal'.split():
        run('defaults','write',D,'x','1'); url('notchisland://open?tab='+tab); time.sleep(2.2); shot('tab-'+tab,TOP); url('notchisland://close'); time.sleep(0.7)
        if not alive(): say('DIED on',tab); start()
if part=='motion':
    start(hasLaunchedBefore=True,whatsNewSeen='10.4',floatingPill=False,visualizerReactive=False)
    url('notchisland://open?tab=controls'); time.sleep(1.5); url('notchisland://close'); time.sleep(1.5); away()
    film('open',5,lambda:(mouse('move',W/2,70,0.05),mouse('move',W/2,5,0.25),time.sleep(1.8),mouse('move',W*0.5,H*0.8,0.2)))
    say(run('./frames','shots/open.mov','measure',t=90)[:20000])

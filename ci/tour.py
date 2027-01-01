import subprocess,sys,time,os,re,json
APP='/Applications/NotchIsland.app'; BIN=APP+'/Contents/MacOS/NotchIsland'; D='local.notchisland.app'; HOME=os.path.expanduser('~')
def run(*a,t=25):
    try: r=subprocess.run([str(x) for x in a],capture_output=True,text=True,errors='replace',timeout=t); return (r.stdout+r.stderr).strip()
    except subprocess.TimeoutExpired: return 'TIMEOUT'
def say(*a): print(*a,flush=True)
W,H=[int(x) for x in run('./mouse','size').split()[:2]]; S=lambda n:'shots/%s.png'%n
def shot(n,box=None): run('screencapture','-x',*(['-R%d,%d,%d,%d'%box] if box else []),S(n))
TOP=(W//2-520,0,1040,400)
def mouse(*a): return run('./mouse',*a)
def pid(): return run('pgrep','-x','NotchIsland').split('\n')[0]
def ui(*a): return run('./ui',a[0],pid(),*a[1:])
def away(): mouse('move',W*0.5+30,H*0.85,0.12); time.sleep(0.7)
def quit(): run('pkill','-x','NotchIsland'); time.sleep(1)
BASE=dict(hasLaunchedBefore=True,sizeIsTrue=True,whatsNewSeen='12.0',floatingPill=False,weatherUseLocation=False,weatherCity='Lisbon',weatherEnabled=True,pretendNotch='190x34',tidyRow=True,pretendCamera=True)
def start(**d):
    quit()
    for k,v in {**BASE,**d}.items(): run('defaults','write',D,k,*(['-bool','YES' if v else 'NO'] if isinstance(v,bool) else ['-int',v] if isinstance(v,int) else ['-array',*v] if isinstance(v,list) else ['-string',v]))
    run('open','-a',APP,'--stdout','shots/app.txt','--stderr','shots/app.txt'); time.sleep(4); say('running',bool(pid()))
def url(u): run('open',u)
def window(name,pattern='.'):
    for l in run('./ui','windows',pid()).splitlines():
        p=l.split('\t')
        if len(p)>3 and p[3]=='0': x,y,w,h=[int(v) for v in p[2].split(',')]; run('screencapture','-x','-o','-l',p[0],S(name)); return w,h
    say('no window for',name); shot(name)
def film(name,seconds,act,box=TOP):
    p=subprocess.Popen(['screencapture','-v','-x','-V',str(seconds),'-R%d,%d,%d,%d'%box,'shots/%s.mov'%name],stdout=subprocess.PIPE,stderr=subprocess.STDOUT); time.sleep(1.2); act()
    try: p.wait(seconds+15)
    except subprocess.TimeoutExpired: p.kill()
def spring(name):
    rows=[l.split() for l in run('./frames','shots/%s.mov'%name,'measure',t=60).splitlines()]; rows=[(float(a),int(b),int(c)) for a,b,c in rows if a.replace('.','',1).isdigit()]
    if len(rows)<20: return say(name,'no frames')
    moves=[i for i in range(1,len(rows)) if rows[i][1:]!=rows[i-1][1:]]; runs=[]
    for i in moves:
        if runs and rows[i][0]-rows[runs[-1][-1]][0]<0.1: runs[-1].append(i)
        else: runs.append([i])
    for r in runs:
        if len(r)<4: continue
        a,b=rows[r[0]-1],rows[r[-1]]; gaps=[rows[i][0]-rows[i-1][0] for i in range(r[0],r[-1]+1)]
        say('%s: %d×%d → %d×%d in %.2f s, %d frames, %.0f a second, longest gap %.0f ms'%(name,a[2],a[1],b[2],b[1],b[0]-a[0],len(gaps),len(gaps)/(b[0]-a[0]),max(gaps)*1000))
def mem(): return int(run('ps','-o','rss=','-p',pid()) or 0)//1024
def idle(name,sec=8):
    # Processor time really used while nothing happens, in percent of one core.
    def used():
        t=run('ps','-o','cputime=','-p',pid()).strip().replace('-',':').split(':'); return sum(float(v)*60**i for i,v in enumerate(reversed(t))) if t and t[0] else 0
    a=used(); time.sleep(sec); b=used(); say(name,'uses %.1f%% of a core at rest'%((b-a)/sec*100))
def busy(name,act,sec=2):
    b=subprocess.Popen(['./beat',pid(),str(sec)],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True); time.sleep(.25); act(); say(name,'|',b.communicate(timeout=60)[0].strip())
def strip(name,nth=0,seconds=0.6,count=20,cols=5,scale='0.5',lead=0.05):
    # Pictures of the nth movement in a film, from just before it starts, and how even it was.
    raw=run('./frames','shots/%s.mov'%name,'changes',t=80).splitlines(); rows=[l.split() for l in raw]; rows=[(float(r[0]),float(r[1])) for r in rows if len(r)==2 and r[0].replace('.','',1).isdigit()]
    runs=[]
    for t,d in rows:
        if d<0.12: continue
        if runs and t-runs[-1][-1][0]<0.2: runs[-1].append((t,d))
        else: runs.append([(t,d)])
    runs=[r for r in runs if len(r)>=4]
    for i,r in enumerate(runs): gaps=[b[0]-a[0] for a,b in zip(r,r[1:])]; say('%s movement %d at %.2f: %.2f s, %d frames, %.0f a second, longest gap %.0f ms'%(name,i,r[0][0],r[-1][0]-r[0][0],len(r),len(r)/max(r[-1][0]-r[0][0],.01),max(gaps)*1000))
    if nth=='most': nth=max(range(len(runs)),key=lambda i:sum(d for t,d in runs[i])) if runs else 0
    for i in ([nth] if isinstance(nth,int) else nth):
        if i<len(runs): a=runs[i][0][0]-lead; run('./frames','shots/%s.mov'%name,'shots/film-%s-%d.png'%(name,i),str(a),str(a+seconds),str(count),str(cols),scale,t=80)
part=sys.argv[1]
# (Without AppleScript: on macOS 27 the test isn't allowed to use it with Music.)
helper=lambda *a: run('/usr/bin/perl',APP+'/Contents/Resources/mediaremote-adapter.pl',APP+'/Contents/Frameworks/MediaRemoteAdapter.framework',*a)
def playing():
    try: j=json.loads(helper('get','--micros')); return j if isinstance(j,dict) else {}
    except ValueError: return {}
def music_pid(): return run('pgrep','-x','Music').split('\n')[0]
def play_song():
    # (A song opened while Music is still starting is only added to the library.)
    if not music_pid(): run('open','-g','-a','Music',t=40); time.sleep(5)
    run('open','-g','-a','Music','ci/song.m4a',t=40); time.sleep(3)
    if not playing().get('playing'): say('   from its menu:',run('./ui','menu',music_pid(),'^Play$')); time.sleep(2)
    return playing()
def answer(button='^(Allow|OK)$'):
    for x in run('pgrep','-x','UserNotificationCenter').split():
        r=run('./ui','press',x,button,t=40)
        if 'pressed' in r: say('macOS asked:',r); return True
def nothing_allowed():
    # (tccutil leaves what was written into the list from outside.)
    quit(); run('pkill','-x','System Settings'); run('pkill','-x','universalAccessAuthWarn')
    for d in ('/Library/Application Support/com.apple.TCC/TCC.db',HOME+'/Library/Application Support/com.apple.TCC/TCC.db'): run('sudo','sqlite3',d,"DELETE FROM access WHERE client='local.notchisland.app'")
    run('sudo','killall','tccd'); time.sleep(1.5)
if part=='motion':
    start(visualizerReactive=False); say(mouse('calm')); url('notchisland://open?tab=controls'); time.sleep(1.5); url('notchisland://close'); time.sleep(1.5); away()
    film('open',5,lambda:(mouse('move',W/2,70,0.05),mouse('move',W/2,5,0.25),time.sleep(1.8),mouse('move',W*0.5,H*0.8,0.2))); spring('open'); run('./frames','shots/open.mov','shots/film-open.png','1.2','2.4','24','4','0.5',t=60)
    url('notchisland://open?tab=home'); time.sleep(1.2); film('tabs',4,lambda:[(url('notchisland://open?tab='+t),time.sleep(0.6)) for t in ('controls','shelf','convert')]); run('./frames','shots/tabs.mov','shots/film-tabs.png','1.2','2.6','24','4','0.5',t=60); url('notchisland://close')
if part=='new':
    start(closedTitle=True); away(); time.sleep(1); shot('title',TOP)
    say('services:',sorted(set(re.findall(r'[^"\n]*NotchIsland[^"\n;]*',run('/System/Library/CoreServices/pbs','-dump_pboard',t=40))))[:12])
    J='ObjC.import("Foundation"); $.NSDistributedNotificationCenter.defaultCenter.postNotificationNameObjectUserInfoDeliverImmediately("pro.betterdisplay.BetterDisplay.osd", JSON.stringify({displayID:1,value:0.6,maxValue:1,controlTarget:"combinedBrightness"}), $(), true)'
    say('osd',run('osascript','-l','JavaScript','-e',J)); time.sleep(0.5); shot('betterdisplay',TOP); time.sleep(2)
    url('notchisland://open?tab=notes'); time.sleep(1.5); say(ui('press','Send a copy')); time.sleep(8); shot('notes-sent',TOP); say('notes:',run('osascript','-e','tell application "Notes" to get name of every note',t=40)); url('notchisland://close'); time.sleep(1)
    for t in ('one','two','three'): subprocess.run('pbcopy',input=t,text=True); time.sleep(1.3)
    run('osascript','-e','tell application "TextEdit" to make new document',t=40); url('notchisland://open?tab=clipboard'); time.sleep(1.5); say(ui('press','Choose several')); time.sleep(0.7)
    for t in ('one','two','three'): say(ui('press',' '+t+'$|^'+t+'$')); time.sleep(0.4)
    shot('pick',TOP); say(ui('press','^Paste in Order')); time.sleep(0.8); shot('paste-ready',TOP); url('notchisland://close'); time.sleep(0.8); shot('paste-closed',TOP); run('osascript','-e','tell application "TextEdit" to activate'); time.sleep(1)
    for i in range(3): mouse('paste'); time.sleep(0.6)
    time.sleep(2)
    say('pasted in order:',run('osascript','-e','tell application "TextEdit" to get text of document 1'))
    run('osascript','-e','tell application "TextEdit" to set text of document 1 to ""'); url('notchisland://open?tab=clipboard'); time.sleep(1.4); say(ui('press','^Choose several'))
    for w in ('one','two','three'): time.sleep(0.3); ui('press','NotchIsland, '+w)
    say(ui('press','^Paste in Order')); time.sleep(0.5); url('notchisland://close'); run('osascript','-e','tell application "TextEdit" to activate'); time.sleep(1)
    for i in range(3): mouse('paste'); time.sleep(0.28)
    time.sleep(0.6); say('pasted quickly:',run('osascript','-e','tell application "TextEdit" to get text of document 1'))
    for name,gap in (('again, slowly',0.7),('again, very slowly',2.4),('again, quickly',0.18)):
        run('osascript','-e','tell application "TextEdit" to set text of document 1 to ""'); url('notchisland://open?tab=clipboard'); time.sleep(1.4); ui('press','^Choose several')
        for w in ('one','two','three'): time.sleep(0.3); ui('press','NotchIsland, '+w)
        ui('press','^Paste in Order'); time.sleep(0.5); url('notchisland://close'); run('osascript','-e','tell application "TextEdit" to activate'); time.sleep(1)
        for i in range(3):
            mouse('paste'); time.sleep(gap)
            if gap>2: shot('paste-count-%d'%i,TOP)
        time.sleep(2); say('pasted',name+':',run('osascript','-e','tell application "TextEdit" to get text of document 1'))
if part=='first':
    quit(); run('defaults','delete',D); run('open',APP); time.sleep(7); shot('first')
    window('welcome1')
    for i in range(3): say(ui('press','^Continue')); time.sleep(1.4); window('welcome%d'%(i+2))
    quit()
    for k,v in BASE.items(): run('defaults','write',D,k,*(['-bool','YES' if v else 'NO'] if isinstance(v,bool) else ['-string',v]))
    run('defaults','write',D,'whatsNewSeen','10.4'); run('open','-a',APP); time.sleep(2.2)
    for i in range(6): window('whatsnew%d'%i); time.sleep(0.55)
    time.sleep(3); window('whatsnew6'); quit()
if part=='music':
    run('open','-a','Music',t=40); time.sleep(9)
    for _ in range(3):
        p=run('pgrep','-x','Music').split('\n')[0]; r=run('./ui','press',p,'Start Listening|^Continue'); say('music:',r); time.sleep(2)
        if r.startswith('none'): break
    run('open','-a','Music','ci/song.m4a',t=40); time.sleep(5); say(run('osascript','-e','tell application "Music" to play')); say('artworks',run('osascript','-e','tell application "Music" to get count of artworks of current track')); run('osascript','-e','tell application "System Events" to set visible of process "Music" to false')
if part=='cover':
    # A click on the cover brings the player forward, with a window even if it had none open. (After part music.)
    ask=lambda t: run('osascript','-e','tell application "System Events" to '+t)
    start(expandedWidth=860,contentHeight=150); run('osascript','-e','tell application "Music" to activate'); time.sleep(1.5); mouse('key',13,'m'); time.sleep(1); run('osascript','-e','tell application "TextEdit" to activate'); time.sleep(1.5)
    say('before the click, in front:',ask('get name of first process whose frontmost is true'),'| windows of Music:',ask('get count of windows of process "Music"'))
    url('notchisland://open?tab=home'); time.sleep(2); r=next((l.split('\t') for l in ui('list').splitlines() if re.search(r'\tOpen (Music|Apple Music)',l)),None); say('the cover:',r)
    if r and len(r)>6:
        x,y=[int(v) for v in r[6].split(' ')[0].split(',')]; w,h=[int(v) for v in r[6].split(' ')[1].split('x')]; mouse('move',x+w/2,y+h/2,.2); time.sleep(.3); shot('cover-before',TOP); mouse('click'); time.sleep(2.5)
        say('after the click, in front:',ask('get name of first process whose frontmost is true'),'| windows of Music:',ask('get count of windows of process "Music"')); shot('cover-after')
if part=='tabs':
    Z=[os.path.abspath('ci/z/'+f) for f in sorted(os.listdir('ci/z'))]
    os.makedirs(HOME+'/Library/Application Support/NotchIsland',exist_ok=True)
    U=lambda i:'0000000%d-0000-4000-8000-000000000000'%i
    json.dump({'scratchpad':'Ideas for the trip\n– trains instead of flights\n– ask Mia about the flat','todos':[{'id':U(i),'text':t,'done':d,'created':0} for i,(t,d) in enumerate([('Book the restaurant',False),('Send the slides to Tom',False),('Water the plants',True),('Renew the passport',False)])]},open(HOME+'/Library/Application Support/NotchIsland/notes.json','w'))
    start(shelfItems=Z[:5]); away()
    for t in ('The quick brown fox jumps over the lazy dog','https://www.apple.com/mac','#FF6A3D','let answer = 42'): subprocess.run('pbcopy',input=t,text=True); time.sleep(1.1)
    shot('closed',TOP)
    for tab in 'home controls shelf convert clipboard agenda timer notes capture system dashboard world mirror teleprompter actions screenTime bluetooth translate code terminal'.split():
        url('notchisland://open?tab='+tab); time.sleep(1.7); shot('tab-'+tab,TOP); url('notchisland://close'); time.sleep(0.6)
        if not pid(): say('DIED on',tab); start()
    url('notchisland://open?tab=mirror'); time.sleep(1.5); say(ui('press','^Adjust')); time.sleep(0.8); shot('tab-mirror-adjust',TOP); url('notchisland://close'); time.sleep(.6)
    url('notchisland://modules'); time.sleep(1.5); shot('modules',TOP); url('notchisland://close'); time.sleep(.6)
    open('shots/ui-home.txt','w').write(run('./ui','list',pid()))
if part=='ring':
    start(); run('osascript','-e','tell application "System Events" to set visible of every process whose name is not "Finder" and visible is true to false'); away(); run('cp','ci/z/photo.jpg','ci/z/report.pdf',HOME+'/Desktop/'); time.sleep(2)
    def place(f): 
        r=run('osascript','-e','tell application "Finder" to get desktop position of item "%s" of desktop'%f); say(f,r); return [int(x) for x in re.findall(r'-?\d+',r)][:2]
    run('osascript','-e','tell application "Finder" to set desktop position of item "photo.jpg" of desktop to {500, 700}','-e','tell application "Finder" to set desktop position of item "report.pdf" of desktop to {700, 700}'); time.sleep(1.5); shot('desk')
    def drag(f,tag,steps):
        x,y=place(f); mouse('move',x,y,0.2); mouse('down'); mouse('dragto',x+20,y-30,0.2); mouse('dragto',W/2,60,0.6); mouse('dragto',W/2,30,0.15); time.sleep(0.9); shot(tag+'-0',TOP)
        for i,(dx,dy,wait,what) in enumerate(steps,1): mouse('dragto',W/2+dx,dy,0.3); time.sleep(wait); shot('%s-%d-%s'%(tag,i,what),TOP)
    drag('photo.jpg','ring-photo',[(-190,75,.35,'left'),(-140,140,.35,'png'),(0,215,.35,'middle'),(150,150,.7,'door'),(60,200,1.6,'inside')])
    mouse('option','down'); mouse('dragto',W/2-60,190,0.2); time.sleep(2.2); shot('ring-photo-option',TOP); mouse('option','up'); mouse('dragto',W/2-61,191,0.1); time.sleep(.5)
    mouse('dragto',W/2-140,140,0.3); time.sleep(.4); shot('ring-photo-before',TOP); mouse('up'); time.sleep(.5); shot('ring-drop',TOP); time.sleep(1.2); shot('ring-result',TOP); away(); time.sleep(1); shot('ring-card',TOP); say('on the desktop:',os.listdir(HOME+'/Desktop'))
    time.sleep(8); drag('report.pdf','ring-pdf',[(0,215,.4,'middle'),(190,75,.8,'right')]); mouse('dragto',W/2,H*.8,.3); mouse('up')
if part=='windows':
    start(); z=os.path.abspath('ci/z')
    url('notchisland://convert?file='+z+'/photo.jpg'); time.sleep(1.8); shot('pick',TOP); open('shots/ui-ring.txt','w').write(ui('list')); say(ui('press','^Edit')); time.sleep(2.5); window('editor'); open('shots/ui-editor.txt','w').write(ui('list'))
    for b in ('^Vivid','^Crop','^4:3','^Turn right','^Size','^50%'): say(ui('press',b)); time.sleep(1); window('editor-'+re.sub(r'\W','',b).lower())
    url('notchisland://convert?file='+z+'/report.pdf'); time.sleep(1.8); shot('pick-pdf',TOP); say(ui('press','^Pages')); time.sleep(2.5); window('pages'); quit()
if part=='settings':
    start()
    for p in 'home permissions appearance animation tabs dashboard activities gestures media convert clipboard widgets world actions capture mirror teleprompter dropSnap code jobs lock desk studio paper breaks general integrations performance about'.split():
        url('notchisland://settings?page='+p); time.sleep(1.5); window('set-'+p)
    quit()
if part=='dark':
    run('osascript','-e','tell application "System Events" to tell appearance preferences to set dark mode to true'); time.sleep(1); start()
    for p in ('home','appearance','convert','permissions','tabs','lock'): url('notchisland://settings?page='+p); time.sleep(1.5); window('dark-'+p)
    quit(); run('defaults','delete',D); run('open','-a',APP); time.sleep(6); window('dark-welcome'); quit(); run('osascript','-e','tell application "System Events" to tell appearance preferences to set dark mode to false')
if part in ('clicks','oldclicks'):
    PRE='old-' if part=='oldclicks' else ''; real=shot
    def shot(n,box=None): real(PRE+n,box)
    say('held keys',mouse('flags'))
    Z=[os.path.abspath('ci/z/'+f) for f in sorted(os.listdir('ci/z'))]; run('open','-a','Music','ci/song.m4a'); time.sleep(5); run('osascript','-e','tell application "Music" to play'); run('osascript','-e','tell application "System Events" to set visible of process "Music" to false'); start(shelfItems=Z[:5]); away()
    for t in ('some text','https://www.apple.com/mac'): subprocess.run('pbcopy',input=t,text=True); time.sleep(1.1)
    def find(label):
        rows=[l.split('\t') for l in ui('list').splitlines()]; return next((r for r in rows if len(r)>6 and re.search(label,r[3]+' '+r[4])),None)
    def go(label):
        r=find(label)
        if not r: say('nothing called',label); return None
        a,b=r[6].split(' '); x,y=[int(v) for v in a.split(',')]; w,h=[int(v) for v in b.split('x')]; mouse('move',x+w/2,y+h/2,0.3); time.sleep(0.35); return r
    BOX=(W//2-520,0,1040,460)
    url('notchisland://open?tab=controls'); time.sleep(1.6)
    r=go('Keep Awake'); say('before',r); mouse('click'); time.sleep(0.9); say('after ',find('Keep Awake')); shot('click-awake',BOX); mouse('click'); time.sleep(0.5)
    for tab,label,name in (('controls','^More','more'),('capture','Screenshot options','capture'),('shelf','^More','files')):
        url('notchisland://open?tab='+tab); time.sleep(1.5)
        if not go(label): continue
        mouse('down'); time.sleep(0.6); shot('hold-'+name,BOX); mouse('up'); time.sleep(0.4); shot('held-'+name,BOX); mouse('escape'); time.sleep(0.5)
        if not go(label): continue
        mouse('click'); time.sleep(0.1); shot('click-'+name,BOX); time.sleep(0.5); shot('clicked-'+name,BOX); mouse('escape'); time.sleep(0.4)
    for tab,label,name in (('clipboard','some text','clipboard'),('shelf','photo','files'),('controls','Paper','paper')):
        url('notchisland://open?tab='+tab); time.sleep(1.5)
        if go(label): mouse('right'); time.sleep(0.6); shot('right-'+name,BOX); mouse('escape'); time.sleep(0.4)
    D2=lambda k: run('defaults','read',D,k)
    url('notchisland://open?tab=capture'); time.sleep(1.5); was=D2('shotCursor')
    if go('Screenshot options'):
        mouse('click'); time.sleep(0.5)
        for i in range(4): mouse('key',125); time.sleep(0.12)
        shot('chosen-capture',BOX); mouse('key',36); time.sleep(0.6); say('Include the Pointer:',was,'→',D2('shotCursor'))
    for tab,label,name in (('translate','Spanish|German|French|English','language'),('home','Sleep timer','sleep'),('home','Sound output','sound')):
        url('notchisland://open?tab='+tab); time.sleep(1.5)
        if go(label): mouse('click'); time.sleep(0.6); shot('clicked-'+name,BOX); mouse('escape'); time.sleep(0.4)
    if go('Sound output'): time.sleep(2.6); shot('tooltip',BOX)
    away(); url('notchisland://convert?file='+Z[0]); time.sleep(1.6)
    if go('Original size'): mouse('click'); time.sleep(0.6); shot('clicked-size',BOX); mouse('escape'); time.sleep(0.4)
    away(); url('notchisland://close'); time.sleep(0.6); url('notchisland://open?tab=mirror'); time.sleep(1.8)
    if go('Effects'):
        r=go('Zoom'); say('zoom',r)
        if r: mouse('down'); a,b=r[6].split(' '); x,y=[int(v) for v in a.split(',')]; w,h=[int(v) for v in b.split('x')]; mouse('dragto',x+w*0.8,y+h/2,0.4); shot('drag-zoom',BOX); mouse('up'); time.sleep(0.3); say('zoom',find('Zoom'))
    away(); url('notchisland://close')
    wins=lambda: [l.split('\t')[2] for l in run('./ui','windows',pid()).splitlines() if l.count('\t')>2]
    time.sleep(1); before=wins(); mouse('key',11,'co'); time.sleep(1.6); shot('basket'); one=wins(); say('windows before and with a basket:',len(before),len(one))
    if go('Another basket'): mouse('click'); time.sleep(1.4); shot('basket-two'); two=wins(); say('after a click on +:',len(two))
    if go('Close and empty'): mouse('click'); time.sleep(1.2); say('after a click on x:',len(wins())); shot('basket-closed')
if part=='swap':
    # as an update goes: the old one is running with music on and its own settings, then the new one takes its place
    if not os.path.exists('/tmp/old/NotchIsland.app'): run('mkdir','-p','/tmp/old'); say('old:',run('hdiutil','attach','-nobrowse','-mountpoint','/tmp/old','ci/old.dmg')[-60:])
    version=lambda: run('defaults','read',APP+'/Contents/Info','CFBundleShortVersionString')
    run('open','-a','Music','ci/song.m4a'); time.sleep(4); run('osascript','-e','tell application "Music" to play')
    quit(); run('defaults','delete',D); run('rm','-rf',APP); run('cp','-R','/tmp/old/NotchIsland.app','/Applications/'); start(whatsNewSeen=version()); url('notchisland://open?tab=home'); time.sleep(5); url('notchisland://close'); shot('swap-old'); say('old one',version(),'keeps',len(run('defaults','read',D).splitlines()),'lines of settings')
    quit(); run('rm','-rf',APP); run('cp','-R','/Volumes/NotchIsland/NotchIsland.app','/Applications/'); run('open',APP); time.sleep(4); shot('swap-news'); say('new one',version(),'runs:',pid() or 'no')
    mouse('key',36); time.sleep(1.2); shot('swap-news-gone'); url('notchisland://open?tab=home'); time.sleep(6); shot('swap-new'); n=len(ui('list').splitlines()); say('after the update the island answers:',n); say('row:',run('defaults','read',D,'enabledTabs').replace('\n',''))
    if n<5: run('sample',pid(),'2','-file','shots/sample-swap.txt')
    url('notchisland://close')
if part=='dialog':
    # a question of macOS is open: does the island go on working?
    for k in ('Calendar','AudioCapture','Reminders'): run('tccutil','reset',k,D)
    start(); away(); url('notchisland://settings?page=permissions'); time.sleep(3); say(ui('press','^Allow')); time.sleep(3); shot('dialog')
    url('notchisland://open?tab=controls'); time.sleep(2.5); n=len(ui('list').splitlines()); say('with a question open:',n); shot('dialog-open')
    if n<12: run('sample',pid(),'2','-file','shots/sample-dialog.txt')
    start(); url('notchisland://open?tab=controls'); time.sleep(3); n=len(ui('list').splitlines()); say('started again with the question still open:',n); shot('dialog-again')
    if n<12: run('sample',pid(),'2','-file','shots/sample-again.txt')
if part=='sizes':
    Z=[os.path.abspath('ci/z/'+f) for f in sorted(os.listdir('ci/z'))]; big=(W//2-680,0,1360,520)
    subprocess.run('pbcopy',input='hello',text=True)
    tabs='home controls shelf convert clipboard agenda timer notes capture system dashboard world mirror teleprompter actions screenTime bluetooth translate code terminal'.split()
    for w,h in ((560,110),(820,140),(1000,200),(1250,260)):
        start(shelfItems=Z[:5],sizeIsTrue=True); run('pkill','-x','NotchIsland'); time.sleep(.8)
        for k,v in (('expandedWidth',w),('contentHeight',h),('mirrorSize',max(h*1.25,150)),('tpHeight',max(h,136))): run('defaults','write',D,k,'-float',v)
        run('open','-a',APP); time.sleep(3.5); away()
        for t in ('The quick brown fox jumps over the lazy dog','https://www.apple.com/mac','#FF6A3D'): subprocess.run('pbcopy',input=t,text=True); time.sleep(1.1)
        for tab in tabs+['modules']:
            url('notchisland://modules' if tab=='modules' else 'notchisland://open?tab='+tab); time.sleep(1.2); shot('z%d-%s'%(w,tab),big)
        url('notchisland://close'); time.sleep(.6)
    run('defaults','write',D,'noSharpen','-bool','YES'); run('pkill','-x','NotchIsland'); time.sleep(1); run('open','-a',APP); time.sleep(3.5); url('notchisland://open?tab=controls'); time.sleep(1.5); shot('soft-controls',big); run('defaults','delete',D,'noSharpen')
    start(expandedWidth=820,contentHeight=140); url('notchisland://open?tab=controls'); time.sleep(1.6)
    x=W/2+410-15; y=34+25+140-15; mouse('move',x,y,.3); time.sleep(.5); shot('corner-0',big); mouse('down'); mouse('dragto',x+120,y+70,.6); shot('corner-1',big); mouse('up'); time.sleep(.8); shot('corner-2',big); say('size',run('defaults','read',D,'expandedWidth'),run('defaults','read',D,'contentHeight'))
    url('notchisland://settings?page=appearance'); time.sleep(2); window('size-settings')
    for k,v in (('expandedWidth',1250),('contentHeight',260),('mirrorSize',320)): run('defaults','write',D,k,'-float',v)
if part=='big':
    quit()
    for k,v in (('expandedWidth',1250),('contentHeight',260),('mirrorSize',320)): run('defaults','write',D,k,'-float',v)
if part in ('flow','oldflow'):
    old=part=='oldflow'; PRE='old-' if old else ''
    if old: quit(); run('rm','-rf',APP); say(run('cp','-R','/tmp/old/NotchIsland.app','/Applications/',t=60))
    say('version',run('defaults','read',APP+'/Contents/Info','CFBundleShortVersionString'))
    def find(label):
        rows=[l.split('\t') for l in ui('list').splitlines()]; return next((r for r in rows if len(r)>6 and re.search(label,r[3]+' '+r[4])),None)
    def middle(label):
        r=find(label)
        if not r: say('nothing called',label); return None
        a,b=r[6].split(' '); x,y=[int(v) for v in a.split(',')]; w,h=[int(v) for v in b.split('x')]; return x+w/2,y+h/2
    start(whatsNewSeen='11.1' if old else '11.3',visualizerReactive=False,expandedWidth=820,contentHeight=140,mirrorSize=190,tabTransition='depth'); say(mouse('calm'))
    url('notchisland://open?tab=controls'); time.sleep(1.8)
    # The icons are 24 points wide or so; their places come from the picture of the row: controls is the second.
    spots=[middle('^'+n) for n in ('Controls','Files','Agenda','Timer','Capture','System')]; say(spots)
    spots=[p for p in spots if p] 
    if len(spots)<3: spots=[(446+25*(i-1),17) for i in (1,2,5,6,8,9)]; say('guessed',spots)
    mouse('move',*spots[0],0.3); time.sleep(.6)
    def go():
        for p in spots[1:]+spots[-2::-1]: mouse('move',*p,0.16); time.sleep(.1); mouse('click'); time.sleep(.75)
    film(PRE+'flow',15,go)
    raw=run('./frames','shots/%sflow.mov'%PRE,'changes',t=80).splitlines(); say(len(raw),'lines, first',raw[:2]); rows=[l.split() for l in raw]; rows=[(float(r[0]),float(r[1])) for r in rows if len(r)==2 and r[0].replace('.','',1).isdigit()]
    runs=[]
    for t,d in rows:
        if d<0.12: continue
        if runs and t-runs[-1][-1][0]<0.15: runs[-1].append((t,d))
        else: runs.append([(t,d)])
    for r in runs:
        if len(r)<4: continue
        gaps=[b[0]-a[0] for a,b in zip(r,r[1:])]; say('%sswitch at %.2f: %.2f s, %d frames, longest gap %.0f ms, biggest step %.1f, steps %s'%(PRE,r[0][0],r[-1][0]-r[0][0],len(r),max(gaps)*1000,max(d for _,d in r),' '.join('%.1f'%d for _,d in r[:16])))
    big=[r for r in runs if len(r)>=4]; g=sorted(b[0]-a[0] for r in big for a,b in zip(r,r[1:])); say(PRE+'ALL: %d changes, %.0f frames a second, gaps over 40 ms: %d of %d, longest %.0f'%(len(big),len(g)/max(sum(g),.01),sum(x>.04 for x in g),len(g),1000*max(g or [0])))
    if big:
        a=big[min(1,len(big)-1)][0][0]; run('./frames','shots/%sflow.mov'%PRE,'shots/film-%sflow.png'%PRE,str(a-0.05),str(a+0.5),'18','3','0.6',t=60)
    if part=='flow':
        url('notchisland://open?tab=mirror'); time.sleep(1.8); shot('cam-m',(W//2-620,0,1240,480))
        for n in ('Small picture','Large picture','Huge picture'):
            p=middle(n)
            if p: mouse('move',*p,.2); mouse('click'); time.sleep(1); shot('cam-'+n.split()[0],(W//2-620,0,1240,480))
        p=middle('Medium picture')
        if p: mouse('move',*p,.2); mouse('click'); time.sleep(1)
        p=middle('Effects')
        if p:
            mouse('move',*p,.2); mouse('click'); time.sleep(1.2); shot('fx-1'); mouse('move',W-200,250,.4); time.sleep(3); shot('fx-2'); say('open with the pointer away:',bool(find('Effects')))
            mouse('move',W/2,H*.8,.3); mouse('click'); time.sleep(2.5); shot('fx-3'); say('open after a click elsewhere:',bool(find('Effects')))
        for style in ('slide','zoom','flip','blur','fade'):
            start(visualizerReactive=False,tabTransition=style); url('notchisland://open?tab=controls'); time.sleep(1.5); film('s-'+style,3,lambda:url('notchisland://open?tab=agenda')); run('./frames','shots/s-%s.mov'%style,'shots/film-%s.png'%style,'1.2','2.2','15','5','0.35',t=60)

if part in ('scroll','oldscroll'):
    old=part=='oldscroll'; PRE='old-' if old else ''
    quit()
    if old: run('rm','-rf',APP); run('cp','-R','/tmp/old/NotchIsland.app','/Applications/',t=60)
    say('version',run('defaults','read',APP+'/Contents/Info','CFBundleShortVersionString'))
    every=['home','controls','shelf','convert','clipboard','agenda','timer','notes','capture','system','dashboard','world','mirror','teleprompter','actions','screenTime','bluetooth','translate','code','terminal']
    start(whatsNewSeen='11.3',visualizerReactive=False,enabledTabs=every,tabRow=every,expandedWidth=1000,contentHeight=160)
    def beat(name,act,sec):
        p=subprocess.Popen(['./beat',pid(),str(sec)],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True); time.sleep(.3); act()
        try: say(PRE+name,p.communicate(timeout=sec+45)[0].strip())
        except subprocess.TimeoutExpired: p.kill(); say(PRE+name,'NO ANSWER AT ALL')
    url('notchisland://open?tab=home'); time.sleep(2); mouse('move',W/2-300,15,.3); time.sleep(.5)
    beat('resting',lambda:None,2)
    def swipes():
        for i in range(8): mouse('fingers',-700 if i%2==0 else 700,0,0.45)
    beat('fast swipes',swipes,9); shot(PRE+'after-swipes',TOP)
    if not old:
        q=subprocess.Popen(['sample',pid(),'4','1','-mayDie','-file','shots/sample.txt'],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL); time.sleep(.4); swipes(); q.wait(90)
    def wheel():
        for i in range(4): mouse('wheel',-1 if i%2==0 else 1,18)
    beat('mouse wheel',wheel,7); shot(PRE+'after-wheel',TOP)
    def slow():
        for i in range(6): mouse('fingers',-90,0,0.5); time.sleep(.5)
    beat('slow swipes',slow,8)
    def drag(): mouse('move',W/2-430,15,.2); mouse('down'); mouse('dragto',W/2-140,15,.5); mouse('dragto',W/2-430,15,.5); mouse('up')
    beat('dragging along the row',drag,4)
    film(PRE+'pass',4,lambda:(mouse('move',W/2-300,15,.1),mouse('fingers',-420,0,0.5))); run('./frames','shots/%spass.mov'%PRE,'shots/film-%spass.png'%PRE,'1.2','2.6','24','4','0.5',t=60)
    say('processor after it',run('ps','-o','%cpu=','-p',pid()),'running',bool(pid())); time.sleep(5); say('five seconds later',run('ps','-o','%cpu=','-p',pid()))
if part=='freeze':
    start(whatsNewSeen='11.3',pretendFreeze=True,hudVolume=True); a=pid(); time.sleep(12); t=time.time(); subprocess.run('pbcopy',input='x',text=True); run('osascript','-e','tell application "System Events" to key code 53',t=30); say('a key while frozen took %.2f s'%(time.time()-t)); time.sleep(8); say('written down:',run('ls','-la',HOME+'/Library/Logs/NotchIsland/')); time.sleep(20); say('written down later:',run('ls','-la',HOME+'/Library/Logs/NotchIsland/')); b=pid(); say('before',a,'after',b,'started afresh:',a!=b and bool(b))

if part=='first':
    every=['home','controls','shelf','convert','clipboard','agenda','timer','notes','capture','system','dashboard','world','mirror','teleprompter','actions','screenTime','bluetooth','translate','code','terminal']
    start(enabledTabs=every,expandedWidth=1000,contentHeight=160); time.sleep(22)
    q=subprocess.Popen(['sample',pid(),'45','2','-mayDie','-file','shots/sample.txt'],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
    url('notchisland://open?tab=home'); time.sleep(2.5)
    for n in (1,2):
        out=[]
        for t in every[1:]:
            b=subprocess.Popen(['./beat',pid(),'0.9'],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True); time.sleep(.12); url('notchisland://open?tab='+t); r=b.communicate(timeout=30)[0]; m=re.search(r'longest (\d+) ms',r); out.append(t+' '+(m[1] if m else '?'))
        say('longest wait, time',n,':',', '.join(out)); url('notchisland://open?tab=home'); time.sleep(.6)
    q.wait(120)

if part=='trust':
    # Permissions given to one build, with the requirement macOS itself writes down: does the next build still have them?
    quit(); G='/Library/Application Support/com.apple.TCC/TCC.db'
    run('rm','-rf','/tmp/A','/tmp/B'); run('mkdir','-p','/tmp/A','/tmp/B'); run('ditto','-xk','ci/A.zip','/tmp/A'); run('cp','-R',APP,'/tmp/B/',t=60)
    for n in 'AB': say(n,run('codesign','-dv','/tmp/%s/NotchIsland.app'%n).split('CDHash=')[-1].split()[0][:12],'|',run('codesign','-d','-r-','/tmp/%s/NotchIsland.app'%n).split('designated')[-1][:140],'| verify:',run('codesign','--verify','--deep','--strict','-v','/tmp/%s/NotchIsland.app'%n).split('\n')[-1][:90])
    req=[l for l in run('codesign','-d','-r-','/tmp/A/NotchIsland.app').split('\n') if 'designated' in l][0].split('designated => ')[-1].strip(); say('csreq',run('csreq','-r','='+req,'-b','/tmp/req.bin') or 'ok')
    blob=open('/tmp/req.bin','rb').read().hex()
    say('gatekeeper A',run('spctl','-a','-vv','/tmp/A/NotchIsland.app'))
    for s in ('Accessibility','ScreenCapture'):
        run('sudo','sqlite3',G,"DELETE FROM access WHERE service='kTCCService%s' AND client='local.notchisland.app'"%s)
        say(s,run('sudo','sqlite3',G,"INSERT OR REPLACE INTO access(service,client,client_type,auth_value,auth_reason,auth_version,csreq,flags) VALUES('kTCCService%s','local.notchisland.app',0,2,4,1,X'%s',0)"%(s,blob)) or 'given to A')
    run('sudo','killall','tccd'); time.sleep(1)
    for n in 'AB':
        quit(); run('rm','-rf',APP); run('cp','-R','/tmp/%s/NotchIsland.app'%n,'/Applications/',t=60); start(); url('notchisland://settings?page=permissions'); time.sleep(2.5); window('trust-'+n); say(n,'entries now',run('sudo','sqlite3',G,"SELECT service,auth_value FROM access WHERE client='local.notchisland.app'").replace('\n',' '))
    say('adapter:',run('/usr/bin/perl',APP+'/Contents/Resources/mediaremote-adapter.pl',APP+'/Contents/Frameworks/MediaRemoteAdapter.framework','get')[:300])
if part=='menubar':
    say(run('sw_vers','-productVersion')); agents=[l for l in run('ps','-axo','pid=,comm=').splitlines() if re.search('MenuBarAgent|ControlCenter$|SystemUIServer$',l)]; say('who draws it:',agents)
    q=subprocess.Popen(['./menubar','make','14']); time.sleep(3); say(run('./menubar','list')); shot('menubar',(0,0,W,120))
    for b in ('com.apple.MenuBarAgent','com.apple.controlcenter'): say('== tree of',b); say(run('./menubar','tree',b,t=40))
    say(run('./menubar','press','Icon3',t=20)); time.sleep(.6); shot('menubar-3',(0,0,W,260)); mouse('escape'); time.sleep(.4)
    say(run('./menubar','press','Icon14',t=20)); time.sleep(.6); shot('menubar-14',(0,0,W,260)); mouse('escape')
    # The app's own icon under a real click, and the others from the island: Apps, Menu Bar. (macOS 27 draws the menu bar in a new way.)
    start(expandedWidth=860,contentHeight=150); time.sleep(3); own=next((l for l in run('./menubar','list').splitlines() if 'local.notchisland.app' in l),''); say('own icon:',own or 'none')
    m=re.search(r'at\t\(([-\d.]+), ([-\d.]+), ([-\d.]+), ([-\d.]+)\)',own)
    if m: x,y,w,h=[float(v) for v in m.groups()]; mouse('move',x+w/2,y+h/2,.2); mouse('click'); time.sleep(1); shot('menubar-own',(0,0,W,520)); mouse('escape'); time.sleep(.5)
    url('notchisland://open?tab=apps'); time.sleep(2); say(ui('press','Menu Bar')); time.sleep(2); shot('menubar-apps',(W//2-480,0,960,300)); say(ui('press','Icon4')); time.sleep(1.6); shot('menubar-apps-open',(0,0,W,300)); mouse('escape'); q.kill()
if part=='privacy':
    # What the pages under Privacy & Security are called on this macOS, which links open them, and what the Allow buttons lead to.
    sh=lambda c,t=60: run('bash','-c',c,t=t)
    say(sh('sw_vers; csrutil status; ls -d /System/Library/ExtensionKit/Extensions/*rivac* /System/Library/ExtensionKit/Extensions/*ecurit*'))
    E='/System/Library/ExtensionKit/Extensions/SecurityPrivacyExtension.appex'
    found=sh("find '%s' -type f -perm +111 | head -5 | while read f; do strings -a \"$f\"; done | grep -oE 'Privacy_[A-Za-z_]+' | sort -u"%E).split(); say('anchors:',' '.join(found))
    say('words:',sh("find '%s' -type f \\( -perm +111 -o -name '*.loctable' -o -name '*.strings' -o -name '*.plist' \\) | while read f; do strings -a \"$f\" | grep -iE 'Protection Override|Device Control and|kTCCService(Access|System|App|Device|Post|Listen)' | cut -c1-200 | sed \"s|^|$(basename \"$f\"): |\"; done | sort -u | head -60"%E))
    say('tccutil:',sh("strings -a /usr/bin/tccutil | head -60 | tr '\\n' ' ' | cut -c1-1500")); say('tccd:',sh("strings -a /System/Library/PrivateFrameworks/TCC.framework/Support/tccd | grep -oE 'kTCCService[A-Za-z]+' | sort -u | tr '\\n' ' '"))
    def look(name,link):
        run('pkill','-x','System Settings'); time.sleep(1); say('--',name,link,run('open',link)); time.sleep(4); p=run('pgrep','-x','System Settings').split('\n')[0]
        if not p: return say('   System Settings is not running')
        rows=[l.split('\t') for l in run('./ui','list',p).splitlines()]; say('   ',len(rows),'things |',' | '.join(dict.fromkeys((r[3] or r[5])[:60] for r in rows if len(r)>5 and (r[3] or r[5])))[:900]); say('    title:',run('osascript','-e','tell application "System Events" to get name of windows of process "System Settings"')); shot('pv-'+name)
    OLD,NEW='x-apple.systempreferences:com.apple.preference.security?','x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?'
    for a in ('Privacy_Accessibility','Privacy_AllFiles'): look('old-'+a,OLD+a); look('new-'+a,NEW+a)
    for a in [x for x in found if re.search('Control|Overrid|Protect|Device|Disk|System',x)][:6]: look('new-'+a,NEW+a)
    look('plain',NEW[:-1])
    run('pkill','-x','System Settings'); run('tccutil','reset','Accessibility',D); say('reset:',run('tccutil','reset','Accessibility',D)); start(expandedWidth=860,contentHeight=150)
    url('notchisland://settings?page=permissions'); time.sleep(3); shot('pv-app-before'); say(ui('press','^Allow')); time.sleep(1.2); shot('pv-app-asks'); time.sleep(4); shot('pv-app-after')
if part in ('allow','players','back'):
    # From nothing allowed to allowed, the way a person goes: the app's button, macOS's question, the list, and the guide beside it.
    G='/Library/Application Support/com.apple.TCC/TCC.db'; U=HOME+G; ME=os.environ.get('USER','runner'); WORD='notchisland'
    say(run('sw_vers','-productVersion')); say('someone to ask:',run('sudo','sysadminctl','-addUser','tester','-fullName','Tester','-password',WORD,'-admin')[-160:]); say('counts:',subprocess.run(['dscl','.','-authonly','tester',WORD],capture_output=True,text=True).returncode==0)
    def forbid():
        quit(); run('pkill','-x','System Settings'); run('pkill','-x','universalAccessAuthWarn')
        for d in (G,U): run('sudo','sqlite3',d,"DELETE FROM access WHERE client='local.notchisland.app'")
        run('sudo','killall','tccd'); time.sleep(1.5)
    # What comes when, once the button is pressed: macOS's question, the app's entry in the list, System Settings.
    def follow(press,secs=6):
        w=subprocess.Popen(['./mouse','appear',str(secs)],stdout=subprocess.PIPE,text=True); t=time.time(); say(press(),'at %.2f'%(time.time()-t)); seen=''
        while time.time()-t<secs:
            e=entries()
            if e!=seen: say('   entry at %.2f: %s'%(time.time()-t,e or 'gone')); seen=e
            time.sleep(.04)
        say('   windows:',w.communicate()[0].strip().replace('\n',' | '))
    # macOS's own question, and what the app shows beside it.
    def question(name,button='Open System Settings'):
        shot(name); q=[x for x in run('pgrep','-x','universalAccessAuthWarn|UserNotificationCenter').split() if x.isdigit()]
        for x in q:
            a=run('./ui','press',x,button,t=40); say('in the question:',a)
            if 'pressed' in a: time.sleep(1.5); say('its program afterwards:',run('pgrep','-l','-x','universalAccessAuthWarn') or 'gone'); return
    def give(s):
        say('given behind its back:',s,run('sudo','sqlite3',G,"INSERT OR REPLACE INTO access(service,client,client_type,auth_value,auth_reason,auth_version,csreq,flags) VALUES('kTCCService%s','local.notchisland.app',0,2,3,1,NULL,0)"%s)); run('sudo','killall','tccd')
    settings=lambda: run('pgrep','-x','System Settings').split('\n')[0]
    def listed():
        p=settings(); return [l for l in run('./ui','list',p).splitlines() if 'NotchIsland' in l] if p else 'System Settings is not running'
    title=lambda: run('osascript','-e','tell application "System Events" to get name of windows of process "System Settings"')
    rows=lambda: [r[0] for r in (l.split('\t') for l in ui('list').splitlines()) if len(r)>3 and re.match('Allow|Open Settings',r[3])]
    entries=lambda: run('sudo','sqlite3',G,"SELECT service,auth_value,auth_reason,length(csreq) FROM access WHERE client='local.notchisland.app'").replace('\n',' ; ')
    # The real switch, and the password macOS wants for it. (Changing the database behind an app's back is something macOS doesn't tell the app.)
    def switch(name):
        p=settings(); say('the switch:',run('./ui','switch',p,'NotchIsland',t=40) if p else 'System Settings is not running'); time.sleep(2.2); shot(name+'-password'); b=next((b for b in ([int(v) for v in l.split('\t')[2].split(',')] for l in run('./ui','windows',p,t=40).splitlines()) if b[2]<400 and b[3]>200),None); say('the dialog:',b)
        if b:
            for up,word in ((150,'tester'),(112,WORD)): mouse('move',b[0]+b[2]/2+50,b[1]+b[3]-up,.1); mouse('click'); time.sleep(.15); mouse('key',0,'m'); mouse('type',word); time.sleep(.25)
        shot(name+'-typed'); mouse('key',36); t=time.time()
        while time.time()-t<9 and 'on' not in mouse('taps',pid()): time.sleep(.1)
        say('the app has noticed after %.1f s:'%(time.time()-t),mouse('taps',pid())); time.sleep(.5); shot(name+'-switched')
        is_=run('./ui','switch',p,'NotchIsland','look',t=40); say('then:',is_)
        if not re.search(r'is (1|true)',is_):
            say('by its dialog:',run('osascript','-e','tell application "System Events" to get {name, name of windows} of (every process whose name is "SecurityAgent" or name contains "Authentication" or name is "coreautha")'))
            say(run('osascript','-e','tell application "System Events" to tell process "SecurityAgent" to set value of text field 2 of window 1 to "%s"'%WORD)); say(run('osascript','-e','tell application "System Events" to tell process "SecurityAgent" to click button 2 of window 1')); time.sleep(1.5); shot(name+'-again'); say('then:',run('./ui','switch',p,'NotchIsland','look',t=40))
    front=lambda: run('osascript','-e','tell application "System Events" to get name of first process whose frontmost is true')
    # Which app is in front, and when that changes.
    def fronts(secs):
        import threading
        out=[]
        def look():
            t=time.time(); was=''
            while time.time()-t<secs:
                n=mouse('front').strip()
                if n!=was: out.append('%.1f %s'%(time.time()-t,n)); was=n
                time.sleep(.1)
        th=threading.Thread(target=look); th.start(); return lambda: (th.join(),' | '.join(out))[1]
    showing=lambda: ' | '.join(l for l in mouse('appear',.1).splitlines() if 'Music' in l) or 'nothing of Music'
    if part=='back':
        # Closing System Settings, after NotchIsland had sent you there: the keyboard has to be back where you were. (Mostly macOS sees to
        # that by itself, but not every time.)
        say('build',run('defaults','read',APP+'/Contents/Info.plist','CFBundleVersion')); T='/tmp/typed.txt'; open(T,'w').write(''); right=0; there=lambda: (lambda x: bool(x.strip()) and 'error' not in x)(title())
        # (The test itself has to be allowed to press that button.)
        p=subprocess.Popen(['osascript','-e','tell application "System Events" to get name of first process'],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL); time.sleep(3); answer()
        try: p.wait(30)
        except subprocess.TimeoutExpired: p.kill()
        run('pkill','-x','Music'); forbid(); start(expandedWidth=860,contentHeight=150); run('open','-a','TextEdit',T); time.sleep(3.5)
        def trip(name,press,to,key=None,again=False):
            global right
            say('press:',press()) if again else press(); t=time.time()
            if again: question('back-asks')
            while time.time()-t<15 and not there(): time.sleep(.25)
            time.sleep(.5+len(name)*.37%1.7); f=fronts(2.4); r=run('osascript','-e','tell application "System Events" to tell process "System Settings" to click button 1 of window 1'); seen=f(); ok=seen.split('|')[-1].strip().split(' ',1)[-1]==to
            if key:
                mouse('type',key); time.sleep(.2); mouse('key',1,'m'); time.sleep(.9); has=open(T).read(); ok=ok and has.endswith(key); seen+=' | TextEdit has: %r'%has
            right+=ok; say(name,'| in front:',seen,'' if ok else '→ WRONG',r if 'error' in r else '')
            if not ok: shot('back-wrong-%d'%len(name)); [say('   asked by macOS:',[l.split('\t')[3] for l in run('./ui','list',x,t=40).splitlines() if len(l.split('\t'))>3]) for x in run('pgrep','-x','UserNotificationCenter').split()]
        def island(stays=False):
            url('notchisland://open?tab=apps'); time.sleep(1.7); ui('press','Menu Bar'); time.sleep(.7); r=ui('press','^Allow')
            if not stays: url('notchisland://close')
            return r
        # (Numbers: TextEdit turns the first letter into a capital.)
        for n in range(10): run('open','-a','TextEdit'); time.sleep(1); trip(('from the open island ' if n%2 else 'from the island ')+'.'*n,lambda: island(n%2),'TextEdit','%d '%(11+n),n==0)
        url('notchisland://close')
        for n in range(3): run('osascript','-e','tell application "Finder" to activate'); time.sleep(1); trip('from Finder '+'.'*n,island,'Finder')
        for n in range(4): run('open','-a','TextEdit'); url('notchisland://settings?page=permissions'); time.sleep(2.2); trip('from its own settings '+'.'*n,lambda: ui('press','^Open Settings'),'NotchIsland')
        shot('back'); say('right',right,'of 17'); run('pkill','-x','TextEdit'); sys.exit()
    if part=='players':
        # "Deny" to a question that came from the island: the guide goes with it, and what you type next reaches the app you were in.
        forbid(); start(expandedWidth=860,contentHeight=150); open('/tmp/typed.txt','w').write(''); run('open','-a','TextEdit','/tmp/typed.txt'); time.sleep(3.5); mouse('type','one '); time.sleep(.4)
        url('notchisland://open?tab=apps'); time.sleep(2); say(ui('press','Menu Bar')); time.sleep(1.2); shot('pl-1'); follow(lambda: ui('press','^Allow'),12 if run('sw_vers','-productVersion').startswith('27') else 3); question('pl-2-asks','^Deny'); time.sleep(1); shot('pl-3-denied'); time.sleep(1.5); say('windows left:',mouse('appear',.1).replace('\n',' | ')); say('in front:',front())
        mouse('type','two '); mouse('key',1,'m'); time.sleep(1.2); say('TextEdit has:',repr(open('/tmp/typed.txt').read())); shot('pl-4')
        # A second time it leads straight to the list. Closing System Settings has to bring you back as well.
        url('notchisland://open?tab=apps'); time.sleep(2); ui('press','Menu Bar'); time.sleep(1.2); say(ui('press','^Allow')); time.sleep(6); shot('pl-4-list'); say('page:',title()); say(run('osascript','-e','tell application "System Events" to tell process "System Settings" to click button 1 of window 1')); time.sleep(2.5); say('in front after closing System Settings:',front())
        mouse('type','three '); mouse('key',1,'m'); time.sleep(1.2); say('TextEdit has:',repr(open('/tmp/typed.txt').read())); shot('pl-4-back'); run('pkill','-x','TextEdit')
        # Music and Spotify with neither open: one is started out of sight, so that macOS can ask, and is quit again afterwards. (Only hidden,
        # if it has never been opened before: its welcome doesn't let it quit.)
        run('pkill','-x','Music'); forbid(); start(expandedWidth=860,contentHeight=150,playersAllowed=False); url('notchisland://settings?page=permissions'); time.sleep(2.5); r=rows(); say(len(r),'buttons to allow'); mine=lambda: run('sudo','sqlite3',U,"SELECT service,auth_value,indirect_object_identifier FROM access WHERE client='local.notchisland.app'").replace('\n',' ; ') or 'none'
        used=lambda: run('mdls','-raw','-name','kMDItemLastUsedDate','/System/Applications/Music.app'); music=lambda: run('pgrep','-l','-x','Music') or 'closed'; first=lambda: 'says "On first use"' if 'On first use' in ui('state') else 'has a button'
        was=used(); say('Music was last used:',was,'| the line of the players',first(),'| Music:',music())
        if '(null)' in was:
            # Never opened, there's nothing to ask about yet, and nothing starts. You open it yourself, go through its welcome and quit it: from then on there's a button.
            shot('pl-0-first-use'); run('open','-a','Music',t=40); time.sleep(9)
            for _ in range(3):
                x=run('./ui','press',run('pgrep','-x','Music').split('\n')[0],'Start Listening|^Continue'); say('its welcome:',x); time.sleep(2)
                if x.startswith('none'): break
            shot('pl-0-welcome'); url('notchisland://settings?page=permissions'); time.sleep(2.5); say('while it is open: the line',first(),'|',len(rows()),'buttons'); say(run('./ui','menu',music_pid(),'^Quit Music')); time.sleep(4); url('notchisland://settings?page=permissions'); time.sleep(2.5)
            r=rows(); say('after quitting it: Music:',music(),'| last used:',used(),'| the line',first(),'|',len(r),'buttons'); shot('pl-0-used')
        # "No" several times: each time you're back in the settings, although the player it was about quits at that very moment.
        ends=[]
        for n in range(4):
            ui('press',rows()[8]); time.sleep(7); question('pl-5-again%d'%n,'^Don.t Allow'); time.sleep(3.5); ends.append(mouse('front').strip()); time.sleep(1)
        say('back in the settings:',sum('NotchIsland' in e for e in ends),'of',len(ends),ends)
        for name,button in (('pl-5-no','^Don.t Allow'),('pl-6-yes','^(Allow|OK)$')):
            r=rows(); f=fronts(14); follow(lambda: ui('press',r[8]),14); say('   in front:',f()); say('Music:',run('pgrep','-l','-x','Music') or 'closed','| on screen:',showing()); [say('   can be pressed there:',[l.split('\t')[3] for l in run('./ui','list',x,t=40).splitlines() if len(l.split('\t'))>3]) for x in run('pgrep','-x','UserNotificationCenter').split()]
            f=fronts(6); question(name,button); time.sleep(3); shot(name+'-after'); say('   in front:',f()); say('Music:',run('pgrep','-l','-x','Music') or 'closed','| on screen:',showing(),'| System Settings:',settings() or 'closed','| entries:',mine(),'| buttons to allow:',len(rows()))
        quit(); start(expandedWidth=860,contentHeight=150); url('notchisland://settings?page=permissions'); time.sleep(2.5); shot('pl-7-again'); say('after a new start, Music closed: buttons to allow:',len(rows()))
        # Opened by yourself while macOS is asking, it's yours: it stays, whatever the answer.
        run('pkill','-x','Music'); forbid(); start(expandedWidth=860,contentHeight=150,playersAllowed=False); url('notchisland://settings?page=permissions'); time.sleep(2.5); r=rows(); say(len(r),'buttons to allow'); follow(lambda: ui('press',r[8]),8); say('before the click, on screen:',showing())
        at=run('osascript','-e','tell application "System Events" to tell process "Dock" to get {position, size} of (first UI element of list 1 whose name is "Music")'); say('Music in the Dock:',at); v=[int(x) for x in re.findall(r'-?\d+',at)][:4]
        if len(v)==4:
            f=fronts(5); mouse('move',v[0]+v[2]/2,v[1]+v[3]/2,.2); time.sleep(.2); mouse('click'); time.sleep(3); shot('pl-8-mine'); say('after the click, on screen:',showing()); say('   in front:',f()); question('pl-8-mine-asks','^Don.t Allow'); time.sleep(4); shot('pl-8-mine-after'); say('Music:',run('pgrep','-l','-x','Music') or 'closed','| on screen:',showing(),'| entries:',mine(),'| in front:',front()); run('pkill','-x','Music'); time.sleep(1)
        sys.exit()
    forbid(); start(expandedWidth=860,contentHeight=150,replaceSystemHUD=True); say('taps before:',mouse('taps',pid()))
    url('notchisland://settings?page=permissions'); time.sleep(2.5); shot('al-1-before'); follow(lambda: ui('press','^Allow'),12 if run('sw_vers','-productVersion').startswith('27') else 3.4); question('al-2-asks'); time.sleep(4.5); shot('al-3-guide'); say('page:',title(),'| in the list:',run('./ui','switch',settings(),'NotchIsland','look',t=40),'| entries:',entries())
    switch('al-4'); time.sleep(3); shot('al-6-later'); say('entries:',entries(),'| taps after switching it on:',mouse('taps',pid())); say('buttons:',len(rows()))
    # Screen Recording, the same way.
    run('pkill','-x','System Settings'); time.sleep(1.5); url('notchisland://settings?page=permissions'); time.sleep(1.5); follow(lambda: ui('press','^Allow'),3.4); question('al-7-screen-asks'); time.sleep(4.5); shot('al-7-screen-guide'); say('page:',title(),'| in the list:',run('./ui','switch',settings(),'NotchIsland','look',t=40),'| entries:',entries())
    run('osascript','-e','tell application "System Events" to tell process "System Settings" to click button 1 of window 1'); time.sleep(2); shot('al-8-closed'); say('windows left:',mouse('appear',.1).replace('\n',' | '))
    # "Deny", and then the way through "Open Settings…" after all.
    forbid(); start(expandedWidth=860,contentHeight=150,replaceSystemHUD=True); url('notchisland://settings?page=permissions'); time.sleep(2.5); say(ui('press','^Allow')); time.sleep(2); question('al-9-asks','^Deny'); time.sleep(10); shot('al-9-denied'); say('windows left:',mouse('appear',.1).replace('\n',' | '))
    follow(lambda: ui('press','^Open Settings'),5); shot('al-9-again'); say('page:',title(),'| in the list:',run('./ui','switch',settings(),'NotchIsland','look',t=40))
    # The new lists of macOS 27.3: other words, and the guide goes along when System Settings is moved.
    forbid(); start(expandedWidth=860,contentHeight=150,replaceSystemHUD=True,pretendNewLists=True); url('notchisland://settings?page=permissions'); time.sleep(2.5); r=rows(); say(len(r),'buttons to allow'); follow(lambda: ui('press',r[0])); shot('al-new-1'); say('page:',title(),'| in the list:',listed(),'| entries:',entries())
    run('osascript','-e','tell application "System Events" to tell process "System Settings" to set position of window 1 to {60,130}'); time.sleep(2.2); shot('al-new-2-moved')
    r=rows(); say(ui('press',r[-1]) if r else 'none'); time.sleep(5); shot('al-new-5-disk'); say('page:',title()); run('pkill','-x','System Settings'); time.sleep(10); shot('al-new-6-closed')
    r=rows(); say(ui('press',r[0]) if r else 'none'); time.sleep(6.5); shot('al-new-7-screen'); say('page:',title()); run('pkill','-x','System Settings'); run('defaults','delete',D,'pretendNewLists')
if part=='quits':
    # A player you quit has to stay away. (A script sent to it just then would start it again.) The first two times without NotchIsland, to compare. After part music.
    say('build',run('defaults','read',APP+'/Contents/Info.plist','CFBundleVersion')); ps=lambda: run('pgrep','-x','Music').split(); back=0; answer('^Don.t Allow')
    for n in range(14):
        if n==2: start(expandedWidth=860,contentHeight=150)
        elif n<2: quit()
        play_song(); time.sleep(n%3*.7)
        if n==2: time.sleep(2); answer(); time.sleep(3)
        if n in (5,9): helper('send','1'); time.sleep(1)
        j=playing(); state='playing' if j.get('playing') else 'not playing'; isOpen=n>2 and n%2==0
        if isOpen: url('notchisland://open?tab=home'); time.sleep(1.5+n*.83%2.4); shot('quits-%d'%n,TOP)
        was=ps(); out=[]; last=was; t=time.time(); q=subprocess.Popen(['./ui','menu',was[0] if was else '0','^Quit Music'],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
        while time.time()-t<8:
            now=ps()
            if now!=last: out.append('%.1f s: %s'%(time.time()-t,' '.join(now) or 'gone')); last=now
            time.sleep(.06)
        back+=bool(last) and bool(out); say('quit',n+1,'without NotchIsland' if n<2 else 'island open' if isOpen else 'island closed','|',state,j.get('title'),'|',q.communicate()[0].strip(),'| was',' '.join(was),'→',' | '.join(out) or 'still there','→ stays away' if not last else '→ CAME BACK' if out else '')
        if isOpen: shot('quits-%d-after'%n,TOP); url('notchisland://close')
        run('pkill','-x','Music'); time.sleep(1.5)
    say('came back',back,'times of 14')
if part=='sysplay':
    # What macOS itself says about the song that's playing, and what the island shows of it when it may not ask Music. After part music.
    U=HOME+'/Library/Application Support/com.apple.TCC/TCC.db'; quit(); answer('^Don.t Allow'); play_song()
    for i in range(3): time.sleep(1.5); j=playing(); say({k:len(v) if k=='artworkData' and v else v for k,v in j.items() if k!='supportedCommands'},'commands',[c.get('id') for c in j.get('supportedCommands') or [] if c.get('enabled',True)])
    say('may not ask Music:',run('sudo','sqlite3',U,"UPDATE access SET auth_value=0 WHERE client='local.notchisland.app' AND service='kTCCServiceAppleEvents'") or 'done'); run('sudo','killall','tccd'); time.sleep(1); start(expandedWidth=860,contentHeight=150); time.sleep(2); answer('^Don.t Allow'); time.sleep(1)
    url('notchisland://open?tab=home'); time.sleep(2.5); shot('sysplay',TOP); url('notchisland://close'); time.sleep(1.5); shot('sysplay-closed',TOP); run('pkill','-x','Music')
if part=='swell':
    # Behind the camera the black swells where the pointer is. Once it has left, whichever way, the edge has to be as it was: no line at a corner.
    # (As PNG, to be measured afterwards.)
    say('build',run('defaults','read',APP+'/Contents/Info.plist','CFBundleVersion')); click=dict(openMode='click')
    # (Bare: with nothing beside the notch the island is as narrow as the camera, and the swelling meets both corners.)
    for s,d in (('',{}),('bare-',dict(weatherEnabled=False))):
        d=dict(pretendNotch='185x33',visualizerReactive=False,**d); pic=lambda n: run('screencapture','-x','-R%d,0,300,60'%(W//2-150),'shots/swell-%s%s.PNG'%(s,n))
        start(**click,**d); away(); time.sleep(1.2); pic('0-before')
        for x in (-90,-70,-45,0,45,70,90): mouse('move',W/2+x*.5,14,.1); mouse('move',W/2+x,14,.15); time.sleep(.7); pic('1-in%+d'%x)
        for n,(ax,ay,bx,by) in enumerate(((40,14,190,14),(-40,14,-190,14),(80,14,190,14),(-80,14,-190,14),(70,20,110,90),(-70,20,-110,90),(20,20,24,120),(88,14,130,14),(-88,14,-130,14))):
            mouse('move',W/2+ax,ay,.12); time.sleep(.35); mouse('move',W/2+bx,by,.2); time.sleep(1.1); pic('2-out%d'%n); away(); time.sleep(.8); pic('3-away%d'%n)
        # Straight through, as when you go along the menu bar: it doesn't open. (Each time from afar, or an island that had opened would stay so.)
        start(openMode='hover',**d); away(); time.sleep(1); isopen=lambda: any('All modules' in r for r in ui('list').splitlines()); count=0
        for n in range(8): e=1 if n%2 else -1; away(); mouse('move',W/2-e*560,12,.15); time.sleep(.25); mouse('move',W/2+e*560,12,.28+n*.09); time.sleep(.5); o=isopen(); count+=o; time.sleep(.7); pic('4-through%d'%n); time.sleep(1 if o else 0)
        say('opened',count,'times of 8 while passing by'); away(); time.sleep(1.2); seen=[]
        for x,y,s in ((-300,300,.3),(40,500,.4),(-420,10,.35),(60,70,.2)): away(); time.sleep(.9); mouse('move',W/2+x,y,.1); time.sleep(.2); mouse('move',W/2+x*.05,11,s); time.sleep(.55); seen.append(isopen())
        say('opened when you go to it:',seen); away(); time.sleep(1)
        # And while it goes from side to side: nothing past the corners either.
        start(**click,**d); away(); mouse('move',W/2,14,.2); film('swell',4,lambda:[mouse('move',W/2+x,14,.22) for x in (88,-88,60,-60,88,-150)],(W//2-150,0,300,60)); run('./frames','shots/swell.mov','shots/film-swell%s.png'%('-bare' if s else ''),'1.2','3.2','30','5','1',t=60); away()
if part=='drops':
    # Three things going on: the second and the third sit in little bubbles beside the island. They split off it like drops, and once they're in
    # their place, nothing is left between them. (As PNG, to be measured afterwards. After part music.)
    play_song(); say('build',run('defaults','read',APP+'/Contents/Info.plist','CFBundleVersion')); box=(W//2-20,0,330,64)
    for s,d in (('notch',dict(pretendNotch='185x33')),('floating',dict(pretendNotch='',floatingPill=True)),('high',dict(pretendNotch='200x44'))):
        pic=lambda n: run('screencapture','-x','-R%d,%d,%d,%d'%box,'shots/drops-%s-%s.PNG'%(s,n)); start(visualizerReactive=False,**d); away(); time.sleep(1)
        film('drops-'+s,7,lambda:(url('notchisland://timer?minutes=20'),time.sleep(2),url('notchisland://stopwatch'),time.sleep(2)),box); pic('1-rest'); run('./frames','shots/drops-%s.mov'%s,'shots/film-drops-%s.png'%s,'1.2','5.2','60','6','1',t=80)
        # Open, and closed again: both at once.
        film('again-'+s,6,lambda:(mouse('move',W/2,12,.2),time.sleep(1.4),mouse('move',W/2,H*.8,.2),time.sleep(1.6)),box); pic('2-again'); run('./frames','shots/again-%s.mov'%s,'shots/film-again-%s.png'%s,'2.6','4.6','60','6','1',t=80)
        # A click on the last one brings it to the front.
        if s=='notch': mouse('move',W/2+230,17,.25); time.sleep(.5); pic('3-pointed'); mouse('click'); time.sleep(.3); away(); time.sleep(1.6); pic('4-swapped')
    run('pkill','-x','Music')
if part=='split':
    # Does a bubble come out in one go? Filmed beside a dot of another program, which shows how well the test Mac keeps up. (After part music.)
    play_song(); say('build',run('defaults','read',APP+'/Contents/Info.plist','CFBundleVersion')); box=(W//2-20,0,330,64); quietly=lambda u: run('open','-g',u)
    def three(send,wait=2.5): send('notchisland://timer?minutes=20'); time.sleep(wait); send('notchisland://stopwatch'); time.sleep(wait)
    for name,send in (('link',url),('quiet',quietly)):
        start(visualizerReactive=False,pretendNotch='185x33'); away(); time.sleep(1); q=subprocess.Popen(['./pulse',str(W//2-20),'44','330','20','12']); time.sleep(.6)
        film('split-'+name,8,lambda:three(send),box); q.wait(20); open('shots/split-%s.txt'%name,'w').write(run('./frames','shots/split-%s.mov'%name,'row','16','54',t=90)); run('./frames','shots/split-%s.mov'%name,'shots/film-split-%s.png'%name,'1.5','3.0','60','6','1',t=80)
    # Nobody filming: what the app is doing meanwhile, and how fast it answers.
    start(visualizerReactive=False,pretendNotch='185x33'); away(); time.sleep(1); busy('bubbles, by link',lambda:three(url),6); start(visualizerReactive=False,pretendNotch='185x33'); away(); time.sleep(1); busy('bubbles, quietly',lambda:three(quietly),6)
    for name,send in (('link',url),('quiet',quietly)):
        start(visualizerReactive=False,pretendNotch='185x33'); away(); time.sleep(1); send('notchisland://timer?minutes=20'); time.sleep(3)
        q=subprocess.Popen(['sample',pid(),'2','1','-mayDie','-file','shots/sample-split-%s.txt'%name],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL); time.sleep(.5); send('notchisland://stopwatch'); q.wait(90)
    run('pkill','-x','Music')
if part=='cards':
    # Cards unfold out of the notch with what's on them; Search shrinks back into it; files drop into the shelf and go up in a puff.
    say('build',run('defaults','read',APP+'/Contents/Info.plist','CFBundleVersion')); box=(W//2-230,0,460,190); start(pretendNotch='185x33'); away(); time.sleep(1)
    film('card',9,lambda:url('notchisland://timer?minutes=0.05&name=Tea'),box); strip('card','most',1.2,36,6,'0.72',.1)
    away(); url('notchisland://close'); time.sleep(6); box=(W//2-370,0,740,170)
    film('search-closes',6,lambda:(url('notchisland://search'),time.sleep(1.6),mouse('escape'),time.sleep(.6)),box); rows=run('./frames','shots/search-closes.mov','row','60','16',t=90); open('shots/search-closes.txt','w').write(rows)
    v=[(float(l.split('|')[0]),l.split('|')[1].strip()) for l in rows.splitlines() if l.split('|')[0].strip().replace('.','',1).isdigit()]; last=max([t for t,r in v if len(r)>0] or [3]); say('Search has gone at',last); run('./frames','shots/search-closes.mov','shots/film-search-closes.png','%.2f'%(last-.35),'%.2f'%(last+.85),'36','6','.45',t=80)
    # What you copy drops in; what you delete goes up in a puff. The three buttons on a card, with real clicks.
    start(expandedWidth=860,contentHeight=150,clipboardEnabled=True); url('notchisland://open?tab=clipboard'); time.sleep(2); box=(W//2-430,0,860,190); copy=lambda t: subprocess.run('pbcopy',input=t,text=True)
    rows=lambda: [x for x in (l.split('\t') for l in ui('list').splitlines()) if len(x)>6]; clips=lambda: [x[3] for x in rows() if 'thing' in x[3]]
    def small(what):
        x=next((x for x in rows() if re.search(what,x[3])),None)
        if not x: return None
        a,b=x[6].split(' '); a=[int(float(v)) for v in a.split(',')]; b=[int(float(v)) for v in b.split('x')]; return a[0]+b[0]//2,a[1]+b[1]//2
    copy('The first thing'); time.sleep(1.5); film('drop-in',4,lambda:(copy('The second thing'),time.sleep(1.8)),box); run('./frames','shots/drop-in.mov','shots/film-drop-in.png','1.2','2.6','36','6','.4',t=80); say('copied:',clips())
    mouse('move',W/2-350,120,.3); time.sleep(.6); shot('clips-pointed',box)
    for what in ('^Favourite','^Pin'):
        p=small(what); say(what,p)
        if p: mouse('move',*p,.2); mouse('click',*p); time.sleep(.8); mouse('move',W/2-350,120,.2); time.sleep(.4)
    shot('clips-after',box); say('on the card now:',[x[3] for x in rows() if re.search('^(Not a fav|Unpin|Favourite|Pin|Delete)',x[3])],'| clipboard:',run('pbpaste')); p=small('^Delete'); say('Delete',p)
    if p: mouse('move',*p,.2); time.sleep(.3); film('poof',4,lambda:(mouse('click',*p),time.sleep(1)),box); run('./frames','shots/poof.mov','shots/film-poof.png','1.2','2.4','36','6','.4',t=80)
    say('left:',clips())
    # Files that arrive on the shelf: the first in place of the empty page, the second beside it.
    for n in (1,2): open('/tmp/arrives%d.txt'%n,'w').write('x'*900)
    url('notchisland://open?tab=shelf'); time.sleep(2); film('arrives',5,lambda:(say('service:',mouse('service','Add to NotchIsland Shelf','/tmp/arrives1.txt')),time.sleep(1.5),say('service:',mouse('service','Add to NotchIsland Shelf','/tmp/arrives2.txt')),time.sleep(1.2)),box); run('./frames','shots/arrives.mov','shots/film-arrives.png','1.2','4.2','48','6','.4',t=80); say('on the shelf:',[x[3] for x in rows() if 'arrives' in x[3]]); url('notchisland://close')
if part=='late':
    # A song is on already when NotchIsland starts, and macOS has yet to ask about Music: the island shows it with its cover all the same, its
    # buttons work, and nothing is asked over the welcome guide or What's New. After part music.
    asks=lambda: [' / '.join(l.split('\t')[3] for l in run('./ui','list',x,t=40).splitlines() if len(l.split('\t'))>3) for x in run('pgrep','-x','UserNotificationCenter').split()]; is_on=lambda: (lambda j: (j.get('title'),'plays' if j.get('playing') else 'is paused'))(playing())
    say('build',run('defaults','read',APP+'/Contents/Info.plist','CFBundleVersion')); quit(); run('tccutil','reset','AppleEvents',D); play_song(); say('before:',is_on(),'| macOS asks:',asks())
    start(expandedWidth=860,contentHeight=150); time.sleep(1.5); say('macOS asks:',asks()); shot('late-1-closed',TOP); shot('late-1-all'); url('notchisland://open?tab=home'); time.sleep(2.2); shot('late-2-open',TOP)
    say(ui('press','^Pause$')); time.sleep(1.4); say('   then:',is_on()); say(ui('press','^Play$')); time.sleep(1.4); say('   then:',is_on(),'| macOS asks:',asks()); answer('^Don.t Allow'); time.sleep(1.5); shot('late-3-refused',TOP); say(ui('press','^Pause$')); time.sleep(1.4); say('   then:',is_on()); url('notchisland://close'); time.sleep(1.2); shot('late-3-closed',TOP)
    for name,old,steps in (('first',None,('^Continue',)*3+('^Start Using',)),('update','11.3',('^Continue',))):
        quit(); run('tccutil','reset','AppleEvents',D); play_song(); run('defaults','delete',D); time.sleep(.5)
        if old: [run('defaults','write',D,k,*(['-bool','YES' if v else 'NO'] if isinstance(v,bool) else ['-string',v])) for k,v in {**BASE,'whatsNewSeen':old}.items()]
        run('open',APP); time.sleep(6.5); say(name,'start:',is_on(),'| macOS asks over it:',asks()); shot('late-'+name)
        for s in steps: say(ui('press',s)); time.sleep(1.5)
        time.sleep(2); say('once it has closed, macOS asks:',asks()); shot('late-%s-asks'%name); answer(); time.sleep(2.5); url('notchisland://open?tab=home'); time.sleep(2.2); shot('late-%s-allowed'%name,TOP); say('   then:',is_on(),'| macOS asks:',asks(),'|',[l.split('\t')[3] for l in ui('list').splitlines() if len(l.split('\t'))>3][:24])
if part=='busy':
    # A song is on and macOS is still asking about Music, while you press the other buttons on the page about permissions: none of them may
    # wait for that answer. (And where the app's own queues are meanwhile.) After part music.
    asks=lambda: [' / '.join(l.split('\t')[3] for l in run('./ui','list',x,t=40).splitlines() if len(l.split('\t'))>3) for x in run('pgrep','-x','UserNotificationCenter').split()]
    def queues():
        run('sample',pid(),'1','-file','/tmp/queues.txt',t=60); name=None; out={}
        for l in open('/tmp/queues.txt',errors='replace'):
            if 'Binary Images' in l: break
            h=re.search(r'Thread_\w+.*?(notchisland\.[\w.]+)',l)
            if h: name=h.group(1); out[name]=[]; continue
            if 'Thread_' in l: name=None; continue
            f=re.search(r'(\d+)\s+(\S.*?)\s+\(in ',l)
            if name and f and re.search('AEDetermine|waitUntilExit|TCCAccess|refresh|clear|askAbout|speak|queryApple',f.group(2)): out[name].append(f.group(1)+' '+f.group(2)[:70])
        return {k:' > '.join(v[:6]) for k,v in out.items() if v} or 'none of its own waits'
    say('build',run('defaults','read',APP+'/Contents/Info.plist','CFBundleVersion')); nothing_allowed(); play_song(); start(expandedWidth=860,contentHeight=150); time.sleep(1.5); say('macOS asks:',asks()); url('notchisland://settings?page=permissions'); time.sleep(2.5); say('queues before:',queues())
    t=time.time(); r=run('tccutil','reset','Accessibility','com.example.none',t=20); say('tccutil by itself: %.1f s'%(time.time()-t),r)
    def buttons(): return [l.split('\t') for l in ui('list').splitlines() if len(l.split('\t'))>3 and re.match('Allow|Open Settings',l.split('\t')[3])]
    say(len(buttons()),'buttons to allow'); w=subprocess.Popen(['./mouse','appear','9'],stdout=subprocess.PIPE,text=True); say(ui('press',buttons()[0][0])); time.sleep(2.5); say('queues, 2.5 s after the click:',queues()); shot('busy-1'); say('windows:',w.communicate()[0].strip().replace('\n',' | ')); shot('busy-2'); say(len(buttons()),'buttons to allow')
    say('macOS asks:',asks()); answer('^Don.t Allow'); time.sleep(4); shot('busy-3'); say('once Music has been answered, macOS asks:',asks(),'| on screen:',mouse('appear',.1).replace('\n',' | ')); say('queues after:',queues()); run('pkill','-x','System Settings'); run('pkill','-x','universalAccessAuthWarn')
if part=='folder':
    # A folder with very many files on the shelf: the pointer rests on it, and the app goes on answering while it's read. Then a folder that's
    # watched: what appears in it comes onto the shelf.
    say('build',run('defaults','read',APP+'/Contents/Info.plist','CFBundleVersion')); B='/tmp/Many files'; run('rm','-rf',B,'/tmp/watched'); os.makedirs(B); os.makedirs('/tmp/watched')
    for i in range(30000): open('%s/picture %05d.txt'%(B,i),'w').close()
    start(expandedWidth=860,contentHeight=150,hoverPeek=True,shelfWatchFolder='/tmp/watched'); say('service:',mouse('service','Add to NotchIsland Shelf',B)); url('notchisland://open?tab=shelf'); time.sleep(2)
    r=next((l.split('\t') for l in ui('list').splitlines() if 'Many files' in l),None); say('on the shelf:',r)
    if r:
        x,y=[int(v) for v in r[6].split(' ')[0].split(',')]; w,h=[int(v) for v in r[6].split(' ')[1].split('x')]; b=subprocess.Popen(['./beat',pid(),'4'],stdout=subprocess.PIPE,text=True); mouse('move',x+w/2,y+h/2,.2); time.sleep(3); shot('folder-peek'); say(b.communicate()[0].strip()[-240:])
    for n in ('one.txt','two.txt'): open('/tmp/watched/'+n,'w').write('x'); time.sleep(.3)
    time.sleep(2.2); shot('folder-watched',TOP); say('from the watched folder:',[l.split('\t')[3] for l in ui('list').splitlines() if re.search('one.txt|two.txt',l)]); url('notchisland://close'); run('rm','-rf',B)
if part=='blink':
    # A window opened from Search, by the gear, by a link and by its icon: is it in front at once, or behind the app before it for a moment?
    # And does the island close evenly meanwhile?
    T='/tmp/typed.txt'; open(T,'w').write(''); say(run('sw_vers','-productVersion')); say('build',run('defaults','read',APP+'/Contents/Info.plist','CFBundleVersion')); start(expandedWidth=860,contentHeight=150,showMenuBarIcon=True)
    def text(): run('open','-a','TextEdit',T); time.sleep(1)
    def look(name,do,secs=2.8):
        w=subprocess.Popen(['./mouse','order',str(secs)],stdout=subprocess.PIPE,text=True); time.sleep(.4); do(); out=w.communicate()[0].strip().split('\n'); names=[l.split(' ',1)[1] for l in out if ' ' in l]
        # (Out of the Dock, macOS shows its own animation: the window may be off the list for a moment.)
        good=names[-1].startswith('NotchIsland') if name.startswith('from the Dock') else names[-1].startswith('NotchIsland') and not any(n.startswith('TextEdit') for n in names[next(i for i,n in enumerate(names) if 'NotchIsland' in n):]) if any('NotchIsland' in n for n in names) else False
        tally.append(good); say(name,'|',' → '.join(out),'' if good else '→ WRONG','| the cursor is in:',run('osascript','-e','tell application "System Events" to tell process "NotchIsland" to get role of (value of attribute "AXFocusedUIElement")')[-40:])
    tally=[]
    def search(): url('notchisland://search'); time.sleep(1.4)
    def shut(): mouse('key',13,'m'); time.sleep(1.5)
    def island(): url('notchisland://open?tab=controls'); time.sleep(1.6); gear(True)
    spot=[]
    def gear(find=False):
        if find or not spot:
            for l in ui('list').splitlines():
                f=l.split('\t')
                if len(f)>6 and 'NotchIsland Settings' in f[3]+f[4]: x,y=[int(v) for v in f[6].split(' ')[0].split(',')]; w,h=[int(v) for v in f[6].split(' ')[1].split('x')]; spot[:]=[x+w/2,y+h/2]
        if spot and find: mouse('move',*spot,.15)
        if spot and not find: mouse('click')
    link=lambda: url('notchisland://settings'); keys=lambda: mouse('key',43,'m'); icon=lambda: run('open','-a',APP)
    text(); link(); time.sleep(2.5); shut()
    for name,first,do in (('from search',search,keys),('by the gear',island,gear),('by link',lambda: None,link),('by its icon',lambda: None,icon))*2: text(); first(); look(name,do); shut()
    # Put into the Dock, then asked for again.
    text(); link(); time.sleep(2); mouse('key',46,'m'); time.sleep(2); text(); look('from the Dock, by link',link,3.4); shot('blink-from-the-dock'); shut()
    say('right',sum(tally),'of',len(tally))
    for name,first,do in (('search',search,keys),('gear',island,gear),('link',lambda: None,link),('search2',search,keys),('gear2',island,gear)):
        text(); first(); film('blink-'+name,4,do,(W//2-650,0,1300,420)); run('./frames','shots/blink-%s.mov'%name,'shots/film-blink-%s.png'%name,'0.3','2.3','60','6','0.3',t=80)
        rows=[l.split() for l in run('./frames','shots/blink-%s.mov'%name,'measure',t=60).splitlines()]; rows=[(float(r[0]),int(r[2])) for r in rows if len(r)==3 and r[0].replace('.','',1).isdigit()]
        wide=max((w for t,w in rows),default=0); rest=rows[-1][1] if rows else 0
        moving=[(t,w) for t,w in rows if rest+3<w<wide-3]; gaps=[b[0]-a[0] for a,b in zip(moving,moving[1:])]
        if wide>rest+100 and moving:
            last=max(t for t,w in rows if w>=wide-3 and t<=moving[0][0]+.001 or t==rows[0][0]); say(name,'closes: %d → %d in %.2f s, %d pictures, longest gap %.0f ms, the first one after %.0f ms:'%(wide,rest,moving[-1][0]-moving[0][0],len(moving),max(gaps or [0])*1000,(moving[0][0]-last)*1000),[w for t,w in moving][:24])
        elif wide>rest+100: say(name,'closes in one jump:',wide,'→',rest)
        shut()
    run('pkill','-x','TextEdit'); sys.exit()
if part=='menus':
    # Its menus, one by one: what's in them, and does it do that?
    say(run('sw_vers','-productVersion')); say('build',run('defaults','read',APP+'/Contents/Info.plist','CFBundleVersion')); T='/tmp/typed.txt'; open(T,'w').write('')
    def there(): return [' '.join(l.split('\t')[1:4])[:60] for l in ui('windows').splitlines() if l.split('\t')[3:4]==['0']]
    start(expandedWidth=860,contentHeight=150,showMenuBarIcon=True); run('open','-a','TextEdit',T); time.sleep(2.5); url('notchisland://settings'); time.sleep(2.5); say(ui('menus')); say(there())
    for x,y,n in ((92,8,'app'),(175,8,'edit'),(220,8,'window'),(275,8,'help')): mouse('move',x,y,.2); mouse('click'); time.sleep(1); shot('menus-'+n,(0,0,700,520)); mouse('escape'); time.sleep(.5)
    for what in ('^About NotchIsland','^Welcome','^What.s New$'): say(ui('menu',what)); time.sleep(1.8); say(there(),mouse('front').strip()); shot('menus-'+re.sub('[^a-z]','',what.lower())); mouse('key',13,'m'); time.sleep(1.2)
    url('notchisland://settings'); time.sleep(1.5); say(ui('menu','^Hide Others')); time.sleep(1.5); say(there(),mouse('front').strip(),'| TextEdit hidden:',run('osascript','-e','tell application "System Events" to get visible of process "TextEdit"')); say(ui('menu','^Show All')); time.sleep(1.5); say('TextEdit visible:',run('osascript','-e','tell application "System Events" to get visible of process "TextEdit"')); mouse('key',13,'m'); time.sleep(1)
    # ⌘H and ⌘Q in Search are for Search.
    for k,n in ((4,'⌘H'),(12,'⌘Q')): run('open','-a','TextEdit'); time.sleep(1); was=pid(); url('notchisland://search'); time.sleep(1.4); mouse('key',k,'m'); time.sleep(1.4); say(n,'in Search: still running',pid()==was and bool(was),there(),mouse('front').strip()); shot('menus-search-%d'%k,TOP)
    run('pkill','-x','TextEdit'); sys.exit()
if part=='hide':
    # ⌥⌘H in another app, and ⌘H in one of its own windows: the island is no window, it has to stay. (And everything else that floats.)
    say(run('sw_vers','-productVersion')); say('build',run('defaults','read',APP+'/Contents/Info.plist','CFBundleVersion')); T='/tmp/typed.txt'; open(T,'w').write('')
    def there(): return [' '.join(l.split('\t')[1:4])[:60] for l in ui('windows').splitlines()]
    start(expandedWidth=860,contentHeight=150,showMenuBarIcon=True); run('open','-a','TextEdit',T); time.sleep(2.5); say('before:',there()); shot('hide-0',TOP)
    mouse('key',4,'om'); time.sleep(1.5); say('after ⌥⌘H in TextEdit:',there()); shot('hide-1-others',TOP)
    mouse('move',W/2,8,.3); time.sleep(1.5); say('the pointer on it:',there()); shot('hide-2-hover',TOP); away()
    run('open','-a','TextEdit',T); time.sleep(1); url('notchisland://settings'); time.sleep(2.5); say('settings open:',there(),mouse('front').strip()); mouse('key',4,'m'); time.sleep(1.5); say('after ⌘H in the settings:',there(),mouse('front').strip()); shot('hide-3-own')
    mouse('move',W/2,8,.3); time.sleep(1.5); say('the pointer on it:',there()); shot('hide-4-hover',TOP); away()
    run('open','-a',APP); time.sleep(2); say('its icon clicked:',there(),mouse('front').strip()); shot('hide-5-back'); mouse('key',13,'m'); time.sleep(1.5); say('settings closed:',there(),mouse('front').strip())
    # A module in a window of its own, and the desk display, while the others are hidden.
    run('open','-a','TextEdit',T); time.sleep(1); url('notchisland://settings'); time.sleep(2); mouse('key',4,'m'); time.sleep(1); url('notchisland://open?tab=music'); time.sleep(1.8); say('opened by a link while hidden:',there(),mouse('front').strip()); shot('hide-6-link'); url('notchisland://close'); time.sleep(1); say('closed:',there(),mouse('front').strip())
    run('pkill','-x','TextEdit'); sys.exit()
if part=='bar':
    # Whose menus are at the top once one of its windows has opened? (menus/keyboard, with the time it changed)
    say(run('sw_vers','-productVersion')); say('build',run('defaults','read',APP+'/Contents/Info.plist','CFBundleVersion')); T='/tmp/typed.txt'; open(T,'w').write('')
    right=[0,0]
    def opened(name,do,to='NotchIsland/NotchIsland',secs=2.6,pic=True):
        w=subprocess.Popen(['./mouse','bar',str(secs)],stdout=subprocess.PIPE,text=True); time.sleep(.35); r=do(); out=w.communicate()[0].strip().split('\n'); ok=out[-1].endswith(to); right[0]+=ok; right[1]+=1
        say(name,'|',' → '.join(out),'' if ok else '→ WRONG',(r or '').strip()[:60])
        # (Only the menus: is one of them lit up although none is open?)
        if to.startswith('NotchIsland'): right.append(0); shot('lit-%02d'%(len(right)-2),(0,0,420,24))
        if pic: shot('bar-'+re.sub('[^a-z]+','-',name.lower()).strip('-'))
    def menu(what): return run('osascript','-e','tell application "System Events" to tell process "NotchIsland" to click menu bar item 1 of menu bar 2','-e','delay 0.4','-e','tell application "System Events" to tell process "NotchIsland" to click (first menu item of menu 1 of menu bar item 1 of menu bar 2 whose name starts with "%s")'%what)[-90:]
    def gear():
        for l in ui('list').splitlines():
            f=l.split('\t')
            if len(f)>6 and 'NotchIsland Settings' in f[3]+f[4]: x,y=[int(v) for v in f[6].split(' ')[0].split(',')]; w,h=[int(v) for v in f[6].split(' ')[1].split('x')]; mouse('move',x+w/2,y+h/2,.15); mouse('click'); return ''
        return 'no gear'
    def shut(to): opened('  closed again',lambda: mouse('key',13,'m'),to,1.6,False)
    if '--ways' in sys.argv or os.path.exists('ci/ways'):
        for way in range(8):
            run('defaults','write',D,'menusWay','-int',way); start(expandedWidth=860,contentHeight=150,showMenuBarIcon=True); say('########## way',way); was=list(right)
            for app in ('Finder','TextEdit'):
                def back(): run('open','-a',app,*([T] if app=='TextEdit' else [])); time.sleep(1.2)
                back(); time.sleep(1); opened('settings by link, from '+app,lambda: url('notchisland://settings'),pic=False); shut(app+'/'+app)
                back(); url('notchisland://search'); time.sleep(1.2); opened('settings from search, from '+app,lambda: mouse('key',43,'m'),pic=False); shut(app+'/'+app)
                back(); opened('opened again, from '+app,lambda: run('open','-a',APP),pic=False); shut(app+'/'+app)
                if way<2: back(); url('notchisland://open?tab=controls'); time.sleep(1.6); opened('settings by the gear, from '+app,gear,pic=False); shut(app+'/'+app); url('notchisland://close')
            say('way',way,'right',right[0]-was[0],'of',right[1]-was[1]); say(open('shots/app.txt').read()[-2600:]); open('shots/app.txt','w').close()
        run('pkill','-x','TextEdit'); sys.exit()
    start(expandedWidth=860,contentHeight=150,showMenuBarIcon=True)
    for app in ('Finder','TextEdit'):
        def back(): run('open','-a',app,*([T] if app=='TextEdit' else [])); time.sleep(1.2)
        back(); time.sleep(1.5); opened('settings by link, from '+app,lambda: url('notchisland://settings')); shut(app+'/'+app)
        back(); url('notchisland://open?tab=controls'); time.sleep(1.6); opened('settings by the gear, from '+app,gear); shut(app+'/'+app)
        back(); opened('opened again, from '+app,lambda: run('open','-a',APP),pic=False); shut(app+'/'+app)
        for what in ('Settings','Notes','Teleprompter','What','Welcome'): back(); opened(what+' by the menu, from '+app,lambda: menu(what),secs=4.6,pic=False); shut(app+'/'+app)
        back(); url('notchisland://search'); time.sleep(1.2); opened('settings from search, from '+app,lambda: mouse('key',43,'m')); opened('  over to '+app,back,app+'/'+app,2.4,False); opened('  and back by its icon',lambda: run('open','-a',APP),pic=False); shut(app+'/'+app)
    run('open','-a','Finder'); start(whatsNewSeen='11.0'); time.sleep(.5); opened('news at the start',lambda: None); shut('Finder/Finder'); start(hasLaunchedBefore=False); time.sleep(.5); opened('welcome at the start',lambda: None)
    say('right',right[0],'of',right[1]); run('pkill','-x','TextEdit'); sys.exit()
if part=='notify':
    # The question about notifications is a banner at the top right. Does it come, what does macOS itself say about it, and is the app on the list?
    say(run('sw_vers','-productVersion')); say('build',run('defaults','read',APP+'/Contents/Info.plist','CFBundleVersion')); start(expandedWidth=860,contentHeight=150); url('notchisland://settings?page=permissions'); time.sleep(2.5)
    def rows(): return [l.split('\t') for l in ui('list').splitlines() if len(l.split('\t'))>3 and re.match('Allow|Open Settings',l.split('\t')[3])]
    def seen(): return ' | '.join(l for l in run('log','show','--last','40s','--style','compact','--info','--predicate','(process == "usernoted" OR process == "NotchIsland" OR process == "NotificationCenter" OR process == "UserNotificationCenter") AND (eventMessage CONTAINS[c] "notchisland" OR eventMessage CONTAINS[c] "authoriz")',t=90).split('\n') if re.search('authoriz|Request|suppress|allow|denied|prompt|present',l,re.I))[:3500]
    b=rows(); say(len(b),[x[3] for x in b]); w=subprocess.Popen(['./mouse','appear','8'],stdout=subprocess.PIPE,text=True); at=[i for i,x in enumerate(b)]; say(ui('press',b[-2][0]))
    for n,s in enumerate((.6,.8,1.5,3,3)): time.sleep(s); shot('notify-%d'%n)
    say('windows:',w.communicate()[0].strip().replace('\n',' | ')); say('buttons now:',[x[3] for x in rows()]); say('macOS says:',seen()); say('who runs:',run('pgrep','-lx','NotificationCenter|usernoted|UserNotificationCenter|donotdisturbd').replace('\n',' ')); say('its entry:',run('/bin/sh','-c',"defaults read com.apple.ncprefs apps 2>/dev/null | grep -B6 -A12 -i notchisland | tr '\\n' ' '")[:900])
    b=rows(); say('again:',ui('press',b[-2][0])); time.sleep(7); shot('notify-again'); run('pkill','-x','System Settings')
    # A notice that's sent all the same: does it arrive?
    say('macOS says:',seen()[-1200:])
if part=='spot':
    # When does Spotlight know a new file, and how does it want to be asked? And the same words in Search.
    say(run('sw_vers','-productVersion'),'|',run('mdutil','-sa').replace('\n',' ')); say('build',run('defaults','read',APP+'/Contents/Info.plist','CFBundleVersion')); DESK=HOME+'/Desktop/'
    names=('Opened from the island.txt','quarterly report.txt','Offer for M\u00fcller.txt','my_big-plan v2.txt','HolidayPlan.txt')
    for n in names: open(DESK+n,'w').write('Hello')
    run('mdimport',*[DESK+n for n in names]); t=time.time(); D2='kMDItemDisplayName == "%s"'; N='kMDItemFSName == "%s"'; both=lambda a: ' && '.join(a)
    asks=dict(opened=D2%'opened*'+'cdw',from_=D2%'from*'+'cdw',opened_from=both([D2%'opened*'+'cdw',D2%'from*'+'cdw']),opened_from_by_name=both([N%'opened*'+'cdw',N%'from*'+'cdw']),anywhere=both([D2%'*opened*'+'cd',D2%'*from*'+'cd']),report=D2%'report*'+'cdw',quarterly_rep=both([D2%'quarterly*'+'cdw',D2%'rep*'+'cdw']),muller=D2%'muller*'+'cdw',big=D2%'big*'+'cdw',plan=D2%'plan*'+'cdw')
    for wait in (0,10,30,60,100):
        while time.time()-t<wait: time.sleep(.5)
        say('after %d s'%wait,{k:[os.path.basename(x) for x in run('mdfind','-onlyin',HOME,q).split('\n') if x.startswith(DESK)] for k,q in asks.items()})
    start(expandedWidth=860,contentHeight=150); time.sleep(4)
    for words in ('report','opened','opened from','quarterly rep','from the island','muller','big plan','holiday','island'):
        url('notchisland://search'); time.sleep(1.2); mouse('type',words); time.sleep(2.2); shot('spot-'+words.replace(' ','-'),(W//2-430,0,860,420)); say(words,'→',[x for x in (l.split('\t')[3] for l in ui('list').splitlines() if len(l.split('\t'))>3) if x][:8]); mouse('escape'); mouse('escape'); time.sleep(.6)
if part=='opens':
    # A file from the shelf, a folder, a page and a file from Search, the licences from the settings, with the app they belong to closed: each comes
    # to the front, and NotchIsland isn't held up while that app starts.
    front=lambda: mouse('front').strip(); F=HOME+'/Desktop/Opened from the island.txt'; open(F,'w').write('Hello'); run('mdimport',F)
    say('build',run('defaults','read',APP+'/Contents/Info.plist','CFBundleVersion')); start(expandedWidth=860,contentHeight=150); time.sleep(3); mouse('service','Add to NotchIsland Shelf',F)
    def opens(name,app,act,sec=9):
        run('pkill','-x','TextEdit'); run('pkill','-x','Safari'); time.sleep(1.2); q=subprocess.Popen(['./beat',pid(),str(sec)],stdout=subprocess.PIPE,text=True); time.sleep(.5); act(); t=time.time(); came=None
        while time.time()-t<sec-2:
            if front()==app: came=time.time()-t; break
            time.sleep(.05)
        say(name,'→',app,'in front after %.1f s'%came if came is not None else 'NOT in front, but '+front(),'|',q.communicate()[0].strip()); shot('opens-'+name)
    def shelf(): say(ui('press','Opened from the island'))
    def search(words):
        def act(): url('notchisland://search'); time.sleep(1.2); mouse('type',words); time.sleep(1.8); shot('opens-found-'+words[:4]); mouse('key',36)
        return act
    url('notchisland://open?tab=shelf'); time.sleep(1.5); opens('shelf','TextEdit',shelf); url('notchisland://close'); time.sleep(1)
    # (Spotlight has to know the file first.)
    def known(): return run('mdfind','kMDItemDisplayName == "opened*"cdw && kMDItemDisplayName == "from*"cdw')
    t=time.time()
    while time.time()-t<40 and 'island' not in known(): time.sleep(1)
    say('Spotlight knows the file after %.0f s:'%(time.time()-t),known() or 'no','|',run('mdutil','-s','/').replace('\n',' '))
    for name,app,words in (('folder','Finder','downloads'),('page','Safari','apple.com'),('file','TextEdit','opened from')): run('open','-a','System Settings') if name=='folder' else None; time.sleep(3 if name=='folder' else 0); opens(name,app,search(words),14); mouse('escape'); mouse('escape')
    run('pkill','-x','System Settings'); url('notchisland://settings?page=about'); time.sleep(2.5); opens('licences','TextEdit',lambda:say(ui('press','^Licences'))); run('pkill','-x','TextEdit'); run('pkill','-x','Safari')
if part=='each':
    # Every other button on the page about permissions, one after another, with macOS's question left open for a while: the app goes on
    # answering all the while, and the button is there again afterwards.
    asks=lambda: [' / '.join(l.split('\t')[3] for l in run('./ui','list',x,t=40).splitlines() if len(l.split('\t'))>3) for x in run('pgrep','-x','UserNotificationCenter|CoreLocationAgent|universalAccessAuthWarn|NotificationCenter').split()]
    say('build',run('defaults','read',APP+'/Contents/Info.plist','CFBundleVersion')); nothing_allowed(); start(expandedWidth=860,contentHeight=150); url('notchisland://settings?page=permissions'); time.sleep(2.5)
    def buttons(): return [l.split('\t') for l in ui('list').splitlines() if len(l.split('\t'))>3 and re.match('Allow|Open Settings',l.split('\t')[3])]
    n=len(buttons()); say(n,'buttons to allow:',[b[3] for b in buttons()])
    for i in range(2,n):
        b=buttons()
        if i>=len(b): break
        # (Watched from before the click on. And for those that open System Settings: where the main thread is meanwhile.)
        w=subprocess.Popen(['./mouse','appear','4'],stdout=subprocess.PIPE,text=True); q=subprocess.Popen(['./beat',pid(),'5'],stdout=subprocess.PIPE,text=True)
        s=subprocess.Popen(['sample',pid(),'3','5','-mayDie','-file','shots/sample-each-%d.txt'%i],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL) if i in (9,12) else None; time.sleep(.9 if s else .5); r=ui('press',b[i][0]); beat=q.communicate()[0].strip()
        if s: s.wait(90)
        new=[x for x in w.communicate()[0].strip().split('\n') if x[:1]=='+' and float(x[1:].split()[0])>.1]
        say(i,r,'| new on screen:',new,'|',beat); shot('each-%d'%i); run('pkill','-x','System Settings')
        for a in range(3):
            if not answer('^(Don.t Allow|Deny|Cancel|OK)$'): break
            time.sleep(.6)
        time.sleep(.8)
    say(len(buttons()),'buttons left:',[b[3] for b in buttons()]); shot('each-end')
if part=='hid':
    # What VoiceOver can reach: with the pointer on the icon of a page that isn't showing, that page is prepared, but it isn't there yet.
    for s in ('Calendar','Reminders','BluetoothAlways'): run('tccutil','reset',s,D)
    names=lambda: [x[3] for x in (l.split('\t') for l in ui('list').splitlines()) if len(x)>3]
    start(expandedWidth=860,contentHeight=150); away(); say('closed:',names()); url('notchisland://open?tab=apps'); time.sleep(2); at=[l.split('\t') for l in ui('list').splitlines()]; before=[a[3] for a in at if len(a)>3]; say('open:',before)
    for name in ('Agenda','Files','Now Playing'):
        r=next((x for x in at if len(x)>6 and x[3]==name),None)
        if not r: say('no icon',name); continue
        x,y=[int(v) for v in r[6].split(' ')[0].split(',')]; w,h=[int(v) for v in r[6].split(' ')[1].split('x')]
        mouse('move',x+w/2,y+h/2,.2); time.sleep(1); new=[a for a in names() if a not in before]; say('pointing at',name,'→ new within reach:',new or 'nothing')
    shot('hid-island',TOP); mouse('click'); time.sleep(1.2); say('after a click on it:',names()); url('notchisland://modules'); time.sleep(1.5); say('all modules:',names()); away(); url('notchisland://close'); time.sleep(1.5); say('closed again:',names())
if part=='row':
    # More modules than fit: the row's ends are soft only where there's more to come, and the icon you're on is always whole.
    every=['home','controls','apps','shelf','convert','clipboard','agenda','timer','notes','capture','system','dashboard','world','mirror','teleprompter','actions','screenTime','bluetooth','translate','code','terminal']
    start(expandedWidth=860,contentHeight=150,enabledTabs=every)
    for t in ('home','controls','clipboard','system','teleprompter','code','terminal'): url('notchisland://open?tab='+t); time.sleep(1.8); shot('row-'+t,(W//2-440,0,880,44))
    url('notchisland://close'); time.sleep(1)
if part=='photos':
    every=['home','controls','shelf','convert','clipboard','agenda','timer','notes','capture','system','dashboard','world','mirror','teleprompter','actions','screenTime','bluetooth','translate','code','terminal']
    start(expandedWidth=860,contentHeight=150)
    for t in ('The quick brown fox jumps over the lazy dog','https://www.apple.com/mac','#FF6A3D'): subprocess.run('pbcopy',input=t,text=True); time.sleep(1.1)
    for t in every+['modules']: url('notchisland://modules' if t=='modules' else 'notchisland://open?tab='+t); time.sleep(1.3); shot('p-'+t,(W//2-460,0,920,260))
    url('notchisland://close'); time.sleep(1); shot('p-closed',(W//2-460,0,920,120))
    for g in ('home','permissions','appearance','animation','gestures','tabs','activities','media','convert','clipboard','widgets','world','actions','capture','mirror','dropSnap','code','lock','desk','paper','general','integrations','performance','about'):
        url('notchisland://settings?page='+g); time.sleep(1.2); window('s-'+g)

if part=='search':
    open(HOME+'/Desktop/quarterly report.txt','w').write('numbers'); open(HOME+'/Documents/Holiday plan.md','w').write('sun'); run('mdimport',HOME+'/Desktop',HOME+'/Documents')
    start(whatsNewSeen='12.0',expandedWidth=860,contentHeight=150,clipboardPasteDirectly=False,islandStyle='clear'); time.sleep(8)
    for t in ('https://www.apple.com/mac','The quick brown fox jumps over the lazy dog'): subprocess.run('pbcopy',input=t,text=True); time.sleep(1.1)
    BIG=(W//2-430,0,860,560)
    def clear(): mouse('escape'); time.sleep(.35)
    busy('Search opens the first time',lambda:url('notchisland://search')); mouse('escape'); mouse('escape'); time.sleep(.6); busy('Search opens again',lambda:url('notchisland://search')); mouse('escape'); mouse('escape'); time.sleep(.6)
    film('search-open',4,lambda:(url('notchisland://search'),time.sleep(1.3),mouse('escape')),BIG); strip('search-open',(0,1))
    url('notchisland://search'); time.sleep(1.3); shot('f-start',BIG)
    for n,t in (('saf','saf'),('sum','18% of 250'),('money','100 usd in eur'),('timer','tea 4 min timer'),('event','lunch with sam tomorrow 1pm'),('wifi','wifi'),('lock','lock'),('emoji','rocket'),('file','report'),('word','define ennui'),('site','apple.com'),('sys','sys'),('none','zzqx'),('fox','brown')):
        mouse('type',t); time.sleep(1.5 if n in ('money','file','fox') else .8); shot('f-'+n,BIG); clear()
    mouse('type','s'); time.sleep(.5); mouse('key',125); mouse('key',125); time.sleep(.4); shot('f-down',BIG); clear()
    for n in (2,3,4,5): mouse('key',{2:19,3:20,4:21,5:23}[n],'m'); time.sleep(.9); shot('f-scope%d'%n,BIG)
    mouse('key',18,'m'); time.sleep(.3); mouse('type','calculator'); time.sleep(.7); mouse('key',36); time.sleep(2.5); say('calculator runs:',run('pgrep','-x','Calculator')); run('pkill','-x','Calculator')
    url('notchisland://search'); time.sleep(1); mouse('type','c'); time.sleep(.6); shot('f-learned',BIG); mouse('escape'); mouse('escape'); time.sleep(.6)
    url('notchisland://open?tab=controls'); time.sleep(1.5); film('search-over',4,lambda:(url('notchisland://search'),time.sleep(1.2),mouse('escape')),BIG); strip('search-over',(0,1))
    # Pointing at the notch while Search is open means nothing; afterwards the island opens again as always. A shortcut for the island puts Search away.
    opened=lambda: any('All modules' in r or 'All Modules' in r for r in ui('list').splitlines())
    away(); url('notchisland://search'); time.sleep(1); mouse('move',W/2,8,.3); mouse('move',W/2+6,10,.1); time.sleep(1); say('island open while pointing at the notch behind Search:',opened()); shot('search-point',BIG); mouse('escape'); time.sleep(.6); mouse('move',W/2-4,9,.1); time.sleep(.8); say('and right after Search:',opened()); away(); mouse('move',W/2,8,.3); mouse('move',W/2+3,9,.1); time.sleep(1.2); say('back again on the notch:',opened())
    p=next((r[6] for r in (l.split('\t') for l in ui('list').splitlines()) if len(r)>6 and re.search('^Search',r[3]+' '+r[4])),None); say('the magnifying glass is at',p)
    if p:
        x,y=[int(v) for v in p.split(' ')[0].split(',')]; w,h=[int(v) for v in p.split(' ')[1].split('x')]; mouse('move',x+w/2,y+h/2,.2); film('search-click',3,lambda:(mouse('click'),time.sleep(1.2),mouse('type','q')),BIG); strip('search-click',(0,)); shot('search-clicked',BIG); mouse('escape'); mouse('escape'); time.sleep(.6)
    away(); url('notchisland://search'); time.sleep(1); url('notchisland://open?tab=timer'); time.sleep(1.2); say('a link opens the island over Search:',opened()); shot('search-then-open',BIG); url('notchisland://close'); time.sleep(.8)
    # Its window is larger than what you see of it: a click beside Search goes where it's aimed, and puts Search away.
    words=lambda: run('osascript','-e','tell application "TextEdit" to get text of document 1')
    run('osascript','-e','tell application "TextEdit" to activate','-e','tell application "TextEdit" to make new document','-e','tell application "TextEdit" to set bounds of window 1 to {%d,%d,%d,%d}'%(W//2-380,330,W//2+380,660),t=40); time.sleep(2.5)
    mouse('type','one '); url('notchisland://search'); time.sleep(1); mouse('move',W/2,500,.2); time.sleep(.2); mouse('click'); time.sleep(.8); mouse('type','two '); time.sleep(.6); say('a click below Search reaches TextEdit:',words()); shot('search-below',BIG)
    # Another app's window is clicked while Search is open: that app comes forward, not the one you were in.
    front=lambda: run('osascript','-e','tell application "System Events" to get name of first process whose frontmost is true')
    run('osascript','-e','tell application "Finder" to make new Finder window to desktop','-e','tell application "Finder" to set bounds of Finder window 1 to {20,500,%d,820}'%(W//2-400)); run('osascript','-e','tell application "TextEdit" to activate'); time.sleep(1.2)
    url('notchisland://search'); time.sleep(1); mouse('move',W//2-480,790,.2); mouse('click'); time.sleep(1.2); say('a click on Finder while Search is open brings:',front()); shot('search-finder'); run('osascript','-e','tell application "Finder" to close every window')
    # The pointer keeps still, and Search grows under it.
    mouse('move',W/2,281,.2); url('notchisland://search'); time.sleep(1); mouse('type','saf'); time.sleep(1.3); shot('search-under',BIG); mouse('click'); time.sleep(.8); say('the line that came up under the pointer, clicked:',run('pbpaste')[:60]); shot('search-under-after',BIG)
    # A menu of the app you're in, opened while Search is up: the menu stays open and Search goes.
    mouse('escape'); mouse('escape'); time.sleep(.6); run('osascript','-e','tell application "TextEdit" to activate'); time.sleep(.8); url('notchisland://search'); time.sleep(1); mouse('move',150,10,.2); mouse('click'); time.sleep(1.2); shot('search-menubar',(0,0,W,520)); mouse('escape'); time.sleep(.5)
    # Over a window of its own: from that one into the list, and a click there takes the line.
    url('notchisland://settings?page=home'); time.sleep(2.5); url('notchisland://search'); time.sleep(1); mouse('key',23,'m'); time.sleep(.4); mouse('type','face'); mouse('move',W/2,620,.3); time.sleep(1); mouse('move',W/2,281,.4); time.sleep(.4); shot('search-over-settings',(W//2-560,0,1120,760)); subprocess.run('pbcopy',input='nothing',text=True); mouse('click'); time.sleep(1); say('from Settings into the list, clicked:',run('pbpaste')[:60]); shot('search-over-settings-after',(W//2-560,0,1120,760)); mouse('key',13,'m'); time.sleep(.6)
    mouse('escape'); mouse('escape'); run('osascript','-e','tell application "TextEdit" to quit saving no'); time.sleep(1)
    url('notchisland://search'); time.sleep(1); mouse('type','safari'); time.sleep(.6); mouse('click'); time.sleep(3); idle('After Search'); shot('f-after')

if part=='abuse':
    start(whatsNewSeen='12.0',expandedWidth=860,contentHeight=150,visualizerReactive=False); crashes=lambda: len([f for f in os.listdir(HOME+'/Library/Logs/DiagnosticReports') if 'NotchIsland' in f]) if os.path.isdir(HOME+'/Library/Logs/DiagnosticReports') else 0
    AREA=(W//2-480,0,960,320); mem=lambda: int(run('ps','-o','rss=','-p',pid()) or 0)//1024
    def calm(name,wait=1.6):
        mouse('move',W/2+300,H*.8,.1); time.sleep(wait); shot('ab-'+name,AREA); say(name,'| processor',run('ps','-o','%cpu=','-p',pid()),'| memory',mem(),'MB | running',bool(pid()),'| crashes',crashes())
    away(); time.sleep(2); calm('0-before')
    mouse('wiggle',30); calm('1-hover'); mouse('move',W/2,6,.1); mouse('storm',14); calm('2-clicks')
    for i in range(24): url('notchisland://open?tab='+('controls','agenda','home','mirror')[i%4]); time.sleep(.09 if i%3 else .25); url('notchisland://close'); time.sleep(.07)
    calm('3-open-close')
    for i in range(12): url('notchisland://search'); time.sleep(.12); mouse('escape'); time.sleep(.05 if i%2 else .3)
    calm('4-search')
    for t in range(20): subprocess.run('pbcopy',input='text %d'%t,text=True); time.sleep(.08)
    calm('5-copies',3)
    modes=int(run('./mouse','mode').split()[0]); say('modes',run('./mouse','mode'))
    for m in (0,modes-1,modes//2,0): say('mode',run('./mouse','mode',m)); time.sleep(.8)
    run('./mouse','bigscreen'); time.sleep(2); calm('6-resolution',2.5)
    run('osascript','-e','tell application "TextEdit" to activate','-e','tell application "TextEdit" to make new document',t=40); time.sleep(2); mouse('key',3,'cm'); time.sleep(3); shot('ab-7a-full',AREA); mouse('move',W/2,5,.2); time.sleep(1.2); shot('ab-7b-full-hover',AREA); mouse('move',W/2,H*.7,.2); time.sleep(1); mouse('key',3,'cm'); time.sleep(3); run('pkill','-x','TextEdit'); calm('7-full')
    m0=mem()
    for i in range(60): url('notchisland://open?tab='+('shelf','system','clipboard','world','notes','capture')[i%6]); time.sleep(.16); url('notchisland://close'); time.sleep(.12)
    calm('8-sixty',3); say('memory grew by',mem()-m0,'MB in 60 openings')
    for g in ('home','permissions','appearance','animation','gestures','tabs','activities','media','convert','clipboard','widgets','world','actions','capture','mirror','dropSnap','code','lock','desk','paper','general','about'): url('notchisland://settings?page='+g); time.sleep(.18)
    time.sleep(1); window('ab-9-settings'); mouse('key',13,'m'); calm('9-settings')
if part=='heavy':
    # A full life: hundreds of files, clips and to-dos, a long note, a long speech. Nothing may take noticeably long.
    for i in range(300): open('/tmp/heavy-%03d.txt'%i,'w').write('file %d'%i)
    clips=[dict(id='%08X-0000-0000-0000-000000000000'%i,text=('Clip number %d with some words in it. '%i)*(1+i%40 if i%50 else 20000),kind='text',date=788000000-i*60,pinned=False) for i in range(400)]
    sup=HOME+'/Library/Application Support/NotchIsland'; quit(); os.makedirs(sup,exist_ok=True); json.dump(clips,open(sup+'/clipboard.json','w'))
    json.dump(dict(scratchpad='\n'.join('Line %d of a long note'%i for i in range(6000)),todos=[dict(id='%08X-0000-0000-0000-000000000001'%i,text='To-do number %d'%i,done=i%3==0,created=788000000-i) for i in range(400)]),open(sup+'/notes.json','w'))
    files=['/tmp/heavy-%03d.txt'%i for i in range(300)]
    speech='\n\n'.join('Paragraph %d. '%i+'This is what somebody would say in a long speech about something they know well. '*4 for i in range(1,61))
    def longest(t,sec='1.2'):
        b=subprocess.Popen(['./beat',pid(),sec],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True); time.sleep(.12); url('notchisland://open?tab='+t); r=b.communicate(timeout=60)[0]; m=re.search(r'longest (\d+) ms',r); return t+' '+(m[1] if m else '?')
    TABS=('shelf','clipboard','notes','teleprompter','terminal','apps','home','controls')
    start(whatsNewSeen='12.0',expandedWidth=860,contentHeight=150,clipboardPersist=True,clipboardLimit=400,shelfItems=files,teleprompterScripts=[speech],tellTimes=True,terminalFavorites=['seq 1 20000','uptime'],enabledTabs=['home','controls','apps','shelf','clipboard','notes','teleprompter','terminal']); time.sleep(13)
    say('memory',mem(),'MB, warming up:',', '.join(re.findall(r'warmed (.*)',open('shots/app.txt').read()))); url('notchisland://open?tab=home'); time.sleep(2)
    def watched(name,sec): return subprocess.Popen(['sample',pid(),str(sec),'2','-mayDie','-file','shots/sample-%s.txt'%name],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
    for n in (1,2):
        w=[]
        for t in TABS: q=watched('heavy-%s'%t,2) if n==1 else None; time.sleep(.35 if q else 0); w.append(longest(t,'2.2')); q and q.wait(60)
        say('heavy, longest wait, time',n,':',', '.join(w))
    for t in ('shelf','clipboard','notes','apps'): url('notchisland://open?tab='+t); time.sleep(1.2); shot('hv-'+t,(W//2-460,0,920,260))
    # the note and the speech, far down
    url('notchisland://open?tab=notes'); time.sleep(1); mouse('move',W/2-250,130,.2); busy('Scrolling a note of 6000 lines',lambda:[mouse('fingers',0,-1500,.7) for i in range(3)],4); shot('hv-notes-far',(W//2-460,0,920,260))
    url('notchisland://open?tab=teleprompter'); time.sleep(1); mouse('move',W/2-150,130,.2); shot('hv-speech',(W//2-460,0,920,320)); busy('Scrolling a long speech',lambda:[mouse('fingers',0,-1600,.7) for i in range(4)],5); time.sleep(.6); shot('hv-speech-far',(W//2-460,0,920,320)); say('memory',mem(),'MB')
    # a command that prints a lot
    url('notchisland://open?tab=terminal'); time.sleep(1.2); say(ui('press','seq 1 20000')); busy('A command that prints 20000 lines',lambda:None,4); shot('hv-terminal',(W//2-460,0,920,260)); say('memory',mem(),'MB')
    mouse('move',W/2,120,.2); mouse('fingers',0,700,.6); time.sleep(1); shot('hv-terminal-up',(W//2-460,0,920,260)); say(ui('press','uptime')); time.sleep(1.5); shot('hv-terminal-next',(W//2-460,0,920,260))
    mouse('move',W/2,120,.2); mouse('wheel',3,4); time.sleep(.5); shot('hv-terminal-wheel',(W//2-460,0,920,260)); say(ui('press','seq 1 20000')); time.sleep(4); shot('hv-terminal-end',(W//2-460,0,920,260))
    url('notchisland://open?tab=clipboard'); time.sleep(1); mouse('move',W/2,120,.2); busy('Scrolling 400 clips',lambda:[mouse('fingers',-900,0,.8) for i in range(3)],4); shot('hv-clipboard-far',(W//2-460,0,920,260))
    url('notchisland://search'); time.sleep(1); q=watched('heavy-typing',4); time.sleep(.3); busy('Typing in Search',lambda:mouse('type','clip number 39'),4); q.wait(60); shot('hv-search',(W//2-430,0,860,560)); mouse('escape'); mouse('escape'); time.sleep(.5)
    # a huge copy, and the same pasted into Search
    open('/tmp/huge.txt','w').write('A log line with some words in it, again and again.\n'*60000); busy('Copying 3 MB of text',lambda:subprocess.run('pbcopy < /tmp/huge.txt',shell=True),4)
    url('notchisland://search'); time.sleep(1); busy('Pasting it into Search',lambda:mouse('paste'),4); shot('hv-search-paste',(W//2-430,0,860,560)); mouse('escape'); mouse('escape'); time.sleep(.5)
    url('notchisland://open?tab=clipboard'); time.sleep(1.5); shot('hv-clipboard-huge',(W//2-460,0,920,260)); say('memory',mem(),'MB, processor at rest',idle('heavy'))
    # (Others come after this one.)
    quit(); [os.remove(sup+'/'+x) for x in ('clipboard.json','notes.json')]; [run('defaults','delete',D,x) for x in ('shelfItems','teleprompterScripts','terminalFavorites','enabledTabs','clipboardPersist','clipboardLimit')]

if part=='feel':
    say('keys held at the start:',mouse('flags')); mouse('key',53)
    # The moments that matter, filmed: opening by hovering, closing, the pointer behind the camera, Apps under the pointer, news.
    start(whatsNewSeen='12.0',expandedWidth=860,contentHeight=150,visualizerReactive=False,islandStyle='clear',tellTimes=True); BOX=(W//2-480,0,960,300); away(); busy('The first 14 seconds after the start',lambda:None,14); say('warming up:',', '.join(re.findall(r'warmed (.*)',open('shots/app.txt').read())))
    film('hover',5,lambda:(mouse('move',W/2+40,120,.15),mouse('move',W/2,8,.12),time.sleep(1.7),mouse('move',W/2+200,H*.8,.25)),BOX); strip('hover',(0,1,2)); spring('hover'); strip('hover',0,1.5,30,6,'0.5',0)
    run('defaults','write',D,'openMode','click'); quit(); run('open','-a',APP); time.sleep(5); away()
    film('swell',5,lambda:(mouse('move',W/2-70,60,.1),mouse('move',W/2-60,12,.15),mouse('move',W/2+60,14,.9),mouse('move',W/2-20,10,.6),mouse('move',W/2,H*.7,.2)),(W//2-240,0,480,150)); run('./frames','shots/swell.mov','shots/film-swell.png','1.4','3.2','18','6','0.7',t=60)
    run('defaults','delete',D,'openMode'); quit(); run('open','-a',APP); time.sleep(5)
    url('notchisland://open?tab=apps'); time.sleep(2.2); shot('apps-1',BOX); mouse('move',W/2-60,130,.3); time.sleep(.5); shot('apps-2',BOX); film('apps',4,lambda:(mouse('move',W/2+250,130,1.2),mouse('move',W/2-100,130,.8)),BOX); strip('apps',0)
    q=subprocess.Popen(['./menubar','make','9']); time.sleep(2)
    for w,n in (('All Apps','apps-all'),('Menu Bar','apps-menubar')): say(ui('press',w)); time.sleep(1.5); shot(n,BOX)
    say(ui('press','Icon4')); time.sleep(1.6); shot('apps-menubar-open',(0,0,W,300)); mouse('escape'); q.kill(); time.sleep(.5)
    run('defaults','write',D,'whatsNewSeen','11.3'); quit(); run('open','-a',APP); time.sleep(6.5); window('news-1'); time.sleep(1.5); window('news-2'); time.sleep(5); window('news-3')
    mouse('key',13,'m'); time.sleep(6); idle('Closed, music playing'); url('notchisland://open?tab=home'); time.sleep(4); idle('Open on the player'); url('notchisland://open?tab=controls'); time.sleep(3); idle('Open on Controls')

if part=='hovertest':
    def state(n): rows=ui('list').splitlines(); say(n,'| things:',len(rows),'| open:',any('All modules' in r or 'All Modules' in r for r in rows),'|',mouse('flags'))
    for style in ('clear','black'):
        start(whatsNewSeen='12.0',expandedWidth=860,contentHeight=150,visualizerReactive=False,islandStyle=style); away(); time.sleep(3); state(style+' before')
        for wait in (0,14):
            time.sleep(wait); b=subprocess.Popen(['./beat',pid(),'3'],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
            q=subprocess.Popen(['sample',pid(),'2','2','-mayDie','-file','shots/sample-%s-%d.txt'%(style,wait)],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
            mouse('move',W/2+40,120,.15); mouse('move',W/2,8,.12); time.sleep(1.5); shot('ht-%s-%d'%(style,wait),(W//2-480,0,960,300)); state(style+' after hovering, waited %d'%wait); say(b.communicate(timeout=60)[0].strip()); q.wait(60); away(); time.sleep(1.5)

if part=='fresh':
    # What's new in 12.0 and hadn't been tried on a Mac yet.
    BOX=(W//2-520,0,1040,420); HIDE="tell application \"System Events\" to set visible of every process whose name is not \"Finder\" and visible is true to false"
    def things(): return [r for r in (l.split('\t') for l in ui('list').splitlines()) if len(r)>6]
    def middle(label):
        r=next((r for r in things() if re.search(label,r[3]+' '+r[4])),None)
        if not r: say('nothing called',label); return None
        a,b=r[6].split(' '); x,y=[int(v) for v in a.split(',')]; w,h=[int(v) for v in b.split('x')]; return x+w/2,y+h/2
    KEEP=dict(whatsNewSeen='12.0',expandedWidth=860,contentHeight=150,visualizerReactive=False,islandStyle='clear')
    start(**KEEP,pretendBattery=True,enabledTabs=['home','controls','apps','shelf','convert','system']); away(); time.sleep(4)
    url('notchisland://open?tab=system'); time.sleep(2); shot('sys-1',BOX); say(ui('press','^Battery')); time.sleep(1.4); shot('battery',BOX); p=middle('^Battery')
    if p: mouse('move',W/2+40,110,.3); time.sleep(.5); shot('battery-hover',BOX)
    say(ui('press','^Gauges|^Overview|^System')); time.sleep(.8); shot('sys-2',BOX); url('notchisland://close'); away()
    # A file in hand: rest on an icon and its page opens; let go on an app and it opens there.
    run('osascript','-e',HIDE); run('cp','ci/z/report.pdf','ci/z/photo.jpg',HOME+'/Desktop/'); time.sleep(2)
    run('osascript','-e','tell application "Finder" to set desktop position of item "report.pdf" of desktop to {700, 700}'); time.sleep(1.2)
    r=run('osascript','-e','tell application "Finder" to get desktop position of item "report.pdf" of desktop'); say('report.pdf is at',r); x,y=[int(v) for v in re.findall(r'-?\d+',r)][:2] if 'rror' not in r else (700,700)
    url('notchisland://open?tab=home'); time.sleep(1.5); icon=middle('^Apps$') or middle('^Apps'); say('the Apps icon is at',icon); url('notchisland://close'); time.sleep(1)
    def carry(): mouse('move',x,y,.2); mouse('down'); mouse('dragto',x+20,y-30,.2); mouse('dragto',W/2,60,.6); mouse('dragto',W/2,30,.15); time.sleep(1)
    film('ring',9,lambda:(carry(),mouse('dragto',W/2-90,90,.4),mouse('dragto',W/2+90,90,.6),mouse('dragto',W/2,H*.8,.3),mouse('up')),BOX); strip('ring',nth=[1,2,3],seconds=.8,count=24,cols=6); time.sleep(1); url('notchisland://close'); away()
    run('osascript','-e','tell application "Finder" to set desktop position of item "report.pdf" of desktop to {700, 700}'); time.sleep(1.5); carry(); shot('dragin-1',BOX)
    p=icon
    if p:
        mouse('dragto',p[0],p[1],.4); time.sleep(.25); shot('dragin-2',BOX); time.sleep(.9); shot('dragin-3',BOX); q=middle('^Preview'); say('Preview is at',q)
        if not q: q=middle('^Safari'); say('Safari is at',q)
        if q: mouse('dragto',q[0],q[1],.4); time.sleep(.5); shot('dragin-4',BOX); mouse('up'); time.sleep(3); shot('dragin-5'); say('opened by:',run('osascript','-e','tell application "System Events" to get name of every process whose visible is true'))
        else: mouse('dragto',W/2,H*.8,.3); mouse('up')
    else: mouse('dragto',W/2,H*.8,.3); mouse('up')
    run('pkill','-x','Preview'); run('pkill','-x','Safari'); away()
    # Apps with the real mouse: a click opens one and the island goes, dragging one changes the order, a right click has a menu.
    run('osascript','-e',HIDE); url('notchisland://open?tab=apps'); time.sleep(1.8); p=middle('^Reminders'); say('Reminders is at',p)
    if p:
        mouse('move',p[0],p[1],.3); time.sleep(.5); shot('apps-point',BOX); mouse('click'); time.sleep(.35); shot('apps-hop',BOX); time.sleep(3.5); say('Reminders runs:',run('pgrep','-x','Reminders'),'| island open:',bool(middle('^Reminders'))); run('pkill','-x','Reminders'); time.sleep(1)
    url('notchisland://open?tab=apps'); time.sleep(1.8); p,q=middle('^Notes'),middle('^Safari'); say('Notes',p,'Safari',q)
    if p and q:
        mouse('move',p[0],p[1],.3); mouse('down'); mouse('dragto',(p[0]+q[0])/2,(p[1]+q[1])/2,.3); time.sleep(.2); shot('apps-carry',BOX); mouse('dragto',q[0],q[1],.4); time.sleep(.4); shot('apps-carry-2',BOX); mouse('up'); time.sleep(1.2); shot('apps-moved',BOX)
        say('order now:',re.findall(r'([^/]+)\.app',run('defaults','read',D,'pinnedApps'))[:8])
        q=middle('^Safari')
        if q: mouse('move',q[0],q[1],.3); mouse('right'); time.sleep(.7); shot('apps-menu',BOX); mouse('escape'); time.sleep(.4)
    run('defaults','delete',D,'pinnedApps'); url('notchisland://close'); away()
    # The keys for Search
    for k,(code,mods) in (('optionSpace',(49,'o')),('shiftCommandSpace',(49,'ms')),('controlOptionK',(40,'co')),('none',(40,'co'))):
        run('defaults','write',D,'searchKey',k); quit(); run('open','-a',APP); time.sleep(4.5); mouse('key',code,mods); time.sleep(.9); say('Search by',k,'open:',any('Search' in r[3] or 'Search' in r[4] for r in things()),'| windows:',run('./ui','windows',pid()).count('\n')+1); shot('key-'+k,(W//2-430,0,860,300)); mouse('escape'); mouse('escape')
    run('defaults','delete',D,'searchKey'); quit(); run('open','-a',APP); time.sleep(5)
    # Questions macOS asks. They're answered with Cancel.
    for n,t in (('trash','empty trash'),('restart','restart'),('logout','log out')):
        url('notchisland://search'); time.sleep(1); mouse('type',t); time.sleep(.8); shot('ask-'+n+'-0',(W//2-430,0,860,400)); mouse('key',36); time.sleep(4); shot('ask-'+n); mouse('escape'); time.sleep(2)
    say('still running:',bool(pid()),'| in the Trash:',run('osascript','-e','tell application "Finder" to get count of items of trash'))

if part=='profile':
    # Where the time goes when the island opens, when its page is turned and when Search opens.
    start(whatsNewSeen='12.0',expandedWidth=860,contentHeight=150,tellTimes=True); time.sleep(13); say('warming up:',', '.join(re.findall(r'warmed (.*)',open('shots/app.txt').read())))
    def hovers(n=4):
        for i in range(n): mouse('move',W/2,5,.15); time.sleep(.75); mouse('move',W/2+30,H*.7,.15); time.sleep(.75)
    def searches(n=4):
        for i in range(n): url('notchisland://search'); time.sleep(.75); mouse('escape'); time.sleep(.6)
    def turns(n=2):
        for i in range(n):
            for t in ('controls','apps','clipboard','agenda','system','home'): url('notchisland://open?tab='+t); time.sleep(.55)
    run('sample',pid(),'1','10','-mayDie','-file','/tmp/first.txt',t=60)
    def sampled(name,act,sec):
        q=subprocess.Popen(['sample',pid(),str(sec),'1','-mayDie','-file','shots/sample-%s.txt'%name],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL); time.sleep(.6); act(); q.wait(90)
    for n,act,sec in (('hover',hovers,7),('search',searches,7),('turns',turns,8)):
        if n=='turns': url('notchisland://open?tab=home'); time.sleep(1)
        busy(n,act,sec); sampled(n,act,sec)
    url('notchisland://close'); away()
    film('open-hover',4,lambda:hovers(2)); spring('open-hover'); film('open-search',5,lambda:searches(2)); strip('open-search',nth=[0,2] ,seconds=.5,count=20)

if part=='keys':
    # Whose keyboard is it? Search has to hand it back the moment it goes.
    BOX=(W//2-430,0,860,560); TOP2=(W//2-520,0,1040,320)
    def words(): return run('osascript','-e','tell application "TextEdit" to get text of document 1')
    start(whatsNewSeen='12.0',clipboardPasteDirectly=True,expandedWidth=860,contentHeight=150,islandStyle='clear'); away()
    run('osascript','-e','tell application "TextEdit" to activate','-e','tell application "TextEdit" to make new document',t=40); time.sleep(3); mouse('type','one '); time.sleep(.6); say('typed into TextEdit:',words())
    front=lambda: run('osascript','-e','tell application "System Events" to get name of first process whose frontmost is true')
    mouse('key',40,'co'); time.sleep(1); mouse('type','zzz'); time.sleep(.5); mouse('escape'); mouse('escape'); mouse('type','two '); time.sleep(.9); say('opened by its keys, typed right after Esc:',words())
    url('notchisland://search'); time.sleep(1.2); say('in front while Search is open by a link:',front()); mouse('type','zzz'); time.sleep(.5); mouse('escape'); mouse('escape'); time.sleep(.25); mouse('type','three '); time.sleep(.9); say('opened by a link, typed after Esc:',words(),'| in front:',front())
    url('notchisland://show?text=Hello'); time.sleep(.8); mouse('type','four '); time.sleep(.7); say('after a link that only shows something:',words(),'| in front:',front())
    for t in ('pasted from Search ','something newer '): subprocess.run('pbcopy',input=t,text=True); time.sleep(.9)
    mouse('key',40,'co'); time.sleep(1); mouse('key',21,'m'); time.sleep(.6); shot('keys-clips',BOX); mouse('type','pasted'); time.sleep(.7); shot('keys-clip',BOX); mouse('key',36); time.sleep(1.3); say('chosen in Search, pasted by it:',words()); mouse('type','five '); time.sleep(.7); say('and typing goes on:',words())
    url('notchisland://search?in=emoji'); time.sleep(1.2); mouse('type','rocket'); time.sleep(.7); mouse('key',36); time.sleep(1.5); say('an emoji, by a link:',words())
    url('notchisland://settings'); time.sleep(2.5); say('in front with Settings open:',front()); mouse('key',13,'m'); time.sleep(1); mouse('type','six '); time.sleep(.7); say('after closing Settings:',words(),'| in front:',front())
    # closed and opened again before it has gone
    url('notchisland://search'); time.sleep(1); mouse('escape'); url('notchisland://search'); time.sleep(.9); mouse('type','calculator'); time.sleep(.7); shot('keys-again',BOX); mouse('move',W/2-100,110,.2); mouse('click'); time.sleep(3); say('clicked after opening again, Calculator runs:',bool(run('pgrep','-x','Calculator'))); run('pkill','-x','Calculator')
    run('osascript','-e','tell application "TextEdit" to quit saving no'); run('defaults','delete',D,'clipboardPasteDirectly')
    # a click on what to search, and typing goes on in the same line
    mouse('key',40,'co'); time.sleep(1); mouse('type','re'); time.sleep(.3); mouse('move',W/2-220,17,.2); mouse('click'); time.sleep(.4); mouse('type','port'); time.sleep(1.4); shot('keys-scope',BOX); mouse('escape'); mouse('escape'); time.sleep(.6)
    # translation of what you type
    url('notchisland://search'); time.sleep(1); mouse('type','good morning in french'); time.sleep(.9); shot('tr-search',BOX); mouse('key',36); time.sleep(3); shot('tr-page',TOP2); time.sleep(4); shot('tr-page-later'); mouse('escape')
    url('notchisland://open?tab=translate'); time.sleep(1.5); shot('tr-tab',TOP2); say(ui('press','Type Something|Type something|Translate Something')); time.sleep(1); shot('tr-type',BOX); mouse('type','where is the station'); time.sleep(.6); shot('tr-typed',BOX); mouse('key',36); time.sleep(3); shot('tr-typed-page',TOP2); url('notchisland://close'); mouse('escape'); away()
    # settings: what they take, and what's left of it once they're closed
    def take(n): open('shots/mem-%s.txt'%n,'w').write('\n====\n'.join([run('footprint',pid(),t=40),run('vmmap','--summary',pid(),t=60),'\n'.join(run('heap',pid(),t=60).splitlines()[:140])]))
    take('before'); a=mem(); url('notchisland://settings?page=appearance'); time.sleep(4); b=mem()
    for p in ('modules','music','actions','convert','lock'): url('notchisland://settings?page='+p); time.sleep(1.2)
    c=mem(); window('set-before'); mouse('key',13,'m'); time.sleep(5); d=mem(); url('notchisland://settings'); time.sleep(2.5); window('set-again'); mouse('key',13,'m'); time.sleep(1); say('memory: %d MB, settings open %d, after six pages %d, closed again %d'%(a,b,c,d)); time.sleep(30); say('half a minute later',mem()); take('after'); say('footprint',[re.search(r'Footprint: *([\d.]+ \w+)',open('shots/mem-%s.txt'%n).read()) and re.search(r'Footprint: *([\d.]+ \w+)',open('shots/mem-%s.txt'%n).read())[1] for n in ('before','after')])

if part=='waits':
    # A menu or a question may stay open for as long as you like: the island goes on behind it, and nobody takes it for frozen.
    BOX=(W//2-520,0,1040,460); Z=[os.path.abspath('ci/z/'+f) for f in sorted(os.listdir('ci/z'))]; start(shelfItems=Z[:3],hudVolume=True); away(); a=pid(); time.sleep(8)
    def middle(label):
        r=next((r for r in (l.split('\t') for l in ui('list').splitlines()) if len(r)>6 and re.search(label,r[3]+' '+r[4])),None)
        if not r: say('nothing called',label); return None
        p,b=r[6].split(' '); x,y=[int(v) for v in p.split(',')]; w,h=[int(v) for v in b.split('x')]; return x+w/2,y+h/2
    url('notchisland://timer?minutes=20'); time.sleep(1.5); url('notchisland://open?tab=timer'); time.sleep(1.4); shot('wait-timer',BOX)
    url('notchisland://open?tab=capture'); time.sleep(1.4); p=middle('Screenshot options')
    if p:
        mouse('move',p[0],p[1],.3); mouse('click'); time.sleep(1); shot('wait-menu-1',BOX); time.sleep(23); shot('wait-menu-3',BOX); say('a menu open for 24 seconds, still the same process:',a==pid()); mouse('escape'); time.sleep(.6); shot('wait-menu-4',BOX)
    run('osascript','-e','tell application "TextEdit" to activate','-e','tell application "TextEdit" to make new document',t=40); time.sleep(3)
    url('notchisland://open?tab=convert'); time.sleep(1.5); say(ui('press','^Choose')); time.sleep(2); shot('wait-dialog'); time.sleep(23); say('a dialog open for 25 seconds, still the same process:',a==pid()); mouse('escape'); time.sleep(1.2); mouse('type','back again '); time.sleep(.8)
    say('after the dialog TextEdit has:',run('osascript','-e','tell application "TextEdit" to get text of document 1')); url('notchisland://close'); time.sleep(1); shot('wait-end')
    # Something chosen in it: the island comes back with the ring for it, or with it on the shelf.
    for tab,press in (('convert','^Choose'),('shelf','Choose')):
        url('notchisland://open?tab='+tab); time.sleep(1.5); say(ui('press',press)); time.sleep(2); mouse('key',5,'ms'); time.sleep(1.2); mouse('type',Z[4]); time.sleep(.8); mouse('key',36); time.sleep(1.2); shot('wait-choose-'+tab); mouse('key',36); time.sleep(1.6); shot('wait-chosen-'+tab,BOX); mouse('escape'); mouse('escape'); time.sleep(.6)
    run('osascript','-e','tell application "TextEdit" to quit saving no')

if part=='area':
    # Choosing a part of the screen: your app stays the active one, Esc ends it, and the keys are where they were.
    def words(): return run('osascript','-e','tell application "TextEdit" to get text of document 1')
    front=lambda: run('osascript','-e','tell application "System Events" to get name of first process whose frontmost is true')
    start(pretendVisible=True); away(); run('osascript','-e','tell application "TextEdit" to activate','-e','tell application "TextEdit" to make new document',t=40); time.sleep(3)
    mouse('type','one '); mouse('key',1,'cos'); time.sleep(.8); say('in front while choosing:',front()); run('screencapture','-x','-C',S('area-1'))
    mouse('escape'); time.sleep(.6); mouse('type','two '); time.sleep(.6); say('typed after Esc:',words())
    mouse('key',1,'cos'); time.sleep(.6); mouse('move',int(W*.3),int(H*.3),.2); mouse('down'); mouse('dragto',int(W*.5),int(H*.5),.5); shot('area-2'); mouse('keydown',49); mouse('dragto',int(W*.6),int(H*.6),.4); mouse('keyup',49); mouse('dragto',int(W*.7),int(H*.65),.3); shot('area-3'); mouse('up'); time.sleep(1.8); shot('area-4')
    mouse('type','three '); time.sleep(.6); say('typed after pinning:',words(),'| in front:',front())
    mouse('key',1,'cos'); time.sleep(.6); beats=subprocess.Popen(['./beat',pid(),'6'],stdout=subprocess.PIPE,text=True) if os.path.exists('beat') else None
    mouse('move',int(W*.2),int(H*.2),.1); mouse('down')
    for x,y in ((.8,.8),(.3,.7),(.7,.3),(.5,.9)): mouse('dragto',int(W*x),int(H*y),.5)
    mouse('dragto',int(W*.2)+2,int(H*.2)+2,.4); mouse('up'); time.sleep(.6); say('a drag that comes to nothing leaves nothing behind:',words()); shot('area-5')
    if beats: say('while dragging:',beats.communicate(timeout=20)[0].strip()[-300:])
    run('osascript','-e','tell application "TextEdit" to quit saving no')

if part=='gate':
    # Downloaded as Safari marks it, copied by Finder: does macOS stop it the same way as before, with "Open Anyway" in the settings?
    import uuid
    quit(); say('Gatekeeper:',run('spctl','--status')); say(run('sudo','spctl','--global-enable')); say('now:',run('spctl','--status'))
    run('osascript','-e','tell application "Finder" to close every window')
    for name,dmg in (('new','ci/Trial.dmg'),('old','ci/old.dmg')):
        for v in ('/Volumes/NotchIsland','/Volumes/NotchIsland 1'): run('hdiutil','detach','-force',v)
        run('rm','-rf',APP,'/tmp/g-'+name); run('mkdir','-p','/tmp/g-'+name); file='/tmp/g-%s/NotchIsland.dmg'%name; run('cp',dmg,file)
        run('xattr','-w','com.apple.quarantine','0083;%x;Safari;%s'%(int(time.time()),str(uuid.uuid4()).upper()),file)
        run('open',file); time.sleep(9); shot('gate-%s-dmg'%name)
        say(name,'copied by Finder:',run('osascript','-e','with timeout of 60 seconds','-e','tell application "Finder" to duplicate item "NotchIsland.app" of disk "NotchIsland" to (path to applications folder) with replacing','-e','end timeout',t=70)[:200])
        say(name,'marked:',run('xattr','-p','com.apple.quarantine',APP)); say(name,'signature:',run('codesign','--verify','--deep','--strict','-vv',APP)); say(name,'spctl:',run('spctl','-a','-vvv','-t','exec',APP)); say(name,'policy:',run('syspolicy_check','distribution',APP)[:900])
        run('open',APP); time.sleep(8); shot('gate-%s-open'%name); say(name,'runs:',pid() or 'no')
        # "Move to Trash" is the button Return presses, so "Done" it is.
        for _ in range(2): say(name,'pressed',run('./ui','press',run('pgrep','-x','CoreServicesUIAgent').split('\n')[0],'^Done$')[-120:]); time.sleep(1.5)
        shot('gate-%s-after'%name); run('open','x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Security'); time.sleep(7); shot('gate-%s-settings'%name)
        there=[l for l in run('./ui','list',run('pgrep','-x','System Settings').split('\n')[0],t=60).splitlines() if 'Anyway' in l]; say(name,'Open Anyway:',there[0][:200] if there else 'not there')
        run('pkill','-x','System Settings'); time.sleep(1); quit()

if part=='memo':
    # What each page of the settings takes, and what's left of it half a minute after it's closed.
    def surfaces(): return [l for l in run('vmmap',pid(),t=60).splitlines() if l.startswith('IOSurface')]
    def foot(): m=re.search(r'Footprint: *([\d.]+ \w+)',run('footprint',pid(),t=40)); return m and m[1]
    start(); away(); time.sleep(8); say('at rest',mem(),'MB',foot(),len(surfaces()),'surfaces')
    for page in ('home','appearance','lock','desk','widgets','paper','convert'):
        url('notchisland://settings?page='+page); time.sleep(4); a=(mem(),foot(),len(surfaces())); mouse('key',13,'m'); time.sleep(25); L=surfaces(); say('page',page,'open',a,'| closed',mem(),foot(),len(L)); open('shots/surfaces-%s.txt'%page,'w').write('\n'.join(L))
    open('shots/heap-memo.txt','w').write('\n'.join(run('heap',pid(),t=60).splitlines()[:200]))

if part=='panes':
    # Does every link to System Settings open the page it names?
    title='tell application "System Events" to tell process "System Settings" to get name of window 1'
    run('open','x-apple.systempreferences:com.apple.Appearance-Settings.extension'); time.sleep(6)
    for l in open('ci/panes.txt').read().splitlines():
        name,link=l.split('\t'); run('open','x-apple.systempreferences:'+link); before,t=globals().get('t',''),''
        for _ in range(8):
            time.sleep(.45); n=run('osascript','-e',title,t=8)
            if n==t and n!=before: break
            t=n
        say('pane',name,'→',t[:80])
    run('pkill','-x','System Settings')

if os.path.exists(HOME+'/Library/Logs/NotchIsland/frozen.txt'): say('THE GUARD WROTE SOMETHING DOWN'); run('cp',HOME+'/Library/Logs/NotchIsland/frozen.txt','shots/frozen-%s.txt'%part); run('rm',HOME+'/Library/Logs/NotchIsland/frozen.txt')

# Everything a full Mac has and a test Mac hasn't: a battery, Spotify, a busy day. (Without it, rows look roomier than they are.)
def full(w,h,**d):
    quit()
    for k,v in (('expandedWidth',w),('contentHeight',h),('mirrorSize',max(h,130)),('tpHeight',h)): run('defaults','write',D,k,'-float',v)
    sp='/Applications/Spotify.app/Contents'
    if not os.path.isdir(sp):
        os.makedirs(sp+'/MacOS'); open(sp+'/MacOS/Spotify','w').write('#!/bin/sh\nsleep 99999\n'); os.chmod(sp+'/MacOS/Spotify',0o755)
        open(sp+'/Info.plist','w').write('<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>com.spotify.client</string><key>CFBundleName</key><string>Spotify</string><key>CFBundleExecutable</key><string>Spotify</string><key>CFBundlePackageType</key><string>APPL</string></dict></plist>')
        run('/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister','-f','/Applications/Spotify.app')
    start(**{**dict(pretendBattery=True,batteryPercent=False,enabledTabs=['home','clipboard','shelf','convert','timer','capture','system','mirror','notes','agenda'],shelfItems=[os.path.abspath('ci/z/'+f) for f in sorted(os.listdir('ci/z'))]),**d})
EVERY='home controls apps shelf convert clipboard agenda timer notes capture system dashboard world mirror teleprompter actions screenTime bluetooth translate code terminal'.split()
if part in ('readsmall','readusual','readodd'):
    # Every page, full of things, at every size. Made for the build that draws a box around each text that's cut short (red) or wrapped (orange).
    BOX=(W//2-680,0,1360,500)
    for n,(w,h) in enumerate(dict(readsmall=((600,112),(460,100),(700,100)),readusual=((820,140),(960,180),(1160,230)),readodd=((1300,100),(460,400),(1300,400)))[part]):
        full(w,h,batteryPercent=n>0); away()
        for t in ('The quick brown fox jumps over the lazy dog','https://www.apple.com/mac','#FF6A3D'): subprocess.run('pbcopy',input=t,text=True); time.sleep(1.1)
        for tab in EVERY+['modules']: url('notchisland://modules' if tab=='modules' else 'notchisland://open?tab='+tab); time.sleep(1); shot('r%dx%d-%s'%(w,h,tab),BOX)
        url('notchisland://close'); time.sleep(.6); say('pages at',w,h)
if part=='row':
    # The row of tabs beside the notch, with more of them than fit: what fingers do to it, and every width of the header.
    BOX=(W//2-340,0,680,230); y=17
    full(600,112); url('notchisland://open?tab=home'); time.sleep(1.2); mouse('move',W/2-300+48,y,.2); time.sleep(.6); shot('row-0',BOX)
    # (Up would fold the island away. Down does nothing, or shouldn't: it used to push the row aside.)
    for i,(dx,dy) in enumerate(((-9,-70),(-14,-50),(12,-60),(-30,-4))): mouse('fingers',dx,dy,.35); time.sleep(.9); shot('row-%d-after-%d-%d'%(i+1,dx,dy),BOX)
    # A page further along: the row glides on, and back.
    for t in ('mirror','agenda','clipboard','home'): url('notchisland://open?tab='+t); time.sleep(1.2); shot('row-at-'+t,BOX)
    url('notchisland://open?tab=home'); time.sleep(1)
    film('row-swipe',5,lambda:(mouse('fingers',-330,0,1.1),time.sleep(.8),mouse('fingers',330,0,1.1)),(W//2-340,0,680,40)); run('./frames','shots/row-swipe.mov','shots/film-row-glide.png','1.3','2.6','39','3','1',t=80); run('./frames','shots/row-swipe.mov','shots/film-row-back.png','3.1','4.5','39','3','1',t=80); open('shots/row-swipe.txt','w').write(run('./frames','shots/row-swipe.mov','changes',t=80)); shot('row-swiped',BOX)
    for w in (460,520,560,600,640,680,720,760,820,900):
        for p in (False,True):
            full(w,112,batteryPercent=p); url('notchisland://open?tab=home'); time.sleep(1.2); shot('head-%d-%s'%(w,'percent' if p else 'plain'),(W//2-470,0,940,180))
if part=='barline':
    # The lower edge of the menu bar over a light wallpaper, without NotchIsland and with it: who draws a line there?
    say(run('sw_vers','-productVersion')); mouse('wallpaper','light'); time.sleep(2); run('osascript','-e','tell application "Finder" to activate')
    def edge(n):
        away(); time.sleep(.8); shot('edge-'+n,(0,0,W,90)); k=int((run('sips','-g','pixelWidth',S('edge-'+n)).split() or ['0'])[-1])/W
        for x in (int(W*k*.30),int(W*k*.70)): say('%-22s x %5d rows %s'%(n,x,run('./mouse','rows',S('edge-'+n),x,x+60,int(16*k),int(44*k))))
    def macos(n,*sets):
        for s in sets: run('defaults','write',*s)
        for p in ('cfprefsd','universalaccessd','ControlCenter','SystemUIServer','Dock','MenuBarAgent','WindowManager'): run('killall',p)
        time.sleep(4); run('osascript','-e','tell application "Finder" to activate'); time.sleep(1); edge(n)
    quit(); edge('plain'); BG='SLSMenuBarUseBlurredAppearance'; UA='com.apple.universalaccess'
    macos('background',('-g',BG,'-bool','YES'))
    macos('background-contrast',(UA,'increaseContrast','-bool','YES')); macos('background-solid',(UA,'increaseContrast','-bool','NO'),(UA,'reduceTransparency','-bool','YES'))
    macos('background-again',(UA,'reduceTransparency','-bool','NO'))
    start(expandedWidth=600,contentHeight=112); edge('app-closed'); say(run('./ui','windows',pid()))
    url('notchisland://open?tab=home'); time.sleep(2); shot('edge-app-open',(0,0,W,300)); edge('app-open-left'); say(run('./ui','windows',pid()))
    url('notchisland://close'); time.sleep(1); quit(); edge('app-gone')
    start(hideNotch=True); edge('app-hides-notch'); start(hideNotch=False); edge('app-shows-notch'); quit()
    macos('plain-again',('-g',BG,'-bool','NO'))
if part=='barauto':
    # A dark line along the lower edge of the menu bar: does macOS draw it by itself when the bar hides automatically, or with its contrast settings? Without NotchIsland first, then with it.
    say(run('sw_vers','-productVersion')); mouse('wallpaper','light'); time.sleep(2); quit(); AX='/System/Library/PrivateFrameworks/UniversalAccess.framework/UniversalAccess'
    names=run('sh','-c',"dyld_info -exports "+AX+" | grep -iE 'contrast|transparen' | awk '{print $NF}' | tr '\\n' ' '"); say('macOS has:',names[:900]); say('now:',mouse('ua','-').replace('\n',' | '))
    say('its own list:',run('sh','-c',"defaults read com.apple.universalaccess 2>&1 | grep -iE 'contrast|transparen|exist' | tr '\\n' ' '"))
    def setter(word): return next((n.lstrip('_') for n in names.split() if re.search(word,n,re.I) and re.search('set',n,re.I) and not re.search('get|notif|observer|default',n,re.I)),'-')
    def events(s): return run('osascript','-e','tell application "System Events" to tell dock preferences to '+s)
    def finder(s): return run('osascript','-e','tell application "Finder" to '+s)
    def edge(n,auto,island=False):
        if island: mouse('move',W//2-240,60,.1); mouse('move',W//2-240,0,.2); time.sleep(.3); mouse('move',W//2-236,16,.15)
        elif auto: mouse('move',W*.2,H*.4,.1); mouse('move',W*.2,2,.2); time.sleep(.2); mouse('move',W*.2+3,0,.1)
        else: away()
        time.sleep(1.2); shot('bar-'+n,(0,0,W,120)); k=int((run('sips','-g','pixelWidth',S('bar-'+n)).split() or ['0'])[-1])/W
        for x in (int(W*k*.16),int(W*k*.80)):
            r=[int(v) for v in run('./mouse','rows',S('bar-'+n),x,x+60,int(14*k),int(46*k)).split() if v.isdigit()]; dip=max(((min(r[i-2],r[i+2])-r[i],i) for i in range(2,len(r)-2)),default=(0,0))
            say('%-26s x %5d %-22s rows %s'%(n,x,'LINE %d darker at %d'%(dip[0],int(14*k)+dip[1]) if dip[0]>5 else 'no line',' '.join(map(str,r))))
    def all(tag,island=False):
        for auto in (False,True):
            events('set autohide menu bar to '+('true' if auto else 'false')); time.sleep(1.4)
            for under in ((False,True) if auto else (False,)):
                if under: finder('make new Finder window'); finder('set bounds of front window to {40, 0, %d, 420}'%(W-60)); finder('activate'); time.sleep(1)
                edge('%s%s%s'%(tag,'-hides' if auto else '','-window' if under else ''),auto,island)
                if under: finder('close every window')
    def dark(on): r=run('osascript','-e','tell application "System Events" to tell appearance preferences to set dark mode to '+('true' if on else 'false')); time.sleep(2.5); say('dark' if on else 'light',r)
    finder('close every window'); finder('activate'); C,T=setter('contrast'),setter('transparen'); say('switches:',C,T); all('light'); dark(True); all('dark')
    say(mouse('ua',T,0).replace('\n',' | ')); time.sleep(2); all('dark-clear'); dark(False); all('light-clear')
    say(mouse('ua',C,1).replace('\n',' | ')); time.sleep(2); all('light-contrast'); dark(True); all('dark-contrast'); say(mouse('ua',C,0).replace('\n',' | ')); time.sleep(1.5)
    start(expandedWidth=600,contentHeight=112); finder('activate'); all('dark-app'); url('notchisland://open?tab=home'); time.sleep(1.5); all('dark-app-open',True); url('notchisland://close'); time.sleep(1); dark(False); all('light-app')
    quit(); events('set autohide menu bar to false')
if part=='glide':
    # A title that's too long glides past, one that fits stays. A film of one whole trip (only the two lines beside the cover), and what it costs.
    say('build',run('defaults','read',APP+'/Contents/Info.plist','CFBundleVersion')); LINES=(W//2-164,44,424,38)
    def song(f):
        if not music_pid(): run('open','-g','-a','Music',t=40); time.sleep(5)
        run('open','-g','-a','Music','ci/'+f,t=40); time.sleep(3)
        if not playing().get('playing'): say('   from its menu:',run('./ui','menu',music_pid(),'^Play$')); time.sleep(2)
        say('plays:',playing().get('title'))
    quit(); full(600,112); away(); song('song.m4a'); song('long.m4a')
    film('glide',24,lambda:url('notchisland://open?tab=home'),LINES); run('./frames','shots/glide.mov','shots/film-glide.png','1','23','45','3','1',t=80)
    rows=[l.split() for l in run('./frames','shots/glide.mov','changes',t=80).splitlines()]; rows=[(float(r[0]),float(r[1])) for r in rows if len(r)==2 and r[0].replace('.','',1).isdigit()]
    steps=[b[0]-a[0] for a,b in zip(rows,rows[1:]) if 4.5<a[0]<12]; steps.sort()
    if steps: say('while it glides: %d frames in 7.5 s, longest gaps %s ms'%(len(steps),[round(x*1000) for x in steps[-5:]]))
    url('notchisland://close'); time.sleep(1); url('notchisland://open?tab=home'); time.sleep(3); idle('a long title, gliding',8); shot('glide-long',(W//2-340,0,680,170)); url('notchisland://close'); time.sleep(.8)
    song('song.m4a'); url('notchisland://open?tab=home'); time.sleep(3); idle('a short title, still',8); shot('glide-short',(W//2-340,0,680,170)); url('notchisland://close')
    # And on a big island, where everything is drawn bigger: as sharp as the line below it?
    full(1160,230); away(); song('long.m4a'); url('notchisland://open?tab=home'); time.sleep(1.8); shot('glide-big-still',(W//2-600,0,1200,300)); time.sleep(4); shot('glide-big-moving',(W//2-600,0,1200,300)); url('notchisland://close')
if part=='rowfilm':
    # Two fingers along the row of tabs, to its end and back; then a slow one, one tab at a time. (More tabs than fit at 600.) Films that start where something moves.
    say('build',run('defaults','read',APP+'/Contents/Info.plist','CFBundleVersion'))
    for (w,h) in ((600,112),(820,140)):
        quit(); full(w,h); url('notchisland://open?tab=home'); time.sleep(1.2); mouse('move',W/2-w/2+60,17,.2); time.sleep(.6); n='rf-%d'%w; HEAD=(W//2-w//2-20,0,w+40,40)
        film(n,8,lambda:(mouse('fingers',330,0,1.1),time.sleep(.9),mouse('fingers',-330,0,1.1)),HEAD)
        for k in (0,1): strip(n,k,1.6,39,3,'1')
        mouse('move',W/2-w/2+60,17,.2); film(n+'-slow',6,lambda:(mouse('fingers',45,0,.5),time.sleep(.7),mouse('fingers',45,0,.5)),(W//2-w//2-20,0,w+40,h+60)); strip(n+'-slow',0,.9,12,3,'0.6'); strip(n+'-slow',1,.9,12,3,'0.6')
        url('notchisland://close'); time.sleep(.6)
if part=='experiment':
    print(run('swiftc','-O','ci/scroller.swift','-o','scroller',t=100)[-600:]); say('experiment\n'+run('./scroller',t=90))
if part=='scrolls':
    # Where the to-do list's scroll view is and where its content is, after opening and after coming back. And an experiment with each effect alone.
    sup=HOME+'/Library/Application Support/NotchIsland'; os.makedirs(sup,exist_ok=True)
    for (w,h) in ((600,112),(820,140)):
        quit(); json.dump(dict(scratchpad='\n'.join('Line %d of the scratchpad'%i for i in range(1,16)),todos=[dict(id='%08X-0000-0000-0000-000000000001'%i,text='Thing %d'%(i+1),done=False,created=788000000-i) for i in range(12)]),open(sup+'/notes.json','w')); full(w,h); away()
        for n in range(3):
            url('notchisland://open?tab=notes'); time.sleep(1.2); say('%dx%d opened\n'%(w,h)+run('./ui','scrolls',pid()))
            url('notchisland://open?tab=system'); time.sleep(.8); url('notchisland://open?tab=notes'); time.sleep(1); say('%dx%d came back\n'%(w,h)+run('./ui','scrolls',pid())); url('notchisland://close'); time.sleep(1.2)
    os.remove(sup+'/notes.json')
if part=='turns':
    # The wheel, two fingers and a smooth mouse over a list: it goes as far as it's asked to, stays there, and comes back to its top. At rest, and while
    # the island is still opening, which is when a list is held where it was. Then the lists that go sideways, and Search with the arrow keys.
    sup=HOME+'/Library/Application Support/NotchIsland'; os.makedirs(sup,exist_ok=True); say('build',run('defaults','read',APP+'/Contents/Info.plist','CFBundleVersion'))
    def areas(): return [[float(x) for x in re.findall(r'-?\d+\.\d+',l)] for l in run('./ui','scrolls',pid()).splitlines() if l.startswith('area')]
    def todo(a): return max((x for x in a if x[2]<W and x[3]>20),key=lambda x:x[0],default=None)
    for (w,h) in ((600,112),(820,140),(1160,230)):
        quit(); json.dump(dict(scratchpad='\n'.join('Line %d of the scratchpad'%i for i in range(1,40)),todos=[dict(id='%08X-0000-0000-0000-000000000001'%i,text='Thing %d'%(i+1),done=False,created=788000000-i) for i in range(40)]),open(sup+'/notes.json','w')); full(w,h); away()
        url('notchisland://open?tab=notes'); time.sleep(1.5); a=todo(areas())
        if not a: say('%dx%d no list'%(w,h),run('./ui','scrolls',pid())); continue
        x,y=a[0]+a[2]/2,a[1]+a[3]/2; up=lambda: (todo(areas()) or [0]*9)[8]
        mouse('move',x,y,.15); time.sleep(.6)
        ways=(('wheel',('wheel',-1,3),('wheel',1,12)),('fingers',('fingers',0,-60,.5),('fingers',0,300,.5)),('smooth',('smooth',-1,40),('smooth',3,60)))
        for name,down,back in ways:
            mouse(*down); time.sleep(.9); one=up(); time.sleep(.9); two=up(); mouse(*back); time.sleep(1); say('%dx%d %-8s at rest: %.1f then %.1f, back at %.1f'%(w,h,name,one,two,up()))
        for name,down,back in ways:
            for wait in (.12,.3):
                url('notchisland://close'); time.sleep(1.3); url('notchisland://open?tab=notes'); time.sleep(wait); mouse(*down); time.sleep(.9); one=up(); time.sleep(.9); two=up()
                url('notchisland://close'); time.sleep(1.3); url('notchisland://open?tab=notes'); time.sleep(1.5); again=up(); mouse(*back); time.sleep(1)
                say('%dx%d %-8s %.2f s after opening: %.1f then %.1f, opened again %.1f, back at %.1f'%(w,h,name,wait,one,two,again,up()))
        shot('turns-%dx%d'%(w,h),(W//2-680,0,1360,420))
    os.remove(sup+'/notes.json')
    # Sideways: the clipboard.
    full(600,112); away()
    for n in range(14): subprocess.run('pbcopy',input='Copied text number %d, long enough to fill its card'%(n+1),text=True); time.sleep(1)
    url('notchisland://open?tab=clipboard'); time.sleep(1.5); side=lambda: [(round(a[4]-a[0],1),round(a[2])) for a in areas()]; say('clipboard',side())
    a=max(areas(),key=lambda a:a[2],default=None)
    if a:
        mouse('move',a[0]+a[2]/2,a[1]+a[3]/2,.15); time.sleep(.5)
        for what in (('fingers',-200,0,.5),('fingers',-200,0,.5),('fingers',900,0,.6),('wheel',-1,3),('wheel',1,9)): mouse(*what); time.sleep(1); say('  ',what,side()); shot('turns-clip-%s%d'%(what[0],what[1]),(W//2-400,0,800,240))
    url('notchisland://close'); away()
    # Search, with the arrow keys down and up again: the chosen row is always whole.
    url('notchisland://search'); time.sleep(1.5); mouse('type','e'); time.sleep(2.5)
    for n in range(14):
        mouse('key',125); time.sleep(.25)
        if n in (5,9,13): time.sleep(.5); shot('turns-search-down%d'%n,(W//2-420,0,840,560))
    for n in range(14):
        mouse('key',126); time.sleep(.25)
        if n in (5,9,13): time.sleep(.5); shot('turns-search-up%d'%n,(W//2-420,0,840,560))
    mouse('key',53); time.sleep(1)
if part=='turnlog':
    # With a build that writes down what the list does: does it stay where it belongs with the pointer over it while the island opens, and does the rubber band come home?
    sup=HOME+'/Library/Application Support/NotchIsland'; os.makedirs(sup,exist_ok=True)
    def areas(): return [[float(x) for x in re.findall(r'-?\d+\.\d+',l)] for l in run('./ui','scrolls',pid()).splitlines() if l.startswith('area')]
    def todo(a): return max((x for x in a if x[2]<W and x[3]>20),key=lambda x:x[0],default=None)
    at=lambda what: say('%.3f %s'%(time.time(),what))
    for (w,h) in ((600,112),(820,140),(1160,230)):
        quit(); json.dump(dict(scratchpad='\n'.join('Line %d of the scratchpad'%i for i in range(1,40)),todos=[dict(id='%08X-0000-0000-0000-000000000001'%i,text='Thing %d'%(i+1),done=False,created=788000000-i) for i in range(40)]),open(sup+'/notes.json','w'))
        full(w,h); away()
        at('%dx%d open'%(w,h)); url('notchisland://open?tab=notes'); time.sleep(1.5); a=todo(areas()); x,y=a[0]+a[2]/2,a[1]+a[3]/2; up=lambda: (todo(areas()) or [0]*9)[8]
        mouse('move',x,y,.15); time.sleep(.6); at('at the top: %.1f'%up())
        box=(int(a[0])-12,int(a[1])-34,int(a[2])+24,int(min(a[3],120))+44)
        film('rubber-%d'%w,5,lambda:[mouse('fingers',0,90,.4),time.sleep(.9),mouse('fingers',0,160,.5),time.sleep(.9)],box); run('./frames','shots/rubber-%d.mov'%w,'shots/film-rubber-%d.png'%w,'0.6','4.2','120','12','1',t=90)
        for n in range(3):
            at('fingers down'); mouse('fingers',0,-60,.4); time.sleep(.7); at('   %.1f'%up()); at('fingers back'); mouse('fingers',0,240,.4); time.sleep(1); at('   %.1f'%up())
        at('fingers to the end'); mouse('fingers',0,-1500,.6); time.sleep(1); at('   %.1f'%up()); at('wheel back'); mouse('wheel',5,40); time.sleep(.6); at('   %.1f'%up())
        for n in range(6):
            at('close'); url('notchisland://close'); time.sleep(1.2); at('open, pointer over it'); url('notchisland://open?tab=notes'); time.sleep(1.4); at('   %.1f'%up())
    os.remove(sup+'/notes.json')
if part=='lists':
    # Does every list start at its top? The first row against the title above it, at each size, when the page comes up, when you come back to it and when the island opens again.
    sup=HOME+'/Library/Application Support/NotchIsland'; os.makedirs(sup,exist_ok=True); BOX=(W//2-680,0,1360,500)
    say('build',run('defaults','read',APP+'/Contents/Info.plist','CFBundleVersion'))
    def spot(word):
        for l in ui('list').splitlines():
            f=l.split('\t')
            if len(f)>6 and (re.search(word,f[3]) or re.search(word,f[4])): return f[6]
    for (w,h) in ((600,112),(820,140),(700,100),(1160,230),(600,160)):
        for count in (4,12):
            quit(); json.dump(dict(scratchpad='\n'.join('Line %d of the scratchpad'%i for i in range(1,3 if count==4 else 16)),todos=[dict(id='%08X-0000-0000-0000-000000000001'%i,text='Thing %d'%(i+1),done=False,created=788000000-i) for i in range(count)]),open(sup+'/notes.json','w')); full(w,h); away()
            def look(when): say('%dx%d with %d, %-12s first %s second %s plus %s'%(w,h,count,when,spot('^Thing 1$'),spot('^Thing 2$'),spot('Add a to-do')))
            url('notchisland://open?tab=notes')
            for t in (.35,.6,1.2): time.sleep(t); look('opened')
            shot('list-%dx%d-%d-opened'%(w,h,count),BOX)
            url('notchisland://open?tab=system'); time.sleep(1); url('notchisland://open?tab=notes'); time.sleep(1); look('came back'); shot('list-%dx%d-%d-back'%(w,h,count),BOX)
            url('notchisland://close'); time.sleep(1.4); url('notchisland://open?tab=notes'); time.sleep(1.2); look('open again'); shot('list-%dx%d-%d-again'%(w,h,count),BOX); url('notchisland://close'); time.sleep(.8)
    os.remove(sup+'/notes.json')
if part=='timers':
    # The timer, a focus session and the stopwatch in every state, at three sizes; and whether anything jumps when a timer starts.
    BOX=(W//2-680,0,1360,500); say('build',run('defaults','read',APP+'/Contents/Info.plist','CFBundleVersion'))
    def side(word):
        # (Two things can be called Timer: the tab, and the line in the menu down the left of the page, which is wider.)
        for l in ui('list').splitlines():
            f=l.split('\t')
            if len(f)>6 and f[3]==word and int(f[6].split(' ')[1].split('x')[0])>60: return ui('press',f[0])
        return 'no line '+word
    for n,(w,h) in enumerate(((600,112),(820,140),(960,180))):
        quit(); [run('defaults','delete',D,x) for x in ('timers','timerState') if run('defaults','read',D,x)]; full(w,h,batteryPercent=n>0); away()
        def pic(name,wait=.9): time.sleep(wait); shot('t%dx%d-%s'%(w,h,name),BOX)
        def go(word,name,wait=.9): r=ui('press','^%s$'%word); 'pressed' in r or say(w,word,r); pic(name,wait)
        url('notchisland://open?tab=timer'); time.sleep(1.1); say(w,side('Timer')); pic('0-ready')
        if n<2:
            film('t-start-%d'%w,4,lambda:ui('press','^Start'),BOX); strip('t-start-%d'%w,0,.7,12,3,'0.5')
        else: ui('press','^Start')
        pic('1-runs'); go('Add 5 minutes','2-plus-five'); go('Pause','3-paused'); go('Resume','4-resumed')
        url('notchisland://timer?minutes=9&name=Eggs'); pic('5-two',1.6); url('notchisland://timer?minutes=45&name=Pasta%20for%20the%20whole%20family'); url('notchisland://timer?minutes=30'); pic('6-four',1.6)
        if n<2: film('t-stop-%d'%w,4,lambda:ui('press','^Stop$'),BOX); strip('t-stop-%d'%w,0,.7,12,3,'0.5')
        for k in range(5): ui('press','^Stop$'); time.sleep(.5)
        pic('7-stopped'); url('notchisland://focus'); pic('8-focus',1.6); go('Skip to Break','9-break'); url('notchisland://timer?minutes=9&name=Eggs'); pic('a-break-two',1.6); ui('press','^Stop$'); ui('press','^Stop$'); time.sleep(.6)
        say(w,side('Stopwatch')); pic('b-watch'); go('Start','c-watch-runs',1.7)
        for k in range(4): ui('press','^Lap$'); time.sleep(.9+.35*k)
        pic('d-laps',.4); go('Pause','e-watch-paused'); go('Reset','f-watch-reset'); url('notchisland://close'); time.sleep(.6)
if part=='readlife':
    # Pages in real use: long names, many things at once, timers that run. (Like readsmall: for the build that draws a box around each text that's cut short or wrapped.)
    sup=HOME+'/Library/Application Support/NotchIsland'; os.makedirs(sup,exist_ok=True); BOX=(W//2-680,0,1360,500); Z=[os.path.abspath('ci/z/'+f) for f in sorted(os.listdir('ci/z'))]
    say('build',run('defaults','read',APP+'/Contents/Info.plist','CFBundleVersion')); LONG='Ask everybody whether the big meeting room is free on Thursday afternoon'
    doc=HOME+'/Desktop/The quarterly report about everything, second draft.txt'; open(doc,'w').write('Hello')
    if not music_pid(): run('open','-g','-a','Music',t=40); time.sleep(5)
    run('open','-g','-a','Music','ci/long.m4a',t=40); time.sleep(3)
    if not playing().get('playing'): say('from its menu:',run('./ui','menu',music_pid(),'^Play$')); time.sleep(2)
    say('plays:',playing().get('title'))
    for n,(w,h) in enumerate(((600,112),(820,140),(960,180))):
        quit(); json.dump(dict(scratchpad='Shopping: milk, bread, two lemons\nCall the garage about the winter tyres before Friday\n12 + 30% = 15.6',todos=[dict(id='%08X-0000-0000-0000-000000000001'%i,text=t,done=i==2,created=788000000-i) for i,t in enumerate((LONG,'Buy milk','Send the report','Water the plants in the kitchen and on the balcony'))]),open(sup+'/notes.json','w'))
        full(w,h,batteryPercent=n>0,recentColors=['#FF6A3D','#2255AA','#33CC88'],shelfItems=[doc]+Z)
        if n==0:
            for t in ('lunch with the whole family at the harbour tomorrow 1pm','remind me to call the garage about the tyres at six'): url('notchisland://search'); time.sleep(1.3); mouse('type',t); time.sleep(1.3); shot('l-'+t.split()[0]); mouse('key',36); time.sleep(1.6); mouse('escape'); mouse('escape'); time.sleep(.5)
        away()
        for t in (LONG,'https://www.example.com/a/very/long/address/that/goes/on/and/on','#FF6A3D'): subprocess.run('pbcopy',input=t,text=True); time.sleep(1.1)
        def page(tab,name=None,wait=1.1): url('notchisland://open?tab='+tab); time.sleep(wait); shot('l%dx%d-%s'%(w,h,name or tab),BOX)
        def sub(word,name,wait=1.1): r=ui('press','^%s$'%word); time.sleep(wait); shot('l%dx%d-%s'%(w,h,name),BOX); 'pressed' in r or say(word,r)
        page('home','song',2); page('system'); sub('Battery','battery'); sub('Busy Apps','busy',2.6); sub('App Volume','volume',1.6); sub('Gauges','gauges')
        page('apps'); sub('All Apps','allapps',1.6); sub('Menu Bar','menubar',2.2); sub('Favourites','favourites')
        page('timer'); sub('Sounds','sounds'); url('notchisland://stopwatch'); page('timer','timer-before'); sub('Stopwatch','stopwatch',1.6); url('notchisland://stopwatch')
        url('notchisland://timer?minutes=20&name=Pasta%20for%20the%20whole%20family'); page('timer','timer-runs',1.6); url('notchisland://timer?minutes=9&name=Eggs'); page('timer','timer-two',1.6); url('notchisland://close'); time.sleep(1.6); shot('l%dx%d-closed-timers'%(w,h),BOX)
        for t in ('notes','clipboard','shelf','agenda','dashboard','translate','capture','convert','actions','screenTime','world','terminal','mirror'): page(t)
        url('notchisland://close'); time.sleep(.6); say('life at',w,h)
        quit(); [run('defaults','delete',D,x) for x in ('timers','timerState') if run('defaults','read',D,x)]; full(w,h,batteryPercent=n>0); url('notchisland://focus'); page('timer','focus-runs',1.6); url('notchisland://close')
    os.remove(sup+'/notes.json'); run('pkill','-x','Music')
if part=='readwindows':
    # Every page of the settings from top to bottom, in a window as high as the screen allows.
    say('build',run('defaults','read',APP+'/Contents/Info.plist','CFBundleVersion')); start(expandedWidth=820,contentHeight=140)
    for g in ('home','permissions','appearance','animation','gestures','tabs','activities','media','convert','clipboard','widgets','world','actions','capture','mirror','dropSnap','code','lock','desk','paper','general','integrations','performance','about'):
        url('notchisland://settings?page='+g); time.sleep(1.3)
        if g=='home': say('size:',run('osascript','-e','tell application "System Events" to tell process "NotchIsland" to set size of window 1 to {900, 960}','-e','tell application "System Events" to tell process "NotchIsland" to set position of window 1 to {300, 40}','-e','tell application "System Events" to tell process "NotchIsland" to get size of window 1',t=40)); time.sleep(.8); mouse('move',860,500,.2)
        window('w-%s-1'%g)
        for k in (2,3): mouse('fingers',0,-820,.35); time.sleep(.9); window('w-%s-%d'%(g,k))

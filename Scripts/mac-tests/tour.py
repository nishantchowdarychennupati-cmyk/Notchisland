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
BASE=dict(hasLaunchedBefore=True,sizeIsTrue=True,whatsNewSeen='13.0',floatingPill=False,weatherUseLocation=False,weatherCity='Lisbon',weatherEnabled=True,pretendNotch='190x34',tidyRow=True,pretendCamera=True)
def start(**d):
    quit()
    for k,v in {**BASE,**d}.items(): run('defaults','write',D,k,*(['-bool','YES' if v else 'NO'] if isinstance(v,bool) else ['-int',v] if isinstance(v,int) else ['-array',*v] if isinstance(v,list) else ['-string',v]))
    run('open','-a',APP,'--stdout','shots/app.txt','--stderr','shots/app.txt'); time.sleep(4); say('running',bool(pid()))
    w=[l.replace('\t',' ') for l in run('./ui','windows',pid()).splitlines() if l.split('\t')[3:4]==['0']]
    if w: say('   windows at the start:',w,'| hasLaunchedBefore',run('defaults','read',D,'hasLaunchedBefore'),'whatsNewSeen',run('defaults','read',D,'whatsNewSeen'))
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
def over():
    # Everything that lies over the settings where the pointer is, from the top down, and the whole screen.
    shot('over-all'); say('in front:',mouse('front').strip()); say(run('./ui','under',pid()))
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
# Every part is about the build on the disk image. (The one before it may have put another in its place, as `update` does.)
FRESH='/Volumes/NotchIsland/NotchIsland.app'; number=lambda app: run('defaults','read',app+'/Contents/Info.plist','CFBundleVersion')
if os.path.exists(FRESH) and number(APP)!=number(FRESH): quit(); run('rm','-rf',APP); run('ditto',FRESH,APP); say('back to build',number(APP))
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
        back(); url('notchisland://open?tab=controls'); time.sleep(1.6); opened('settings by the gear, from '+app,gear,secs=4.5); shut(app+'/'+app)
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
    start(whatsNewSeen='13.0',expandedWidth=860,contentHeight=150,clipboardPasteDirectly=False,islandStyle='clear'); time.sleep(8)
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
    start(whatsNewSeen='13.0',expandedWidth=860,contentHeight=150,visualizerReactive=False); crashes=lambda: len([f for f in os.listdir(HOME+'/Library/Logs/DiagnosticReports') if 'NotchIsland' in f]) if os.path.isdir(HOME+'/Library/Logs/DiagnosticReports') else 0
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
    start(whatsNewSeen='13.0',expandedWidth=860,contentHeight=150,clipboardPersist=True,clipboardLimit=400,shelfItems=files,teleprompterScripts=[speech],tellTimes=True,terminalFavorites=['seq 1 20000','uptime'],enabledTabs=['home','controls','apps','shelf','clipboard','notes','teleprompter','terminal']); time.sleep(13)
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
    start(whatsNewSeen='13.0',expandedWidth=860,contentHeight=150,visualizerReactive=False,islandStyle='clear',tellTimes=True); BOX=(W//2-480,0,960,300); away(); busy('The first 14 seconds after the start',lambda:None,14); say('warming up:',', '.join(re.findall(r'warmed (.*)',open('shots/app.txt').read())))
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
        start(whatsNewSeen='13.0',expandedWidth=860,contentHeight=150,visualizerReactive=False,islandStyle=style); away(); time.sleep(3); state(style+' before')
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
    KEEP=dict(whatsNewSeen='13.0',expandedWidth=860,contentHeight=150,visualizerReactive=False,islandStyle='clear')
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
    start(whatsNewSeen='13.0',expandedWidth=860,contentHeight=150,tellTimes=True); time.sleep(13); say('warming up:',', '.join(re.findall(r'warmed (.*)',open('shots/app.txt').read())))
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
    start(whatsNewSeen='13.0',clipboardPasteDirectly=True,expandedWidth=860,contentHeight=150,islandStyle='clear'); away()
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
if part=='glassbar':
    # The menu bar see-through, as it is on a Mac at home. (GitHub's are set to "Reduce transparency" when they're made, and the menu bar only notices a change made in System Settings.) Is there a line along its lower edge, and who draws it?
    say(run('sw_vers','-productVersion')); new=int(run('sw_vers','-productVersion').split('.')[0])>=26; PF='/System/Library/PrivateFrameworks/'; quit(); mouse('wallpaper','light'); time.sleep(2)
    for lib in (PF+'SkyLight.framework/SkyLight','/usr/lib/libAccessibility.dylib',PF+'UniversalAccess.framework/UniversalAccess'):
        say(lib.split('/')[-1],'|',run('sh','-c',"dyld_info -exports "+lib+" 2>&1 | grep -iE 'ransparen|ncreasecontrast|EnhanceBackground|menubar' | awk '{print $NF}' | tr '\\n' ' '",t=60)[:2400])
    say('words in SkyLight |',run('sh','-c',"dyld_info -section __TEXT __cstring "+PF+"SkyLight.framework/SkyLight 2>&1 | grep -iE 'menu_?bar|hairline|separator' | cut -c1-120 | sort -u | head -90 | tr '\\n' ' '",t=90)[:5000])
    def finder(s): return run('osascript','-e','tell application "Finder" to '+s)
    def dark(on): run('osascript','-e','tell application "System Events" to tell appearance preferences to set dark mode to '+('true' if on else 'false')); time.sleep(2.5)
    def switch(link,words,via=None,times=1):
        run('open',link); time.sleep(6); who=run('pgrep','-x','System Settings').split('\n')[0]; seen=run('./ui','switch',who,words,'look',t=60)
        if 'no line' in seen and via: say('  through',via,run('./ui','press',who,via,t=60)[:120]); time.sleep(3); seen=run('./ui','switch',who,words,'look',t=60)
        say(' ',words,'|',seen.replace('\n',' ')[:600]); shot('gb-settings-'+re.sub('[^a-z]+','-',words.lower()))
        for _ in range(times): say('  ',run('./ui','switch',who,words,t=60).replace('\n',' ')[:200]); time.sleep(2)
        run('pkill','-x','System Settings'); time.sleep(1.5); finder('activate')
    seen={}
    def edge(n):
        away(); time.sleep(1); shot('gb-'+n,(0,0,W,120)); k=int((run('sips','-g','pixelWidth',S('gb-'+n)).split() or ['0'])[-1])/W
        for x in (.16,.26,.74,.84):
            X=int(W*k*x); r=[int(v) for v in run('./mouse','rows',S('gb-'+n),X,X+40,int(14*k),int(46*k)).split() if v.isdigit()]; seen[n,x]=r; dip=max(((min(r[i-2],r[i+2])-r[i],i) for i in range(2,len(r)-2)),default=(0,0))
            say('%-24s at %2d%% %-24s rows %s'%(n,x*100,'LINE %d darker at %d'%(dip[0],int(14*k)+dip[1]) if dip[0]>4 else 'no line',' '.join(map(str,r))))
    def both(tag):
        # The same without NotchIsland, and with it: closed, open, and gone again.
        quit(); edge(tag+'-without'); start(expandedWidth=600,contentHeight=112); finder('activate'); edge(tag+'-closed'); url('notchisland://open?tab=home'); time.sleep(1.6); edge(tag+'-open'); url('notchisland://close'); time.sleep(1); quit(); edge(tag+'-gone')
        for how in ('closed','open','gone'): say('   %s: differs by at most'%how,max((abs(a-b) for x in (.16,.26,.74,.84) for a,b in zip(seen[tag+'-without',x],seen[tag+'-'+how,x])),default=0))
    finder('close every window'); finder('activate'); edge('as-it-comes')
    switch('x-apple.systempreferences:com.apple.Accessibility-Settings.extension?Seeing_Display','Reduce transparency','^Display',2); edge('see-through')
    both('light'); dark(True); both('dark')
    if new: switch('x-apple.systempreferences:com.apple.ControlCenter-Settings.extension','Show menu bar background',None,1); both('dark-background'); dark(False); both('light-background')
    finder('make new Finder window'); finder('set bounds of front window to {40, 0, %d, 420}'%(W-60)); finder('activate'); time.sleep(1); both('light-window' if new else 'dark-window'); finder('close every window'); dark(False)
if part.startswith('retina'):
    # The same Mac with a Retina display of a MacBook's size as its main one, for the part named after it.
    log=open('shots/retina.txt','w'); r=subprocess.Popen(['./retina','1512','982','1500'],stdout=log,stderr=log); time.sleep(9); say(open('shots/retina.txt').read().replace('\n',' | ')); say('size now:',mouse('size')); mouse('wallpaper','light'); time.sleep(3)
    subprocess.run([sys.executable,'-u','ci/tour.py',part[7:] or 'shadowline']); r.terminate(); time.sleep(3); sys.exit()
if part=='shadowline':
    # When is there a dark line along the lower edge of a see-through menu bar, and has NotchIsland any part in it?
    V=run('sw_vers','-productVersion'); new=int(V.split('.')[0])>=26; quit(); mouse('wallpaper','light'); time.sleep(2); found=[]
    def finder(s): return run('osascript','-e','tell application "Finder" to '+s)
    def events(s): return run('osascript','-e','tell application "System Events" to '+s)
    def dark(on): events('tell appearance preferences to set dark mode to '+('true' if on else 'false')); time.sleep(2.5)
    def autohide(on): events('tell dock preferences to set autohide menu bar to '+('true' if on else 'false')); time.sleep(2)
    def switch(link,words,times=1):
        run('open',link); time.sleep(6); who=run('pgrep','-x','System Settings').split('\n')[0]
        for _ in range(times): say('  ',words,run('./ui','switch',who,words,t=60).replace('\n',' ')[:160]); time.sleep(2)
        run('pkill','-x','System Settings'); time.sleep(1.5); finder('activate')
    bar=(W*.2,10); tab=(W//2-300+46,16)
    def edge(n,at=None):
        # (Where the pointer is matters: a menu bar that hides comes down for it.)
        if at==tab: mouse('move',W/2,3,.3); time.sleep(.4); mouse('move',W/2+4,10,.2); time.sleep(1.4); mouse('move',at[0],at[1],.5)
        elif at: mouse('move',at[0],at[1]+60,.1); mouse('move',at[0],0,.2); time.sleep(.3); mouse('move',at[0]+3,at[1],.15)
        else: away()
        time.sleep(1.2); shot('line-'+n,(0,0,W,110)); wide=int((run('sips','-g','pixelWidth',S('line-'+n)).split() or ['0'])[-1]); k=wide/W; out=[]
        for x in (.045,.20,.25,.74,.80):
            X=int(wide*x); r=[int(v) for v in run('./mouse','rows',S('line-'+n),X,X+int(24*k),int(16*k),int(52*k)).split() if v.isdigit()]; j=int(3*k)
            dip,i=max(((min(r[i-j],r[i+j])-r[i],i) for i in range(j,len(r)-j)),default=(0,0)); out.append('%d@%.1f'%(dip,16+i/k))
        line=sum(int(o.split('@')[0])>8 for o in out)>=3; found.append((n,line)); say('%-34s %s  darker by: %s'%(n,'LINE' if line else '-   ',' '.join(out)))
    finder('close every window'); finder('activate')
    switch('x-apple.systempreferences:com.apple.Accessibility-Settings.extension?Seeing_Display','Reduce transparency',2)
    shot('x',(0,0,100,40)); say(V,'points',W,H,'pixels per point',int((run('sips','-g','pixelWidth',S('x')).split() or ['0'])[-1])/100)
    def round_(tag):
        quit(); say(mouse('tops').replace('\n',' | ')[:700]); edge(tag+'without'); edge(tag+'without-pointer-in-bar',bar)
        autohide(True); edge(tag+'without-hides-revealed',bar); autohide(False)
        for style in ('black','clear'):
            start(expandedWidth=600,contentHeight=112,islandStyle=style,pretendNotch='185x%d'%(34 if new else 32)); finder('activate'); edge(tag+style+'-closed')
            url('notchisland://open?tab=home'); time.sleep(1.5); edge(tag+style+'-open-link'); url('notchisland://close'); time.sleep(1); edge(tag+style+'-open-pointer',tab)
            if style=='black': say(mouse('tops').replace('\n',' | ')[:900])
            away(); time.sleep(1)
            if style=='black': autohide(True); edge(tag+style+'-hides-open-pointer',tab); away(); time.sleep(1); autohide(False)
        quit(); edge(tag+'gone')
    dark(True); round_('dark-'); 
    if new: switch('x-apple.systempreferences:com.apple.ControlCenter-Settings.extension','Show menu bar background'); round_('dark-bg-')
    dark(False); edge('light-without')
    switch('x-apple.systempreferences:com.apple.Accessibility-Settings.extension?Seeing_Display','Increase contrast'); edge('light-contrast'); dark(True); edge('dark-contrast'); dark(False)
    switch('x-apple.systempreferences:com.apple.Accessibility-Settings.extension?Seeing_Display','Increase contrast')
    say('a line in:',', '.join(n for n,l in found if l) or 'none')
if part=='widths':
    say(run('./widths',t=60))
if part=='triggers':
    # What has to be under (or over) the menu bar for macOS to draw the line along its lower edge?
    V=run('sw_vers','-productVersion'); new=int(V.split('.')[0])>=26; quit(); mouse('wallpaper','light'); time.sleep(2); BAR=0
    def events(s): return run('osascript','-e','tell application "System Events" to '+s)
    def finder(s): return run('osascript','-e','tell application "Finder" to '+s)
    def dark(on): events('tell appearance preferences to set dark mode to '+('true' if on else 'false')); time.sleep(2.5)
    def switch(link,words,times=1):
        run('open',link); time.sleep(6); who=run('pgrep','-x','System Settings').split('\n')[0]
        for _ in range(times): say('  ',words,run('./ui','switch',who,words,t=60).replace('\n',' ')[:160]); time.sleep(2)
        run('pkill','-x','System Settings'); time.sleep(1.5); finder('activate')
    def look(n):
        # Every 24th of the width: how much darker one row is than those three points above and below it.
        time.sleep(1); shot('t-'+n,(0,0,W,110)); wide=int((run('sips','-g','pixelWidth',S('t-'+n)).split() or ['0'])[-1]); k=wide/W; out=[]
        for i in range(1,24,2):
            X=int(wide*i/24); r=[int(v) for v in run('./mouse','rows',S('t-'+n),X,X+int(16*k),int(14*k),int(50*k)).split() if v.isdigit()]; j=int(2*k)
            dip,y=max(((min(r[q-j],r[q+j])-r[q],q) for q in range(j,len(r)-j)),default=(0,0)); out.append('%3d@%-4.1f'%(dip,14+y/k) if dip>7 else '   .    ')
        say('%-26s'%n,' '.join(out))
    def pane(n,level,x,y,w,h,fill,shadow):
        q=subprocess.Popen(['./mouse','pane']+[str(v) for v in (level,x,y,w,h,fill,shadow,6)],stdout=subprocess.PIPE,stderr=subprocess.STDOUT); time.sleep(1.5); look(n); q.wait(12)
    def hover_open(n,**d):
        start(expandedWidth=600,contentHeight=112,pretendNotch='185x32',**d); finder('activate'); away(); mouse('move',W/2,10,.3); time.sleep(1.6); mouse('move',W/2-245,14,.5); time.sleep(1.2); look(n)
    finder('close every window'); finder('activate')
    switch('x-apple.systempreferences:com.apple.Accessibility-Settings.extension?Seeing_Display','Reduce transparency',2)
    ICON=-2147483603; X=int(W*.15); WI=int(W*.15)
    def all_(t):
        global BAR
        quit(); away(); look(t+'nothing'); b=24 if not new else int(run('osascript','-l','JavaScript','-e','ObjC.import("AppKit"); var s=$.NSScreen.screens.objectAtIndex(0); s.frame.size.height-s.visibleFrame.size.height-s.visibleFrame.origin.y').split('.')[0] or 30); say('menu bar',b)
        pane(t+'window-touching',0,X,b,WI,300,1,0); pane(t+'window-touching-shadow',0,X,b,WI,300,1,1); pane(t+'window-10-below',0,X,b+10,WI,300,1,1); pane(t+'window-under-bar',0,X,0,WI,300,1,0)
        pane(t+'clear-under-bar',0,X,0,WI,300,0,0); pane(t+'clear-whole-screen',0,0,0,W,H,0,0)
        pane(t+'desk-touching',ICON+1,X,b,WI,300,1,0); pane(t+'desk-10-below',ICON+1,X,b+10,WI,300,1,1); pane(t+'desk-clear-whole-screen',ICON+1,0,0,W,H,0,0); pane(t+'desk-clear-under-bar',ICON+1,X,b-12,WI,300,0,0)
        pane(t+'over-bar-clear',27,-144,0,1800,620,0,0); pane(t+'over-bar-filled',27,X,0,WI,200,1,0)
        hover_open(t+'island-by-pointer',islandStyle='black'); say(mouse('tops').replace('\n',' | ')[:300]); away(); time.sleep(1); look(t+'island-closed'); quit()
    dark(True); all_('dark-')
    # "Show Desktop": the windows pushed aside.
    for i in range(3): finder('make new Finder window')
    time.sleep(2); look('dark-three-windows'); MC='/System/Applications/Mission Control.app/Contents/MacOS/Mission Control'
    run(MC,'1'); time.sleep(2.5); look('dark-desktop-shown'); shot('desktop-shown')
    start(expandedWidth=600,contentHeight=112,pretendNotch='185x32',islandStyle='black'); run(MC,'1'); time.sleep(2); mouse('move',W/2,10,.3); time.sleep(1.6); mouse('move',W/2-245,14,.5); time.sleep(1.2); look('dark-desktop-shown-island'); shot('desktop-shown-island'); away(); quit(); finder('close every window')
    if new: switch('x-apple.systempreferences:com.apple.ControlCenter-Settings.extension','Show menu bar background'); all_('dark-bg-')
    dark(False); all_('light-')
if part=='widgets':
    # A real widget on the desktop, as somebody would put it there. Does macOS draw a line along the menu bar then?
    V=run('sw_vers','-productVersion'); new=int(V.split('.')[0])>=26; quit(); mouse('wallpaper','light'); time.sleep(2)
    def finder(s): return run('osascript','-e','tell application "Finder" to '+s)
    def events(s): return run('osascript','-e','tell application "System Events" to '+s)
    def look(n):
        time.sleep(1); shot('g-'+n,(0,0,W,110)); wide=int((run('sips','-g','pixelWidth',S('g-'+n)).split() or ['0'])[-1]); k=wide/W; out=[]
        for i in range(1,24,2):
            X=int(wide*i/24); r=[int(v) for v in run('./mouse','rows',S('g-'+n),X,X+int(16*k),int(22*k),int(50*k)).split() if v.isdigit()]; j=int(2*k)
            dip,y=max(((min(r[q-j],r[q+j])-r[q],q) for q in range(j,len(r)-j)),default=(0,0)); out.append('%3d@%-4.1f'%(dip,22+y/k) if dip>7 else '   .    ')
        say('%-26s'%n,' '.join(out))
    def switch(link,words,times=1):
        run('open',link); time.sleep(6); who=run('pgrep','-x','System Settings').split('\n')[0]
        for _ in range(times): say('  ',words,run('./ui','switch',who,words,t=60).replace('\n',' ')[:160]); time.sleep(2)
        run('pkill','-x','System Settings'); time.sleep(1.5); finder('activate')
    finder('close every window'); finder('activate'); switch('x-apple.systempreferences:com.apple.Accessibility-Settings.extension?Seeing_Display','Reduce transparency',2)
    events('tell appearance preferences to set dark mode to true'); time.sleep(2); away(); look('before')
    import re as R
    def gallery(): return [(m.group(1),m.group(2),*[int(v) for v in m.groups()[2:]]) for m in (R.match(r" *(\w+) '(.*)' (-?\d+),(-?\d+) (\d+)x(\d+)$",l) for l in TREE.splitlines()) if m]
    mouse('move',W*.5,H*.3,.3); mouse('right'); time.sleep(1.3); mouse('move',W*.5+(80 if new else 56),H*.3+(94 if new else 87),.3); time.sleep(.4); shot('w1'); mouse('click'); time.sleep(6); shot('w2'); say(mouse('tops')[:900])
    for name in ('NotificationCenter','Notification Center','Notification Centre','WidgetKit Simulator'):
        q=run('pgrep','-x',name).split('\n')[0]
        if not q: continue
        TREE=run('./ui','tree',q,t=90); say('==',name,q,len(TREE)); say(TREE[:5000]); done=0
        for role,label,x,y,w,h in gallery():
            if w>=100 and h>=100 and w<500 and h<500 and y>60 and done<2: say('clicking',role,label,x,y,w,h); mouse('move',x+w/2,y+h/2,.4); time.sleep(.5); mouse('click'); time.sleep(3); done+=1; shot('w3-%d'%done)
        for role,label,x,y,w,h in gallery():
            if R.match('Done|Fertig|Close',label): mouse('move',x+w/2,y+h/2,.3); mouse('click'); break
    time.sleep(1.5); mouse('escape'); time.sleep(2); away(); shot('w4'); say(mouse('tops')[:900]); look('widget-without')
    for style in ('black','clear'):
        start(expandedWidth=600,contentHeight=112,pretendNotch='185x34',islandStyle=style); finder('activate'); away(); look('widget-%s-closed'%style)
        mouse('move',W/2,3,.3); time.sleep(.4); mouse('move',W/2+4,10,.2); time.sleep(1.5); mouse('move',W/2-245,14,.5); time.sleep(1.2); look('widget-%s-open'%style); shot('w5-'+style)
    quit(); away(); look('widget-gone')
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
if part=='names':
    # Every name beside the notch, at the sizes where it's tight: none may lose its end.
    every=['home','controls','apps','shelf','convert','clipboard','agenda','timer','notes','capture','system','dashboard','world','mirror','teleprompter','actions','screenTime','bluetooth','translate','code','terminal']
    for n,(w,notch,more) in enumerate(((600,'185x32',{}),(600,'200x38',{}),(600,'185x32',dict(batteryPercent=True)),(640,'185x32',{}),(700,'185x32',dict(batteryPercent=True)),(820,'185x32',dict(batteryPercent=True)))):
        full(w,112,pretendNotch=notch,enabledTabs=every,**more); k=int(notch.split('x')[0])//2
        if n==3: url('notchisland://awake?minutes=30'); time.sleep(1)
        for i,t in enumerate(every): url('notchisland://open?tab='+t); time.sleep(.75); shot('n%d-%02d-%s'%(n,i,t),(W//2+k,0,w//2-k+6,34))
# A small app of the test's own, in a folder or on a disk image: see dummy.m.
def dummy(name,ident,version,folder,build='1',**more):
    b=folder+'/'+name+'.app'; run('rm','-rf',b); os.makedirs(b+'/Contents/MacOS'); os.makedirs(b+'/Contents/Resources'); run('cp','dummy',b+'/Contents/MacOS/'+name)
    run('cp','/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/ToolbarFavoritesIcon.icns',b+'/Contents/Resources/Icon.icns')
    import plistlib; plistlib.dump({'CFBundleIdentifier':ident,'CFBundleName':name,'CFBundleExecutable':name,'CFBundlePackageType':'APPL','CFBundleShortVersionString':version,'CFBundleVersion':build,'CFBundleIconFile':'Icon','LSMinimumSystemVersion':'12.0',**more},open(b+'/Contents/Info.plist','wb'))
    say('signed',name,version,run('codesign','-s','-','--force','--deep',b)[-60:]); return b
def image(file,volume,*apps):
    # A disk image as makers hand them out, with the mark a browser leaves on it.
    d='/tmp/image-'+volume.replace(' ','-'); run('rm','-rf',d); os.makedirs(d)
    for a in apps: run('ditto',a,d+'/'+os.path.basename(a))
    run('ln','-s','/Applications',d+'/Applications'); run('hdiutil','create','-volname',volume,'-srcfolder',d,'-ov','-format','UDZO',file,t=90); run('xattr','-w','com.apple.quarantine','0083;%x;Safari;11111111-2222-3333-4444-555555555555'%int(time.time()),file)
def until(f,sec=8.0,step=.1):
    t=time.time()
    while time.time()-t<sec:
        if f(): return '%.1f s'%(time.time()-t)
        time.sleep(step)
    return 'NOT in %.0f s'%sec
front=lambda: mouse('front').strip()
def isup(n): return bool(run('pgrep','-x',n))
def rows(k=10): return [x for x in (l.split('\t')[3] for l in ui('list').splitlines() if len(l.split('\t'))>3) if x][:k]
if part=='holdq':
    # \u2318Q has to be held: a tap keeps the app and shows a ring beside the notch, holding quits. Nothing else a keyboard does is held up.
    F='/Applications/Foo Test.app'; dummy('Foo Test','com.maker.FooTest','1.0','/Applications'); open(HOME+'/Desktop/typed.txt','w').write('')
    def fresh(): run('open','-a',F); return until(lambda:front()=='Foo Test')
    def hold(name,sec,at=(.25,.55,.9,1.3)):
        q=subprocess.Popen(['./mouse','holdkey','12',str(sec),'m']); t=time.time()
        for i,a in enumerate(at): time.sleep(max(0,a-(time.time()-t))); shot('holdq-%s-%d'%(name,i),(W//2-330,0,660,150)); say('   %s: picture %d at %.2f s, it runs: %s'%(name,i,time.time()-t,isup('Foo Test')))
        q.wait(); time.sleep(.9); return 'afterwards it runs: %s'%isup('Foo Test')
    start(holdToQuit=True,expandedWidth=860,contentHeight=150); time.sleep(3); say('taps',mouse('taps',pid())); fresh()
    say('tapped:',hold('tap',.05,(.15,.4,.8))); say('let go half way:',hold('half',.5,(.2,.45,.75))); say('held:',hold('held',1.7)); fresh()
    mouse('move',W//2,8,0.15); time.sleep(1.4); shot('holdq-open',(W//2-430,0,860,200)); say('front:',front(),'NotchIsland runs:',bool(pid())); say('in the open island, tapped:',hold('open-tap',.05,(.25,.7))); say('in the open island, held:',hold('open-held',1.7)); say('NotchIsland runs:',bool(pid())); away(); time.sleep(1)
    fresh(); url('notchisland://open?tab=timer'); time.sleep(1.5); say('opened by a link, front:',front(),hold('link-held',1.7),'NotchIsland runs:',bool(pid())); away(); time.sleep(1)
    fresh(); mouse('holdkey',12,.6); mouse('holdkey',0,.05,'m'); mouse('holdkey',13,.05,'m'); say('q alone, \u2318A and \u2318W pass; runs:',isup('Foo Test'))
    run('open','-a','TextEdit',HOME+'/Desktop/typed.txt'); until(lambda:front()=='TextEdit'); time.sleep(1); mouse('type','quick quotes, QQ'); time.sleep(.6); say('typed:',run('osascript','-e','tell application "TextEdit" to get text of document 1')); mouse('key',1,'m'); time.sleep(.5)
    start(holdToQuit=True,quitAtOnce=['com.maker.FooTest'],expandedWidth=860,contentHeight=150); time.sleep(2); fresh(); mouse('holdkey',12,.05,'m'); time.sleep(.8); say('on the list of those that quit at once: runs',isup('Foo Test'))
    start(holdToQuit=False,expandedWidth=860,contentHeight=150); time.sleep(2); fresh(); mouse('holdkey',12,.05,'m'); time.sleep(.8); say('switched off: runs',isup('Foo Test')); run('rm','-rf',F)
if part=='reach':
    # Search in the app you're in, and in the windows and tabs of the others.
    DIR=HOME+'/Desktop/pages'; os.makedirs(DIR,exist_ok=True); SBOX=(W//2-430,0,860,500)
    for n in ('Alpha weather','Beta recipes','Gamma trains','Delta news','Epsilon chess','Zeta poems'): open(DIR+'/'+n.split()[0]+'.html','w').write('<title>%s</title><h1>%s</h1>'%(n,n))
    for n in ('Meeting notes','Shopping list'): open(DIR+'/'+n+'.txt','w').write('hello world')
    page=lambda *n: ['file://'+DIR+'/'+x+'.html' for x in n]
    have={}
    for b,pages in (('Safari',('Alpha','Beta')),('Google Chrome',('Gamma','Delta')),('Microsoft Edge',('Epsilon','Zeta'))):
        if not os.path.isdir('/Applications/%s.app'%b): say('no',b); continue
        have[b]=1; run('sudo','xattr','-dr','com.apple.quarantine','/Applications/%s.app'%b,t=90)
        if b=='Safari':
            run('open','-a',b,page(pages[0])[0]); time.sleep(5); run('open','-a',b,page(pages[1])[0])
        else: run('open','-a',b,'--args','--no-first-run','--no-default-browser-check',*page(*pages))
        time.sleep(4)
    run('open','-a','TextEdit',DIR+'/Meeting notes.txt',DIR+'/Shopping list.txt'); until(lambda:front()=='TextEdit'); time.sleep(3)
    start(searchKey='optionSpace',expandedWidth=860,contentHeight=150); time.sleep(5); run('open','-a','TextEdit'); until(lambda:front()=='TextEdit'); time.sleep(1)
    def ask(words,name,wait=1.6,go=False):
        mouse('key',49,'o'); time.sleep(.7)
        if words: mouse('type',words)
        for i,w in enumerate((.25,wait-.25)): time.sleep(w); shot('reach-%s-%d'%(name,i),SBOX)
        say(words or '(nothing)','\u2192',rows(14))
        if go: mouse('key',36)
        else: mouse('escape'); mouse('escape')
        time.sleep(1.2)
    q=subprocess.Popen(['sample',pid(),'5','1','-file','shots/reach-sample.txt'],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL) if os.path.exists('ci/SAMPLE') else None
    busy('the first look into the other apps',lambda:ask('zoom','first'),6)
    if q: q.wait(60); busy('the second look',lambda:ask('zoom','second'),6)
    for w,n in (('save','save'),('recipes','tab-safari'),('news','tab-chrome'),('trains','tab-chrome-2'),('poems','tab-edge'),('chess','tab-edge-2'),('shopping','window'),('bigger','bigger')): ask(w,n)
    text=lambda: run('osascript','-e','tell application "TextEdit" to get text of front document'); mouse('key',0,'m'); time.sleep(.3); before=text(); ask('make upper','upper',go=True); say('Make Upper Case:',before,'\u2192',text())
    for w,n,app in (('shopping list','go-window','TextEdit'),('recipes','go-safari','Safari'),('gamma trains','go-chrome','Google Chrome'),('epsilon chess','go-edge','Microsoft Edge')):
        run('open','-a','TextEdit'); time.sleep(1); ask(w,n,go=True); time.sleep(.8)
        title=run('osascript','-e','tell application "System Events" to get name of front window of (first process whose frontmost is true)'); say('went to',w,'\u2192',front(),'|',title); shot('reach-there-'+n)
    run('open','-a','TextEdit'); time.sleep(1); mouse('key',49,'o'); time.sleep(.8); mouse('key',22,'m'); time.sleep(1.3); shot('reach-commands',SBOX); say('commands',rows(20)); mouse('type','font'); time.sleep(.8); shot('reach-commands-font',SBOX); mouse('escape'); mouse('escape'); time.sleep(.6)
    for app in ('Finder','Safari','Google Chrome'):
        if app!='Finder' and app not in have: continue
        run('open','-a',app); time.sleep(1.5); mouse('key',49,'o'); time.sleep(.6); mouse('key',22,'m')
        for i,w in enumerate((.35,.8,1.6)): time.sleep(w); shot('reach-of-%s-%d'%(app.split()[-1],i),SBOX)
        say(app,rows(16)); mouse('escape'); mouse('escape'); time.sleep(.6)
PAGE=(W//2-480,0,960,260)
def there(*names): return ' '.join(('+' if os.path.exists(n) else '-')+os.path.basename(n) for n in names)
def plant(name='Foo Test',ident='com.maker.FooTest',**more):
    # An app with everything apps leave in the Library, and next to that what belongs to others with similar names.
    L=HOME+'/Library/'; F=dummy(name,ident,'1.0','/Applications',**more); own=[]; others=[]
    def put(list,path,size):
        os.makedirs(os.path.dirname(L+path),exist_ok=True); open(L+path,'wb').write(os.urandom(size)); list.append(path)
    for path,size in (('Preferences/%s.plist'%ident,900),('Application Support/%s/data.bin'%name,3000000),('Caches/%s/c.bin'%ident,1200000),('Logs/%s/log.txt'%name,20000),('Saved Application State/%s.savedState/w.data'%ident,4000),('HTTPStorages/%s/h.db'%ident,9000)): put(own,path,size)
    for path,size in (('Preferences/com.maker.Foo.plist',500),('Preferences/com.maker.FooTestPro.plist',500),('Application Support/Foo/x',500),('Application Support/Foo Testing/x',500),('Caches/com.maker.FooTesting/x',500)): put(others,path,size)
    A=L+'LaunchAgents/%s.helper.plist'%ident; os.makedirs(L+'LaunchAgents',exist_ok=True); import plistlib; plistlib.dump({'Label':ident+'.helper','ProgramArguments':['/bin/sleep','5000'],'RunAtLoad':True},open(A,'wb')); run('launchctl','bootstrap','gui/%d'%os.getuid(),A); own.append('LaunchAgents/%s.helper.plist'%ident)
    return F,own,others
def left(list): L=HOME+'/Library/'; return [p for p in list if os.path.exists(L+p)]
def agent(ident='com.maker.FooTest'): return 'running' if ident+'.helper' in run('launchctl','list') else 'gone'
if part=='uninstall':
    # An app goes with everything it has left in the Library, and nothing that belongs to another one does.
    def page(name): shot('uninstall-'+name,PAGE); return rows(24)
    F,own,others=plant(); start(searchKey='optionSpace',expandedWidth=860,contentHeight=150); time.sleep(5); say('helper',agent())
    mouse('key',49,'o'); time.sleep(.7); mouse('type','uninstall foo'); time.sleep(1.2); shot('uninstall-search',(W//2-430,0,860,500)); say('search',rows(12)); mouse('key',36); time.sleep(.5); page('looking'); time.sleep(2.2); say('page',page('ready'))
    for size in ((600,112),(1160,230),(700,136)):
        start(searchKey='optionSpace',expandedWidth=size[0],contentHeight=size[1]); time.sleep(4); mouse('key',49,'o'); time.sleep(.7); mouse('type','uninstall foo'); time.sleep(1); mouse('key',36); time.sleep(2.6); page('%dx%d'%size)
    start(searchKey='optionSpace',expandedWidth=860,contentHeight=150); time.sleep(4); mouse('key',49,'o'); time.sleep(.7); mouse('type','uninstall foo'); time.sleep(1); mouse('key',36); time.sleep(2.6)
    say(ui('press','^Logs')); time.sleep(.5); say('without the logs',page('chosen')); say(ui('press','^Uninstall$'))
    for i,w in enumerate((.1,.3,.6,1.2,2)): time.sleep(w); shot('uninstall-going-%d'%i,PAGE)
    say('gone:',there(F),'| left of its own:',left(own),'| of others:',len(left(others)),'of',len(others),'| helper',agent(),'| trash:',sorted(os.listdir(HOME+'/.Trash'))[:12]); say('page',rows(12)); ui('press','^Done$'); time.sleep(.8); shot('uninstall-after',PAGE)
    # Open while it's being uninstalled: it's closed first. From the ring this time.
    F,own,others=plant(); run('open','-a',F); until(lambda:front()=='Foo Test'); import urllib.parse; url('notchisland://convert?file='+urllib.parse.quote(F)); time.sleep(1.6); shot('uninstall-ring',(W//2-430,0,860,420)); say('ring',rows(20)); say(ui('press','^Uninstall')); time.sleep(2.6); say('page',page('open')); say(ui('press','^Uninstall$'))
    for i,w in enumerate((.15,.5,1.2,2)): time.sleep(w); shot('uninstall-closing-%d'%i,PAGE)
    say('gone:',there(F),'runs:',isup('Foo Test'),'| left of its own:',left(own),'| of others:',len(left(others)))
    ui('press','^Done$'); time.sleep(.5)
    # One that won't quit.
    F,own,others=plant(Stubborn=True); run('open','-a',F); until(lambda:front()=='Foo Test'); url('notchisland://convert?file='+urllib.parse.quote(F)); time.sleep(1.4); ui('press','^Uninstall'); time.sleep(2.4); ui('press','^Uninstall$'); time.sleep(1); shot('uninstall-asks',PAGE); say('until it says so:',until(lambda:'Force Quit' in rows(24),25)); say('stubborn',page('stubborn'),there(F)); say(ui('press','^Force Quit')); time.sleep(3.5); page('forced'); say('gone:',there(F),'runs:',isup('Foo Test'),'| left of its own:',left(own))
    # What macOS needs itself.
    url('notchisland://convert?file=/System/Applications/Calculator.app'); time.sleep(1.4); shot('uninstall-apple-ring',(W//2-430,0,860,420)); say('ring of an Apple app',rows(14)); say(ui('press','^Uninstall')); time.sleep(.8); shot('uninstall-apple',PAGE); away()
if part=='openapps':
    # Everything that's open, on one page: go there, quit it, quit them all.
    for n,i in (('Foo Test','com.maker.FooTest'),('Bar Maker','com.maker.Bar')): dummy(n,i,'1.0','/Applications'); run('open','-a','/Applications/'+n+'.app'); time.sleep(1.5)
    for n in ('TextEdit','Calculator'): run('open','-a',n); time.sleep(1.5)
    for size in ((860,150),(600,112),(1160,230)):
        start(expandedWidth=size[0],contentHeight=size[1]); time.sleep(4); url('notchisland://open?tab=apps'); time.sleep(1.2); say(ui('press','^Open$')); time.sleep(1); shot('openapps-%dx%d'%size,PAGE)
        if size[0]==860: say('page',rows(24))
    start(expandedWidth=860,contentHeight=150); time.sleep(4); url('notchisland://open?tab=apps'); time.sleep(1.2); ui('press','^Open$'); time.sleep(.8)
    def spot(name):
        for l in ui('list').splitlines():
            c=l.split('\t')
            if len(c)>6 and c[3]==name: x,y=c[6].split(' ')[0].split(','); w,h=c[6].split(' ')[1].split('x'); return int(x)+int(w)//2,int(y)+int(h)//2,int(w),int(h)
    say('Foo Test is at',spot('Foo Test, open')); x,y,w,h=spot('Foo Test, open') or (W//2,90,60,60); mouse('move',x,y,.3); time.sleep(.6); shot('openapps-pointed',PAGE); say('with the pointer on it',[r for r in rows(30) if 'Foo' in r]); say(ui('press','^Quit Foo Test'))
    for i,wt in enumerate((.1,.3,.8)): time.sleep(wt); shot('openapps-quit-%d'%i,PAGE)
    say('Foo Test runs:',isup('Foo Test')); say(ui('press','^Calculator, open')); time.sleep(1); say('went to',front(),'island',run('./ui','windows',pid()).splitlines()[:2]); shot('openapps-went',PAGE)
    url('notchisland://open?tab=apps'); time.sleep(1.2); ui('press','^Open$'); time.sleep(.7); say(ui('press','^Hide All')); time.sleep(1.2); shot('openapps-hidden'); say(ui('press','^Quit All')); time.sleep(.5); shot('openapps-sure',PAGE); say('after one click Bar Maker runs:',isup('Bar Maker')); time.sleep(3.2); shot('openapps-unsure',PAGE); ui('press','^Quit All'); time.sleep(.6); say(ui('press','^Quit [0-9]')); time.sleep(3); shot('openapps-all',PAGE); say('after two: Bar Maker',isup('Bar Maker'),'TextEdit',isup('TextEdit'),'Calculator',isup('Calculator'),'Finder',isup('Finder'),'NotchIsland',bool(pid())); say('page',rows(20))
    run('rm','-rf','/Applications/Foo Test.app','/Applications/Bar Maker.app')
mark=lambda p: run('xattr','-p','com.apple.quarantine',p)
def about(app): i=app+'/Contents/Info.plist'; return run('defaults','read',i,'CFBundleShortVersionString')+' ('+run('defaults','read',i,'CFBundleVersion')+')' if os.path.exists(i) else 'not there'
def volumes(): return [v for v in os.listdir('/Volumes') if v!='NotchIsland' and not os.path.islink('/Volumes/'+v)]
if part=='install':
    # A disk image is opened, and one click puts the app in its place, as you would by hand.
    MADE='/tmp/made'; os.makedirs(MADE,exist_ok=True); DL=HOME+'/Downloads'; PLACE='/Applications/Foo Test.app'; run('rm','-rf',PLACE)
    def made(version,file=None,**more): return image(DL+'/'+(file or 'Foo-%s.dmg'%version),'Foo Test '+version,dummy('Foo Test','com.maker.FooTest',version,MADE,**more))
    for v in ('1.0','2.0','1.5'): made(v); say('image',v,os.path.getsize(DL+'/Foo-%s.dmg'%v)//1024,'KB, mark',mark(DL+'/Foo-%s.dmg'%v))
    start(expandedWidth=860,contentHeight=150); time.sleep(4)
    def openit(v,name,wait=14): run('open',DL+'/Foo-%s.dmg'%v); say(v,'card after',until(lambda:any('Foo Test' in r or r in ('Install','Update','Eject') for r in rows(12)),wait)); time.sleep(.9); shot('install-'+name,PAGE); say('   ',rows(10),'| volume',volumes(),'mark in there',mark('/Volumes/Foo Test %s/Foo Test.app'%v)[:60])
    def finish(name,what,sec=25):
        say(ui('press',what))
        for i,w in enumerate((.1,.25,.5)): time.sleep(w); shot('install-%s-going-%d'%(name,i),PAGE)
        say('   done after',until(lambda:any(r in ('Open','Done','Trash Image','Trash Original') for r in rows(60)),sec)); time.sleep(.7); shot('install-%s-done'%name,PAGE); say('   ',[r for r in rows(60) if r in ('Open','Done','Trash Image','Trash Original')]); say('   now there:',about(PLACE),'| mark',mark(PLACE)[:60],'| signature',run('codesign','--verify','--deep','--strict',PLACE) or 'fine','| volumes',volumes())
    openit('1.0','new'); finish('new','^Install$'); say(ui('press','^Open$')); say('opens:',until(lambda:isup('Foo Test'),8)); time.sleep(2); shot('install-first-start'); run('xattr','-dr','com.apple.quarantine',PLACE); run('pkill','-x','Foo Test'); time.sleep(1); mouse('escape')
    run('open','-a',PLACE); say('runs',until(lambda:isup('Foo Test'),12)); openit('2.0','update'); finish('update','^Update$'); say('   runs again:',until(lambda:isup('Foo Test'),8),'| trash',[x for x in os.listdir(HOME+'/.Trash') if 'Foo' in x]); say(ui('press','^Trash Image')); time.sleep(1.5); shot('install-trashed',PAGE); say('   image',there(DL+'/Foo-2.0.dmg')); time.sleep(3)
    made('2.0'); openit('2.0','same'); say(ui('press','^Eject')); time.sleep(3); say('   ejected:',volumes()); openit('1.5','older'); ui('press','^Eject'); time.sleep(3)
    # One that lies in Downloads, dropped on the notch.
    run('pkill','-x','Foo Test'); run('rm','-rf',PLACE); dummy('Foo Test','com.maker.FooTest','3.0',DL); import urllib.parse; url('notchisland://convert?file='+urllib.parse.quote(DL+'/Foo Test.app')); time.sleep(1.5); shot('install-ring',(W//2-430,0,860,420)); say('ring',rows(16)); finish('ring','^Install'); say(ui('press','^Trash Original')); time.sleep(1.5); say('   original',there(DL+'/Foo Test.app'))
    # Two apps, or an installer: none of our business, and the card says what it always said.
    image(DL+'/Two.dmg','Two Things',dummy('One','com.maker.One','1.0',MADE),dummy('Two','com.maker.Two','1.0',MADE)); run('open',DL+'/Two.dmg'); time.sleep(6); shot('install-two',PAGE); say('two apps',rows(8)); run('hdiutil','detach','/Volumes/Two Things')
    # This one itself: from the same maker, newer.
    if os.path.exists('NotchIsland-next.dmg'):
        say('own now',about(APP)); run('open','NotchIsland-next.dmg'); time.sleep(7); shot('install-own',PAGE); say('own',rows(10)); old=pid(); say(ui('press','^Update$')); say('another one runs after',until(lambda:pid() and pid()!=old,30)); time.sleep(4); shot('install-own-after'); say('own now',about(APP),'| mark',mark(APP)[:60],'| signature',run('codesign','--verify','--deep','--strict',APP) or 'fine','| volumes',volumes(),'| trash',[x for x in os.listdir(HOME+'/.Trash') if 'Notch' in x])
# What a browser writes on a download: where it was, and the page with the link.
def origin(file,*links):
    import plistlib; run('xattr','-wx','com.apple.metadata:kMDItemWhereFroms',plistlib.dumps(list(links),fmt=plistlib.FMT_BINARY).hex(),file); return run('xattr',file).split()
setting=lambda k: run('defaults','read',D,k)
if part=='news':
    # What's New, and its two switches: hold to quit, and updates that find out by themselves where they come from.
    B=os.environ.get('GITHUB_REF_NAME','zoo'); R=os.environ.get('GITHUB_REPOSITORY',''); DL=HOME+'/Downloads'; run('rm','-f',DL+'/NotchIsland-12.1.dmg')
    def news():
        quit(); [run('defaults','delete',D,k) for k in ('updateRepository','autoCheckUpdates','holdToQuit')]
        for k,v in {**BASE,'whatsNewSeen':'12.0','updateBranch':B}.items(): run('defaults','write',D,k,*(['-bool','YES' if v else 'NO'] if isinstance(v,bool) else ['-string',v]))
        run('open','-a',APP,'--stdout','shots/app.txt','--stderr','shots/app.txt')
    news(); time.sleep(2.2)
    for i in range(7): window('news-%d'%i); time.sleep(.5)
    time.sleep(4); window('news-rest'); say([l[:160] for l in ui('list').splitlines()][:20])
    say(ui('press','^Hold ⌘Q')); time.sleep(.8); window('news-hold'); say('hold to quit',setting('holdToQuit'))
    # Nothing in Downloads says where it's from: the page where it can be said opens, and the switch goes back.
    say(ui('press','^It updates itself')); time.sleep(3); shot('news-nowhere'); say('from',setting('updateRepository')[-60:],'| windows',[l.split('\t')[1:3] for l in run('./ui','windows',pid()).splitlines()])
    open(DL+'/NotchIsland-12.1.dmg','w').write('only its mark counts'); say('mark',origin(DL+'/NotchIsland-12.1.dmg','https://raw.githubusercontent.com/%s/%s/NotchIsland-12.1.dmg'%(R,B),'https://github.com/'+R))
    news(); time.sleep(5); say(ui('press','^It updates itself')); time.sleep(2.5); window('news-on'); say('from',setting('updateRepository'),'| on',setting('autoCheckUpdates')[-20:]); say(ui('press','^Continue')); time.sleep(1.5); shot('news-after')
    # The same from Settings.
    start(updateBranch=B,updateRepository=''); url('notchisland://settings?page=about'); time.sleep(2.5); say(ui('press','^Update source')); time.sleep(.6); say(ui('press','^Check Now')); say('found after',until(lambda:'Install & Relaunch' in ui('list'),20)); time.sleep(.8); window('news-about'); say('from',setting('updateRepository')); run('rm','-f',DL+'/NotchIsland-12.1.dmg')
if part=='edges':
    # Rows that go on to the side: whole where they end, fading where they go on, and even while they move.
    say('build',run('defaults','read',APP+'/Contents/Info.plist','CFBundleVersion')); files=[]; os.makedirs('/tmp/edges',exist_ok=True)
    for n in range(2):
        for f in sorted(os.listdir('ci/z')): t='/tmp/edges/'+('' if n==0 else 'another ')+f; run('cp','ci/z/'+f,t); files.append(t)
    for (w,h) in ((600,112),(820,140)):
        full(w,h,shelfItems=files); away()
        for n in range(10): subprocess.run('pbcopy',input=('https://example.com/page/%d'%n if n%4==1 else '#%06X'%(n*99999) if n%4==2 else 'Copied text number %d, long enough to fill its card'%n),text=True); time.sleep(.9)
        BOX=(W//2-w//2-40,0,w+80,h+80)
        def both(name,x,y):
            mouse('move',x,y,.15); time.sleep(.7); shot('edge-%d-%s-0'%(w,name),BOX)
            busy('%d %s while it moves'%(w,name),lambda:mouse('fingers',-150,0,1.4),2); time.sleep(.5); shot('edge-%d-%s-1'%(w,name),BOX); mouse('fingers',-3000,0,.6); time.sleep(1); shot('edge-%d-%s-2'%(w,name),BOX); mouse('fingers',3000,0,.6); time.sleep(1); shot('edge-%d-%s-3'%(w,name),BOX)
        for tab,x,y in (('shelf',-120,90),('clipboard',0,110),('apps',60,90)):
            url('notchisland://open?tab='+tab); time.sleep(1.4)
            if tab=='apps': say(ui('press','^All Apps')); time.sleep(1.2)
            both(tab,W//2+x,y)
        url('notchisland://open?tab=clipboard'); time.sleep(1.2); mouse('move',W//2-100,56,.15); time.sleep(.5); shot('edge-%d-chips-0'%w,BOX); mouse('fingers',-400,0,.5); time.sleep(.8); shot('edge-%d-chips-1'%w,BOX)
        # By its arrow.
        mouse('fingers',400,0,.5); mouse('move',W//2+60,112,.15); time.sleep(.6); say(ui('press','^Further right')); time.sleep(.9); shot('edge-%d-arrow'%w,BOX); url('notchisland://close'); time.sleep(1)
if part=='update':
    # It finds a newer one of itself on the net, fetches it, looks whether it's from the same maker, and starts again.
    B=os.environ.get('GITHUB_REF_NAME','zoo'); R=os.environ.get('GITHUB_REPOSITORY','')
    run('rm','-rf',APP); run('ditto','/Volumes/NotchIsland/NotchIsland.app',APP); say('own now',about(APP),'the page says',run('curl','-s','https://raw.githubusercontent.com/%s/%s/latest.json'%(R,B))[:300])
    start(expandedWidth=860,contentHeight=150,updateBranch=B,updateRepository=''); url('notchisland://settings?page=about'); time.sleep(2.5); window('update-empty'); say(ui('press','Update source')); time.sleep(.8); window('update-source')
    # One whose sum is wrong, and one that somebody else has signed: both stay out.
    for odd in ('wrong','foreign'):
        start(expandedWidth=860,contentHeight=150,updateBranch=B+'/'+odd,updateRepository=R,updateAskedFor=''); say(odd,'found after',until(lambda:any('Later' in r for r in rows(12)),45)); old=pid(); say(ui('press','^Update$')); time.sleep(.6); shot('update-%s-0'%odd,PAGE)
        say('   refused after',until(lambda:any('Try Again' in r for r in rows(12)),40)); time.sleep(.8); shot('update-%s-1'%odd,PAGE); say('   ',run('./ui','state',pid()).splitlines()[-1][:400],'| same one runs:',pid()==old,'| own now',about(APP),'| volumes',volumes())
    start(expandedWidth=860,contentHeight=150,updateBranch=B,updateRepository=R,updateAskedFor=''); say('found by itself after',until(lambda:any('Later' in r for r in rows(12)),45)); time.sleep(.8); shot('update-card',PAGE); say(rows(8)); url('notchisland://settings?page=about'); time.sleep(2); window('update-found'); old=pid(); say(ui('press','^Update$|^Install & Relaunch'))
    for i,w in enumerate((.3,.5,.8,1.2)): time.sleep(w); shot('update-going-%d'%i,PAGE)
    say('another one runs after',until(lambda:pid() and pid()!=old,60)); time.sleep(4); shot('update-after'); say('own now',about(APP),'| signature',run('codesign','--verify','--deep','--strict',APP) or 'fine','| trash',[x for x in os.listdir(HOME+'/.Trash') if 'Notch' in x],'| volumes',volumes())
if part=='markup':
    # Drawing on a picture with the real pointer, and what of it is in the file and on the clipboard.
    import shutil,urllib.parse as U
    M='/tmp/marks'; shutil.rmtree(M,True); os.makedirs(M); shutil.copy('ci/picture.png',M+'/Bank letter.png'); shutil.copy('ci/glass.png',M+'/Glass.png')
    for k in ('markStyle',): run('defaults','delete',D,k)
    def titled(): return [(l.split('\t')[1],[int(v) for v in l.split('\t')[2].split(',')]) for l in run('./ui','windows',pid()).splitlines() if l.split('\t')[3:4]==['0']]
    def box(): return (titled() or [('',[0,0,1020,680])])[0][1]
    AREA=[0,0,1,1]
    def measure():
        # (What's kept of the picture, as the app itself says. The pointer's area is 16 points larger on each side.)
        m=re.match(r'([-\d.]+),([-\d.]+) ([\d.]+)x([\d.]+)',ui('place','to draw on')); say('the picture lies at',m and m[0])
        if m: AREA[:]=[float(m[1])+16,float(m[2])+16,float(m[3])-32,float(m[4])-32]
    def at(a,b): return round(AREA[0]+a*AREA[2],1),round(AREA[1]+b*AREA[3],1)
    def go(a,b,s=.15): mouse('move',*at(a,b),s)
    def drag(*way,s=.45,shift=False):
        go(*way[0]); mouse('down')
        if shift: mouse('shift','down')
        for p in way[1:]: mouse('dragto',*at(*p),s)
        mouse('up')
        if shift: mouse('shift','up')
        time.sleep(.35)
    KEYS=dict(a=0,b=11,o=31,t=17,p=35,m=46,s=1,h=4)
    def tool(l): mouse('key',KEYS[l]); time.sleep(.25)
    def pic(n): away(); window('markup-'+n)
    def edit(f): url('notchisland://markup?file='+U.quote(M+'/'+f)); time.sleep(2.6); say('editor',titled()); measure()
    def things(): return [r.split('\t') for r in ui('list').splitlines()]
    def closeit(name,answer='Don.t Save'):
        mouse('escape'); time.sleep(.3); mouse('escape'); time.sleep(1); w=titled(); say(name,'asks' if len(w)>1 else 'closed',w)
        if len(w)>1: shot('markup-%s-asks'%name); say(ui('press',answer)); time.sleep(1); say('   now',titled())
    start(captureOpenAfter=False,shotDestination='file',expandedWidth=860,contentHeight=150)
    edit('Bank letter.png'); pic('00-open')
    say('tools',[r[3] for r in things() if len(r)>3][:40])
    drag((.72,.62),(.58,.36)); pic('01-arrow')
    tool('b'); drag((.06,.185),(.5,.25)); tool('o'); drag((.655,.19),(.945,.57)); pic('02-box-oval')
    tool('p'); drag((.07,.125),(.15,.135),(.25,.12),(.385,.13),s=.25); tool('m'); drag((.065,.557),(.535,.557)); drag((.065,.845),(.3,.845),shift=True); pic('03-pen-marker')
    tool('s')
    # (The second on the oval's line, the third on the marker's: a number goes where you click.)
    for p in ((.6,.24),(.655,.38),(.3,.845)): go(*p); mouse('click'); time.sleep(.45)
    pic('04-steps')
    tool('h'); drag((.245,.36),(.485,.412)); drag((.18,.42),(.41,.468)); pic('05-hidden')
    # An arrow can begin on a line drawn before. (Then it's taken back.)
    tool('a'); drag((.25,.557),(.33,.72)); pic('05-arrow-from-a-line'); mouse('key',6,'m'); time.sleep(.4)
    tool('t'); go(.52,.66); mouse('click'); time.sleep(.5); mouse('type','Pay by the 14th'); time.sleep(.4); window('markup-06-typing'); mouse('shift','down'); run('osascript','-e','tell application "System Events" to key code 36 using shift down'); mouse('shift','up'); mouse('type','or call us'); time.sleep(.4); window('markup-06-typing2'); mouse('key',36); time.sleep(.5); pic('07-words')
    # Taking hold of things again, whatever the tool.
    go(.6,.7); mouse('double'); time.sleep(.6); window('markup-08-again'); mouse('type','Pay by March 14'); mouse('key',36); time.sleep(.5); pic('08-again-done')
    tool('b'); go(.65,.49); mouse('click'); time.sleep(.4); pic('09-arrow-chosen'); drag((.58,.36),(.5,.3)); pic('10-tip-pulled'); drag((.61,.46),(.55,.56)); pic('11-moved')
    say(ui('press','^Blue$')); say(ui('press','^Large$')); time.sleep(.5); pic('12-blue-large')
    go(.275,.25); mouse('click'); time.sleep(.3); say(ui('press','^Filled$')); time.sleep(.3); pic('13-filled')
    # Words on it, then the box again, and a line: one click each.
    tool('t'); go(.3,.217); mouse('click'); time.sleep(.5); mouse('type','Hi there'); time.sleep(.3); window('markup-13-words-on-it'); mouse('key',36); time.sleep(.4); mouse('key',6,'m'); time.sleep(.3)
    tool('b'); go(.2,.845); mouse('click'); time.sleep(.4); pic('13-line-chosen'); go(.1,.217); mouse('click'); time.sleep(.4); pic('13-box-chosen'); mouse('key',124,'s'); mouse('key',125,'s'); time.sleep(.3); pic('14-nudged'); mouse('key',51); time.sleep(.5); pic('15-deleted')
    for i in range(3): mouse('key',6,'m'); time.sleep(.3)
    pic('16-undone'); mouse('key',6,'ms'); time.sleep(.4); pic('17-redone')
    x,y,w,h=box(); mouse('move',x+w-280-20-15,y+h-14-15,.2); mouse('down'); time.sleep(.6); window('markup-18-compared'); mouse('up'); time.sleep(.4)
    # How fast it follows the pointer.
    tool('p')
    def sampled(name,act,sec):
        p=subprocess.Popen(['./beat',pid(),str(sec)],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True); time.sleep(.2); act(); say(name,'|',p.communicate(timeout=sec+20)[0].strip().replace('\n',' ')[:300])
    if os.path.exists('beat'):
        sampled('drawing with the pen',lambda:drag(*[(.1+.08*i,.5+.25*(i%2)) for i in range(11)],s=.3),5); mouse('key',6,'m'); time.sleep(.3)
        tool('h'); sampled('pulling open a hiding place',lambda:drag((.1,.1),(.9,.9),(.3,.3),(.8,.95),s=.9),4); mouse('key',6,'m'); time.sleep(.3)
    film('markup-film',5,lambda:(tool('o'),drag((.1,.5),(.6,.95),s=1.2),mouse('key',6,'m')),tuple(box()))
    # The clipboard and the file hold the same.
    mouse('key',8,'m'); time.sleep(.5); window('markup-19-copied'); time.sleep(1.5); say('clipboard',mouse('clip','shots/markup-clip.bin'))
    mouse('key',1,'m'); time.sleep(2); pic('20-saved'); say('files',os.listdir(M)); saved=[f for f in os.listdir(M) if 'edited' in f]
    if saved: shutil.copy(M+'/'+saved[0],'shots/markup-saved.bin')
    # Turned and cropped, they go along.
    say(ui('press','^Crop$')); time.sleep(.6); say(ui('press','Turn right')); time.sleep(.8); pic('21-turned'); say(ui('press','^1:1$')); time.sleep(.6); pic('22-square'); say(ui('press','^Mark Up$')); time.sleep(.8); pic('23-square-marks'); measure(); tool('a'); drag((.85,.9),(.6,.6)); tool('t'); go(.2,.25); mouse('click'); time.sleep(.4); mouse('type','Here'); mouse('key',36); time.sleep(.5); pic('23-square-drawn')
    say(ui('press','^Size$')); time.sleep(.5); say(ui('press','^50%$')); time.sleep(.7); pic('24-half'); say(ui('press','^Mark Up$')); time.sleep(.6); mouse('key',1,'m'); time.sleep(2); saved=sorted([f for f in os.listdir(M) if 'edited' in f],key=lambda f:os.path.getmtime(M+'/'+f)); say('files',saved); saved and shutil.copy(M+'/'+saved[-1],'shots/markup-saved2.bin')
    # The smallest window.
    say(run('osascript','-e','tell application "System Events" to tell process "NotchIsland" to set size of window 1 to {820, 600}')); time.sleep(1); say(titled()); measure(); tool('b'); drag((.1,.55),(.5,.95)); pic('25-small'); say(ui('press','^Adjust$')); time.sleep(.5); pic('26-small-adjust'); say(ui('press','^Mark Up$')); time.sleep(.5)
    closeit('first')
    # See-through pictures stay so, and what's hidden is gone there, too.
    edit('Glass.png'); tool('h'); drag((.25,.4),(.85,.56)); tool('m'); drag((.15,.25),(.85,.25)); tool('a'); drag((.02,.95),(.3,.7)); pic('30-glass'); mouse('key',1,'m'); time.sleep(1.5)
    g=[f for f in os.listdir(M) if f.startswith('Glass (')]; say(g); g and shutil.copy(M+'/'+g[0],'shots/markup-glass.bin'); closeit('glass')
    # From the clipboard.
    say('copied',mouse('setclip','ci/picture.png')); time.sleep(2.5); url('notchisland://open?tab=clipboard'); time.sleep(2); shot('markup-40-clipboard',TOP)
    it=[r for r in things() if len(r)>6 and 'Picture' in r[3]]; say('item',it[:1])
    if it:
        m=re.match(r'(-?\d+),(-?\d+) (\d+)x(\d+)',it[0][6]); mouse('move',int(m[1])+int(m[3])/2,int(m[2])+int(m[4])/2,.3); time.sleep(.3); mouse('right'); time.sleep(.9); shot('markup-41-menu'); mouse('type','Mark'); time.sleep(.3); mouse('key',36); time.sleep(2.5); say('editor',titled()); measure(); tool('a'); drag((.5,.5),(.2,.2)); pic('42-from-clipboard'); mouse('key',1,'m'); time.sleep(2); say('downloads',[f for f in os.listdir(HOME+'/Downloads') if 'lipboard' in f]); closeit('clip')
    # Right after a screenshot.
    away(); url('notchisland://open?tab=capture'); time.sleep(2); say(ui('press','The whole screen')); time.sleep(2.2); shot('markup-50-card',TOP); say('card',[r[3:5] for r in things() if len(r)>4][:12]); time.sleep(.2); say(ui('press','^Mark up$')); time.sleep(2.5); shot('markup-51-opened'); say('editor',titled()); closeit('shot')
    url('notchisland://search'); time.sleep(1.2); mouse('type','annotate'); time.sleep(1.2); shot('markup-52-search'); mouse('key',36); time.sleep(3); say('from Search',titled()); closeit('search')
    url('notchisland://markup'); time.sleep(2.5); say('the last one',titled()); closeit('last')
    # One that macOS took itself, with its own keys. It lies on the Desktop, once the little picture in the corner has gone.
    desk=HOME+'/Desktop'; had=set(os.listdir(desk)); mouse('key',20,'ms'); say('macOS saved one after',until(lambda:set(os.listdir(desk))-had-{'.DS_Store'},14)); time.sleep(1); new=[f for f in set(os.listdir(desk))-had if not f.startswith('.')]; say(new,[run('xattr',desk+'/'+f).split('\n') for f in new])
    url('notchisland://markup'); time.sleep(3); say('the last one now',titled()); window('markup-54-of-macos'); closeit('mac')
    start(captureOpenAfter=True,shotDestination='file',expandedWidth=600,contentHeight=112); url('notchisland://open?tab=capture'); time.sleep(2); say(ui('press','The whole screen')); time.sleep(3); shot('markup-53-right-after'); say('by itself',titled())
if part=='sharp':
    # Small pictures of large ones, as sharp as they can be: the cover beside the notch and in the player, app icons in every size. (After part music.)
    full(600,112); away(); time.sleep(2); say('plays:',playing().get('title')); shot('sharp-closed',(W//2-200,0,400,60)); url('notchisland://open?tab=home'); time.sleep(2); shot('sharp-player',(W//2-340,0,680,170))
    for w,h in ((600,112),(1160,230)):
        full(w,h); url('notchisland://open?tab=apps'); time.sleep(1.5); ui('press','All Apps'); time.sleep(2); shot('sharp-apps-%d'%w,(W//2-w//2-40,0,w+80,h+70)); url('notchisland://close'); time.sleep(.6)
    url('notchisland://search'); time.sleep(1); mouse('type','te'); time.sleep(1.5); shot('sharp-search',(W//2-400,0,800,500)); mouse('key',53)
if part=='clips':
    # Copied pictures fill their cards at every size: a tiny one, a tall one, a wide one and a photo, beside a text and a colour. And a page that opens again has its pictures at once.
    say('build',run('defaults','read',APP+'/Contents/Info.plist','CFBundleVersion')); run('sips','-Z','24','ci/z/tall.png','--out','/tmp/tiny.png'); run('sips','-s','format','png','ci/z/photo.jpg','--out','/tmp/photo.png')
    files=[]; os.makedirs('/tmp/clips',exist_ok=True)
    for f in ('photo.jpg','second.jpg','tall.png','report.pdf'): run('cp','ci/z/'+f,'/tmp/clips/'+f); files.append('/tmp/clips/'+f)
    # (The history starts afresh with the app, so it's all copied again for every size.)
    def copy():
        for text in ('A line of text beside the pictures','#FF6A3D'): subprocess.run('pbcopy',input=text,text=True); time.sleep(1)
        for f in ('/tmp/photo.png','ci/picture.png','ci/z/tall.png','/tmp/tiny.png'): mouse('setclip',f); time.sleep(1.3)
    for w,h in ((460,100),(600,112),(820,140),(960,180),(1160,230)):
        full(w,h,shelfItems=files); copy(); away(); BOX=(W//2-w//2-40,0,w+80,h+80); url('notchisland://open?tab=clipboard'); time.sleep(2.2); shot('clips-%d'%w,BOX); say(w,[l.split('\t')[1:4] for l in ui('list').splitlines() if 'Picture' in l][:4])
        if w in (600,1160):
            url('notchisland://open?tab=shelf'); time.sleep(2.2); shot('clips-files-%d'%w,BOX); url('notchisland://close'); time.sleep(1.2); film('clips-again-%d'%w,4,lambda:url('notchisland://open?tab=shelf'),BOX); run('./frames','shots/clips-again-%d.mov'%w,'shots/clips-film-%d.png'%w,'1.1','2.5','14','2','1',t=80)
        url('notchisland://close'); time.sleep(.7)
    full(820,140); copy(); url('notchisland://open?tab=clipboard'); time.sleep(1.5); say(ui('press','^Search everything')); time.sleep(2); window('clips-window'); mouse('key',13,'m')
if part=='favs':
    # Names of apps: of a few favourites, far enough apart to be read, and in the list of all of them, in whole columns at every size.
    U='/System/Applications/Utilities/'; A='/System/Applications/'; say('build',run('defaults','read',APP+'/Contents/Info.plist','CFBundleVersion'))
    many=[A+'System Settings.app',U+'Activity Monitor.app',A+'Calculator.app',U+'System Information.app',A+'TextEdit.app',U+'Audio MIDI Setup.app',A+'Notes.app',U+'Disk Utility.app',U+'Terminal.app']
    for w,h in ((460,100),(600,112),(820,140),(1160,230)):
        for n in (3,5,7,9) if w in (600,820) else (9,):
            full(w,h,pinnedApps=many[:n]); away(); url('notchisland://open?tab=apps'); time.sleep(1.4); ui('press','^Favourites'); time.sleep(.9); shot('favs-%d-%d'%(w,n),(W//2-w//2-40,0,w+80,h+80))
        # (The pointer on one of nine: does what swells stay on its card?)
        mouse('move',W//2+w*.1,h*.5,.2); time.sleep(.6); shot('favs-swell-%d'%w,(W//2-w//2-40,0,w+80,h+80))
    x=W//2+40; mouse('move',x,100,.2); time.sleep(.5); shot('favs-swell',(W//2-450,0,900,220)); mouse('move',x+60,100,.2); time.sleep(.5); shot('favs-swell-2',(W//2-450,0,900,220))
    for w,h in ((460,100),(600,112),(700,100),(820,140),(960,180),(1160,230),(1300,400)):
        full(w,h); away(); url('notchisland://open?tab=apps'); time.sleep(1.4); ui('press','^All Apps'); time.sleep(1.2); shot('favs-all-%d'%w,(W//2-w//2-20,0,w+40,h+70))
if part=='tree':
    EDGE='/Applications/Microsoft Edge.app'; B='<title>%s</title><body>%s'
    for i,n in enumerate(('Epsilon chess','Zeta poems')): open('/tmp/edge%d.html'%i,'w').write(B%(n,n))
    run('open','-a',EDGE,'/tmp/edge0.html','/tmp/edge1.html'); time.sleep(8); p=run('pgrep','-x','Microsoft Edge').split('\n')[0]; tree=''
    for i in range(14):
        tree=run('./ui','tree',p,t=60)
        if tree.count('\n')>12: break
        time.sleep(3)
    open('shots/edge-tree.txt','w').write(tree); shot('edge'); say('edge',p,tree.count('\n'),'lines after',8+3*i,'s')
if part=='over':
    # The new one dragged over the old one while that still runs, as most people do it: what does Finder say?
    run('hdiutil','detach','-force','/Volumes/NotchIsland'); run('hdiutil','attach','ci/Trial.dmg'); start(); old=pid(); say('runs',old,about(APP))
    say('Finder:',run('osascript','-e','tell application "Finder" to duplicate item "NotchIsland.app" of disk "NotchIsland" to (path to applications folder) with replacing',t=40)); time.sleep(1); shot('over-script'); say('still runs',pid()==old,about(APP))
    # The same by hand: in the disk image's own window, from the app's icon to the one of Applications beside it.
    run('osascript','-e','tell application "Finder"\nclose every window\nactivate\nopen disk "NotchIsland"\nend tell'); time.sleep(2.5); shot('over-0')
    place=run('osascript','-e','tell application "Finder"\nset w to first window whose name is "NotchIsland"\nset p to position of item "NotchIsland.app" of w\nset q to position of item "Applications" of w\nset b to bounds of w\nreturn ((item 1 of p) as text) & "," & (item 2 of p) & "," & (item 1 of q) & "," & (item 2 of q) & "," & (item 1 of b) & "," & (item 2 of b)\nend tell'); say('icons at',place)
    try:
        x,y,X,Y,l,o=[int(float(v)) for v in place.split(',')]; mouse('move',l+x,o+28+y,.3); mouse('drag',X-x,Y-y,1.6)
        for i in range(1,4):
            time.sleep(2.5); shot('over-%d'%i); say('asked:',[l for l in run('./ui','tree',run('pgrep','-x','Finder').split('\n')[0],'6',t=30).splitlines() if 'MenuItem' not in l and ('NotchIsland' in l or 'eplace' in l or 'open' in l)][:12])
            mouse('key',36)
    except ValueError: pass
    say('in the end: runs',pid(),'was',old,about(APP))
if part=='icons':
    # How macOS draws the app's icon: the old file, the new file, and the new one with its layers (three ways), on a light and a dark ground.
    import plistlib,glob
    K='ci/icons/'; say(run('swiftc','-O',K+'show.swift','-o','show',t=120)[-300:])
    def made(x):
        try: return [int(v) for v in run('defaults','read',x+'/Contents/Info','CFBundleShortVersionString').split('.')]
        except ValueError: return [0]
    X=sorted(set(os.path.realpath(x) for x in glob.glob('/Applications/Xcode*.app')),key=made); say('Xcodes',[(os.path.basename(x),made(x)) for x in X]); xc=X[-1]; V=sorted(d for d in os.listdir(K) if os.path.isdir(K+d)); apps=[]
    T=xc+'/Contents/Applications/Icon Composer.app/Contents/Executables/ictool'; say('tool',os.path.exists(T),run(T,'--help')[:1200])
    def app(name,icns,car=None):
        b='/Applications/Icons/'+name+'.app'; os.makedirs(b+'/Contents/MacOS'); os.makedirs(b+'/Contents/Resources'); run('cp','dummy',b+'/Contents/MacOS/run'); run('cp',icns,b+'/Contents/Resources/AppIcon.icns')
        i={'CFBundleIdentifier':'com.maker.icon'+re.sub('[^a-z]','',name.lower()),'CFBundleName':name,'CFBundleExecutable':'run','CFBundlePackageType':'APPL','CFBundleShortVersionString':'1.0','CFBundleVersion':str(int(time.time())),'CFBundleIconFile':'AppIcon','LSMinimumSystemVersion':'12.0'}
        if car: run('cp',car,b+'/Contents/Resources/Assets.car'); i['CFBundleIconName']='AppIcon'
        plistlib.dump(i,open(b+'/Contents/Info.plist','wb')); run('codesign','-s','-','--force',b); run('/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister','-f',b); apps.append(b)
    app('Old',K+'old.icns'); app('New',K+'new.icns')
    for v in V:
        os.makedirs('shots/car-'+v,exist_ok=True); say(v,run('env','DEVELOPER_DIR='+xc+'/Contents/Developer','bash',K+'compile.sh',os.path.abspath(K+v+'/AppIcon.icon'),os.path.abspath('shots/car-'+v),t=150)[-700:])
        c='shots/car-'+v+'/Assets.car'
        if os.path.exists(c): app('Layers '+v,K+'new.icns',c); say(run('xcrun','assetutil','--info',c)[:900] if v==V[0] else os.path.getsize(c))
        p=[]
        for r in ('Default','Dark','ClearLight','ClearDark','TintedLight','TintedDark'):
            f='/tmp/ic-%s-%s.png'%(v,r); say(v,r,run(T,K+v+'/AppIcon.icon','--export-preview','macOS',r,'412','412','1','-45',f,t=60)[-200:])
            if not os.path.exists(f): say(run(T,K+v+'/AppIcon.icon','--export-image','--output-file',f,'--platform','macOS','--rendition',r,'--width','412','--height','412','--scale','1',t=60)[-200:])
            if os.path.exists(f): p.append(f)
        if p: say(run('./show',S('icons-looks-'+v),'206',*p))
    time.sleep(3); say(run('./show',S('icons-macos'),'256',*apps))
    run('osascript','-e','tell application "Finder"\nactivate\nopen POSIX file "/Applications/Icons"\nset w to front Finder window\nset current view of w to icon view\nset bounds of w to {120, 120, 1120, 560}\nset icon size of icon view options of w to 128\nset arrangement of icon view options of w to arranged by name\nend tell'); time.sleep(3); shot('icons-finder',(120,120,1000,440))
if part=='polish':
    # The pages of the settings that were tidied up last, and the ready-made sizes: which one is marked, and does choosing one change the island?
    say('build',run('defaults','read',APP+'/Contents/Info.plist','CFBundleVersion')); start(expandedWidth=820,contentHeight=140)
    size=lambda: run('defaults','read',D,'expandedWidth')+' x '+run('defaults','read',D,'contentHeight')
    marked=lambda: [l.split('\t')[1:5] for l in ui('list').splitlines() if re.search(r'\t(Small|Standard|Large|Huge|Custom)\t',l)]
    for g in ('home','permissions','tabs','activities','desk','performance','about','appearance'):
        url('notchisland://settings?page='+g); time.sleep(1.3)
        if g=='home': run('osascript','-e','tell application "System Events" to tell process "NotchIsland" to set size of window 1 to {900, 860}'); time.sleep(.6)
        window('p-'+g)
    say('marked',marked())
    for n in ('Large','Small','Huge','Standard'): r=ui('press','^%s$'%n)[-60:]; time.sleep(.9); say(n,r,size(),marked())
    start(expandedWidth=700,contentHeight=150); url('notchisland://settings?page=appearance'); time.sleep(1.5); window('p-own'); say('of its own',size(),marked()); say(ui('press','^Small$')[-60:]); time.sleep(.9); window('p-own-small'); say('then',size(),marked())
if part in ('clicked','clickedold'):
    # The settings used by hand: every row of the list clicked, then several quickly one after another, then the arrow keys. The page has to be the one that's marked, and the mark has to come before the page. (`clickedold`: the same with the older app, ci/old.dmg.)
    if part=='clickedold': quit(); run('mkdir','-p','/tmp/old'); run('hdiutil','attach','-nobrowse','-mountpoint','/tmp/old','ci/old.dmg'); run('rm','-rf',APP); run('ditto','/tmp/old/NotchIsland.app',APP)
    o='old-' if part=='clickedold' else ''; t0=time.time(); at=lambda: '%5.1f'%(time.time()-t0)
    say('build',run('defaults','read',APP+'/Contents/Info.plist','CFBundleVersion'),'cores',os.cpu_count(),'load',os.getloadavg()); start(expandedWidth=820,contentHeight=140); url('notchisland://settings?page=home'); time.sleep(2)
    say('size:',run('osascript','-e','tell application "System Events" to tell process "NotchIsland" to set size of (first window whose name contains "Settings") to {900, 860}','-e','tell application "System Events" to tell process "NotchIsland" to set position of (first window whose name contains "Settings") to {300, 40}')); time.sleep(.6)
    mouse('move',420,300,.2); over()
    def spots():
        out=[]
        for l in ui('spots').splitlines():
            p=l.split('\t')
            if len(p)==2 and ' ' in p[1]: a,b=p[1].split(' '); x,y=[int(v) for v in a.split(',')]; w,h=[int(v) for v in b.split('x')]; out.append((p[0],x,y,w,h))
        return out
    subjects=['Overview','Permissions','Look','Modules','Live Activities','Mouse & Keys','Music','Files & Convert','Clipboard','Time & Weather','Voice & Shortcuts','Capture & Camera','Window Snap','Code & Jobs','Lock Screen','Desk Display','Paper & Breaks','General']
    def side(): return {t:(x+w/2,y+h/2) for t,x,y,w,h in spots() if x<300+214 and t in subjects}
    def head():
        # (Only the page itself; the island hangs from the top of the screen.)
        s=[(y,t) for t,x,y,w,h in spots() if x>=300+200 and 40<=y<40+150 and h<90]; return next((n for n in subjects if any(t.startswith(n) for y,t in s)),'Overview' if any(t=='NotchIsland' for y,t in s) else [t[:30] for y,t in sorted(s)][:3])
    def click(at,settle=0): mouse('move',at[0],at[1],.06); mouse('click'); time.sleep(settle)
    mouse('key',125); time.sleep(1.5); say(at(),'just opened, one down →',head(),'| the keyboard is with:',ui('focus'))
    rows=side(); say(at(),len(rows),'rows',[n for n in subjects if n not in rows]); wrong=[]
    for n in subjects[::-1]:
        if n not in rows: continue
        b=subprocess.Popen(['./beat',pid(),'1.5'],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True); time.sleep(.2); click(rows[n]); r=b.communicate(timeout=60)[0]; m=re.search(r'longest (\d+) ms',r); h=head()
        if h!=n: wrong.append((n,h))
        say(at(),'%-18s longest %5s ms | page'%(n,m[1] if m else '?'),h)
    say('wrong pages:',wrong)
    for n in ('Look','General','Clipboard'):
        click(rows[n])
        for k,w in enumerate((.2,.6,1.6)): time.sleep(w); window(o+'after-%s-%d'%(n,k))
        say(at(),n,'→',head())
    for k,burst in enumerate((['Look','Modules','Live Activities','Mouse & Keys','Music'],['General','Desk Display','Lock Screen','Clipboard'],['Lock Screen','Desk Display'])):
        for n in burst: click(rows[n])
        time.sleep(2.5); say(at(),'quickly',burst,'→',head()); window(o+'quick-%d'%k)
    click(rows['Overview'],1); say('the keyboard is with:',ui('focus'))
    for k in range(9): mouse('key',125)
    time.sleep(2.5); say(at(),'nine times down →',head(),'| the keyboard is with:',ui('focus')); window(o+'down-9')
    for k in range(4): mouse('key',126); time.sleep(.25)
    time.sleep(2); say(at(),'four up →',head()); window(o+'up-4')
    WIN=(300,40,900,860); click(rows['Overview'],1)
    film(o+'rows',6,lambda:[click(rows[n],1.3) for n in ('Look','Desk Display','General')],WIN); strip(o+'rows',nth=(0,1,2,3),seconds=.7,count=14,cols=5,scale='0.42',lead=.08)
    # The tabs of a page, and the search field.
    click(rows['General'],1.2); say(ui('press','^About$')); time.sleep(1.2); say(at(),'tab About →',head()); window(o+'tab-about'); say(ui('press','^General$')); time.sleep(1.2); say(at(),'tab General →',head())
    mouse('key',3,'m'); time.sleep(.5); mouse('type','teleprompter'); time.sleep(1.8); say(at(),'⌘F teleprompter →',head()); window(o+'searched')
if part=='paneled':
    # How long the main thread takes while the settings are used: every page opened for the first time and once more, and everything that redraws a lot on the heavy ones. Each slow step leaves a sample of what it did.
    say('build',run('defaults','read',APP+'/Contents/Info.plist','CFBundleVersion')); start(expandedWidth=820,contentHeight=140); url('notchisland://settings?page=home'); time.sleep(2)
    run('osascript','-e','tell application "System Events" to tell process "NotchIsland" to set size of window 1 to {900, 860}'); time.sleep(.6); slow=[]
    def step(name,act,sec=1.6,keep=250):
        f='/tmp/sample-%s.txt'%re.sub(r'[^a-zA-Z0-9]+','-',name); s=subprocess.Popen(['sample',pid(),str(sec),'10','-mayDie','-file',f],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL); time.sleep(.1)
        b=subprocess.Popen(['./beat',pid(),str(sec)],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True); time.sleep(.2); act(); r=b.communicate(timeout=60)[0]; s.wait(60); m=re.search(r'longest (\d+) ms, over 100 ms: (\d+) \(([\d.]+) s',r)
        say('%-26s longest %5s ms, over 100 ms: %s times, %s s in all'%(name,m[1],m[2],m[3]) if m else name+' ? '+r[:200])
        if m and int(m[1])>=keep: run('cp',f,'shots/'); slow.append(name)
    every=['permissions','appearance','animation','gestures','tabs','activities','media','convert','clipboard','widgets','world','actions','capture','mirror','dropSnap','code','lock','paper','general','integrations','performance','about','desk']
    def page(g): url('notchisland://settings?page='+g)
    for g in every: step('first '+g,lambda: page(g))
    for g in ('home','desk','paper','lock','appearance','desk'): step('again '+g,lambda: page(g),1.3)
    # On the Desk Display page: another face, a face switched off and on, the size pulled along.
    def rows(): return [l.split('\t') for l in ui('list').splitlines() if l.count('\t')>=6]
    def middle(r): x,y=[int(v) for v in r[6].split(' ')[0].split(',')]; w,h=[int(v) for v in r[6].split(' ')[1].split('x')]; return x+w/2,y+h/2
    b=rows(); say(len(b),'things on the page',[r[1:4] for r in b if r[1] in ('CheckBox','Switch','Slider')][:14])
    t=next((r for r in b if r[1] in ('CheckBox','Switch') and 'Clock' in r[3]),None)
    if t: p=middle(t); step('pick another face',lambda:(mouse('move',p[0]-20,p[1]-60,.15),mouse('click'))); window('desk-picked'); step('face off',lambda: ui('press',t[3])); step('face on',lambda: ui('press',t[3]))
    for g in ('desk','paper'):
        page(g); time.sleep(1.2); mouse('move',W/2+150,H/2,.1)
        step('wheel on '+g,lambda: mouse('fingers',0,-900,.8),2.2); step('wheel back on '+g,lambda: mouse('fingers',0,900,.8),2.2)
    say('slow:',slow)

# ---- Version 13 ----
import threading,http.server,plistlib
NEW='tools workspaces mail passwords news house habits'.split(); EVERY+=NEW
def box13(**d):
    # The settings of the new tools, as the app keeps them.
    run('defaults','write',D,'toolbox','-data',json.dumps(d).encode().hex())
class Home(http.server.BaseHTTPRequestHandler):
    # A house to switch: answers like Home Assistant.
    things={k:dict(entity_id=k,state=s,attributes=dict(friendly_name=n,**x)) for k,n,s,x in (('light.sofa','Sofa Lamp','on',dict(brightness=180)),('light.kitchen','Kitchen Ceiling Lights','off',{}),('switch.coffee','Coffee Machine','on',{}),('climate.living','Living Room','heat',dict(current_temperature=21.5)),('cover.bed','Bedroom Blinds','open',{}),('scene.film','Film Night','x',{}),('lock.door','Front Door','locked',{}),('media_player.tv','Television','playing',{}),('fan.office','Office Fan','off',{}))}
    asked=[]
    def log_message(self,*a): pass
    def answer(self,x): b=json.dumps(x).encode(); self.send_response(200 if self.headers.get('Authorization')=='Bearer secret' or True else 401); self.send_header('Content-Type','application/json'); self.send_header('Content-Length',str(len(b))); self.end_headers(); self.wfile.write(b)
    def do_GET(self): self.answer(list(self.things.values()))
    def do_POST(self):
        d=json.loads(self.rfile.read(int(self.headers.get('Content-Length',0))) or '{}'); self.asked.append((self.path,d)); t=self.things.get(d.get('entity_id'))
        if t: t['state']='on' if 'turn_on' in self.path else 'off' if 'turn_off' in self.path else t['state']
        self.answer([])
def house(): threading.Thread(target=http.server.ThreadingHTTPServer(('127.0.0.1',8123),Home).serve_forever,daemon=True).start()
DAY=time.strftime('%Y-%m-%d')
U=lambda n:'00000000-0000-0000-0000-%012d'%n
FULL=dict(homeAddress='127.0.0.1:8123',homeFavourites=['switch.coffee'],projects=['Website for the Bakery','Accounts'],rates=[] if False else {'Accounts':80},
    habits=[dict(id=U(1),name='Water',symbol='drop.fill',goal=8,days={DAY:5}),dict(id=U(2),name='Stretch',symbol='figure.flexibility',goal=3,days={DAY:3}),dict(id=U(3),name='Read',symbol='book.fill',goal=1,days={})],
    workspaces=[dict(id=U(4),name='Writing',symbol='book.fill',places=[dict(app='com.apple.TextEdit',title='',frame=[[40,60],[500,400]],screen=[[0,0],[W,H]])],apps=['com.apple.Safari'],shortcut='',output='',input='',hidesOthers=True),
                dict(id=U(5),name='Calls & Planning',symbol='video.fill',places=[],apps=['com.apple.FaceTime','com.apple.iCal','com.apple.Notes','com.apple.Safari','com.apple.reminders','com.apple.mail','com.apple.Music'],shortcut='',output='',input='',hidesOthers=False)])
def side(name):
    # (Some modules have the same name as a page: the one in the side menu is below the row of modules.)
    for l in ui('list').splitlines():
        r=l.split('\t'); m=re.match(r'(-?\d+),(-?\d+) ',r[-2]) if len(r)>6 else None
        if m and r[3]==name and int(m.group(2))>36: return ui('press',r[0])
    return 'none: '+name
def errors13():
    say('app says:',run('sh','-c','tail -n 12 shots/app.txt')[-900:])
if part in ('pages13','pages13b'):
    house(); BOX=(W//2-620,0,1240,300)
    for w,h in (((820,140),(600,112)) if part=='pages13' else ((1160,230),(460,100))):
        quit(); box13(**FULL); full(w,h); away()
        for tab in NEW:
            url('notchisland://open?tab='+tab); time.sleep(2.2 if tab in ('news','house') else 1.1)
            sides=dict(tools=['Screen','Text','Files','Displays','Network'],passwords=['New One','Vault','Codes'],news=['Markets','News'],habits=['Hours','Habits']).get(tab,[''])
            for s in sides:
                if s: r=side(s); time.sleep(3 if s in ('Network','Markets') else .9); 'pressed' in r or say('no',s,'in',tab,r[:80])
                shot('p%d-%s-%s'%(w,tab,s.replace(' ','')),BOX)
        url('notchisland://open?tab=system'); time.sleep(.8); ui('press','^Equaliser$'); time.sleep(.8); shot('p%d-equaliser'%w,BOX)
        url('notchisland://modules'); time.sleep(1); shot('p%d-modules'%w,BOX); url('notchisland://close'); time.sleep(.6); say('pages at',w,h,'| memory',mem(),'MB')
    if part=='pages13':
        for p in ('typing','helpers','secrets','online'): url('notchisland://settings?page='+p); time.sleep(1.6); window('set-'+p)
    idle('closed'); errors13()
if part in ('tools13','tools13b'):
    # Every tile once. What comes up is photographed, then sent away again.
    box13(**FULL); start(shelfItems=[os.path.abspath('ci/picture.png')]); run('open','-a','TextEdit','ci/prepare.sh'); time.sleep(2)
    subprocess.run('pbcopy',input='# Title\n\nSome **bold** words',text=True); time.sleep(1); subprocess.run('pbcopy',input='# Title\n\nSome bold words, changed',text=True); time.sleep(1)
    def press(page,name,keep=False):
        before=run('./ui','windows',pid()).count('\n'); url('notchisland://open?tab=tools'); time.sleep(1); side(page); time.sleep(.6); r=ui('press','^%s$'%name); time.sleep(2.2); alive=bool(pid())
        answer(); shot('t-'+name.replace(' ','')); say('%-14s %s | alive %s | windows %d → %d'%(name,r[:60].replace('\n',' '),alive,before,run('./ui','windows',pid()).count('\n')))
        if not alive: run('open','-a',APP); time.sleep(4); return
        if keep: url('notchisland://open?tab=tools'); time.sleep(.9); ui('press','^%s$'%name); time.sleep(.6)
        mouse('move',W/2+40,H*.6,.1); mouse('move',W/2+60,H*.62,.1)
        for i in range(2): mouse('escape'); time.sleep(.25)
        if mouse('front')=='NotchIsland' : mouse('key',13,'m'); time.sleep(.4)
        url('notchisland://close'); run('open','-a','TextEdit'); time.sleep(.6)
    for page,names in ((('Screen',['Measure','Long Shot','Which Font','Colours','Float Window','Camera Bubble','Show Keys','Dim Others','Trim Film','Zoom Clicks']),) if part=='tools13' else (('Text',['Writing','Count Words','Synonyms','Compare','Scratchpad','To Markdown','To Rich Text','Captions','Meeting Notes','App Shortcuts']),('Files',['Rename','Free Up Space','Checksum','Encrypt','Clean Photos','Share Link','Save from Link','Phone','Eject All']))):
        for n in names: press(page,n,keep=n in ('Camera Bubble','Show Keys','Dim Others','Captions','Meeting Notes'))
    say('memory',mem(),'MB'); idle('after all tools'); errors13()
if part=='up13':
    # From 12.1, as people have it, to this version: its own updater finds it, fetches it and starts it, and what was set stays set.
    B=os.environ.get('GITHUB_REF_NAME','probe'); R=os.environ.get('GITHUB_REPOSITORY','')
    quit(); run('mkdir','-p','/tmp/old'); run('hdiutil','attach','-nobrowse','-mountpoint','/tmp/old','ci/old.dmg'); run('rm','-rf',APP); run('ditto','/tmp/old/NotchIsland.app',APP); before=about(APP)
    say('before',before,'the page says',run('curl','-s','https://raw.githubusercontent.com/%s/%s/latest.json'%(R,B))[:260])
    start(expandedWidth=900,contentHeight=150,whatsNewSeen='12.1',updateBranch=B,updateRepository=R,updateAskedFor=''); say('found after',until(lambda:any('Later' in r for r in rows(12)),45)); time.sleep(.8); shot('up-card',PAGE); old=pid(); say(ui('press','^Update$'))
    say('another one runs after',until(lambda:pid() and pid()!=old,90)); time.sleep(6); shot('up-after'); say('now',about(APP),'| signature',run('codesign','--verify','--deep','--strict',APP) or 'fine','| width kept',run('defaults','read',D,'expandedWidth'),'| may use other apps:',run('./ui','list',pid())[:80].replace('\n',' ')); errors13()
if part=='calm13':
    # Why the closed island isn't quite still after the smallest size: how much it uses after every page, and a sample of it.
    house(); box13(**FULL)
    for w,h in ((460,100),(820,140)):
        full(w,h); away(); idle('just started %d'%w)
        for tab in NEW+['system']:
            url('notchisland://open?tab='+tab); time.sleep(2); url('notchisland://close'); time.sleep(1.5); idle('closed after '+tab,4)
        url('notchisland://modules'); time.sleep(1); url('notchisland://close'); time.sleep(.6); idle('closed after modules',4); run('sample',pid(),'4','-file','shots/calm-%d.txt'%w,t=40); time.sleep(8); idle('a while later')
if part=='mend13':
    # Checksums, duplicates and the floating window, each against the truth.
    d=os.path.expanduser('~/Documents/twins'); os.makedirs(d,exist_ok=True)
    for n,t in (('one.txt','same words '*9000),('two.txt','same words '*9000),('other.txt','other word '*9000)): open(d+'/'+n,'w').write(t)
    f=os.path.abspath('ci/picture.png'); truth=run('shasum','-a','256',f).split()[0]; box13(**FULL); start(shelfItems=[f]); run('open','-a','TextEdit','ci/prepare.sh'); time.sleep(2)
    def tool(page,name): url('notchisland://open?tab=tools'); time.sleep(1); side(page); time.sleep(.6); return ui('press','^%s$'%name)[:50]
    subprocess.run('pbcopy',input='nothing',text=True); tool('Files','Checksum'); time.sleep(1.5); shot('m-sum',TOP); say(ui('press','^Copy$')[:40]); time.sleep(.5); say('checksum right:',run('pbpaste').strip()==truth or run('pbpaste')[:70])
    subprocess.run('pbcopy',input=truth,text=True); time.sleep(.5); tool('Files','Checksum'); time.sleep(1.5); shot('m-sum-same',TOP)
    subprocess.run('pbcopy',input='0'*64,text=True); time.sleep(.5); tool('Files','Checksum'); time.sleep(1.5); shot('m-sum-other',TOP)
    url('notchisland://close'); run('open','-a','TextEdit'); time.sleep(1); tool('Screen','Float Window'); answer(); time.sleep(2); url('notchisland://close'); time.sleep(.8); shot('m-float1'); mouse('type','Z'); mouse('type','Z'); mouse('key',36); time.sleep(1.5); shot('m-float2')
    say('floating:',run('./ui','windows',pid())); idle('with a floating window'); tool('Screen','Float Window'); time.sleep(1); url('notchisland://close'); say('after closing it:',run('./ui','windows',pid())); idle('after closing it')
    for i in range(2):
        run('hdiutil','create','-size','20m','-fs','HFS+','-volname','Stick Test','shots/stick%d.dmg'%i,t=60); run('hdiutil','attach','shots/stick%d.dmg'%i,t=60); url('notchisland://open?tab=tools'); time.sleep(1); side('Displays'); time.sleep(1 if i==0 else 6); say(ui('press','^Eject Stick Test')[:60]); t=time.time(); say('ejected:',until(lambda:not os.path.exists('/Volumes/Stick Test'),15),'after %.1f s'%(time.time()-t)); time.sleep(.6); shot('m-eject%d'%i,TOP); url('notchisland://close'); time.sleep(1); run('hdiutil','detach','/Volumes/Stick Test','-force'); run('rm','shots/stick%d.dmg'%i)
    tool('Files','Free Up Space'); time.sleep(2); mouse('key',5,'ms'); time.sleep(1.2); subprocess.run('pbcopy',input=d,text=True); mouse('key',9,'m'); time.sleep(.6); mouse('key',36); time.sleep(1.2); mouse('key',36); time.sleep(4); shot('m-twins'); errors13()
if part=='works13':
    house(); sets=dict(FULL,expands=True,snippets=[dict(id=U(8),trigger=';hi',text='Hello from {date}{cursor}!')],hyperKey=True,logsSensors=True); box13(**sets); start()
    def text(): return run('osascript','-e','tell application "TextEdit" to get text of document 1')
    run('osascript','-e','tell application "TextEdit" to make new document',t=40); run('osascript','-e','tell application "TextEdit" to activate'); time.sleep(1.5)
    mouse('type',';'); mouse('type','h'); mouse('type','i'); time.sleep(1.2); mouse('type','X'); time.sleep(.4); say('text shortcut:',repr(text()))
    say('caps lock is now:',run('hidutil','property','--get','UserKeyMapping')[:200].replace('\n',' '))
    # Lights
    url('notchisland://open?tab=house'); time.sleep(2.5); say(ui('press','Kitchen')[:60]); time.sleep(.8); say(ui('press','Film Night')[:60]); time.sleep(.8); say('the house heard:',Home.asked)
    # Habits and hours
    url('notchisland://open?tab=habits'); time.sleep(1); side('Habits'); time.sleep(.5); say(ui('press','^Read')[:60]); time.sleep(.6); side('Hours'); time.sleep(.6); say(ui('press','Start the clock')[:60]); time.sleep(2.2); shot('w-hours',TOP)
    # Workspaces
    url('notchisland://open?tab=workspaces'); time.sleep(1); say(ui('press','Writing')[:60]); time.sleep(5); shot('w-workspace'); say('windows of TextEdit:',run('./ui','windows',run('pgrep','-x','TextEdit').split('\n')[0])[:200])
    # Secrets aren't kept
    subprocess.run('pbcopy',input='4111 1111 1111 1111',text=True); time.sleep(1.5); subprocess.run('pbcopy',input='just words',text=True); time.sleep(1.5); url('notchisland://open?tab=clipboard'); time.sleep(1); say('card kept:','4111' in ui('list'),'| words kept:','just words' in ui('list'))
    # New password
    url('notchisland://open?tab=passwords'); time.sleep(.9); side('New One'); time.sleep(.6); say(ui('press','^Copy$')[:50]); time.sleep(.5); p=run('pbpaste'); say('password of',len(p),'letters'); time.sleep(31); say('gone after 30 s:',run('pbpaste')=='')
    # A drive
    run('hdiutil','create','-size','20m','-fs','HFS+','-volname','Stick Test','shots/stick.dmg',t=60); run('hdiutil','attach','shots/stick.dmg',t=60); url('notchisland://open?tab=tools'); time.sleep(1); side('Displays'); time.sleep(2); shot('w-drive',TOP); say(ui('press','^Eject Stick Test')[:60]); time.sleep(4); say('ejected:',not os.path.exists('/Volumes/Stick Test')); run('rm','shots/stick.dmg')
    # The phone's page
    url('notchisland://open?tab=tools'); time.sleep(.9); side('Files'); time.sleep(.6); ui('press','^Phone$'); time.sleep(2.5); shot('w-phone')
    ports=[l.split(':')[-1].split()[0] for l in run('lsof','-nP','-iTCP','-sTCP:LISTEN','-a','-p',pid()).splitlines() if 'LISTEN' in l]; say('listening at',ports)
    for q in ports: say('without the word:',run('curl','-s','-m','4','-o','/dev/null','-w','%{http_code}','http://127.0.0.1:%s/'%q))
    say(ui('windows').replace('\t',' ')[:200])
    # DNS
    url('notchisland://open?tab=tools'); time.sleep(.9); side('Network'); time.sleep(5); shot('w-network',TOP); say('dns now:',run('networksetup','-getdnsservers','Ethernet')[:80])
    for r in ('tree',): pass
    busy('tiles',lambda:[(side('Screen'),time.sleep(.3),side('Text'),time.sleep(.3),side('Files')) for i in range(2)],4)
    quit(); time.sleep(1); say('caps lock after quitting:',run('hidutil','property','--get','UserKeyMapping')[:120].replace('\n',' ')); errors13()
if part=='film13':
    house(); box13(**FULL); start(); away(); url('notchisland://open?tab=tools'); time.sleep(1.5)
    film('pages',6,lambda:[(side(s),time.sleep(.7)) for s in ('Text','Files','Displays','Screen')]); strip('pages',nth=[0,1],count=15)
    busy('seven modules',lambda:[(url('notchisland://open?tab='+t),time.sleep(.45)) for t in NEW],5)
    url('notchisland://open?tab=news'); time.sleep(3); film('swap',5,lambda:[(url('notchisland://open?tab='+t),time.sleep(.8)) for t in ('habits','workspaces','house','tools')]); strip('swap',nth=[0,1,2],count=15)

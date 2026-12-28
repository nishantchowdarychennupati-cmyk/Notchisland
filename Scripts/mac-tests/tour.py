import subprocess,sys,time,os,re,json
APP='/Applications/NotchIsland.app'; BIN=APP+'/Contents/MacOS/NotchIsland'; D='local.notchisland.app'; HOME=os.path.expanduser('~')
def run(*a,t=25):
    try: r=subprocess.run([str(x) for x in a],capture_output=True,text=True,timeout=t); return (r.stdout+r.stderr).strip()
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
BASE=dict(hasLaunchedBefore=True,sizeIsTrue=True,whatsNewSeen='11.3',floatingPill=False,weatherUseLocation=False,weatherCity='Lisbon',weatherEnabled=True,pretendNotch='190x34',tidyRow=True,pretendCamera=True)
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
part=sys.argv[1]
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
    # as an update goes: the old one is running with music on, then the new one takes its place
    run('open','-a','Music','ci/song.m4a'); time.sleep(4); run('osascript','-e','tell application "Music" to play')
    quit(); run('rm','-rf',APP); run('cp','-R','/tmp/old/NotchIsland.app','/Applications/'); start(); url('notchisland://open?tab=home'); time.sleep(5); url('notchisland://close'); shot('swap-old')
    quit(); run('rm','-rf',APP); run('cp','-R','/Volumes/NotchIsland/NotchIsland.app','/Applications/'); start(); url('notchisland://open?tab=home'); time.sleep(6); shot('swap-new'); n=len(ui('list').splitlines()); say('after the update the island answers:',n)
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

# On the Mac: every recipe on every file it fits, one report line each.
import subprocess,sys,os,time,shutil,json,concurrent.futures as F
B=sys.argv[1]; os.makedirs('w',exist_ok=True); env=dict(os.environ,NOTCH_PASSWORD='pass123')
jobs=[]
def j(files,*ids,**k): 
    for i in ids: jobs.append((files if isinstance(files,list) else [files],i,k.get('o',[])))
PH='jpg png heic webp avif tiff gif bmp ico icns jp2 psd tga exr hdr qoi ppm svg pdf docx cutout bigger.2 square clean turn.right turn.left turn.half flip.across flip.down grey squeeze.light squeeze.balanced squeeze.strong squeeze.extreme fit.500 fit.100 size.half size.1920 size.1280'.split()
j('photo.jpg',*PH); j('logo.png','jpg','webp','heic','gif','ico','square','squeeze.balanced','clean','bigger.4'); j('icon.svg','png','jpg'); j('web.webp','jpg','png'); j('ball.gif','mp4','png','jpg','squeeze.extreme'); j('scan.jpg','docx','pdf.search','text'); j(['photo.jpg','second.jpg','tall.png'],'pdf','loop','pptx','zip','heic')
j('report.pdf','docx','txt','md','jpg','png','pdf.split','pdf.images','turn.right','pdf.numbers','pdf.stamp','squeeze.light','squeeze.balanced','squeeze.strong','squeeze.extreme','pptx','text'); j('scan.pdf','pdf.search','docx','txt'); j('forbidden.pdf','pdf.unlock'); j('secret.pdf','pdf.unlock','docx'); j('turned.pdf','pdf.numbers','pdf.stamp','jpg'); j(['report.pdf','photo.jpg','scan.pdf'],'pdf.merge')
j('report.docx','pdf','txt','md','html','rtf','odt','epub','squeeze.strong'); j('notes.md','pdf','docx','html','epub','txt','odt','rtf'); j('page.html','pdf','docx','md','txt'); j('old.rtf','pdf','docx','md'); j('plain.txt','pdf','docx'); j('deck.pptx','pdf','jpg','png','txt')
j('table.csv','xlsx','json','yaml','xml','sql','md','pdf','html','tsv','jsonl','toml'); j('records.json','csv','xlsx','yaml'); j('settings.yaml','json','toml','csv'); j('data.xml','json','csv'); j('sheet.xlsx','csv','json','pdf','md')
j('film.mp4','mov','gif','m4a','mp3','wav','film.mute','film.720','squeeze.light','squeeze.balanced','squeeze.strong','squeeze.extreme'); j('upright.mov','mp4','film.720','squeeze.strong'); j('film.mkv','mp4'); j('speech.m4a','words.txt','words.md','words.docx','srt','vtt','lrc'); j('speech.mov','srt')
j('song.mp3','m4a','wav','flac','alac','aiff','caf','aac','squeeze.light','squeeze.extreme'); j('song.wav','mp3','m4a','flac'); j('hires.flac','mp3','m4a','wav'); j('song.ogg','m4a','mp3')
j('film.srt','vtt','ass','lrc','txt','md','docx','sbv','ttml')
j('stuff.zip','unpack','7z','tar.gz','tar.xz'); j('stuff.7z','unpack','zip'); j('stuff.tar.gz','unpack','zip'); j('locked-old.zip','unpack'); j('locked-aes.zip','unpack','zip'); j('a.txt.gz','unpack'); j('folder','zip','zip.lock','7z','tar.gz','tar.xz','tar.zst','tar.bz2','tar','cbz')
j('hdr.mov','squeeze.balanced','film.720','mp3','film.mute'); j('font.ttf','woff','woff2','eot'); j('post.otf','woff2'); j('web.woff2','desktop.font','woff')
def run(n):
    files,i,o=jobs[n]; d='w/%03d-%s-%s'%(n,files[0].replace('.','_'),i); os.makedirs(d); t=time.time()
    for f in files: (shutil.copytree if os.path.isdir('z/'+f) else shutil.copy)('z/'+f,d+'/'+f)
    try:
        if files[0].startswith('speech'):
            r=subprocess.run(['open','-n','-W','-a','/Applications/NotchIsland.app','--stdout',d+'/.out','--stderr',d+'/.err','--args','convert',i,*[os.path.abspath(d+'/'+f) for f in files]],capture_output=True,text=True,timeout=150); r.stdout=open(d+'/.out').read(); r.stderr=open(d+'/.err').read(); os.remove(d+'/.out'); os.remove(d+'/.err'); r.returncode=0
        else: r=subprocess.run([B,'convert',i,*[d+'/'+f for f in files],*(['--password-from-environment'] if 'lock' in i or 'locked' in files[0] else [])],capture_output=True,text=True,timeout=150,env=env)
        code,out,err=r.returncode,r.stdout,r.stderr
    except subprocess.TimeoutExpired: code,out,err='TIMEOUT','',''
    for f in files: p=d+'/'+f; (shutil.rmtree if os.path.isdir(p) else os.remove)(p)
    got=[(os.path.relpath(os.path.join(a,x),d),os.path.getsize(os.path.join(a,x))) for a,_,b in os.walk(d) for x in b]
    noise=('IOServiceMatching','CoreText','AddInstance','WebContent','[C:','objc[')
    return '%s %-22s %-17s %5.1fs %s %s %s'%('ok ' if code==0 and (got or out.strip()) else '✗✗✗',files[0]+('+' if len(files)>1 else ''),i,time.time()-t,' '.join('%s=%d'%(a,b) for a,b in got[:4])+(' …%d'%len(got) if len(got)>4 else ''),(out.strip()[:90].replace('\n',' / ') if not got else ''),' '.join(l for l in err.splitlines() if not any(x in l for x in noise))[:230])
if os.environ.get('ONLY'): jobs=[x for x in jobs if x[0][0].startswith(os.environ['ONLY'])]
t=time.time(); lines=[]
with F.ThreadPoolExecutor(3) as ex:
    for l in ex.map(run,range(len(jobs))): lines.append(l); print(l,flush=True)
print(sum(l.startswith('ok') for l in lines),'of',len(lines),'work ·',round(time.time()-t),'s')

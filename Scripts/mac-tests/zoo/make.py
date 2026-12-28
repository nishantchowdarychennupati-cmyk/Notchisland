# Makes the sample files in z/ (on any computer): pip install pillow numpy imageio-ffmpeg reportlab python-docx python-pptx openpyxl pypdfium2 fonttools brotli pyzipper py7zr
import sys,os,subprocess,io,random,json,zipfile
from PIL import Image,ImageDraw,ImageFont,ImageFilter
import numpy as np
Z='z/'; FF=__import__('imageio_ffmpeg').get_ffmpeg_exe()
def ff(*a): r=subprocess.run([FF,'-v','error','-y',*a],capture_output=True,text=True); r.stderr and print(r.stderr[:300])
font=lambda n:ImageFont.truetype('/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf',n)
# a "photo": soft shapes, detail, a person-like subject
def photo(w,h,seed=1):
    r=np.random.default_rng(seed); y,x=np.mgrid[0:h,0:w]; a=np.stack([120+80*np.sin(x/w*3+seed),110+70*np.cos(y/h*4),150+60*np.sin((x+y)/w*2)],2); n=np.array(Image.fromarray((r.random((h//4,w//4))*255).astype('uint8')).resize((w,h),Image.BICUBIC))[...,None]; im=Image.fromarray(np.clip(a+(n-127)*.25,0,255).astype('uint8')); d=ImageDraw.Draw(im)
    cx,cy=w//2,h//2; d.ellipse([cx-w*.1,cy-h*.33,cx+w*.1,cy-h*.05],fill=(224,180,150)); d.rounded_rectangle([cx-w*.17,cy-h*.05,cx+w*.17,cy+h*.5],int(w*.05),fill=(30,60,160)); d.ellipse([cx-w*.05,cy-h*.22,cx-w*.03,cy-h*.19],fill=(20,20,20)); d.ellipse([cx+w*.03,cy-h*.22,cx+w*.05,cy-h*.19],fill=(20,20,20))
    d.text((w*.03,h*.03),'TOP',font=font(int(h*.06)),fill=(255,255,255)); return im
im=photo(2400,1600); ex=im.getexif(); ex[0x0112]=6; ex[0x010F]='TestCam'; ex[0x0110]='Model X'; gps=ex.get_ifd(0x8825); gps[1]='N'; gps[2]=(48.0,51.0,30.0); gps[3]='E'; gps[4]=(2.0,17.0,40.0)
im.rotate(90,expand=True).save(Z+'photo.jpg',quality=93,exif=ex)       # stored lying down, shown upright
photo(1600,1067,2).save(Z+'second.jpg',quality=90); photo(900,1200,3).save(Z+'tall.png')
im=Image.new('RGBA',(700,500),(0,0,0,0)); d=ImageDraw.Draw(im); d.ellipse([100,50,600,450],fill=(255,90,40,255)); d.ellipse([200,150,500,350],fill=(255,255,255,120)); im.save(Z+'logo.png')
fr=[]; 
for i in range(16): f=Image.new('RGB',(320,200),(20,20,40)); ImageDraw.Draw(f).ellipse([i*18,80,i*18+40,120],fill=(255,200,0)); fr.append(f)
fr[0].save(Z+'ball.gif',save_all=True,append_images=fr[1:],duration=70,loop=0); photo(1200,800,5).save(Z+'web.webp',quality=85)
open(Z+'icon.svg','w').write('<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><circle cx="12" cy="12" r="10" fill="#e11"/><path d="M7 12l4 4 6-8" stroke="#fff" stroke-width="2" fill="none"/></svg>')
# a scan with words
s=Image.new('L',(1240,1754),250); d=ImageDraw.Draw(s); y=120
for size,t in [(54,'Quarterly Report'),(28,'The numbers for spring are better than expected.'),(28,'Sales grew by 14 percent, mostly in Europe,'),(28,'while costs stayed the same as last year.'),(38,'Next steps'),(28,'1. Hire two more engineers'),(28,'2. Open the office in Lisbon')]: d.text((130,y),t,font=font(size),fill=25); y+=int(size*1.9)
s=s.rotate(.4,fillcolor=250).filter(ImageFilter.GaussianBlur(.6)); s.convert('RGB').save(Z+'scan.jpg',quality=80)
# PDFs
from reportlab.lib.pagesizes import A4; from reportlab.platypus import Paragraph,ListFlowable,Table,PageBreak,Spacer,SimpleDocTemplate; from reportlab.lib.styles import getSampleStyleSheet; from reportlab.lib import colors; from reportlab.pdfgen import canvas
S=getSampleStyleSheet(); body='This is a paragraph with <b>bold words</b>, <i>italic ones</i> and a <a href="https://example.com/page" color="blue">link</a>. '+'It goes on for a while so that it fills more than a single line, and hyphen-ation shows. '*4
flow=[Paragraph('Annual Report',S['Title']),Paragraph('Introduction',S['Heading1']),Paragraph(body,S['BodyText']),Paragraph(body,S['BodyText']),ListFlowable([Paragraph(x,S['BodyText']) for x in('First point','Second point','Third point')],bulletType='bullet'),Paragraph('Numbers',S['Heading2']),Table([['Name','Qty','Price'],['Tea','2','3.50'],['Coffee','12','4.20']],style=[('GRID',(0,0),(-1,-1),.5,colors.grey)]),PageBreak(),Paragraph('Second Chapter',S['Heading1']),Paragraph(body,S['BodyText']),Spacer(1,1)]
from reportlab.platypus import Image as RI
flow[-1]=RI(Z+'second.jpg',360,240); flow+=[PageBreak(),Paragraph('Last Chapter',S['Heading1']),Paragraph(body,S['BodyText']),RI(Z+'photo.jpg',240,360)]
def foot(c,d): c.setFont('Helvetica',9); c.drawCentredString(A4[0]/2,30,'Annual Report · Page %d'%d.page); (d.page==1) and (c.bookmarkPage('p1'),c.addOutlineEntry('Start','p1',0))
SimpleDocTemplate(Z+'report.pdf',pagesize=A4,title='Annual Report').build(flow,onFirstPage=foot,onLaterPages=foot)
c=canvas.Canvas(Z+'scan.pdf',pagesize=A4); c.drawImage(Z+'scan.jpg',0,0,*A4); c.showPage(); c.save()
from pypdf import PdfReader,PdfWriter
w=PdfWriter(clone_from=Z+'report.pdf'); w.encrypt('',owner_password='secret',permissions_flag=0b0,algorithm='AES-256'); w.write(Z+'forbidden.pdf'); w=PdfWriter(clone_from=Z+'report.pdf'); w.pages[0].rotate(90); w.write(Z+'turned.pdf')
# documents
os.system('cp ../probe/s/*.* z/'); open(Z+'notes.md','w').write(open('/home/user/notchisland/README.md').read()[:6000]+'\n\n## Code\n\n```python\nprint("hi")\n```\n\n| A | B |\n|---|---|\n| 1 | two |\n\n![pic](second.jpg)\n')
open(Z+'page.html','w').write('<!doctype html><html><head><title>My Page</title><style>body{font-family:Georgia}h1{color:#b00}</style></head><body><h1>Hello &amp; welcome</h1><p>Some <b>bold</b> text and <a href="https://a.b">a link</a>.</p><ul><li>One<li>Two</ul>'+'<p>Filler text that makes it long. '*200+'<table border=1><tr><th>X<th>Y<tr><td>1<td>2</table></body></html>')
open(Z+'plain.txt','w').write('First paragraph.\nStill first.\n\nSecond paragraph, é ü ñ 日本語.\n'); open(Z+'old.rtf','w').write(r'{\rtf1\ansi{\fonttbl\f0\fswiss Helvetica;}\f0\fs48\b Big Title\b0\fs24\par Normal text with {\b bold} and {\i italic}.\par}')
open(Z+'table.csv','w').write('Name,Date,Amount,Note\nTea,2026-01-05,3.5,"with, comma"\nCoffee,2026-02-11,4.25,"two\nlines"\n'); json.dump([{'name':'A','size':{'w':1,'h':2},'tags':['x','y']},{'name':'B','size':{'w':3,'h':4},'tags':[]}],open(Z+'records.json','w')); open(Z+'settings.yaml','w').write('server:\n  port: 8080\n  hosts:\n    - a.example\n    - b.example\ndebug: true\n'); open(Z+'data.xml','w').write('<items><item id="1"><name>A</name></item><item id="2"><name>B</name></item></items>')
# films and sound
ff('-f','lavfi','-i','testsrc2=size=1920x1080:rate=30:duration=6','-f','lavfi','-i','sine=frequency=440:duration=6','-c:v','libx264','-pix_fmt','yuv420p','-b:v','6M','-c:a','aac','-shortest',Z+'film.mp4'); ff('-i',Z+'film.mp4','-c','copy',Z+'film.mkv'); ff('-i',Z+'film.mp4','-vf','transpose=1,scale=720:1280','-c:v','libx264','-pix_fmt','yuv420p','-t','3',Z+'upright.mov')
ff('-i','../mp3/music44100256.mp3','-t','12',Z+'song.wav') if os.path.exists('../mp3/music44100256.mp3') else None
im=photo(600,600,9); im.save('cover.jpg'); ff('-i',Z+'song.wav','-i','cover.jpg','-map','0','-map','1','-c:a','libmp3lame','-b:a','192k','-metadata','title=Test Söng','-metadata','artist=The Testers','-metadata','album=First','-disposition:v','attached_pic',Z+'song.mp3'); ff('-i',Z+'song.wav','-c:a','libvorbis',Z+'song.ogg'); ff('-i',Z+'song.wav','-ar','96000','-c:a','flac',Z+'hires.flac')
# archives and the rest
os.makedirs('stuff/inner',exist_ok=True); open('stuff/a.txt','w').write('hello '*500); open('stuff/inner/b ü.txt','w').write('world'); open('stuff/.DS_Store','w').write('x')
os.system('rm -f z/*.zip z/*.7z z/*.gz; zip -qr z/stuff.zip stuff -x "*.DS_Store"; zip -qr -P pass123 z/locked-old.zip stuff; 7z a -bd -y -ppass123 -mem=AES256 -tzip z/locked-aes.zip stuff >/dev/null; 7z a -bd -y z/stuff.7z stuff >/dev/null; tar czf z/stuff.tar.gz stuff; gzip -kc stuff/a.txt > z/a.txt.gz; cp -r stuff z/folder')
os.system('cp /usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf z/font.ttf; cp /usr/share/fonts/opentype/tlwg/Loma.otf z/post.otf')
from fontTools.ttLib import TTFont; t=TTFont(Z+'font.ttf'); t.flavor='woff2'; t.save(Z+'web.woff2')
open(Z+'film.srt','w').write('1\n00:00:01,000 --> 00:00:03,500\nHello there.\nSecond line.\n\n2\n00:00:04,000 --> 00:00:06,000\n<i>Goodbye.</i>\n')
print(len(os.listdir('z')),'files',sum(os.path.getsize(Z+f) for f in os.listdir('z') if os.path.isfile(Z+f))//1000,'KB')

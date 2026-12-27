#!/usr/bin/env python3
"""sigcheck.py <App.app>: checks a bundle's code signature the way macOS does: every page, every sealed file."""
import sys,os,struct,hashlib,plistlib,re
app=sys.argv[1]; bad=[]; notes=[]
def fail(m): bad.append(m)
def slices(b):
    m=struct.unpack('>I',b[:4])[0]
    if m==0xcafebabe:
        n=struct.unpack('>I',b[4:8])[0]
        for i in range(n):
            c,s,o,z,a=struct.unpack('>5I',b[8+20*i:28+20*i]); assert o%(1<<a)==0 or fail('slice alignment'); yield c,b[o:o+z]
    else: yield struct.unpack('<I',b[4:8])[0],b
H={1:('sha1',20),2:('sha256',32),3:('sha256',20),4:('sha384',48)}
ARCH={0x0100000c:'arm64',0x01000007:'x86_64'}
def check_macho(path,info=None,res=None):
    out={}
    for cpu,b in slices(open(path,'rb').read()):
        name=f"{os.path.relpath(path,app)} [{ARCH.get(cpu,hex(cpu))}]"
        magic,ct,cs,ft,ncmds,sz,fl,_=struct.unpack('<8I',b[:32]); p=32; sig=None; link=None; build=None
        for _ in range(ncmds):
            c,l=struct.unpack('<2I',b[p:p+8])
            if c==0x1d: sig=struct.unpack('<2I',b[p+8:p+16])
            if c==0x19 and b[p+8:p+24].rstrip(b'\0')==b'__LINKEDIT': link=struct.unpack('<4Q',b[p+24:p+56])
            if c==0x32: build=struct.unpack('<4I',b[p+8:p+24])
            p+=l
        if not sig: fail(name+': no signature'); continue
        off,size=sig
        if off+size!=len(b): fail(f'{name}: signature isn\'t at the end ({off+size} of {len(b)})')
        if off%16: fail(name+': signature not aligned')
        if link and link[2]+link[3]!=len(b): fail(name+': __LINKEDIT doesn\'t reach the end')
        s=b[off:off+size]; mg,ln,cnt=struct.unpack('>3I',s[:12])
        if mg!=0xfade0cc0: fail(name+': not an embedded signature'); continue
        blobs={}
        for i in range(cnt):
            t,o=struct.unpack('>2I',s[12+8*i:20+8*i]); bm,bl=struct.unpack('>2I',s[o:o+8]); blobs[t]=s[o:o+bl]
        cds=[blobs[t] for t in blobs if t==0 or 0x1000<=t<0x1006]; best=None
        for cd in cds:
            m,l,ver,flags,ho,io,ns,nc,cl,hs,ht,plat,ps,sp=struct.unpack('>9I4BI',cd[:44]); algo,keep=H[ht]
            exec_flags=struct.unpack('>Q',cd[80:88])[0] if ver>=0x20400 else 0
            cl=struct.unpack('>Q',cd[56:64])[0] or cl if ver>=0x20300 else cl
            ident=cd[io:cd.index(b'\0',io)].decode()
            if cl!=off: fail(f'{name}: covers {cl}, not {off}')
            page=1<<ps if ps else cl; want=(cl+page-1)//page
            if nc!=want: fail(f'{name}: {nc} pages, not {want}')
            h=lambda d: hashlib.new(algo,d).digest()[:hs]
            wrong=sum(1 for i in range(nc) if h(b[i*page:min((i+1)*page,cl)])!=cd[ho+i*hs:ho+(i+1)*hs])
            if wrong: fail(f'{name}: {wrong} pages changed')
            sl=lambda i: cd[ho-i*hs:ho-(i-1)*hs] if i<=ns else None
            zero=b'\0'*hs
            for i,data in ((1,info),(2,blobs.get(2)),(3,res),(5,blobs.get(5)),(7,blobs.get(7))):
                have=sl(i)
                if data is None:
                    if have not in (None,zero): fail(f'{name}: slot {i} seals something that isn\'t there')
                elif have!=h(data): fail(f'{name}: slot {i} doesn\'t match')
            cdh=hashlib.new(algo,cd).digest()[:20]
            if best is None or ht>best[0]: best=(ht,cdh,ident,flags,exec_flags,page,nc)
        v=lambda x:f'{x>>16}.{x>>8&255}.{x&255}'
        cms=blobs.get(0x10000)
        notes.append(f"{name}: {best[2]} · {len(cds)} code director{'y' if len(cds)==1 else 'ies'} ({H[best[0]][0]}), flags {best[3]:#x}, main {best[4]}, {best[6]} pages of {best[5]} · cms {len(cms)-8 if cms else 'none'} · for macOS {v(build[1])}, SDK {v(build[2])}")
        out[cpu]=best[1]
    return out
def check_bundle(root,exe,info_path,res_dir,base):
    info=open(info_path,'rb').read(); rp=os.path.join(base,'_CodeSignature/CodeResources'); res=open(rp,'rb').read()
    cd=check_macho(exe,info,res); r=plistlib.loads(res); f2=r['files2']; seen=set()
    for rel,e in f2.items():
        p=os.path.join(base,rel); seen.add(rel)
        if isinstance(e,(bytes,)): e={'hash':e}
        if e.get('optional') and not os.path.lexists(p): continue
        if 'symlink' in e:
            if not os.path.islink(p) or os.readlink(p)!=e['symlink']: fail(f'{rel}: link differs')
        elif 'cdhash' in e:
            nested.append((p,e))
        elif not os.path.isfile(p): fail(f'{rel}: missing')
        elif 'hash2' in e and hashlib.sha256(open(p,'rb').read()).digest()!=e['hash2']: fail(f'{rel}: changed')
        elif 'hash2' not in e: fail(f'{rel}: no sha256')
    count=0; own=os.path.relpath(exe,base)
    for d,ds,fs in os.walk(base):
        rd=os.path.relpath(d,base)
        if rd=='_CodeSignature' or any(rd==os.path.relpath(p,base) or rd.startswith(os.path.relpath(p,base)+'/') for p,_ in nested): continue
        for f in fs+[x for x in ds if os.path.islink(os.path.join(d,x))]:
            rel=os.path.normpath(os.path.join(rd,f)); count+=1
            if rel in ('Info.plist','PkgInfo',own) and rel not in f2: continue
            if rel not in f2 and not any(rel.startswith(os.path.relpath(p,base)) for p,_ in nested): fail(f'{rel}: not sealed')
    notes.append(f'{os.path.relpath(base,app)}: {len(f2)} sealed entries, {count} files'); return cd
nested=[]
C=os.path.join(app,'Contents'); ip=os.path.join(C,'Info.plist'); exe=os.path.join(C,'MacOS',plistlib.load(open(ip,'rb'))['CFBundleExecutable'])
if os.path.exists(os.path.join(C,'_CodeSignature/CodeResources')): check_bundle(app,exe,ip,None,C)
else: fail('the bundle isn\'t sealed')
for p,e in list(nested):
    v=os.path.join(p,'Versions/A'); x=os.path.join(v,os.path.basename(p).split('.')[0]); nested=[]
    cds=check_bundle(p,x,os.path.join(v,'Resources/Info.plist'),None,v)
    if e['cdhash'] not in cds.values(): fail(f'{os.path.relpath(p,app)}: sealed with another cdhash')
    notes.append(f"{os.path.relpath(p,app)}: requirement {e.get('requirement')}")
print('\n'.join(notes)); print('✗ '+'\n✗ '.join(bad) if bad else '✓ signature complete and unbroken'); sys.exit(bool(bad))

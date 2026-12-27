"""Every symbol the app imports, checked against the libraries of several macOS versions."""
import struct,sys,re,os,glob,pickle
B=os.environ.get("NOTCH_BUILD",os.path.expanduser("~/notch-build")); CACHE=B+"/"
def slice_arm(d,arch):
    want={"arm64":0x100000c,"x86_64":0x1000007}[arch]
    if struct.unpack_from(">I",d,0)[0]==0xcafebabe:
        for i in range(struct.unpack_from(">I",d,4)[0]):
            c,s,o,z,a=struct.unpack_from(">iiIII",d,8+20*i)
            if c==want: return d[o:o+z]
    return d
def imports(d):
    n=struct.unpack_from("<I",d,16)[0]; p=32; libs=[]; ch=None
    for _ in range(n):
        c,s=struct.unpack_from("<II",d,p); k=c&0x7fffffff
        if k in(0xc,0x18,0x1f,0x23) : o=struct.unpack_from("<I",d,p+8)[0]; libs.append((d[p+o:p+s].split(b"\0")[0].decode(),k==0x18))
        if c==0x80000034: ch=struct.unpack_from("<II",d,p+8)
        p+=s
    assert ch,"no chained fixups"
    b=ch[0]; ver,so,io,sy,cnt,fmt,sf=struct.unpack_from("<IIIIIII",d,b); out=[]
    for i in range(cnt):
        if fmt==1: v=struct.unpack_from("<I",d,b+io+4*i)[0]; lo=v&0xff; wk=(v>>8)&1; no=v>>9
        elif fmt==2: v=struct.unpack_from("<I",d,b+io+8*i)[0]; lo=v&0xff; wk=(v>>8)&1; no=v>>9
        e=d.index(b"\0",b+sy+no); lo=lo-256 if lo>240 else lo
        out.append((libs[lo-1] if lo>0 else (str(lo),False),d[b+sy+no:e].decode(),bool(wk)))
    return out
def sdk(path):
    c=path.rstrip("/").replace("/","_")+".pkl"
    if os.path.exists(CACHE+c[-80:]): return pickle.load(open(CACHE+c[-80:],"rb"))
    db={}
    for f in glob.glob(path+"/usr/lib/**/*.tbd",recursive=True)+glob.glob(path+"/System/Library/**/*.tbd",recursive=True):
        if os.path.islink(f): continue
        for doc in open(f,errors="replace").read().split("--- !tapi-tbd")[1:]:
            m=re.search(r"install-name:\s*'?([^'\n]+)",doc); 
            if not m: continue
            e=db.setdefault(m.group(1).strip(),[set(),set()])
            for key,lst in re.findall(r"(symbols|weak-symbols|objc-classes|objc-eh-types|objc-ivars|thread-local-symbols|libraries):\s*\[(.*?)\]",doc,re.S):
                it=[x.strip().strip("'\"") for x in re.split(r",\s*",lst.replace("\n"," "))]
                if key=="objc-classes": e[0]|={"_OBJC_CLASS_$_"+x for x in it}|{"_OBJC_METACLASS_$_"+x for x in it}
                elif key=="objc-eh-types": e[0]|={"_OBJC_EHTYPE_$_"+x for x in it}
                elif key=="objc-ivars": e[0]|={"_OBJC_IVAR_$_"+x for x in it}
                elif key=="libraries": e[1]|=set(it)
                else: e[0]|=set(it)
    pickle.dump(db,open(CACHE+c[-80:],"wb")); return db
def has(db,lib,sym,seen=None):
    seen=seen or set()
    if lib in seen or lib not in db: return False
    seen.add(lib); e=db[lib]
    return sym in e[0] or any(has(db,l,sym,seen) for l in e[1])
if __name__=="__main__":
    arch,binf=sys.argv[1:3]; imp=imports(slice_arm(open(binf,"rb").read(),arch)); S="/Platforms/MacOSX.platform/Developer/SDKs/"
    print(len(imp),"imports,",sum(w for *_,w in imp),"optional")
    for name,p in (("14.4","sdk-apple-sdk-14.4"+S+"MacOSX14.4.sdk"),("15.5","sdk-apple-sdk-15.5"+S+"MacOSX15.5.sdk"),("26.5","sdk26"+S+"MacOSX26.5.sdk"),("27.0","sdk27"+S+"MacOSX27.0.sdk")):
        if not os.path.isdir(B+"/"+p): continue
        db=sdk(B+"/"+p); everywhere=set().union(*(e[0] for e in db.values())); bad=[];moved=[];nolib=[]
        for (lib,wl),sym,wk in imp:
            if lib.startswith("/usr/lib/swift/") and lib not in db: 
                if not wl: nolib.append(lib)
                continue
            if has(db,lib,sym): continue
            (bad if not (wk or wl) else []).append((lib.split("/")[-1],sym)) if sym not in everywhere else ((moved.append((lib.split("/")[-1],sym))) if not(wk or wl) else None)
        print(f"macOS {name}: required but missing: {len(bad)}; found only in another library: {len(moved)}; not checked (Swift's own): {sorted(set(x.split('/')[-1] for x in nolib))}")
        for b in bad[:15]+moved[:15]: print("    ",b)

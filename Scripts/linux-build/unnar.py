"""Unpack a NAR (nix archive) after checking its sha256 against the narinfo's NarHash."""
import sys,os,struct,hashlib,subprocess
src,dst,want=sys.argv[1:4]
CH="0123456789abcdfghijklmnpqrsvwxyz"
def b32(d):
    n=(len(d)*8-1)//5+1; o=""
    for i in range(n-1,-1,-1):
        b=i*5; j=b//8; k=b%8
        c=(d[j]>>k)|((d[j+1]<<(8-k))&0xff if j+1<len(d) else 0)
        o+=CH[c&31]
    return o
p=subprocess.Popen(["zstd","-dc",src],stdout=subprocess.PIPE,bufsize=1<<20)
h=hashlib.sha256()
class R:
    def __init__(s): s.f=p.stdout
    def read(s,n):
        b=s.f.read(n)
        if len(b)!=n: raise EOFError
        h.update(b); return b
    def num(s): return struct.unpack("<Q",s.read(8))[0]
    def str(s):
        n=s.num(); b=s.read(n)
        if n%8: s.read(8-n%8)
        return b
r=R(); 
def want_(x):
    g=r.str()
    if g!=x: raise ValueError((g,x))
count=[0,0,0]
def node(path):
    want_(b"("); want_(b"type"); t=r.str()
    if t==b"regular":
        k=r.str(); ex=False
        if k==b"executable": r.str(); ex=True; k=r.str()
        assert k==b"contents"
        n=r.num()
        with open(path,"wb") as f:
            left=n
            while left:
                b=r.read(min(left,1<<20)); f.write(b); left-=len(b)
        if n%8: r.read(8-n%8)
        if ex: os.chmod(path,0o755)
        count[0]+=1; want_(b")")
    elif t==b"symlink":
        want_(b"target"); os.symlink(r.str().decode(),path); count[1]+=1; want_(b")")
    elif t==b"directory":
        os.mkdir(path); count[2]+=1
        while True:
            k=r.str()
            if k==b")": break
            assert k==b"entry"; want_(b"("); want_(b"name"); name=r.str().decode()
            assert "/" not in name and name not in ("",".","..")
            want_(b"node"); node(os.path.join(path,name)); want_(b")")
want_(b"nix-archive-1"); node(dst)
got=b32(h.digest()); assert got==want,(got,want)
print("verified",dst,"files,links,dirs =",count)

"""nixget.py <store-hash> <outdir>: fetches a package from cache.nixos.org and checks it against its published hash."""
import sys,subprocess,urllib.request,os,tempfile
h,out=sys.argv[1:3]
info=dict(l.split(": ",1) for l in urllib.request.urlopen(f"https://cache.nixos.org/{h}.narinfo",timeout=30).read().decode().splitlines() if ": " in l)
fd,f=tempfile.mkstemp(suffix="."+info["Compression"]); os.close(fd)
subprocess.check_call(["curl","-sSfL","--retry","3","-o",f,"https://cache.nixos.org/"+info["URL"]])
if info["Compression"]=="xz": subprocess.check_call(f"xz -dc {f} | zstd -1 -q -f -o {f}.zst",shell=True); os.remove(f); f+=".zst"
subprocess.check_call([sys.executable,"-I",os.path.join(os.path.dirname(os.path.abspath(__file__)),"unnar.py"),f,out,info["NarHash"].split(":")[1]]); os.remove(f)

"""Builds the Swift standard library *module* (declarations only; the code lives in macOS) for Intel, from the 6.3.3 sources."""
import re,subprocess,os,sys
import os as _o; B=_o.environ["NOTCH_BUILD"]; S=B+"/swiftsrc"; C=S+"/stdlib/public/core"; O=B+"/mac/x86std"; os.makedirs(O+"/gen",exist_ok=True)
SDK=B+"/sdk26/Platforms/MacOSX.platform/Developer/SDKs/MacOSX26.5.sdk"
cm=open(S+"/Runtimes/Core/Core/CMakeLists.txt").read()
for g in re.findall(r'gyb_expand\((\S+)\.gyb',cm):
    subprocess.check_call([sys.executable,S+"/utils/gyb.py","--line-directive","","-DCMAKE_SIZEOF_VOID_P=8","-o",f"{O}/gen/{g}",f"{C}/{g}.gyb"])
gen=set(os.listdir(O+"/gen"))
names=re.findall(r'^\s+(?:"\$\{CMAKE_CURRENT_BINARY_DIR\}/)?([\w+/.-]+\.swift)"?',cm.split("add_library(swiftCore",1)[1].split("\n\n#",1)[0],re.M)
extra=re.findall(r'target_sources\(swiftCore PRIVATE(.*?)\)',cm,re.S)
for e in extra: names+=re.findall(r'([\w+/.-]+\.swift)\b',e)
files=[];miss=[]
for n in dict.fromkeys(names):
    b=os.path.basename(n); p=f"{O}/gen/{b}" if b in gen else f"{C}/{n}"
    (files if os.path.exists(p) else miss).append(p)
print(len(files),"files; missing",[os.path.basename(m) for m in miss])
avail=[]
for l in open(S+"/utils/availability-macros.def"):
    l=l.split("#")[0].strip()
    if l: avail+=["-define-availability",l]
head=open(B+"/mac/res/macosx/Swift.swiftmodule/arm64-apple-macos.swiftinterface").read(6000)
flags=re.search(r"swift-module-flags: (.*)",head).group(1).split()+re.search(r"swift-module-flags-ignorable: (.*)",head).group(1).split()
i=0;f=[]
while i<len(flags):
    if flags[i] in("-target","-interface-compiler-version","-module-name"): i+=2; continue
    f.append(flags[i]); i+=1
D=["SWIFT_OBJC_INTEROP","SWIFT_LIBRARY_EVOLUTION","SWIFT_HAVE_CRASHREPORTERCLIENT","SWIFT_ENABLE_REFLECTION","SWIFT_STDLIB_HAS_STDIN","SWIFT_RUNTIME_OS_VERSIONING","SWIFT_STDLIB_ENABLE_UNICODE_DATA","SWIFT_STDLIB_HAS_ENVIRON","SWIFT_STDLIB_HAS_DARWIN_LIBMALLOC","SWIFT_STDLIB_ENABLE_VECTOR_TYPES","SWIFT_STDLIB_HAS_COMMANDLINE"]
def emit(arch,out):
    os.makedirs(out,exist_ok=True)
    cmd=[B+"/sw63/usr/bin/swift-frontend","-frontend","-emit-module","-target",f"{arch}-apple-macosx14.0","-sdk",SDK,"-resource-dir",B+"/mac/res","-module-cache-path",O+"/cache","-module-name","Swift","-parse-as-library","-plugin-path",B+"/mac/res/host/plugins"]+f+avail+["-D"+d for d in D]+sum([["-Xcc","-D"+d] for d in D],[])+["-disable-implicit-concurrency-module-import","-disable-implicit-string-processing-module-import","-require-explicit-availability=ignore","-group-info-path",C+"/GroupInfo.json","-suppress-warnings","-emit-module-path",f"{out}/{arch}-apple-macos.swiftmodule","-emit-module-interface-path",f"{out}/{arch}-apple-macos.swiftinterface"]+files
    r=subprocess.run(cmd,capture_output=True,text=True); e=[l for l in r.stderr.splitlines() if "error:" in l]
    print(arch,"exit",r.returncode,"errors",len(e)); print("\n".join(x[:260] for x in e[:12]))
for a in sys.argv[1:]: emit(a,O+"/Swift."+a)

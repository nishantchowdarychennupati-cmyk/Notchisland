"""swiftlayer.py <tag> <out.tgz>: the Swift toolchain for Linux, out of the official Docker image (no Docker needed)."""
import json,urllib.request,sys,hashlib,subprocess
tag,out=sys.argv[1:3]; repo="library/swift"
t=json.load(urllib.request.urlopen(f"https://auth.docker.io/token?service=registry.docker.io&scope=repository:{repo}:pull"))["token"]
acc="application/vnd.oci.image.index.v1+json,application/vnd.docker.distribution.manifest.list.v2+json,application/vnd.oci.image.manifest.v1+json,application/vnd.docker.distribution.manifest.v2+json"
def g(p): return urllib.request.urlopen(urllib.request.Request(f"https://registry-1.docker.io/v2/{repo}/{p}",headers={"Authorization":"Bearer "+t,"Accept":acc}))
d=[x for x in json.load(g("manifests/"+tag))["manifests"] if x["platform"]["architecture"]=="amd64" and x["platform"]["os"]=="linux"][0]["digest"]
big=max(json.load(g("manifests/"+d))["layers"],key=lambda l:l["size"]); h=hashlib.sha256()
with g("blobs/"+big["digest"]) as r, open(out,"wb") as f:
    while b:=r.read(1<<20): h.update(b); f.write(b)
assert "sha256:"+h.hexdigest()==big["digest"],"digest mismatch"

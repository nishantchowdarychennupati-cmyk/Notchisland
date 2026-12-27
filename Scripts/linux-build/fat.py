import struct,sys
out,ins=sys.argv[1],sys.argv[2:]; datas=[open(i,"rb").read() for i in ins]
if len(datas)==1: open(out,"wb").write(datas[0]); sys.exit()
off=[];p=8+20*len(datas)
for d in datas: p=(p+0x3fff)&~0x3fff; off.append(p); p+=len(d)
b=bytearray(p); struct.pack_into(">II",b,0,0xcafebabe,len(datas))
for i,(d,o) in enumerate(zip(datas,off)): struct.pack_into(">iiIII",b,8+20*i,*struct.unpack_from("<ii",d,4),o,len(d),14); b[o:o+len(d)]=d
open(out,"wb").write(b)

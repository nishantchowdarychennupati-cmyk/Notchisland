# Reads the main thread's tree in a sample file and says where the time went: heavy.py <file> [least samples] [depth]
import re,sys
lines=open(sys.argv[1],errors='replace').read().split('\n'); least=int(sys.argv[2]) if len(sys.argv)>2 else 12
start=next(i for i,l in enumerate(lines) if 'com.apple.main-thread' in l or ': Main Thread' in l); rows=[]
for l in lines[start:]:
    m=re.match(r'^([ +!:|]*?)(\d+) (.*)$',l)
    if not m: break
    if rows and len(m[1])<=rows[0][0]: break
    rows.append((len(m[1]),int(m[2]),re.sub(r'\s+\[0x[0-9a-f,x\. ]+\]?.*$','',m[3])))
total=rows[0][1]; idle=sum(n for d,n,t in rows if t.startswith('mach_msg2_trap')); print('samples',total,'idle',idle,'busy',total-idle)
# everything of our own, by function (the topmost occurrence on each path only)
own={}; stack=[]
for d,n,t in rows:
    while stack and stack[-1][0]>=d: stack.pop()
    if '(in NotchIsland)' in t:
        name=re.sub(r'\s+\(in NotchIsland\).*','',t); names=[s[1] for s in stack]
        if name not in names: own[name]=own.get(name,0)+n
        stack.append((d,name))
    else: stack.append((d,''))
print('--- own functions'); [print('%5d %s'%(n,k[:150])) for k,n in sorted(own.items(),key=lambda x:-x[1])[:45] if n>=least]
# system functions worth knowing, inclusive
sysf={}; stack=[]
for d,n,t in rows:
    while stack and stack[-1][0]>=d: stack.pop()
    name=re.sub(r'\s+\+ [\d, ]+.*$','',t); names=[s[1] for s in stack]
    if name not in names: sysf[name]=sysf.get(name,0)+n
    stack.append((d,name))
print('--- all, inclusive'); [print('%5d %s'%(n,k[:140])) for k,n in sorted(sysf.items(),key=lambda x:-x[1])[:int(sys.argv[3]) if len(sys.argv)>3 else 90] if n>=least and '(in NotchIsland)' not in k]

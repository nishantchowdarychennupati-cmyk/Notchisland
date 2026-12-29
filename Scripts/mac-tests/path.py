# Every way into a function on the main thread: path.py <file> <words> [least samples]: prints the callers with counts, only the lines where the count changes or that are ours
import re,sys
lines=open(sys.argv[1],errors='replace').read().split('\n'); want=sys.argv[2]; least=int(sys.argv[3]) if len(sys.argv)>3 else 5
start=next(i for i,l in enumerate(lines) if 'com.apple.main-thread' in l or ': Main Thread' in l); stack=[]; first=None; shown=0
for l in lines[start:]:
    m=re.match(r'^([ +!:|]*?)(\d+) (.*)$',l)
    if not m: break
    d,n,t=len(m[1]),int(m[2]),re.sub(r'\s+\[0x.*$','',m[3])
    if first is not None and d<=first: break
    if first is None: first=d
    while stack and stack[-1][0]>=d: stack.pop()
    if want in t and n>=least and not any(want in s[2] for s in stack):
        print('=== %d %s'%(n,t[:120])); last=None
        for s in stack[-46:]:
            if '(in NotchIsland)' in s[2] or s[1]!=last or 'NSWindow' in s[2] or 'NSTextField' in s[2] or 'CATransaction' in s[2]: print('   %5d %s'%(s[1],s[2][:150]))
            last=s[1]
        shown+=1
        if shown>7: break
    stack.append((d,n,t))

"""python3 last_part.py <run>: for the &plain=1 pages, when the part sent last reached the app: the first
commit with the page's final height, which its last script sets. ms from the navigation."""
import sys,collections,statistics as st,bisect
run=sys.argv[1]
com=sorted((float(c[1]),float(c[2])) for c in (l.split('\t') for l in open(run+'-commits.tsv')) if len(c)==3)
t=[c[0] for c in com]; d=collections.defaultdict(list); first=collections.defaultdict(list)
for l in open(run+'.tsv'):
    c=l.rstrip('\n').split('\t')
    if len(c)<23 or not c[0].startswith('p-'): continue
    w=float(c[19]); cb=float(c[14])
    i=bisect.bisect_left(t,w+float(c[4])-5)      # from DOMContentLoaded on
    j=bisect.bisect_left(t,w+1200)
    if j<=i: d[(c[3],c[0],'first' if c[1]=='1' else 'next')].append(None); continue
    H=com[j-1][1]
    k=next(x for x in range(bisect.bisect_left(t,w),j) if abs(com[x][1]-H)<1 and com[x][0]>w+20)
    d[(c[3],c[0],'first' if c[1]=='1' else 'next')].append(com[k][0]-w)
for k,v in sorted(d.items()):
    x=[a for a in v if a is not None]; print(*k,len(x),'of',len(v),f'last part in the app: {st.median(x):.0f} ({min(x):.0f}-{max(x):.0f})')

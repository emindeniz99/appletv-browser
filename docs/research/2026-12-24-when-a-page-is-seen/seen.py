"""python3 seen.py <run>: medians of <run>.tsv (server.py) with the app's commits in <run>-commits.tsv
(clock.patch, -WBCostLog). On a &plain=1 page only the first load's commit counts: a later one can be the
last page's, as that clock starts at the navigation."""
import sys,collections,statistics as st,bisect
run=sys.argv[1]
com=sorted((float(c[1]),float(c[2])) for c in (l.split('\t') for l in open(run+'-commits.tsv')) if len(c)==3 and float(c[2])>2000)
t=[c[0] for c in com]
d=collections.OrderedDict()
for l in open(run+'.tsv'):
    c=l.rstrip('\n').split('\t')
    if len(c)<23 or c[0]=='warm': continue
    w=float(c[19]); i=bisect.bisect_left(t,w-1)
    seen=com[i][0]-w if i<len(com) and com[i][0]-w<3000 else None
    d.setdefault((int(c[3]),c[0],'first' if c[1]=='1' else 'later'),[]).append((float(c[14]),float(c[21]),seen,float(c[6]),float(c[22]),float(c[7])))
def f(v,i):
    x=[r[i] for r in v if r[i] is not None]
    return f'{st.median(x):5.0f} ({min(x):.0f}-{max(x):.0f})' if x else '-'
print('n who load runs | callback | FCP | app sees commit | old clock | second callback | longest')
for k,v in sorted(d.items(),key=lambda x:(x[0][2]=='first',x[0][0])): print(*k,len(v),*[f(v,i) for i in range(6)],sep='\t')
if len(sys.argv)>2:
    for k,v in d.items():
        for r in v: print(*k,*[('-' if x is None else round(x)) for x in r],sep='\t')

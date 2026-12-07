import subprocess, sys, collections
repo, commits_file = sys.argv[1], sys.argv[2]
webby = set(open(commits_file).read().split())
files = subprocess.run(["git","-C",repo,"ls-files","*.swift","*.m","*.h","*.js","*.plist","*.xcconfig"],capture_output=True,text=True).stdout.split()
rows=[]
for f in files:
    out = subprocess.run(["git","-C",repo,"blame","--line-porcelain","-w","-M","-C","HEAD","--",f],capture_output=True,text=True).stdout
    total=0; old=0
    for line in out.splitlines():
        if len(line)>=40 and line[40:41]==" " and all(c in "0123456789abcdef" for c in line[:40]):
            total+=1
            if line[:40] in webby: old+=1
    if old: rows.append((old,total,f))
rows.sort(reverse=True)
print("files with Webby lines:",len(rows),"Webby lines:",sum(r[0] for r in rows))
for old,total,f in rows: print(f"{old:5d}/{total:5d}  {f}")

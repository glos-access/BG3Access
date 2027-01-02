# moved-members.py: used by moved-members.sh; reads clang's record layouts from stdin; names classes whose first member was moved because an empty base occurs twice at one place
import re,sys
seen={}; name=None; kids=[]; out=[]
def done():
    if name and name not in seen:
        seen[name]=1
        if kids and not any("vtable pointer" in k[1] or "vftable" in k[1] for k in kids):
            real=[k for k in kids if "(empty)" not in k[1]]; emp=[k for k in kids if "(empty)" in k[1]]
            if real and real[0][0]>0 and emp: out.append((name,real[0][0],real[0][1]))
for l in sys.stdin:
    if l.startswith("*** Dumping AST Record Layout"): done(); name=None; kids=[]; continue
    m=re.match(r"\s*(\d+)(?::\S+)? \|( *)(\S.*)$",l)
    if not m: continue
    ind=len(m[2])
    if name is None and ind==1: name=re.sub(r"^(struct|class|union) ","",m[3]).replace("bg3se::","").strip()
    elif ind==3: kids.append((int(m[1]),m[3].strip()))
done()
print(len(seen),"records,",len(out),"moved")
for n,o,f in out: print(f"  {o:4} {n[:110]}  first member: {f[:80]}")

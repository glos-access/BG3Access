#!/usr/bin/env python3
# ask.py names [most]: lines "label<TAB>regular expression" from stdin; the game's names that match
# ask.py regs '<function>' ...: which argument registers a function reads, to see which parameters the compiler dropped
# ask.py slots: lines "class|slot,slot" or "class|*" from stdin; what stands there in the class's table of functions
# Several questions with one loading of the index that look.py builds.
import contextlib,importlib.util,io,os,re,sys
spec=importlib.util.spec_from_file_location("look",os.path.join(os.path.dirname(os.path.abspath(__file__)),"look.py")); look=importlib.util.module_from_spec(spec); spec.loader.exec_module(look)
if len(sys.argv)<2: print("\n".join(open(__file__).read().split("\n")[1:5])); sys.exit()
p=look.Program(); what=sys.argv[1]
def quiet(call):
    b=io.StringIO()
    with contextlib.redirect_stdout(b), contextlib.redirect_stderr(io.StringIO()):
        try: call()
        except SystemExit: return None
    return b.getvalue().split("\n")
def table(c):
    t=quiet(lambda: p.table(c)); return [x.split(None,2)[2] for x in t[1:] if len(x.split(None,2))==3] if t else None
if what=="names":
    most=int(sys.argv[2]) if len(sys.argv)>2 else 8
    for line in sys.stdin:
        label,_,rx=line.rstrip("\n").partition("\t")
        if not rx: continue
        r=re.compile(rx); hits=sorted({(n[0],n[1][0],n[3]) for n in p.names if r.search(n[3])}); print(f"## {label}: {len(hits)}")
        for a,k,n in hits[:most]: print(f"   {a:#x} {k} {n[:200]}")
elif what=="slots":
    for line in sys.stdin:
        if "|" not in line: continue
        c,ks=line.rstrip("\n").split("|"); t=table(c)
        if t is None: print("==",c[:90],"no table"); continue
        print("==",c[:90],len(t),"entries")
        for k in (range(len(t)) if ks=="*" else map(int,ks.split(","))): print("  ",k,(t[k] if k<len(t) else "-")[:150])
elif what=="regs":
    for name in sys.argv[2:]:
        lines=quiet(lambda: p.code(p.resolve(name),120))
        if lines is None: print("?",name); continue
        written=set(); read=[]
        for l in lines:
            m=re.match(r"\S+ \+\S+\s+(\S+)\s*(.*)$",l)
            if not m: continue
            op,args=m[1],m[2].split(";")[0]; regs=re.findall(r"\b([xwqdsv])(\d+)\b",args)
            if op in("bl","blr"): break
            dest=0 if op.startswith(("st","cmp","cb","tb","cmn","tst","ccmp")) or op in("b","br","ret") else (2 if op.startswith("ldp") else 1)
            for i,(k,n) in enumerate(regs):
                key=("v" if k in "qdsv" else "x",int(n))
                if i>=dest and int(n)<=8 and key not in written and k+n not in read: read.append(k+n)
            for k,n in regs[:dest]: written.add(("v" if k in "qdsv" else "x",int(n)))
            if op=="ret": break
        print(f"{name[:110]}: reads {' '.join(read)}")

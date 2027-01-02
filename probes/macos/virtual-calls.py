# virtual-calls.py <folder> [all]: compares the lists of virtual-calls.sh with the game's tables
import glob,io,os,re,sys,contextlib,importlib.util,collections
spec=importlib.util.spec_from_file_location("look",os.path.join(os.path.dirname(os.path.abspath(__file__)),"look.py")); look=importlib.util.module_from_spec(spec); spec.loader.exec_module(look); prog=look.Program()
calls=collections.defaultdict(set)
for f in glob.glob(sys.argv[1]+"/*.txt"):
    for l in open(f):
        p=l.rstrip("\n").split("|")
        if len(p)==4: calls[(p[0],p[1],int(p[2]))].add(p[3])
def table(c):
    b=io.StringIO()
    try:
        with contextlib.redirect_stdout(b): prog.table(c)
    except (SystemExit,Exception): return None
    r=[re.sub(r"\(.*","",p[2].replace("(anonymous namespace)","anon")).split("::")[-1]+"  "+p[2] for l in b.getvalue().split("\n")[1:] for p in [l.split(None,2)] if len(p)==3]
    return r or None
own=re.compile(r"^bg3se::(lua|extui|ecl::lua|esv::lua|ecl::ExtensionState|esv::ExtensionState|ExtensionState|net::BaseNetworkManager|ecl::NetworkManager|esv::NetworkManager|macos|graph|navigation|CustomFunction|.*Hook|DebugConsole|lua::)|^(Noesis|google|std|absl|optick|Optick|rapidjson)")
by=collections.defaultdict(list)
for (c,m,k),w in calls.items():
    if own.search(c): continue
    by[c].append((k,m,len(w),sorted(w)[0]))
skipped=sorted({c for (c,m,k) in calls if own.search(c)})
for c in sorted(by):
    n=c.replace("bg3se::",""); last=n.split("::")[-1]; t=None; used=None
    for q in [n,"ls::"+last,"ls::"+n,"eoc::"+last,"ecs::"+last,"net::"+last,"esv::"+last,"ecl::"+last]:
        t=table(q)
        if t: used=q; break
    shown=False
    for k,m,cnt,w in sorted(by[c]):
        th=t[k] if t and 0<=k<len(t) else "-"; a=th.split("  ")[0]; same=bool(t) and (m.lower() in a.lower() or a.lower() in m.lower())
        if len(sys.argv)<3 and (same or a=="0"): continue # 0: only the classes made from it have the function
        if not shown: print(f"== {n}" + (f"  as {used}" if used else "  no table of this name")); shown=True
        print(f"   {k:3} {m:32} {th[:110]} {w.replace('BG3Extender/','')} x{cnt}")
print("own classes left out:",len(skipped))

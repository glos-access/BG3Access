#!/usr/bin/env python3
# console.py lua '<code>' [seconds]: runs a line in the client's Lua of the running test game and prints what the log says
# console.py peek <hex address> [words]: memory of the running test game, with names where a word points at one
# console.py sym '<name>': the address of a game function or variable in the running test game
# Ext.Navigation and Ext.Graph answer only inside Ext.OnNextTick(function() ... end).
import os,re,subprocess,sys,time
R=os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
H=os.path.expanduser("~/Library/Application Support/BG3Access/"); LOG=H+"extender.log"
def send(line): subprocess.run(["nc","-U","-w","1",H+"console"],input=(line+"\n").encode(),stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
def after(at):
    with open(LOG,errors="replace") as f: f.seek(at); return f.read()
def peek(a,n=1):
    at=os.path.getsize(LOG); send(f"!peek {a:x} {n}")
    for _ in range(40):
        time.sleep(0.05); r=re.findall(r"^peek ([0-9a-f]+) \+([0-9a-f]+) ([0-9a-f]{16})(?: (\S+))?",after(at),re.M)
        if len(r)>=n or "not readable" in after(at): break
    return [(int(x[2],16),x[3]) for x in r]
def sym(name):
    o=subprocess.run(["python3",R+"/probes/macos/look.py","find","^"+re.escape(name)+"$"],capture_output=True,text=True).stdout
    m=re.search(r"Load Address:\s+0x([0-9a-f]+)",subprocess.run(["vmmap","-summary",open(R+"/build/macos/test/game.pid").read().strip()],capture_output=True,text=True).stdout)
    return int(o.split()[0],16)+int(m[1],16)-0x100000000
if __name__=="__main__" and len(sys.argv)>2:
    if sys.argv[1]=="lua":
        at=os.path.getsize(LOG); send(sys.argv[2]); time.sleep(float(sys.argv[3]) if len(sys.argv)>3 else 1)
        print("\n".join(l[:400] for l in after(at).split("\n") if l and not re.search(r"Dispatching event|last write",l)))
    elif sys.argv[1]=="peek":
        for i,(v,n) in enumerate(peek(int(sys.argv[2],16),int(sys.argv[3]) if len(sys.argv)>3 else 8)): print(f"+{i*8:<4x} {v:016x} {n}")
    elif sys.argv[1]=="sym": print(hex(sym(sys.argv[2])))
elif __name__=="__main__": print("\n".join(open(__file__).read().split("\n")[1:5]))

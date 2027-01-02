#!/usr/bin/env python3
# key.py <key>[+scag] ... : presses keys in the test-mode game, one after the other, and prints what the mod says to each.
# Keys by name; "wait:2" waits; "x5:down" repeats. Uses the console socket of our extender.
import os, re, socket, sys, time
K=dict(a=0,b=11,c=8,d=2,e=14,f=3,g=5,h=4,i=34,j=38,k=40,l=37,m=46,n=45,o=31,p=35,q=12,r=15,s=1,t=17,u=32,v=9,w=13,x=7,y=16,z=6,
 enter=36,esc=53,back=51,tab=48,space=49,left=123,right=124,down=125,up=126,home=115,end=119,pageup=116,pagedown=121,delete=117,
 backslash=42,semicolon=41,apostrophe=39,lbracket=33,rbracket=30,
 f1=122,f2=120,f3=99,f4=118,f5=96,f6=97,f7=98,f8=100,f9=101,f10=109,f11=103,f12=111,comma=43,period=47,slash=44,minus=27,equals=24)
K.update({str(n):c for n,c in zip((1,2,3,4,5,6,7,8,9,0),(18,19,20,21,23,22,26,28,25,29))})
base=os.path.expanduser("~/Library/Application Support/BG3Access/"); log=base+"extender.log"
def send(line):
    s=socket.socket(socket.AF_UNIX); s.connect(base+"console"); s.sendall((line+"\n").encode()); time.sleep(0.05); s.close()
def new(at):
    with open(log,errors="replace") as f: f.seek(at); return f.read()
quiet=[] ; pause=float(os.environ.get("PAUSE","0.55"))
for word in sys.argv[1:]:
    if word.startswith("wait:"): time.sleep(float(word[5:])); continue
    n=1
    if m:=re.match(r"x(\d+):(.+)",word): n,word=int(m[1]),m[2]
    key,_,held=word.partition("+")
    for _ in range(n):
        at=os.path.getsize(log); send(f"!key {K[key]} {held}"); time.sleep(pause)
        said=[re.search(r'text="(.*)"\s*$',l) for l in new(at).split("\n") if l.startswith("[speech]")]
        bad=[l[:200] for l in new(at).split("\n") if not l.startswith("[world-nav]") and re.search(r"rror|ailed|ssert|attempt to",l)]
        print(f"{word}:", " / ".join(s[1][:int(os.environ.get('W','260'))] for s in said if s) or "-", *(["!! "+b for b in bad]))

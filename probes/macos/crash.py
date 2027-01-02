# crash.py [file]: the reason and the crashed thread's frames of the newest crash report of the game
import glob,json,os,sys  # macOS writes the report some seconds after the crash
d=os.path.expanduser("~/Library/Logs/DiagnosticReports/")
f=sys.argv[1] if len(sys.argv)>1 else max(glob.glob(d+"Baldur*.ips"),key=os.path.getmtime)
t=open(f).read(); head,_,body=t.partition("\n"); j=json.loads(body)
print(os.path.basename(f),j.get("captureTime"),"pid",j.get("pid")); print(j.get("exception"),j.get("termination",{}).get("indicator"),j.get("asi"))
im=j["usedImages"]
for n,th in enumerate(j["threads"]):
    if not th.get("triggered") : continue
    print("thread",n,th.get("name"),th.get("queue"))
    for fr in th["frames"][:int(os.environ.get("N","28"))]:
        i=im[fr["imageIndex"]]; print("  ",(i.get("name") or "?")[:24],hex(i["base"]+fr["imageOffset"]),"+"+hex(fr["imageOffset"]),(fr.get("symbol") or "")[:110],fr.get("symbolLocation",""),(fr.get("sourceFile") or "")+":"+str(fr.get("sourceLine","")) if fr.get("sourceFile") else "")
    r=th.get("threadState",{}); print("  far",r.get("far",{}).get("value") and hex(r["far"]["value"]),"x0-x3",[hex(x["value"]) for x in r.get("x",[])[:4]])

"""Host ROM verification and actual reset evidence report."""
import json,csv,re,sys
from pathlib import Path
base=Path(__file__).resolve().parent
modes=("SW","LW")
phase_names=("SETUP","ACCESS_WAIT")
expected_words=[0x100002b7,0x89abd337,0xdef30313,0x123453b7,0x67838393,
                0x05500513,0x0072a223]
for mode in modes:
    rom=[int(s,16) for s in (base/"batches"/f"{mode}.hex").read_text().splitlines()]
    assert len(rom)==128 and rom[:7]==expected_words
    assert rom[7]==(0x0062a223 if mode=="SW" else 0x0042a503)
    assert rom[8]==0x6f and rom[9:]==[0x13]*119
    assert ((rom[1]&0xfffff000)+((rom[2]>>20)-4096))&0xffffffff==0x89abcdef
    assert (rom[3]&0xfffff000)+(rom[4]>>20)==0x12345678
out=base/"reports";out.mkdir(exist_ok=True)
if sys.argv[1]=="plan":
    print("HOST PLAN ONLY: 2 ROMs, 4 reset cases. No DUT PASS.")
    (out/"host_plan.json").write_text(json.dumps({"planned":4,"roms_verified":2,"DUT":"NOT_RUN"},indent=2)+"\n")
    sys.exit(0)
if sys.argv[1]!="report":sys.exit("usage: audit_reset.py plan|report")
rows=[];bins=set()
for mode,name in enumerate(modes):
    for phase,ph in enumerate(phase_names):
        rd=base/"results"/f"{name}_{ph}"
        log=rd/"sim.log"
        raw=log.read_text(errors="replace").splitlines() if log.exists() else []
        obs=[];checks=[];cov=[];summary=[];issues=[]
        for l in raw:
            f=l.split()
            if not f:continue
            if f[0]=="RESET_OBS":obs.append(f)
            elif f[0]=="RESET_CHECK":checks.append(f)
            elif f[0]=="RESET_COV":cov.append(f)
            elif f[0]=="RESET_SUMMARY":summary.append(f)
        status="NOT_RUN" if not raw else "EVIDENCE_ERROR"
        if raw:
            if not (rd/"run_status").is_file() or (rd/"run_status").read_text().strip()!="0":issues.append("simulator exit")
            if summary!=[["RESET_SUMMARY",str(mode),str(phase),"6","0","1","1","1","1","1"]]:issues.append("summary mismatch")
            if checks!=[["RESET_CHECK",str(i),"1"] for i in range(6)]:issues.append("stage check mismatch")
            if cov==[["RESET_COV",str(1-mode),str(phase)]]:bins.add((mode,phase))
            else:issues.append("observed coverage mismatch")
            for level in ("WARNING","ERROR","FATAL"):
                if sum(bool(re.fullmatch(r"UVM_"+level+r"\s*:\s*0\s*",l.strip())) for l in raw)!=1:issues.append("UVM "+level)
            if len(obs)!=6 or any(len(x)!=18 for x in obs):issues.append("observation missing/malformed")
            else:
                word="89abcdef" if mode==0 else "12345678"
                rd_val="00000055" if mode==0 else "12345678"
                for i,x in enumerate(obs):
                    # Stage,time,PC,word,x10,rst,fetch,mem,penable,ready,rf_we,ram_en,counters.
                    pc="0000001c" if i in (0,3,4) else ("00000020" if i==5 else "00000000")
                    expected_word="12345678" if i<3 else word
                    expected_rd="00000055" if i<4 else rd_val
                    counts=["1","0","0","0","0"] if i<3 else ["1","0","1","1","0"]
                    if x[1]!=str(i) or x[3:7]!=[pc,expected_word,expected_rd,"0" if i in (1,2) else "1"] or x[13:18]!=counts:issues.append(f"stage {i} actual state/counter mismatch")
                    if i==0 and x[7:13]!=["0","1",str(phase),"0","0","0"]:issues.append("bad abort state")
                    if i in (1,2) and x[7:13]!=["1","0","0","0","0","0"]:issues.append("bad reset state")
                try:
                    t=[int(x[2]) for x in obs]
                    if not (t[0]+2==t[1] and t[1]<t[2]<t[3] and t[4]-t[3]==10*mode and t[5]>t[4]):
                        issues.append("timestamp mismatch")
                except ValueError:issues.append("bad timestamps")
            if not issues:status="PASS"
            elif any(len(x)==3 and x[2]=="0" for x in checks):status="FAIL"
            elif any("[RESET_TIMEOUT]" in x for x in raw):status="TIMEOUT"
        rows.append({"instruction":name,"abort_phase":ph,"status":status,"issues":issues})
summary={"planned":4,**{s:sum(r["status"]==s for r in rows) for s in ("PASS","FAIL","TIMEOUT","NOT_RUN","EVIDENCE_ERROR")},"observed_cross_bins":len(bins),"total_cross_bins":4,"cases":rows}
(out/"reset_summary.json").write_text(json.dumps(summary,indent=2)+"\n")
with (out/"reset_results.csv").open("w",newline="") as f:
    w=csv.writer(f);w.writerow(["instruction","abort_phase","status","issues"])
    for r in rows:w.writerow([r["instruction"],r["abort_phase"],r["status"],"; ".join(r["issues"])])
print(json.dumps(summary,indent=2))
sys.exit(0 if summary["PASS"]==4 else 1)

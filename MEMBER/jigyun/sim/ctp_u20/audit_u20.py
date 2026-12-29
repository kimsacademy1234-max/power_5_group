"""Audit two gap cases; only a real simulator log can be considered PASS."""
import json, re, csv, sys
from pathlib import Path

base=Path(__file__).resolve().parent
action=sys.argv[1]
# Independent expected values; do not derive them from actual DUT output.
cases=[(0,33,"LUI",0x08,0x7fffe537,10,0x7fffe000),
       (1,34,"AUIPC",0x10,0x7fffe597,11,0x7fffe010)]
rom=[int(x,16) for x in (base/"batches/rom.hex").read_text().splitlines()]
assert len(rom)==128
plan=(base/"batches/cases.txt").read_text().splitlines()
assert plan[0]=="2" and len(plan)==3
for (i,op,name,pc,w,rd,v),line in zip(cases,plan[1:]):
    t=line.split()
    assert len(t)==14
    assert int(t[0])==i and int(t[1])==op and int(t[2],16)==pc and int(t[3],16)==w
    assert int(t[6])==rd and int(t[9])==524286 and rom[pc//4]==w
    assert (w>>12)==0x7fffe and (w>>7)&31==rd
    assert (w&0x7f)==(0x37 if name=="LUI" else 0x17)
    assert ((w&0xfffff000)+(pc if name=="AUIPC" else 0))&0xffffffff==v

out=base/"reports";out.mkdir(exist_ok=True)
if action=="plan":
    (out/"host_plan.json").write_text(json.dumps({"kind":"HOST_PLAN_ONLY_NOT_DUT","cases":2,
            "missing_immediate":524286,"independent_decode":"PASS"},indent=2)+"\n")
    print("HOST PLAN ONLY: LUI and AUIPC encoding/expected values verified; no DUT PASS.")
    sys.exit(0)
if action!="report":sys.exit("usage: audit_u20.py plan|report")
rd=base/"results";log=rd/"sim.log";raw=log.read_text(errors="replace").splitlines() if log.exists() else []
result={};obs={};timeouts=set();errors=[]
for l in raw:
    f=l.split()
    if len(f)==16 and f[0]=="CASE_RESULT":
        i=int(f[1]); 
        if i in result:errors.append("duplicate result")
        result[i]=f
    elif len(f)==15 and f[0]=="COV_OBS":
        i=int(f[1])
        if i in obs:errors.append("duplicate observation")
        obs[i]=f
    elif len(f)==3 and f[0]=="CASE_TIMEOUT":timeouts.add(int(f[1]))
if raw:
    if set(result)|timeouts!={0,1}:errors.append("invalid/missing case IDs")
    if set(result)&timeouts:errors.append("duplicate result/timeout")
    if not (rd/"run_status").exists() or (rd/"run_status").read_text().strip()!="0":errors.append("simulator exit missing/nonzero")
    if raw.count("BATCH_APB 0 0 0 0")!=1:errors.append("APB not idle")
    if raw.count("BATCH_SUMMARY 2 0 0 2")!=1:errors.append("batch summary not 2 PASS")
    for level in ("WARNING","ERROR","FATAL"):
        if sum(bool(re.fullmatch("UVM_"+level+r"\s*:\s*0\s*",x.strip())) for x in raw)!=1:errors.append("UVM "+level+" nonzero/missing")
rows=[]
for i,op,name,pc,w,reg,v in cases:
    rec=result.get(i); o=obs.get(i);actual=rec[10] if rec else ""
    status="NOT_RUN" if not raw else "EVIDENCE_ERROR"
    if i in timeouts:status="TIMEOUT"
    elif rec:
        if rec[2]!=str(op) or rec[3:9]!=["1"]*6 or rec[9:11]!=[f"{v:08x}"]*2 or rec[11:13]!=[f"{pc+4:08x}"]*2:
            status="FAIL"
        elif o and o[2]==str(op) and o[3]==f"{pc:08x}" and o[4]==f"{w:08x}" and o[7]==str(reg) and o[13]==f"{pc+4:08x}" and not errors:
            status="PASS"
        else:errors.append("missing/invalid actual observation or batch issue for "+name)
    rows.append([name,"0x7fffe",f"{pc:08x}",f"{v:08x}",actual,status])
with (out/"u20_results.csv").open("w",newline="") as f:
    writer=csv.writer(f);writer.writerow(["instruction","immediate","pc","expected","actual","status"]);writer.writerows(rows)
summary={"planned":2,"pass":sum(r[-1]=="PASS" for r in rows),"results":{r[0]:r[-1] for r in rows},"issues":errors,"ctp_closed":False}
(out/"u20_summary.json").write_text(json.dumps(summary,indent=2)+"\n");print(json.dumps(summary,indent=2))
sys.exit(0 if summary["pass"]==2 and not errors else 1)

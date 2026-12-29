#!/usr/bin/env python3
"""Host plan audit and actual VCS log report. Never creates simulator PASS records."""
import argparse
import csv
import json
import re
from collections import Counter
from pathlib import Path

OPS = {"BEQ": 27, "BNE": 28, "BLT": 29, "BGE": 30, "BLTU": 31, "BGEU": 32, "JAL": 35}
F3 = {0:"BEQ", 1:"BNE", 4:"BLT", 5:"BGE", 6:"BLTU", 7:"BGEU"}
MASK = 0xffffffff

def sign(v, bits):
    return v - (1 << bits) if v & (1 << (bits-1)) else v

def index(root):
    cases = []
    for line in (root/"index.txt").read_text().splitlines():
        batch, op, num, off, src, dst, instr, mark, marker = line.split()
        cases.append(dict(batch=batch, op=op, id=int(num), off=int(off), src=int(src,16),
                          dst=int(dst,16), instr=int(instr,16), mark=int(mark,16), marker=int(marker)))
    assert len(cases) == 28
    expected = {("JAL", x) for x in (-8192,-4096,-2048,-1024,-512,512,1024,2048,4096,8192)}
    expected |= {(op,x) for op in F3.values() for x in (2048,4092,-4096)}
    assert {(c["op"],c["off"]) for c in cases} == expected
    assert [c["id"] for c in cases] == list(range(0,56,2))
    assert len({c["batch"] for c in cases}) == 28
    return cases

def plan(root, out):
    """Independent tiny interpreter for only the instructions in generated ROMs."""
    for c in index(root):
        rom = [int(v,16) for v in (root/(c["batch"]+".rom")).read_text().splitlines()]
        assert len(rom)==4096 and c["dst"]==c["src"]+c["off"]
        assert rom[c["src"]//4]==c["instr"] and rom[c["dst"]//4]==c["mark"]
        assert rom[(c["src"]+4)//4]==rom[(c["dst"]+4)//4]==0x6f
        rows=(root/(c["batch"]+".txt")).read_text().splitlines()
        assert rows[0]=="2" and len(rows)==3
        plans=[x.split() for x in rows[1:]]
        assert [int(x[0]) for x in plans]==[c["id"],c["id"]+1]
        assert [int(x[1]) for x in plans]==[OPS[c["op"]],10]
        assert [int(x[2],16) for x in plans]==[c["src"],c["dst"]]
        assert [int(x[3],16) for x in plans]==[c["instr"],c["mark"]]
        assert int(plans[0][10])==c["off"] and int(plans[1][9])==c["marker"]
        regs=[0]*32; pc=0; seen=[]
        for _ in range(30):
            assert pc%4==0 and 0<=pc<16384
            w=rom[pc//4]; opc=w&127; rd=(w>>7)&31; f3=(w>>12)&7; rs1=(w>>15)&31; rs2=(w>>20)&31
            a,b=regs[rs1],regs[rs2]; imm=sign(w>>20,12)
            nxt=pc+4; result=None
            if opc==0x13 and f3==0: result=a+imm
            elif opc==0x37: result=w&0xfffff000
            elif opc==0x67 and f3==0: result=pc+4; nxt=(a+imm)&0xfffffffe
            elif opc==0x6f:
                off=sign(((w>>31)<<20)|(((w>>12)&255)<<12)|(((w>>20)&1)<<11)|(((w>>21)&1023)<<1),21)
                result=pc+4; nxt=pc+off
            elif opc==0x63:
                off=sign(((w>>31)<<12)|(((w>>7)&1)<<11)|(((w>>25)&63)<<5)|(((w>>8)&15)<<1),13)
                taken={0:a==b,1:a!=b,4:sign(a,32)<sign(b,32),5:sign(a,32)>=sign(b,32),6:a<b,7:a>=b}[f3]
                if taken: nxt=pc+off
            else: raise ValueError(f"unexpected {w:08x}")
            if pc==c["src"]:
                assert not seen and nxt==c["dst"] and off==c["off"] and regs[21]==0
                if c["op"]=="JAL": assert opc==0x6f and rd==10
                else:
                    assert opc==0x63 and F3[f3]==c["op"] and taken
                    assert [rs1,rs2,a,b]==[int(plans[0][4]),int(plans[0][5]),int(plans[0][7],16),int(plans[0][8],16)]
                seen.append(pc)
            if result is not None and rd: regs[rd]=result&MASK
            if pc==c["dst"]:
                assert seen==[c["src"]] and opc==0x13 and f3==0 and rs1==0 and rd==21
                assert regs[21]==c["marker"] and nxt==pc+4
                if c["op"]=="JAL": assert regs[10]==c["src"]+4
                seen.append(pc);break
            pc=nxt
        assert seen==[c["src"],c["dst"]]
    out.mkdir(parents=True,exist_ok=True)
    (out/"host_plan.json").write_text(json.dumps({"kind":"HOST_PLAN_ONLY_NOT_DUT","transfers":28,
        "marker_instructions":28,"rom_bytes":16384,"independent_interpretation":"PASS"},indent=2)+"\n")
    print("HOST PLAN ONLY: 28 transfer + 28 marker paths independently audited. No RTL PASS.")

def report(root, out, results):
    rows=[];summary=Counter(); notes=[]
    for c in index(root):
        rd=results/c["batch"]; log=rd/"sim.log"; errs=[]; line_results={}; obs={}; timeouts=[]
        st="NOT_RUN"; actual_pc=actual_link=actual_marker=""
        if log.exists():
            raw=log.read_text(errors="replace").splitlines()
            for line in raw:
                f=line.split()
                if not f: continue
                if f[0]=="CASE_RESULT" and len(f)==16:
                    i=int(f[1])
                    if i in line_results: errs.append("duplicate result")
                    line_results[i]=f
                elif f[0]=="CASE_TIMEOUT" and len(f)==3: timeouts.append(int(f[1]))
                elif f[0]=="COV_OBS" and len(f)==15:
                    i=int(f[1])
                    if i in obs: errs.append("duplicate observation")
                    obs[i]=f
            ids={c["id"],c["id"]+1}
            if set(line_results)|set(timeouts)!=ids: errs.append("missing/unexpected result IDs")
            if set(line_results)&set(timeouts) or len(timeouts)!=len(set(timeouts)): errs.append("duplicate timeout/result")
            if not (rd/"run_status").is_file() or (rd/"run_status").read_text().strip()!="0":
                errs.append("simulator exit missing/nonzero")
            if timeouts: st="TIMEOUT"
            elif any(f[3]!="1" for f in line_results.values()): st="FAIL"
            else: st="EVIDENCE_ERROR"
            if set(line_results)==ids and not timeouts:
                t,m=(line_results[c["id"]],line_results[c["id"]+1])
                actual_pc=t[12];actual_link=t[10] if c["op"]=="JAL" else "";actual_marker=m[10]
                target=f'{c["dst"]:08x}'; expected_data=f'{(c["src"]+4 if c["op"]=="JAL" else c["dst"]):08x}'
                value=f'{c["marker"]:08x}'; succ=f'{c["dst"]+4:08x}'
                # All original V2 checks must pass, and the observed values must
                # separately equal the independent CTP target and marker.
                cond=(t[2]==str(OPS[c["op"]]) and m[2]=="10" and
                      t[3:9]==m[3:9]==["1"]*6 and
                      t[9].lower()==t[10].lower()==expected_data and
                      t[11].lower()==t[12].lower()==target and
                      m[9].lower()==m[10].lower()==value and m[11].lower()==m[12].lower()==succ)
                if not cond: st="FAIL"; errs.append("checker flags or independent expected/actual mismatch")
                if set(obs)!=ids: errs.append("missing/unexpected observations")
                else:
                    for i,pc,w,npc,op in ((c["id"],c["src"],c["instr"],c["dst"],OPS[c["op"]]),
                                          (c["id"]+1,c["dst"],c["mark"],c["dst"]+4,10)):
                        f=obs[i]
                        if (int(f[2])!=op or f[3].lower()!=f"{pc:08x}" or
                            f[4].lower()!=f"{w:08x}" or f[13].lower()!=f"{npc:08x}"):
                            errs.append("actual PC/instruction observation mismatch")
                    if c["op"]!="JAL" and obs[c["id"]][12]!="1": errs.append("actual branch not taken")
                if raw.count("BATCH_SUMMARY 2 0 0 2")!=1: errs.append("batch summary not 2 PASS")
                if raw.count("BATCH_APB 0 0 0 0")!=1: errs.append("unexpected APB activity/error")
                for level in ("WARNING","ERROR","FATAL"):
                    if sum(bool(re.fullmatch(r"UVM_"+level+r"\s*:\s*0\s*",l.strip())) for l in raw)!=1:
                        errs.append("UVM "+level+" count not zero/missing")
                if cond and not errs: st="PASS"
            if errs: notes.append({"batch":c["batch"],"issues":errs})
        summary[st]+=1
        rows.append([c["batch"],c["op"],c["off"],f'{c["src"]:08x}',f'{c["dst"]:08x}',actual_pc,
                     f'{c["src"]+4:08x}' if c["op"]=="JAL" else "",actual_link,
                     f'{c["marker"]:08x}',actual_marker,st])
    out.mkdir(parents=True,exist_ok=True)
    with (out/"long_results.csv").open("w",newline="") as f:
        w=csv.writer(f);w.writerow(["batch","instruction","offset","source_pc","expected_target","actual_target",
            "expected_link","actual_link","expected_marker","actual_marker","status"]);w.writerows(rows)
    jal_pass=sum(x[-1]=="PASS" and x[1]=="JAL" for x in rows)
    branch_pass=sum(x[-1]=="PASS" and x[1]!="JAL" for x in rows)
    data={"scope":"extended simulation ROM ONLY","planned_transfers":28,"planned_marker_instructions":28,
          "results":dict(summary),"jal_gap_pass":jal_pass,"jal_gap_planned":10,
          "branch_taken_gap_pass":branch_pass,"branch_taken_gap_planned":18,"issues":notes,
          "ctp_closed":False}
    (out/"long_summary.json").write_text(json.dumps(data,indent=2)+"\n")
    print(json.dumps(data,indent=2))
    return 0 if summary["PASS"]==28 else 1

if __name__=="__main__":
    p=argparse.ArgumentParser()
    p.add_argument("action",choices=["plan","report"]);p.add_argument("batches",type=Path)
    p.add_argument("output",type=Path);p.add_argument("--results",type=Path)
    args=p.parse_args()
    if args.action=="plan":plan(args.batches,args.output)
    else:
        if args.results is None:p.error("--results required")
        raise SystemExit(report(args.batches,args.output,args.results))

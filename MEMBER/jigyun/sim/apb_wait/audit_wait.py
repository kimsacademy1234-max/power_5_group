"""Independent ROM check and evidence audit. Host plan is never DUT evidence."""
import csv
import json
import re
import sys
from pathlib import Path

base = Path(__file__).resolve().parent
delays = (0, 1, 3, 8)
names = ("SB", "SH", "SW", "LB", "LH", "LW", "LBU", "LHU")
ops = (24, 25, 26, 19, 20, 21, 22, 23)
values = (0x1234ef78, 0xcdefef78, 0x89abcdef, 0xffffffef,
          0xffffcdef, 0x89abcdef, 0xef, 0xcdef)
addresses = (5, 6, 4, 4, 4, 4, 4, 4)
f3s = (0, 1, 2, 0, 1, 2, 4, 5)
pcs = tuple(0x2c + 4*i for i in range(8))
before = (0x12345678, 0x1234ef78, 0xcdefef78) + (0x89abcdef,)*5

def sx(value, bits):
    return value - (1 << bits) if value & (1 << (bits-1)) else value

def plan_check():
    rom = [int(x,16) for x in (base/"batches/rom.hex").read_text().splitlines()]
    plan = (base/"batches/cases.txt").read_text().splitlines()
    assert len(rom)==128 and plan[0]=="8" and len(plan)==9
    # Independent decoder/interpreter of actual initialization and IUT words.
    reg = {0:0}
    ram = bytearray(256)
    observed = []
    for i,w in enumerate(rom[:20]):
        pc=i*4
        opc=w&127; rd=(w>>7)&31; f3=(w>>12)&7
        r1=(w>>15)&31; r2=(w>>20)&31; imm=sx(w>>20,12)
        if opc==0x37:
            reg[rd]=w&0xfffff000
        elif opc==0x13:
            assert f3==0
            if rd: reg[rd]=(reg[r1]+imm)&0xffffffff
        elif opc in (0x23,3):
            if opc==0x23: imm=sx(((w>>25)<<5)|((w>>7)&31),12)
            addr=reg[r1]+imm
            offset=addr-0x10000000
            width={0:1,1:2,2:4,4:1,5:2}[f3]
            assert 0<=offset<=256-width and offset%width==0
            k=offset&~3
            old=int.from_bytes(ram[k:k+4],"little")
            if opc==0x23:
                ram[offset:offset+width]=(reg[r2]&((1<<(width*8))-1)).to_bytes(width,"little")
                actual=int.from_bytes(ram[k:k+4],"little")
            else:
                assert reg[rd]==0x55
                actual=int.from_bytes(ram[offset:offset+width],"little",signed=f3 in (0,1))&0xffffffff
                reg[rd]=actual
            if pc==0x28:
                assert opc==0x23 and offset==4 and actual==0x12345678
                continue
            idx=len(observed)
            assert idx<8 and pc==pcs[idx] and f3==f3s[idx] and offset==addresses[idx]
            assert old==before[idx] and actual==values[idx]
            t=plan[idx+1].split()
            assert len(t)==14
            assert [int(t[j]) for j in (0,1,4,5,6,9,10,13)]==[
                idx,ops[idx],5,6 if idx<3 else 0,0 if idx<3 else 10+idx-3,offset,0,-1]
            assert [int(t[j],16) for j in (2,3,7,8,11,12)]==[
                pc,w,0x10000000,0x89abcdef if idx<3 else 0,addr,old]
            observed.append(actual)
        elif opc==0x6f:
            assert pc==0x4c and w==0x0000006f
        else:
            raise AssertionError("unexpected opcode")
    assert tuple(observed)==values and all(w==0x13 for w in rom[20:])
    return rom

rom=plan_check()
out=base/"reports"
out.mkdir(exist_ok=True)
if sys.argv[1]=="plan":
    (out/"host_plan.json").write_text(json.dumps({
        "type":"HOST_PLAN_ONLY_NOT_DUT", "case_count":32, "rom_instructions_checked":8,
        "wait_lengths":delays,"decoder":"PASS"},indent=2)+"\n")
    print("HOST PLAN ONLY: 8 instruction encodings/expected values checked x 4 waits. No DUT PASS.")
    sys.exit(0)
if sys.argv[1]!="report": sys.exit("usage: audit_wait.py plan|report")

rows=[]; batches=[]; observed_bins=set()
for delay in delays:
    rd=base/"results"/f"wait_{delay:02d}"
    p=rd/"sim.log"
    raw=p.read_text(errors="replace").splitlines() if p.exists() else []
    issues=[]; results={}; obs={}; waits={}; checks={}; cycles={}; done=[]; to=set()
    events={k:{} for k in ("MON_IN","SCB_RX_IN","MON_OUT","COV_SAMPLE","SCB_RX_OUT","SCB_CHECK")}
    def unique(dest,key,val):
        if key in dest: issues.append(f"duplicate record {key}")
        dest[key]=val
    for l in raw:
        f=l.split()
        if not f: continue
        try:
            if f[0]=="CASE_RESULT" and len(f)==16: unique(results,int(f[1]),f)
            elif f[0]=="CASE_TIMEOUT" and len(f)==3:
                if int(f[1]) in to: issues.append("duplicate timeout")
                to.add(int(f[1]))
            elif f[0]=="COV_OBS" and len(f)==15: unique(obs,int(f[1]),f)
            elif f[0]=="WAIT_OBS" and len(f)==5: unique(waits,int(f[1]),f)
            elif f[0]=="WAIT_CHECK" and len(f)==10: unique(checks,int(f[1]),f)
            elif f[0]=="WAIT_CYCLE" and len(f)==10: cycles.setdefault(int(f[1]),[]).append(f)
            elif f[0]=="APB_DONE" and len(f)==6: done.append(f)
            elif f[0] in ("CASE_RESULT","CASE_TIMEOUT","COV_OBS","WAIT_OBS","WAIT_CHECK","WAIT_CYCLE","APB_DONE"):
                issues.append("malformed "+f[0])
            if f[0]=="UVM_INFO":
                m=re.search(r"@\s*(\d+)\s+ns: .*?\[(MON_IN|SCB_RX_IN|MON_OUT|COV_SAMPLE|SCB_RX_OUT|SCB_CHECK)\] id=(\d+)",l)
                if m: unique(events[m[2]],int(m[3]),int(m[1]))
        except (ValueError,IndexError): issues.append("malformed evidence record")
    ids=set(range(8))
    if raw:
        if set(results)|to!=ids or set(results)&to: issues.append("missing, extra, or conflicting result IDs")
        if any(set(x)-ids for x in (obs,waits,checks,cycles,*events.values())): issues.append("unexpected observation ID")
        if set(obs)!=ids or set(waits)!=ids: issues.append("missing coverage observations")
        if not (rd/"run_status").is_file() or (rd/"run_status").read_text().strip()!="0": issues.append("simulator exit missing/nonzero")
        if raw.count(f"BATCH_APB 9 9 {9*delay} 0")!=1: issues.append("global protocol/count mismatch")
        if raw.count("BATCH_SUMMARY 8 0 0 8")!=1: issues.append("batch not 8 PASS")
        for level in ("WARNING","ERROR","FATAL"):
            if sum(bool(re.fullmatch(r"UVM_"+level+r"\s*:\s*0\s*",x.strip())) for x in raw)!=1:
                issues.append("UVM "+level+" nonzero/missing")
        if len(done)!=9: issues.append("APB completion count mismatch")
        else:
            for j,f in enumerate(done):
                expected_address=4 if j==0 else addresses[j-1]
                expected_pc=0x28 if j==0 else pcs[j-1]
                if f[1:4]!=[str(j+1),f"{0x10000000+expected_address:08x}",str(int(j<=3))] or f[5]!=f"{expected_pc:08x}":
                    issues.append("APB completion order/address/direction mismatch")
    for i,name in enumerate(names):
        r=results.get(i); c=checks.get(i); o=obs.get(i); w=waits.get(i)
        actual=r[10] if r else ""
        status="NOT_RUN" if not raw else ("TIMEOUT" if i in to else "EVIDENCE_ERROR")
        if w and w[2]==str(ops[i]) and w[3] in map(str,delays):
            observed_bins.add((ops[i],int(w[3])))
        if r:
            try:
                tin,commit,tout=map(int,r[13:16]); access=tin+30+10*delay
                expected=f"{values[i]:08x}"; epc=f"{pcs[i]+4:08x}"; pc=f"{pcs[i]:08x}"
                data_good=r[2:9]==[str(ops[i])]+["1"]*6 and r[9:13]==[expected,expected,epc,epc]
                expected_check=[str(i),str(ops[i]),str(delay),str(delay),"0","0","0","0",str(access)]
                check_good=bool(c and c[1:]==expected_check)
                cov_good=bool(o and o[2:5]==[str(ops[i]),pc,f"{rom[pcs[i]//4]:08x}"] and
                    o[5:8]==["5","6" if i<3 else "-1","-1" if i<3 else str(i+7)] and
                    o[8]=="10000000" and o[9]==("89abcdef" if i<3 else "00000000") and
                    o[10:12]==[f"{0x10000000+addresses[i]:08x}",f"{before[i]:08x}"] and
                    o[13]==epc and (i<3 or o[14]==expected) and
                    w and w[1:]==[str(i),str(ops[i]),str(delay),str(access)])
                wc=cycles.get(i,[])
                cycle_good=len(wc)==delay and all(f[2:]==[
                    str(j+1),str(tin+30+10*j),pc,"1","0","0","0","0"]
                    for j,f in enumerate(wc))
                time_good=(commit==access+(0 if i<3 else 10) and tout==commit+20 and
                    events["MON_IN"].get(i)==events["SCB_RX_IN"].get(i)==tin and
                    all(events[k].get(i)==tout for k in ("MON_OUT","COV_SAMPLE","SCB_RX_OUT","SCB_CHECK")) and
                    len(done)==9 and done[i+1][4]==str(access))
                if not data_good or (c and not check_good): status="FAIL"
                elif check_good and cov_good and cycle_good and time_good and not issues: status="PASS"
                else: status="EVIDENCE_ERROR"
            except (ValueError,IndexError): status="EVIDENCE_ERROR"
        rows.append([delay,name,f"{pcs[i]:08x}",f"{values[i]:08x}",actual,
                     c[4] if c else "",c[5] if c else "",c[6] if c else "",
                     c[7] if c else "",c[8] if c else "",status])
    batches.append({"wait":delay,"issues":issues,"log":bool(raw)})
with (out/"wait_results.csv").open("w",newline="") as f:
    wr=csv.writer(f);wr.writerow(["wait_expected","instruction","pc","expected","actual","wait_observed",
                 "wait_error","early_ram","early_rf_we","pre_changed","status"]);wr.writerows(rows)
statuses={s:sum(r[-1]==s for r in rows) for s in ("PASS","FAIL","TIMEOUT","NOT_RUN","EVIDENCE_ERROR")}
summary={"planned":32,**statuses,"observed_cross_bins":len(observed_bins),"total_cross_bins":32,
         "passing_case_bins":statuses["PASS"],"batches":batches,"scope":"APB delay supplement, not ISA certification"}
(out/"wait_summary.json").write_text(json.dumps(summary,indent=2)+"\n")
print(json.dumps(summary,indent=2))
sys.exit(0 if statuses["PASS"]==32 else 1)

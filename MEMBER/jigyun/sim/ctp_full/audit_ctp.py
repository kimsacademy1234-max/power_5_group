#!/usr/bin/env python3
"""Offline ROM/manifest audit and UVM observation aggregation.
No simulator results are synthesized by this program. 'audit' runs independent
architectural interpretation only; 'report' reads actual UVM logs only.
"""
import argparse, csv, json, re
from pathlib import Path
from collections import defaultdict, Counter
OPS = ("ADD SUB SLL SLT SLTU XOR SRL SRA OR AND ADDI SLTI SLTIU XORI ORI ANDI SLLI SRLI SRAI "
       "LB LH LW LBU LHU SB SH SW BEQ BNE BLT BGE BLTU BGEU LUI AUIPC JAL JALR NOP").split()
MASK=0xffffffff
EDGES=[0,1,2,0x80000000,0x80000001,0x7fffffff,0x7ffffffe,0xffffffff,0xfffffffe,0xaaaaaaaa,0x55555555,0x40000002]
IMM=[0,1,2,3,4,8,16,32,64,128,256,512,1023,1024,2047,-2048,-2047,-2,-1,1795]
SH=[0,1,19,30,31]
BIMM=[4,8,16,2048,4092,-4,-8,-4096]
JIMM=[d*(2**k) for k in range(2,14) for d in (-1,1)]
UIMM=[0,1,2,3,4,8,16,32,64,128,256,512,1024,2048,4096,8192,16384,32768,65536,131072,262143,262144,524287,-524288,-524287,-2,-1]
def sign(x,n):return (x^(1<<(n-1)))-(1<<(n-1))
def edge(x):
    if x in EDGES[:11]:return EDGES.index(x)
    return 11 if (x&0xc0000007)==0x40000002 else None
def group(op):
    return "R" if op<10 else "I" if op<19 else "IL" if op<24 else "S" if op<27 else "B" if op<33 else "U" if op<35 else "J" if op<37 else "N"
def size(op):return 1 if op in (19,22,24) else 2 if op in (20,23,25) else 4
def decode(w):
    opc=w&127;d=(w>>7)&31;f=(w>>12)&7;r1=(w>>15)&31;r2=(w>>20)&31;f7=w>>25
    v=sign(w>>20,12);off=0
    if opc==0x33:
        op={(0,0):0,(0,32):1,(1,0):2,(2,0):3,(3,0):4,(4,0):5,(5,0):6,(5,32):7,(6,0):8,(7,0):9}[f,f7]
    elif opc==0x13:
        op={0:10,2:11,3:12,4:13,6:14,7:15,1:16,5:18 if f7==32 else 17}[f]
        if f in (1,5):v=r2
        if w==0x13:op=37
    elif opc==3:op={0:19,1:20,2:21,4:22,5:23}[f]
    elif opc==0x23:
        op={0:24,1:25,2:26}[f];v=sign((w>>25)<<5|d,12)
    elif opc==0x63:
        op={0:27,1:28,4:29,5:30,6:31,7:32}[f]
        off=sign(((w>>31)&1)<<12|((w>>7)&1)<<11|((w>>25)&63)<<5|((w>>8)&15)<<1,13)
    elif opc in (0x37,0x17):op=33 if opc==0x37 else 34;v=sign(w>>12,20)
    elif opc==0x6f:
        op=35;off=sign(((w>>31)&1)<<20|((w>>12)&255)<<12|((w>>20)&1)<<11|((w>>21)&1023)<<1,21)
    elif opc==0x67:op=36
    else:raise ValueError(f"invalid opcode {w:08x}")
    return op,r1,r2,d,v,off
def load_cases(path,head=True):
    ls=path.read_text().splitlines()
    rows=ls[1:] if head else ls
    if head:assert int(ls[0])==len(rows)
    out=[]
    for line in rows:
        j,o,pc,w,r1,r2,d,a,b,imm,off,addr,m,probe=line.split()
        out.append(dict(id=int(j),op=int(o),pc=int(pc,16),instr=int(w,16),r1=int(r1),r2=int(r2),rd=int(d),
                        a=int(a,16),b=int(b,16),imm=int(imm),off=int(off),addr=int(addr,16),word=int(m,16),probe=int(probe)))
    return out
def do_step(rom,pc,regs,ram):
    assert 0<=pc<512 and pc%4==0, f"PC {pc:08x} outside ROM"
    w=rom[pc//4];o,r1,r2,d,imm,off=decode(w);a,b=regs[r1],regs[r2];s=sign(a,32);t=sign(b,32)
    npc=pc+4;g=group(o);ret=None;addr=None;word=None;taken=None
    if g=="R":ret=[a+b,a-b,a<<(b&31),int(s<t),int(a<b),a^b,a>>(b&31),s>>(b&31),a|b,a&b][o]
    elif g=="I":
        ret=[a+imm,int(s<imm),int(a<(imm&MASK)),a^imm,a|imm,a&imm,a<< (imm&31),a>>(imm&31),s>>(imm&31)][o-10]
    elif g in ("IL","S"):
        addr=(a+imm)&MASK;k=addr-0x10000000;sz=size(o)
        assert 0<=k<=256-sz and k%sz==0,f"bad memory {addr:08x}"
        word=int.from_bytes(ram[k&~3:(k&~3)+4],"little")
        if g=="IL":
            ret=int.from_bytes(ram[k:k+sz],"little")
            if o in (19,20):ret=sign(ret,8*sz)
        else:ram[k:k+sz]=(b&((1<<(8*sz))-1)).to_bytes(sz,"little")
    elif g=="B":
        taken=[a==b,a!=b,s<t,s>=t,a<b,a>=b][o-27]
        if taken:npc=(pc+off)&MASK
    elif o==33:ret=imm<<12
    elif o==34:ret=pc+(imm<<12)
    elif o==35:ret=pc+4;npc=(pc+off)&MASK
    elif o==36:ret=pc+4;npc=((a+imm)&MASK)&~1
    elif o==37:ret=0
    if ret is not None and d:regs[d]=ret&MASK
    regs[0]=0
    return npc,w,o,r1,r2,d,a,b,imm,off,addr,word,taken
def profile(op):
    g=group(op);nz=op in (3,4,11,12,16,17,18)
    if g=="R":return ["cp_asm_count","cp_rs1","cp_rs2","cp_rd"+("_nx0" if nz else ""),"cp_rs1_edges","cp_rs2_edges","cr_rs1_rs2_edges","cmp_rs1_rs2"]+["cmp_"+s+("_nx0" if nz else "") for s in ("rd_rs1","rd_rs2","rd_rs1_rs2")]
    if g=="I":
        if op in (16,17,18):return ["cp_asm_count","cp_rs1","cp_rd_nx0","cp_rs1_edges","cp_imm_edges_uimm","cr_rs1_imm_edges_uimm","cmp_rd_rs1_nx0","cp_uimm"]
        return ["cp_asm_count","cp_rs1","cp_rd"+("_nx0" if nz else ""),"cp_rs1_edges","cr_rs1_imm_edges","cmp_rd_rs1"+("_nx0" if nz else ""),"cp_imm_edges"]
    if g=="IL":
        return ["cp_asm_count","cp_rs1_nx0","cp_rd","cmp_rd_rs1_nx0","cp_imm_edges","cp_align_"+{1:"byte",2:"hword",4:"word"}[size(op)],"cp_memval_"+{1:"byte",2:"hword",4:"word"}[size(op)]]
    if g=="S":return ["cp_asm_count","cp_rs1_nx0","cp_rs2","cp_rs2_edges","cp_imm_edges","cp_align_"+{1:"byte",2:"hword",4:"word"}[size(op)]]
    if g=="B":return ["cp_asm_count","cp_rs1","cp_rs2","cp_rs1_edges","cp_rs2_edges","cr_rs1_rs2_edges_offset","cmp_rs1_rs2","cp_offset","cp_imm_edges_branch"]
    if g=="U":return ["cp_asm_count","cp_rd","cp_imm_edges_20bit"]
    if op==35:return ["cp_asm_count","cp_rd","cp_offset","cp_imm_edges_jal"]
    if op==36:return ["cp_asm_count","cp_rs1_nx0","cp_rd","cmp_rd_rs1_nx0","cp_offset","cp_offset_lsbs","cp_imm_edges"]
    return ["cp_asm_count"]
def universe(k):
    if k=="cp_asm_count":return {0}
    if k.startswith(("cp_rs1","cp_rs2","cp_rd","cmp_")) and not k.endswith("edges"):return set(range(1 if k.endswith("_nx0") else 0,32))
    if k in ("cp_rs1_edges","cp_rs2_edges"):return set(range(12))
    if k=="cr_rs1_rs2_edges":return {(a,b) for a in range(12) for b in range(12)}
    if k=="cr_rs1_rs2_edges_offset":return {(a,b,d) for a in range(12) for b in range(12) for d in (-1,1)}
    if k=="cr_rs1_imm_edges":return {(a,b) for a in range(12) for b in IMM}
    if k=="cr_rs1_imm_edges_uimm":return {(a,b) for a in range(12) for b in SH}
    if k=="cp_imm_edges":return set(IMM)
    if k=="cp_imm_edges_uimm":return set(SH)
    if k=="cp_imm_edges_jal":return set(JIMM)
    if k=="cp_imm_edges_branch":return set(BIMM)
    if k=="cp_imm_edges_20bit":return set(UIMM)
    if k=="cp_uimm":return set(range(32))
    if k=="cp_offset":return {-1,1}
    if k=="cp_offset_lsbs":return {(a,b) for a in range(2) for b in range(2)}
    if k.startswith("cp_align_"):return set(range(0,8,{"byte":1,"hword":2,"word":4}[k.split("_")[-1]]))
    if k.startswith("cp_memval_"):
        n={"byte":8,"hword":16,"word":32}[k.split("_")[-1]]
        return {0,1,(1<<(n-1))-1,1<<(n-1),(1<<n)-1}
    raise ValueError(k)
def sample(hits,op,pc,w,r1,r2,rd,a,b,addr,word,load_value=None):
    # Decode actual instruction for immediate and offset, not from manifest.
    o,_,_,_,imm,off=decode(w)
    if o!=op:return
    e1,e2=edge(a),edge(b)
    direction=None
    if group(op)=="B" or op==35:direction=1 if off>0 else -1 if off<0 else None
    if op==36:
        target=(a+imm)&MASK
        direction=1 if target>pc else -1 if target<pc else None
    h={"cp_asm_count":0,"cp_rs1":r1,"cp_rs2":r2,"cp_rd":rd,"cp_rs1_nx0":r1,"cp_rd_nx0":rd,
       "cp_rs1_edges":e1,"cp_rs2_edges":e2,"cr_rs1_rs2_edges":(e1,e2),
       "cr_rs1_rs2_edges_offset":(e1,e2,direction),"cr_rs1_imm_edges":(e1,imm),
       "cr_rs1_imm_edges_uimm":(e1,imm),"cp_imm_edges":imm,"cp_imm_edges_uimm":imm,
       "cp_imm_edges_jal":off,"cp_imm_edges_branch":off,"cp_imm_edges_20bit":imm,
       "cp_offset":direction,"cp_offset_lsbs":(a&1,imm&1),"cp_uimm":imm}
    for k,x,y,z in [("cmp_rs1_rs2",r1,r2,r1),("cmp_rd_rs1",rd,r1,rd),("cmp_rd_rs2",rd,r2,rd),("cmp_rd_rs1_rs2",rd,r1,rd if rd==r2 else -1)]:
        h[k]=h[k+"_nx0"]=z if x==y else -1
    if group(op) in ("IL","S") and addr is not None and word is not None:
        sz=size(op);suf={1:"byte",2:"hword",4:"word"}[sz]
        h["cp_align_"+suf]=addr%8
        if group(op)=="IL" and load_value is not None:
            h["cp_memval_"+suf]=load_value&((1<<(8*sz))-1)
    for k in profile(op):
        if h.get(k) in universe(k):hits[op,k].add(h[k])
def coverage_rows(hits):
    for o,name in enumerate(OPS):
        for k in profile(o):
            u=universe(k);have=hits[o,k]&u
            # Table 17 says "27" but doesn't enumerate U20 members. Explicit
            # local candidate set, not a verified normative bin mapping.
            status="U20_MAPPING_REVIEW" if k=="cp_imm_edges_20bit" else "MEASURED" 
            yield [name,k,len(have),len(u),round(100*len(have)/len(u),2),status,repr(sorted(u-have))]
def write_rows(path,headers,rows):
    with path.open("w",newline="") as f:
        wr=csv.writer(f);wr.writerow(headers);wr.writerows(rows)
def read_index(root):
    return [l.split() for l in (root/"index.txt").read_text().splitlines()]
def audit(root,dest):
    hits=defaultdict(set);n=0;counts=Counter()
    for g,name,batch,nstr,used in read_index(root):
        path=root/batch
        rom=[int(x,16) for x in (path/"rom.hex").read_text().splitlines()]
        assert len(rom)==128 and int(used)<=128
        cases=load_cases(path/"cases.txt")
        assert len(cases)==int(nstr)
        regs=[0]+[0x13579bdf^r for r in range(1,32)];ram=bytearray((i*37+19)%256 for i in range(256));pc=0;idx=0;probes={}
        for _ in range(3000):
            before=pc
            pc,w,o,r1,r2,d,a,b,imm,off,addr,word,taken=do_step(rom,pc,regs,ram)
            if before in probes:
                assert w==0x00000f93 and a==0 and regs[31]==0
                del probes[before]
            if idx<len(cases) and before==cases[idx]["pc"]:
                c=cases[idx];assert c["id"]==n and c["op"]==o and c["instr"]==w
                g=group(o)
                if g in ("R","I","IL","S","B") or o in (36,37):assert (r1,a)==(c["r1"],c["a"]),(name,c,a)
                if g in ("R","S","B"):assert (r2,b)==(c["r2"],c["b"])
                if g not in ("B","S"):assert d==c["rd"]
                if g in ("IL","S"):assert addr==c["addr"] and word==c["word"],(name,c,addr,word)
                if g in ("I","IL","S","U") or o==36:assert imm==c["imm"]
                if g=="B" or o==35:assert off==c["off"]
                if o==36:assert pc==before+c["off"]
                if c["probe"]>=0:probes[c["probe"]]=c["id"]
                sample(hits,o,before,w,r1,r2,d,a,b,addr,word,((word>>(8*(addr%4))) if group(o)=="IL" else None))
                idx+=1;n+=1;counts[name]+=1
            if idx==len(cases) and not probes:break
        assert idx==len(cases) and not probes,(batch,idx,probes)
    dest.mkdir(parents=True,exist_ok=True)
    rows=list(coverage_rows(hits))
    for row in rows:
        if row[5]=="MEASURED":row[5]="PLANNED_NOT_SIMULATED"
    write_rows(dest/"planned_bins.csv",["instruction","coverpoint","planned_hit","bins","planned_percent","mapping_status","missing"],rows)
    print("ARCHITECTURAL ROM AUDIT ONLY:",n,"cases",len(read_index(root)),"batches; no RTL results")
    print("planned case counts",dict(counts))
    print("planned gaps",[(r[0],r[1],r[2],r[3],r[6]) for r in rows if r[2]!=r[3]])
    (dest/"audit_summary.json").write_text(json.dumps({"kind":"HOST_ROM_INTERPRETER_NOT_DUT","cases":n,"batches":len(read_index(root)),"counts":counts,"planned_bin_gaps":[r for r in rows if r[2]!=r[3]]},indent=2))
def hx(s):
    try:return int(s,16)
    except ValueError:return None
def report(root,results,dest):
    hits=defaultdict(set);passed_hits=defaultdict(set);case_rows=[];summary=Counter();seen=set();errors=[];observed_ops=set();apb_rows=[];type_counts=defaultdict(Counter)
    planned=load_cases(root/"all_cases.txt",False)
    byid={c["id"]:c for c in planned}
    for g,name,batch,nstr,used in read_index(root):
        log=results/batch/"sim.log"
        if not log.exists():continue
        cases=load_cases(root/batch/"cases.txt")
        ids={c["id"] for c in cases}
        raw=log.read_text(errors="replace").splitlines()
        rcfile=log.parent/"run_status"
        if not rcfile.exists() or rcfile.read_text().strip()!="0":
            errors.append(f"{batch} simulator exit status missing/nonzero")
        local={};obs={};batch_summary=None;apb=None;uvm_counts={}
        for l in raw:
            f=l.split()
            if not f:continue
            if f[0]=="CASE_RESULT" and len(f)==16:
                id,o=map(int,f[1:3])
                if id not in ids or id in local or o!=byid[id]["op"]:errors.append(f"{batch} invalid/duplicate case {id}");continue
                local[id]=f[1:]
            elif f[0]=="CASE_TIMEOUT" and len(f)==3:
                id,o=map(int,f[1:3])
                if id not in ids or id in local or o!=byid[id]["op"]:errors.append(f"{batch} invalid/duplicate timeout {id}");continue
                local[id]=[str(id),str(o),"TIMEOUT"]
            elif f[0]=="COV_OBS" and len(f)==15:
                id,o=map(int,f[1:3])
                if id not in ids or id in obs or o!=byid[id]["op"]:errors.append(f"{batch} invalid/duplicate observation {id}");continue
                obs[id]=f[1:]
            elif f[0]=="BATCH_SUMMARY" and len(f)==5:batch_summary=list(map(int,f[1:]))
            elif f[0]=="BATCH_APB" and len(f)==5:apb=list(map(int,f[1:]))
            elif re.match(r"UVM_(ERROR|FATAL|WARNING)\s*:",l.strip()):
                key,val=l.strip().split(":",1)
                try:uvm_counts[key.strip()]=int(val.strip())
                except ValueError:pass
        counts=[sum(v[2]==k for v in local.values()) for k in ("1","0","TIMEOUT")]
        if batch_summary!=counts+[int(nstr)] or len(local)!=int(nstr):
            errors.append(f"{batch} missing/inconsistent BATCH_SUMMARY")
        if apb is None:errors.append(f"{batch} missing BATCH_APB")
        else:
            apb_rows.append([batch]+apb)
            if apb[0]!=apb[1] or apb[3]!=0:errors.append(f"{batch} APB protocol/incomplete transfer")
        if uvm_counts.get("UVM_FATAL",-1)!=0 or uvm_counts.get("UVM_ERROR",-1)!=counts[1]+counts[2]:
            errors.append(f"{batch} UVM summary missing or unexpected errors")
        for id,f in local.items():
            if id in seen:errors.append(f"duplicate global id {id}");continue
            seen.add(id);status={"1":"PASS","0":"FAIL","TIMEOUT":"TIMEOUT"}.get(f[2],"INVALID")
            summary[status]+=1;type_counts[g][status]+=1
            case_rows.append([batch,status]+f)
        for id,f in obs.items():
            if id not in local or local[id][2]=="TIMEOUT":continue
            o=int(f[1]);pc,w=hx(f[2]),hx(f[3])
            if pc!=byid[id]["pc"] or w!=byid[id]["instr"]:errors.append(f"{batch} invalid opcode observation {id}");continue
            r1,r2,rd=map(int,f[4:7]);a,b,addr,word=map(hx,f[7:11])
            if a is None or b is None:continue
            load_value=hx(f[13])
            sample(hits,o,pc,w,r1,r2,rd,a,b,addr,word,load_value)
            observed_ops.add(o)
            if local[id][2]=="1":sample(passed_hits,o,pc,w,r1,r2,rd,a,b,addr,word,load_value)
    dest.mkdir(parents=True,exist_ok=True)
    write_rows(dest/"case_results.csv",["batch","status","id","op","pass","input_ok","control_ok","data_ok","bus_ok","timing_ok","expected","actual","expected_pc","actual_pc","input_ns","commit_ns","output_ns"],case_rows)
    rows=[]
    for row in coverage_rows(hits):
        op=OPS.index(row[0]);k=row[1]
        if op not in observed_ops:row[4]="";row[5]="NOT_MEASURED"
        rows.append(row[:6]+[len(passed_hits[op,k]&universe(k)),row[6]])
    write_rows(dest/"coverage.csv",["instruction","coverpoint","observed_hits","bins","coverage_percent","mapping_status","pass_qualified_hits","missing_bins"],rows)
    write_rows(dest/"apb_batches.csv",["batch","setup","completed_access","wait_cycles","protocol_errors"],apb_rows)
    planned_group=Counter(group(c["op"]) for c in planned)
    write_rows(dest/"type_summary.csv",["type","planned","pass","fail","timeout","not_run_or_missing"],
               [[g,n,type_counts[g]["PASS"],type_counts[g]["FAIL"],type_counts[g]["TIMEOUT"],n-sum(type_counts[g].values())] for g,n in planned_group.items()])
    missing=len(planned)-len(seen)
    overall={"planned_cases":len(planned),"recorded_cases":len(seen),"not_run_or_missing":missing,"results":dict(summary),"evidence_integrity_errors":errors,"ctp_closed":False,
             "note":"Coverage is a union of observed bins, separate from PASS; no certification or automatic closure. U20 candidate mapping and ROM constraints need review."}
    (dest/"summary.json").write_text(json.dumps(overall,indent=2))
    print(json.dumps(overall,indent=2))
    return bool(errors or summary["FAIL"] or summary["TIMEOUT"])
if __name__=="__main__":
    p=argparse.ArgumentParser();p.add_argument("mode",choices=["audit","report"]);p.add_argument("batches",type=Path);p.add_argument("output",type=Path);p.add_argument("--results",type=Path)
    a=p.parse_args()
    if a.mode=="audit":audit(a.batches,a.output)
    else:
        if a.results is None:p.error("report needs --results")
        raise SystemExit(report(a.batches,a.results,a.output))

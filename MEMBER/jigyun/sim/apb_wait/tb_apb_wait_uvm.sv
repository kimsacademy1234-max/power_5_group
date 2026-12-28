`timescale 1ns/1ps
`include "uvm_macros.svh"

interface ctp_if(input logic clk, rst_n);
    logic execute, mem, wb, decode;
    logic pc_en, cpu_ready, ram_enable;
    int trace_wait_count=0;
    logic [31:0] pc, instr, a, b;
    logic [4:0] ra1, ra2, wa;
    logic rf_we, wreq, rreq, branch, taken, jal, jalr;
    logic [31:0] rf[1:31];
    logic [31:0] paddr, pwdata, prdata, rdata;
    logic [5:0] psel, pready;
    logic penable, pwrite;
    logic [2:0] itype;
    logic [7:0] ram[0:255];
    int trace_cycle=0, trace_id=-1;
    int mon_in_count=0, scb_rx_in_count=0, mon_out_count=0;
    int scb_rx_out_count=0, scb_check_count=0, cov_sample_count=0;
    logic [31:0] trace_pc, trace_a, trace_b, trace_expected, trace_actual, trace_next_pc;
    logic trace_pass=0;
endinterface

package ctp_pkg;
    import uvm_pkg::*;
    typedef enum int {ADD,SUB,SLL,SLT,SLTU,XOR,SRL,SRA,OR,AND,
        ADDI,SLTI,SLTIU,XORI,ORI,ANDI,SLLI,SRLI,SRAI,
        LB,LH,LW,LBU,LHU,SB,SH,SW,BEQ,BNE,BLT,BGE,BLTU,BGEU,
        LUI,AUIPC,JAL,JALR,NOP} op_t;
    typedef struct {
        int id, op, r1, r2, rd, imm, off, probe;
        logic [31:0] pc, instr, a, b, addr, word;
    } case_t;

    function automatic bit is_load(int op); return op>=LB && op<=LHU; endfunction
    function automatic bit is_store(int op); return op>=SB && op<=SW; endfunction
    function automatic bit is_branch(int op); return op>=BEQ && op<=BGEU; endfunction
    function automatic bit is_jump(int op); return op==JAL || op==JALR; endfunction
    function automatic bit has_r1(int op);
        return op<=SW || is_branch(op) || op==JALR || op==NOP;
    endfunction
    function automatic bit has_r2(int op); return op<=AND || is_store(op) || is_branch(op); endfunction
    function automatic bit has_rd(int op); return !is_store(op) && !is_branch(op); endfunction
    function automatic int width_bytes(int op);
        case(op)
            LB,LBU,SB: return 1;
            LH,LHU,SH: return 2;
            default: return 4;
        endcase
    endfunction
    function automatic logic [31:0] mask_size(int op);
        case(width_bytes(op))
            1:return 32'hff;
            2:return 32'hffff;
            default:return 32'hffffffff;
        endcase
    endfunction
    function automatic bit branch_ref(case_t p);
        case(p.op)
            BEQ:return p.a==p.b;
            BNE:return p.a!=p.b;
            BLT:return $signed(p.a)<$signed(p.b);
            BGE:return $signed(p.a)>=$signed(p.b);
            BLTU:return p.a<p.b;
            BGEU:return p.a>=p.b;
            default:return 0;
        endcase
    endfunction
    function automatic logic [31:0] pc_ref(case_t p);
        if(is_branch(p.op) && branch_ref(p)) return p.pc+p.off;
        if(p.op==JAL) return p.pc+p.off;
        if(p.op==JALR) return (p.a+p.imm)&32'hfffffffe;
        return p.pc+4;
    endfunction
    // Functional reference: independent of ALU, bus and actual DUT value.
    function automatic logic [31:0] result_ref(case_t p);
        logic [31:0] a,b,d,m;
        a=p.a;b=p.b;d=p.imm;
        m=(p.word>>(8*p.addr[1:0]))&mask_size(p.op);
        case(p.op)
            ADD:return a+b; SUB:return a-b; SLL:return a<<b[4:0];
            SLT:return {31'b0,$signed(a)<$signed(b)};
            SLTU:return {31'b0,a<b}; XOR:return a^b; SRL:return a>>b[4:0];
            SRA:return $signed(a)>>>b[4:0]; OR:return a|b; AND:return a&b;
            ADDI:return a+d; SLTI:return {31'b0,$signed(a)<$signed(d)};
            SLTIU:return {31'b0,a<d}; XORI:return a^d; ORI:return a|d; ANDI:return a&d;
            SLLI:return a<<d[4:0]; SRLI:return a>>d[4:0]; SRAI:return $signed(a)>>>d[4:0];
            LB:return {{24{m[7]}},m[7:0]}; LH:return {{16{m[15]}},m[15:0]};
            LW,LBU,LHU:return m;
            SB,SH,SW:return (p.word&~(mask_size(p.op)<<(8*p.addr[1:0]))) |
                ((b&mask_size(p.op))<<(8*p.addr[1:0]));
            LUI:return d<<12; AUIPC:return p.pc+(d<<12);
            JAL,JALR:return p.pc+4;
            default:return 0;
        endcase
    endfunction
    function automatic int edge_id(logic [31:0] v);
        case(v)
            0:return 0; 1:return 1; 2:return 2;
            32'h80000000:return 3;32'h80000001:return 4;
            32'h7fffffff:return 5;32'h7ffffffe:return 6;
            32'hffffffff:return 7;32'hfffffffe:return 8;
            32'haaaaaaaa:return 9;32'h55555555:return 10;
            default:if(v[31:30]===2'b01 && v[2:0]===3'b010)return 11;else return -1;
        endcase
    endfunction

    class ctp_plan extends uvm_object;
        `uvm_object_utils(ctp_plan)
        case_t items[128];
        int n;
        function new(string name="ctp_plan"); super.new(name); endfunction
        function void load_file();
            string path; int fd,fields;
            if(!$value$plusargs("PLAN=%s",path)) `uvm_fatal("PLAN","Missing +PLAN")
            fd=$fopen(path,"r"); if(!fd) `uvm_fatal("PLAN","Cannot open plan")
            fields=$fscanf(fd,"%d",n);
            if(fields!=1 || n<1 || n>128) `uvm_fatal("PLAN","Invalid case count")
            for(int i=0;i<n;i++)begin
                fields=$fscanf(fd,"%d %d %h %h %d %d %d %h %h %d %d %h %h %d",
                    items[i].id,items[i].op,items[i].pc,items[i].instr,
                    items[i].r1,items[i].r2,items[i].rd,items[i].a,items[i].b,
                    items[i].imm,items[i].off,items[i].addr,items[i].word,items[i].probe);
                if(fields!=14 || items[i].op<0 || items[i].op>37 ||
                   items[i].r1<0 || items[i].r1>31 || items[i].r2<0 || items[i].r2>31 ||
                   items[i].rd<0 || items[i].rd>31 || items[i].pc>=512 || items[i].pc[1:0]!=0 ||
                   (i>0 && items[i].pc<=items[i-1].pc))
                    `uvm_fatal("PLAN","Invalid manifest row")
            end
            $fclose(fd);
        endfunction
        function int find_slot(logic [31:0] pc);
            for(int i=0;i<n;i++)if(pc===items[i].pc)return i;
            return -1;
        endfunction
    endclass

    class ctp_transaction extends uvm_sequence_item;
        `uvm_object_utils(ctp_transaction)
        int slot,id,op,cycle,finish_cycle,setup_count,access_count;
        time in_time,out_time,access_time,commit_time;
        int wait_count;
        bit wait_bad, early_ram;
        logic [2:0] setup_type;
        logic [31:0] pc,instr,a,b,old_rd,result,next_pc;
        logic [4:0] ra1,ra2,wa,commit_wa;
        logic we,wreq,rreq,branch,taken,jal,jalr,commit_we;
        logic [31:0] setup_addr,setup_data,addr,pwdata,prdata,rdata,word_before,word_after;
        logic [5:0] bus_sel;
        logic [2:0] bus_type;
        logic setup_write,bus_write;
        bit proto_error,early_write,pre_changed,req_seen,probe_seen,probe_ok,complete,other_rf_changed,other_ram_changed;
        function new(string name="ctp_transaction");super.new(name);endfunction
        function void copy_input(ctp_transaction t);
            slot=t.slot;id=t.id;op=t.op;cycle=t.cycle;in_time=t.in_time;
            pc=t.pc;instr=t.instr;a=t.a;b=t.b;ra1=t.ra1;ra2=t.ra2;wa=t.wa;
            old_rd=t.old_rd;we=t.we;wreq=t.wreq;rreq=t.rreq;branch=t.branch;
            taken=t.taken;jal=t.jal;jalr=t.jalr;
        endfunction
    endclass

    class ctp_monitor extends uvm_monitor;
        `uvm_component_utils(ctp_monitor)
        virtual ctp_if vif;
        ctp_plan plan;
        uvm_analysis_port #(ctp_transaction) in_ap,out_ap;
        int cycle=0;
        int apb_setups=0,apb_accesses=0,apb_waits=0,apb_errors=0;
        bit seen[128];
        function new(string name="ctp_monitor",uvm_component parent=null);
            super.new(name,parent);in_ap=new("in_ap",this);out_ap=new("out_ap",this);
        endfunction
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            if(!uvm_config_db#(virtual ctp_if)::get(this,"","vif",vif)) `uvm_fatal("CONFIG","vif")
            if(!uvm_config_db#(ctp_plan)::get(this,"","plan",plan)) `uvm_fatal("CONFIG","plan")
        endfunction
        task tick();
            @(posedge vif.clk);
            if(vif.rst_n===1'b1)cycle++;else cycle=0;
            vif.trace_cycle=cycle;
        endtask
        function logic [31:0] ram_word(logic [31:0] addr);
            int k;
            if($isunknown(addr) || addr<32'h10000000 || addr>32'h100000ff)return 'x;
            k={addr[7:2],2'b00};
            return {vif.ram[k+3],vif.ram[k+2],vif.ram[k+1],vif.ram[k]};
        endfunction
        // Observe APB SETUP and ACCESS at posedge, before NBA.
        function void observe_bus(ctp_transaction t);
            if((is_load(t.op)&&vif.rreq===1'b1)||(is_store(t.op)&&vif.wreq===1'b1))t.req_seen=1;
            if((is_load(t.op)&&vif.wreq!==1'b0)||(is_store(t.op)&&vif.rreq!==1'b0))t.proto_error=1;
            if(vif.psel!==6'b0)begin
                if(vif.psel!==6'b000001 || $isunknown({vif.penable,vif.pwrite,vif.paddr}))t.proto_error=1;
                if(vif.penable===1'b0)begin
                    t.setup_count++;t.setup_addr=vif.paddr;t.setup_write=vif.pwrite;t.setup_data=vif.pwdata;
                    t.setup_type=vif.itype;
                    if(vif.mem!==1'b1 || vif.pc!==t.pc || vif.pc_en!==1'b0 ||
                       vif.rf_we!==1'b0 || vif.cpu_ready!==1'b0 || vif.ram_enable!==1'b0)
                        t.wait_bad=1;
                end else if(vif.penable===1'b1)begin
                    if(t.setup_count!=1 || vif.paddr!==t.setup_addr || vif.pwrite!==t.setup_write ||
                       (vif.pwrite===1'b1 && vif.pwdata!==t.setup_data) ||
                       vif.itype!==t.setup_type)t.proto_error=1;
                    if(vif.mem!==1'b1 || vif.pc!==t.pc || vif.pc_en!==1'b0 ||
                       vif.rf_we!==1'b0 || vif.cpu_ready!==vif.pready[0] ||
                       vif.ram_enable!==vif.pready[0])t.wait_bad=1;
                    if(vif.pready[0]===1'b0)begin
                        t.wait_count++;
                        vif.trace_wait_count=t.wait_count;
                        if((is_load(t.op) && vif.rreq!==1'b1) ||
                           (is_store(t.op) && vif.wreq!==1'b1))t.wait_bad=1;
                        $display("WAIT_CYCLE %0d %0d %0d %08h %0b %0b %0b %0b %0b",
                            t.id,t.wait_count,$time,vif.pc,vif.mem,vif.pc_en,
                            vif.rf_we,vif.cpu_ready,vif.ram_enable);
                    end else if(vif.pready[0]!==1'b1)t.wait_bad=1;
                    if(vif.pready[0]===1'b1)begin
                        t.access_count++;t.access_time=$time;
                        t.bus_sel=vif.psel;t.bus_type=vif.itype;t.addr=vif.paddr;
                        t.bus_write=vif.pwrite;t.pwdata=vif.pwdata;t.prdata=vif.prdata;
                        t.rdata=vif.rdata;t.word_before=ram_word(vif.paddr);
                    end
                end
            end else if(vif.penable!==1'b0)t.proto_error=1;
            if(t.access_count>1 || t.setup_count>1)t.proto_error=1;
        endfunction
        // Independent passive protocol check for every setup store and IUT transfer.
        task watch_apb();
            bit active;logic [31:0] addr,data,pc;logic wr;logic [5:0] sel;
            logic [2:0] access_type;
            active=0;
            forever begin
                @(posedge vif.clk);
                if(vif.rst_n!==1'b1)begin active=0;continue;end
                if(vif.wreq===1'b1&&vif.rreq===1'b1)apb_errors++;
                if(!active)begin
                    if(vif.psel===6'b0)begin
                        if(vif.penable!==1'b0)apb_errors++;
                    end else if(vif.psel===6'b000001 && vif.penable===1'b0)begin
                        active=1;addr=vif.paddr;wr=vif.pwrite;data=vif.pwdata;sel=vif.psel;apb_setups++;
                        pc=vif.pc;access_type=vif.itype;
                        if(vif.mem!==1'b1||vif.pc_en!==1'b0||vif.rf_we!==1'b0||
                           vif.cpu_ready!==1'b0||vif.ram_enable!==1'b0)apb_errors++;
                        if($isunknown({addr,wr})||(wr===1'b1&&$isunknown(data)))apb_errors++;
                    end else apb_errors++;
                end else begin
                    if(vif.psel!==sel||vif.penable!==1'b1||vif.paddr!==addr||
                       vif.pwrite!==wr||(wr===1'b1&&vif.pwdata!==data)||
                       vif.pc!==pc||vif.itype!==access_type||vif.mem!==1'b1||
                       vif.pc_en!==1'b0||vif.rf_we!==1'b0||
                       vif.cpu_ready!==vif.pready[0]||vif.ram_enable!==vif.pready[0])begin
                        apb_errors++;active=0;
                    end else if(vif.pready[0]===1'b1)begin
                        apb_accesses++;active=0;
                        $display("APB_DONE %0d %08h %0b %0d %08h",apb_accesses,addr,wr,$time,pc);
                    end
                    else if(vif.pready[0]===1'b0)apb_waits++;
                    else apb_errors++;
                end
            end
        endtask
        task run_phase(uvm_phase phase);
            fork monitor_cases();watch_apb();join
        endtask
        function void report_phase(uvm_phase phase);
            super.report_phase(phase);
            $display("BATCH_APB %0d %0d %0d %0d",apb_setups,apb_accesses,apb_waits,apb_errors);
        endfunction
        task monitor_cases();
            int slot;case_t p;ctp_transaction it,ot;bit done;
            logic [31:0] rf_before[1:31];
            logic [7:0] ram_before[0:255];
            forever begin
                tick();
                if(vif.rst_n!==1'b1 || vif.execute!==1'b1)continue;
                slot=plan.find_slot(vif.pc);
                if(slot<0 || seen[slot])continue;
                seen[slot]=1;p=plan.items[slot];vif.trace_wait_count=0;
                for(int r=1;r<=31;r++)rf_before[r]=vif.rf[r];
                for(int m=0;m<256;m++)ram_before[m]=vif.ram[m];
                it=ctp_transaction::type_id::create("input");
                it.slot=slot;it.id=p.id;it.op=p.op;it.cycle=cycle;it.in_time=$time;
                it.pc=vif.pc;it.instr=vif.instr;it.a=vif.a;it.b=vif.b;
                it.ra1=vif.ra1;it.ra2=vif.ra2;it.wa=vif.wa;
                it.we=vif.rf_we;it.wreq=vif.wreq;it.rreq=vif.rreq;
                it.branch=vif.branch;it.taken=vif.taken;it.jal=vif.jal;it.jalr=vif.jalr;
                if(has_rd(p.op)&&p.rd!=0)it.old_rd=vif.rf[p.rd];
                vif.trace_id=p.id;vif.trace_pc=it.pc;vif.trace_a=it.a;vif.trace_b=it.b;vif.mon_in_count++;
                `uvm_info("MON_IN",$sformatf("id=%0d op=%0d pc=%08h cycle=%0d A=%08h B=%08h",p.id,p.op,it.pc,cycle,it.a,it.b),UVM_LOW)
                in_ap.write(it);
                ot=ctp_transaction::type_id::create("output");ot.copy_input(it);
                done=0;
                if(is_load(p.op)||is_store(p.op))begin
                    if(vif.rf_we!==1'b0)ot.early_write=1;
                    observe_bus(ot);
                    // A load may not write until WB; store completes at APB handshake.
                    repeat(100)begin
                        tick();
                        if(vif.pc!==p.pc)begin ot.wait_bad=1;break;end
                        if(vif.mem===1'b1 && vif.rf_we!==1'b0)ot.early_write=1;
                        // Read all bytes before the completing edge, not after NBA.
                        // A stalled transfer must not modify memory prematurely.
                        if(ot.access_count==0)
                            for(int m=0;m<256;m++)
                                if(vif.ram[m]!==ram_before[m])ot.early_ram=1;
                        if(is_load(p.op)&&p.rd!=0&&vif.rf[p.rd]!==ot.old_rd)ot.pre_changed=1;
                        observe_bus(ot);
                        if(is_store(p.op)&&ot.access_count>0)begin
                            #1;ot.word_after=ram_word(ot.addr);ot.result=ot.word_after;
                            ot.commit_time=ot.access_time;done=1;break;
                        end
                        if(is_load(p.op)&&vif.wb===1'b1)begin
                            ot.commit_we=vif.rf_we;ot.commit_wa=vif.wa;ot.commit_time=$time;
                            #1;ot.word_after=ram_word(ot.addr);
                            if(p.rd!=0)ot.result=vif.rf[p.rd];
                            done=1;break;
                        end
                    end
                end else begin
                    ot.commit_we=vif.rf_we;ot.commit_wa=vif.wa;ot.commit_time=$time;
                    #1;
                    if(has_rd(p.op)&&p.rd!=0)ot.result=vif.rf[p.rd];
                    done=1;
                end
                // Check side effects at the commit/handshake observation,
                // BEFORE the x0 probe itself writes x31.
                if(done)begin
                    for(int r=1;r<=31;r++)
                        if((!has_rd(p.op)||r!=p.rd)&&vif.rf[r]!==rf_before[r])ot.other_rf_changed=1;
                    for(int m=0;m<256;m++)
                        if((!is_store(p.op)||m<int'(p.addr[7:0])||m>=int'(p.addr[7:0])+width_bytes(p.op))&&
                            vif.ram[m]!==ram_before[m])ot.other_ram_changed=1;
                    // Immediate architectural successor at DECODE (all IUTs).
                    done=0;
                    repeat(20)begin
                        tick();
                        if(vif.decode===1'b1)begin ot.next_pc=vif.pc;done=1;break;end
                    end
                end
                // x0 is not stored in DUT register_file. Verify a real ADDI read
                // at the explicit probe PC; also check the result in x31.
                if(done&&p.probe>=0)begin
                    repeat(100)begin
                        tick();
                        if(vif.execute===1'b1 && vif.pc===p.probe)begin
                            ot.probe_seen=1;
                            ot.probe_ok=(vif.instr===32'h00000f93 && vif.ra1===5'd0 &&
                                vif.a===32'b0 && vif.rf_we===1'b1 && vif.wa===5'd31);
                            #1;
                            ot.result=vif.rf[31];
                            ot.probe_ok=ot.probe_ok&&(ot.result===32'b0);
                            break;
                        end
                    end
                end
                ot.complete=done;
                ot.out_time=$time;ot.finish_cycle=cycle;
                vif.trace_actual=is_branch(p.op)?ot.next_pc:ot.result;vif.trace_next_pc=ot.next_pc;vif.mon_out_count++;
                `uvm_info("MON_OUT",$sformatf("id=%0d cycle=%0d commit=%0t access=%0t",p.id,cycle,ot.commit_time,ot.access_time),UVM_LOW)
                out_ap.write(ot);
            end
        endtask
    endclass

    `uvm_analysis_imp_decl(_in)
    `uvm_analysis_imp_decl(_out)
    class ctp_scoreboard extends uvm_scoreboard;
        `uvm_component_utils(ctp_scoreboard)
        virtual ctp_if vif;ctp_plan plan;
        uvm_analysis_imp_in #(ctp_transaction,ctp_scoreboard) in_imp;
        uvm_analysis_imp_out #(ctp_transaction,ctp_scoreboard) out_imp;
        ctp_transaction pending[128];bit checked[128];
        int received=0,completed=0,passes=0,fails=0,timeouts=0;
        int expected_wait;
        function new(string name="ctp_scoreboard",uvm_component parent=null);
            super.new(name,parent);in_imp=new("in_imp",this);out_imp=new("out_imp",this);
        endfunction
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            if(!uvm_config_db#(virtual ctp_if)::get(this,"","vif",vif)) `uvm_fatal("CONFIG","vif")
            if(!uvm_config_db#(ctp_plan)::get(this,"","plan",plan)) `uvm_fatal("CONFIG","plan")
        endfunction
        function void start_of_simulation_phase(uvm_phase phase);
            super.start_of_simulation_phase(phase);
            if(!$value$plusargs("WAIT=%d",expected_wait))
                `uvm_fatal("WAIT","Missing expected wait length")
        endfunction
        function void write_in(ctp_transaction t);
            vif.scb_rx_in_count++;
            if(t.slot!=received || pending[t.slot]!=null) `uvm_error("ORDER","Unexpected input")
            pending[t.slot]=t;received++;
            vif.trace_expected=is_branch(t.op)?pc_ref(plan.items[t.slot]):
                ((has_rd(t.op)&&plan.items[t.slot].rd==0)?0:result_ref(plan.items[t.slot]));
            `uvm_info("SCB_RX_IN",$sformatf("id=%0d cycle=%0d",t.id,t.cycle),UVM_LOW)
        endfunction
        function void write_out(ctp_transaction t);
            case_t p;logic [31:0] exp,epc,shown_exp,shown_actual;bit ok,input_ok,control_ok,data_ok,bus_ok,timing_ok;
            vif.scb_rx_out_count++;
            `uvm_info("SCB_RX_OUT",$sformatf("id=%0d cycle=%0d",t.id,t.finish_cycle),UVM_LOW)
            if(t.slot<0||t.slot>=plan.n||pending[t.slot]==null||checked[t.slot])begin
                `uvm_error("ORDER","Output without unique input") return;
            end
            p=plan.items[t.slot];exp=result_ref(p);epc=pc_ref(p);
            input_ok=(t.id==p.id && t.pc===p.pc && t.instr===p.instr &&
                t.cycle==pending[t.slot].cycle && t.in_time==pending[t.slot].in_time);
            if(has_r1(p.op))input_ok&=(t.ra1===p.r1[4:0] && t.a===p.a);
            if(has_r2(p.op))input_ok&=(t.ra2===p.r2[4:0] && t.b===p.b);
            if(has_rd(p.op))input_ok&=(t.wa===p.rd[4:0]);
            control_ok=1;data_ok=1;bus_ok=1;timing_ok=t.complete;
            if(is_load(p.op)||is_store(p.op))begin
                bus_ok=(t.setup_count==1 && t.access_count==1 && !t.proto_error && t.req_seen &&
                    t.bus_sel===6'b1 && t.addr===p.addr && t.bus_write===is_store(p.op) &&
                    t.bus_type===p.instr[14:12] && t.word_before===p.word);
                timing_ok&=(!t.early_write && !t.pre_changed &&
                    !t.wait_bad && !t.early_ram && t.wait_count==expected_wait);
                // Baseline: EXEC -> ACCESS=30 ns; additional waits cost 10 ns each.
                // Store commits at ACCESS, load at next WB edge.
                timing_ok&=(t.access_time==t.in_time+30+10*expected_wait &&
                    t.commit_time==t.access_time+(is_load(p.op)?10:0));
                $display("WAIT_CHECK %0d %0d %0d %0d %0d %0d %0d %0d %0d",
                    p.id,p.op,expected_wait,t.wait_count,t.wait_bad,t.early_ram,
                    t.early_write,t.pre_changed,t.access_time);
                if(is_load(p.op))begin
                    bus_ok&=(t.prdata===exp && t.rdata===exp && t.word_after===p.word);
                    control_ok=(t.we===1'b0 && (p.rd==0?!$isunknown(t.commit_we):t.commit_we===1'b1) &&
                        (t.commit_we===1'b0 || t.commit_wa===p.rd[4:0]));
                end else begin
                    bus_ok&=(t.pwdata===p.b);data_ok=(t.word_after===exp);
                    control_ok=(t.we===1'b0);
                end
            end else begin
                bus_ok=(t.wreq===1'b0 && t.rreq===1'b0);
                control_ok=has_rd(p.op)?(p.rd==0?!$isunknown(t.we):t.we===1'b1):(t.we===1'b0);
            end
            if(is_branch(p.op))control_ok&=(t.branch===1'b1 && t.taken===branch_ref(p) && t.next_pc===epc);
            // This DUT uses jal as the common jump enable, and jalr
            // to select the register-relative target. Both are 1 for JALR.
            if(is_jump(p.op))begin
                control_ok&=(t.jal===1'b1 && t.jalr===(p.op==JALR) && t.next_pc===epc);
                `uvm_info("JUMP_CTRL",$sformatf("id=%0d observed JAL=%b JALR=%b WE=%b expected JAL=1 JALR=%b target_expected=%08h target_actual=%08h",
                    p.id,t.jal,t.jalr,t.we,(p.op==JALR),epc,t.next_pc),UVM_LOW)
            end
            if(has_rd(p.op))begin
                if(p.rd==0)begin data_ok=(t.probe_seen && t.probe_ok);end
                else data_ok=(t.result===exp);
            end
            control_ok&=(t.next_pc===epc);
            data_ok&=(!t.other_rf_changed&&!t.other_ram_changed);
            // No check can turn missing/unknown data into PASS.
            ok=input_ok&&control_ok&&data_ok&&bus_ok&&timing_ok;
            checked[t.slot]=1;completed++;vif.scb_check_count++;
            vif.trace_pass=ok;
            if(ok)passes++;else fails++;
            // rd=x0 compares the actual probe against 0; branch compares PC.
            // Load bus data still compares against the unmodified result_ref.
            shown_exp=is_branch(p.op)?epc:((has_rd(p.op)&&p.rd==0)?0:exp);
            shown_actual=is_branch(p.op)?t.next_pc:t.result;
            $display("CASE_RESULT %0d %0d %0d %0d %0d %0d %0d %0d %08h %08h %08h %08h %0d %0d %0d",
                p.id,p.op,ok,input_ok,control_ok,data_ok,bus_ok,timing_ok,shown_exp,shown_actual,epc,t.next_pc,
                t.in_time,t.commit_time,t.out_time);
            `uvm_info("SCB_CHECK",$sformatf("id=%0d check_time=%0t expected=%08h actual=%08h pass=%0b",p.id,$time,shown_exp,shown_actual,ok),UVM_LOW)
            if(!ok)
                `uvm_error("FAIL",$sformatf("id=%0d input=%0b control=%0b data=%0b bus=%0b timing=%0b A=%08h B=%08h addr=%08h word_before=%08h word_after=%08h setup=%0d access=%0d req=%0b",p.id,input_ok,control_ok,data_ok,bus_ok,timing_ok,t.a,t.b,t.addr,t.word_before,t.word_after,t.setup_count,t.access_count,t.req_seen))
        endfunction
        function void check_phase(uvm_phase phase);
            super.check_phase(phase);
            for(int i=0;i<plan.n;i++)if(!checked[i])begin
                timeouts++;$display("CASE_TIMEOUT %0d %0d",plan.items[i].id,plan.items[i].op);
                `uvm_error("TIMEOUT","Missing IUT completion")
            end
        endfunction
        function void report_phase(uvm_phase phase);
            super.report_phase(phase);
            $display("BATCH_SUMMARY %0d %0d %0d %0d",passes,fails,timeouts,plan.n);
        endfunction
    endclass

    class ctp_coverage extends uvm_subscriber #(ctp_transaction);
        `uvm_component_utils(ctp_coverage)
        virtual ctp_if vif;ctp_plan plan;bit sampled[128];
        // Generic per-batch UVM covergroup. Official-profile bin union is
        // reconstructed from *observed* COV_OBS records across ROM batches.
        covergroup observed_cg with function sample(int op,int slot,int r1,int r2,int rd,int e1,int e2);
            option.per_instance=1;
            cp_asm:coverpoint op {bins instructions[]={[0:37]};}
            cp_slot:coverpoint slot {bins slots[]={[0:127]};}
            cp_rs1:coverpoint r1 {bins regs[]={[0:31]};ignore_bins unused={-1};}
            cp_rs2:coverpoint r2 {bins regs[]={[0:31]};ignore_bins unused={-1};}
            cp_rd:coverpoint rd {bins regs[]={[0:31]};ignore_bins unused={-1};}
            cp_edge1:coverpoint e1 {bins edges[]={[0:11]};ignore_bins other={-1};}
            cp_edge2:coverpoint e2 {bins edges[]={[0:11]};ignore_bins other={-1};}
            edge_cross:cross cp_edge1,cp_edge2;
        endgroup
        // APB-specific cross, based on observed Access wait cycles.
        covergroup wait_cg with function sample(int op,int cycles);
            option.per_instance=1;
            cp_op:coverpoint op {bins operations[]={[19:26]};}
            cp_wait:coverpoint cycles {bins delays[]={0,1,3,8};}
            op_wait_cross:cross cp_op,cp_wait;
        endgroup
        function new(string name="ctp_coverage",uvm_component parent=null);
            super.new(name,parent);observed_cg=new();wait_cg=new();
        endfunction
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            if(!uvm_config_db#(virtual ctp_if)::get(this,"","vif",vif)) `uvm_fatal("CONFIG","vif")
            if(!uvm_config_db#(ctp_plan)::get(this,"","plan",plan)) `uvm_fatal("CONFIG","plan")
        endfunction
        function void write(ctp_transaction t);
            case_t p;int a_reg,b_reg,d_reg;logic [31:0] a,b,load_value;
            p=plan.items[t.slot];
            if(sampled[t.slot] || !t.complete || t.instr!==p.instr ||
               (has_r1(p.op)&&($isunknown(t.a)||t.ra1!==p.r1[4:0])) ||
               (has_r2(p.op)&&($isunknown(t.b)||t.ra2!==p.r2[4:0])) ||
               (has_rd(p.op)&&t.wa!==p.rd[4:0]))return;
            if((is_load(p.op)||is_store(p.op))&&
               (t.access_count!=1||$isunknown({t.addr,t.word_before})))return;
            sampled[t.slot]=1;vif.cov_sample_count++;
            a_reg=has_r1(p.op)?int'(t.ra1):-1;b_reg=has_r2(p.op)?int'(t.ra2):-1;d_reg=has_rd(p.op)?int'(t.wa):-1;
            a=has_r1(p.op)?t.a:0;b=has_r2(p.op)?t.b:0;
            observed_cg.sample(p.op,t.slot,a_reg,b_reg,d_reg,
                has_r1(p.op)?edge_id(a):-1,has_r2(p.op)?edge_id(b):-1);
            if(is_load(p.op)||is_store(p.op))begin
                wait_cg.sample(t.op,t.wait_count);
                $display("WAIT_OBS %0d %0d %0d %0d",t.id,t.op,t.wait_count,t.access_time);
            end
            // These are observations, not planned inputs or PASS-conditioned hits.
            load_value=is_load(p.op)?(p.rd==0?t.rdata:t.result):'x;
            $display("COV_OBS %0d %0d %08h %08h %0d %0d %0d %08h %08h %08h %08h %0b %08h %08h",
                t.id,p.op,t.pc,t.instr,a_reg,b_reg,d_reg,a,b,t.addr,t.word_before,t.taken,t.next_pc,load_value);
            `uvm_info("COV_SAMPLE",$sformatf("id=%0d time=%0t",t.id,$time),UVM_LOW)
        endfunction
    endclass
    class ctp_env extends uvm_env;
        `uvm_component_utils(ctp_env)
        ctp_monitor mon;ctp_scoreboard scb;ctp_coverage cov;
        function new(string name="ctp_env",uvm_component parent=null);super.new(name,parent);endfunction
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            mon=ctp_monitor::type_id::create("mon",this);
            scb=ctp_scoreboard::type_id::create("scb",this);
            cov=ctp_coverage::type_id::create("cov",this);
        endfunction
        function void connect_phase(uvm_phase phase);
            super.connect_phase(phase);
            mon.in_ap.connect(scb.in_imp);mon.out_ap.connect(scb.out_imp);mon.out_ap.connect(cov.analysis_export);
        endfunction
        function void start_of_simulation_phase(uvm_phase phase);
            super.start_of_simulation_phase(phase);
            if(mon.in_ap.size()!=1||mon.out_ap.size()!=2) `uvm_fatal("TLM","Incorrect connection")
            `uvm_info("TLM_CONNECT","in_ap targets=1 out_ap targets=2",UVM_LOW)
        endfunction
    endclass
    class ctp_test extends uvm_test;
        `uvm_component_utils(ctp_test)
        ctp_env env;ctp_plan plan;virtual ctp_if vif;
        function new(string name="ctp_test",uvm_component parent=null);super.new(name,parent);endfunction
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            if(!uvm_config_db#(virtual ctp_if)::get(this,"","vif",vif)) `uvm_fatal("CONFIG","vif")
            plan=ctp_plan::type_id::create("plan");plan.load_file();
            uvm_config_db#(ctp_plan)::set(this,"env.*","plan",plan);
            env=ctp_env::type_id::create("env",this);
        endfunction
        function void end_of_elaboration_phase(uvm_phase phase);
            super.end_of_elaboration_phase(phase);uvm_top.print_topology();
        endfunction
        task run_phase(uvm_phase phase);
            phase.raise_objection(this);
            wait(vif.rst_n===1'b1);
            repeat(3000)begin @(negedge vif.clk);if(env.scb.completed==plan.n)break;end
            phase.drop_objection(this);
        endtask
    endclass
endpackage

module tb_apb_wait_uvm;
    import uvm_pkg::*;import rv32i_pkg::*;import ctp_pkg::*;
    logic clk,rst_n;logic [7:0] GPI,GPO;
    rv32i_wait_top dut(.*);
    ctp_if obs_if(clk,rst_n);
    assign obs_if.execute=(dut.U_RV32I_CPU.U_RV32I_CONTROL_UNIT.c_state==EXECUTE);
    assign obs_if.mem=(dut.U_RV32I_CPU.U_RV32I_CONTROL_UNIT.c_state==MEM);
    assign obs_if.wb=(dut.U_RV32I_CPU.U_RV32I_CONTROL_UNIT.c_state==WB);
    assign obs_if.decode=(dut.U_RV32I_CPU.U_RV32I_CONTROL_UNIT.c_state==DECODE);
    assign obs_if.pc=dut.instr_addr;
    assign obs_if.instr=dut.instr;
    assign obs_if.a=dut.U_RV32I_CPU.U_RV32I_DATAPATH.RD1;
    assign obs_if.b=dut.U_RV32I_CPU.U_RV32I_DATAPATH.RD2;
    assign obs_if.ra1=dut.U_RV32I_CPU.U_RV32I_DATAPATH.U_REG_FILE.RA1;
    assign obs_if.ra2=dut.U_RV32I_CPU.U_RV32I_DATAPATH.U_REG_FILE.RA2;
    assign obs_if.wa=dut.U_RV32I_CPU.U_RV32I_DATAPATH.U_REG_FILE.WA;
    assign obs_if.rf_we=dut.U_RV32I_CPU.rf_we;
    assign obs_if.pc_en=dut.U_RV32I_CPU.pc_en;
    assign obs_if.cpu_ready=dut.READY;
    assign obs_if.ram_enable=dut.U_APB_DATA_MEM.ram_enable;
    assign obs_if.wreq=dut.wreq;
    assign obs_if.rreq=dut.rreq;
    assign obs_if.branch=dut.U_RV32I_CPU.branch;
    assign obs_if.taken=dut.U_RV32I_CPU.U_RV32I_DATAPATH.b_taken;
    assign obs_if.jal=dut.U_RV32I_CPU.jal;
    assign obs_if.jalr=dut.U_RV32I_CPU.jalr;
    assign obs_if.paddr=dut.PADDR;
    assign obs_if.pwdata=dut.PWDATA;
    assign obs_if.prdata=dut.PRDATA0;
    assign obs_if.rdata=dut.rdata;
    assign obs_if.psel=dut.PSELx;
    assign obs_if.pready=dut.PREADY;
    assign obs_if.penable=dut.PENABLE;
    assign obs_if.pwrite=dut.PWRITE;
    assign obs_if.itype=dut.itype;
    for(genvar r=1;r<=31;r++)begin:rf_bridge
        assign obs_if.rf[r]=dut.U_RV32I_CPU.U_RV32I_DATAPATH.U_REG_FILE.register_file[r];
    end
    for(genvar m=0;m<256;m++)begin:ram_bridge
        assign obs_if.ram[m]=dut.U_APB_DATA_MEM.U_ORIGINAL_RAM.data_ram[m];
    end
    initial begin clk=0;rst_n=0;GPI=0;repeat(2)@(negedge clk);rst_n=1;end
    always #5 clk=~clk;
    initial begin
        string path;
        $timeformat(-9,0," ns",8);
        if($value$plusargs("FSDB=%s",path))begin
            $fsdbDumpfile(path);$fsdbDumpvars(0,tb_apb_wait_uvm,"+all");
        end
        uvm_config_db#(virtual ctp_if)::set(null,"*","vif",obs_if);
        run_test("ctp_test");
    end
endmodule

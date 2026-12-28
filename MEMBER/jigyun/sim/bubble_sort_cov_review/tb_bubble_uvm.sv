`timescale 1ns/1ps
`include "uvm_macros.svh"

interface bubble_if(input logic clk);
    logic rst_n=0;
    logic [31:0] pc, instr, sp, paddr, pwdata, prdata, cpu_rdata;
    logic [5:0] psel;
    logic penable, pwrite, pready, cpu_ready, mem, rf_we;
    logic [2:0] itype;
    logic [7:0] ram[0:255];
    bit finished=0;
    int trace_cycle=0, mon_count=0, scb_count=0, cov_count=0;
    int trace_index=-1;
    logic [31:0] trace_data, trace_expected, trace_actual;
    bit trace_write, trace_pass;
endinterface

package bubble_pkg;
    import uvm_pkg::*;
    localparam logic [31:0] BASE=32'h10000000;
    localparam logic [31:0] DONE_ADDR=BASE+32'h80;
    localparam logic [31:0] STACK_LOW=BASE+32'h90;
    localparam logic [31:0] STACK_TOP=BASE+32'h100;
    localparam int MAX_CYCLES=2000000;
    typedef enum int {ARRAY_WORD, STACK_WORD, DONE_WORD, INVALID_WORD} region_t;

    // Independent fixed input and expected arrays, not computed by the DUT.
    class bubble_plan extends uvm_object;
        `uvm_object_utils(bubble_plan)
        int id, n, comparisons, swaps;
        logic [31:0] input_word[32], expected_word[32];
        function new(string name="bubble_plan"); super.new(name); endfunction
        function void load();
            string path;
            int fd, fields, selected;
            if (!$value$plusargs("PLAN=%s",path) ||
                !$value$plusargs("CASE_ID=%d",selected))
                `uvm_fatal("PLAN","Missing PLAN or CASE_ID")
            fd=$fopen(path,"r");
            if (!fd) `uvm_fatal("PLAN","Cannot open test plan")
            fields=$fscanf(fd,"%d %d %d %d",id,n,comparisons,swaps);
            if (fields!=4 || id!=selected || id<1 || id>7 ||
                n!=(id==7 ? 32 : 16) || comparisons!=n*(n-1)/2 ||
                swaps<0 || swaps>comparisons)
                `uvm_fatal("PLAN","Invalid plan header")
            for (int i=0;i<n;i++) begin
                fields=$fscanf(fd,"%h %h",input_word[i],expected_word[i]);
                if (fields!=2 || $isunknown({input_word[i],expected_word[i]}))
                    `uvm_fatal("PLAN","Invalid plan data")
            end
            $fclose(fd);
        endfunction
    endclass

    class bubble_item extends uvm_sequence_item;
        `uvm_object_utils(bubble_item)
        int cycle, index;
        time access_time;
        region_t region;
        logic [31:0] pc, addr, value, before_word, after_word, sp;
        bit wr, ok;
        function new(string name="bubble_item"); super.new(name); endfunction
    endclass

    class bubble_monitor extends uvm_monitor;
        `uvm_component_utils(bubble_monitor)
        virtual bubble_if vif;
        bubble_plan plan;
        uvm_analysis_port #(bubble_item) ap;
        int cycle=0, errors=0, setups=0, accesses=0;
        bit pending=0, sp_started=0, sp_bad=0;
        logic setup_wr;
        logic [31:0] setup_addr, setup_data;
        logic [2:0] setup_type;
        logic [31:0] min_sp=STACK_TOP;
        function new(string name="bubble_monitor",uvm_component parent=null);
            super.new(name,parent); ap=new("ap",this);
        endfunction
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            if (!uvm_config_db#(virtual bubble_if)::get(this,"","vif",vif) ||
                !uvm_config_db#(bubble_plan)::get(this,"","plan",plan))
                `uvm_fatal("CONFIG","Monitor configuration missing")
        endfunction
        function logic [31:0] ram_word(logic [31:0] addr);
            int k;
            if ($isunknown(addr) || addr<BASE || addr>BASE+252 || addr[1:0]!=0)
                return 'x;
            k=int'(addr-BASE);
            return {vif.ram[k+3],vif.ram[k+2],vif.ram[k+1],vif.ram[k]};
        endfunction
        function region_t region(logic [31:0] addr);
            if ($isunknown(addr) || addr[1:0]!=0) return INVALID_WORD;
            if (addr>=BASE && addr<BASE+4*plan.n) return ARRAY_WORD;
            if (addr==DONE_ADDR) return DONE_WORD;
            if (addr>=STACK_LOW && addr<STACK_TOP) return STACK_WORD;
            return INVALID_WORD;
        endfunction
        function void error_seen(string reason);
            errors++;
            `uvm_error("APB",reason)
        endfunction
        task run_phase(uvm_phase phase);
            bubble_item t;
            forever begin
                @(posedge vif.clk);
                if (vif.rst_n!==1'b1) continue;
                cycle++; vif.trace_cycle=cycle;
                // LUI first writes the base; only check SP after startup sets its top.
                if (vif.sp===STACK_TOP) sp_started=1;
                if (sp_started) begin
                    if ($isunknown(vif.sp) || vif.sp<STACK_LOW ||
                        vif.sp>STACK_TOP || vif.sp[1:0]!=0) begin
                        if (!sp_bad) error_seen("Stack pointer out of reserved region");
                        sp_bad=1;
                    end else if (vif.sp<min_sp) min_sp=vif.sp;
                end

                if (vif.psel===6'b0) begin
                    if (pending) begin error_seen("SETUP without ACCESS"); pending=0; end
                end else if (vif.psel!==6'b000001) begin
                    error_seen("Unexpected peripheral or unknown PSEL");
                end else if (vif.penable===1'b0) begin
                    if (pending) error_seen("Repeated SETUP");
                    setups++;
                    pending=1; setup_addr=vif.paddr; setup_wr=vif.pwrite;
                    setup_data=vif.pwdata; setup_type=vif.itype;
                end else if (vif.penable===1'b1) begin
                    if (vif.pready!==1'b1) begin
                        error_seen("Baseline RAM did not complete ACCESS");
                        continue;
                    end
                    accesses++;
                    t=bubble_item::type_id::create("access");
                    t.cycle=cycle; t.access_time=$time; t.pc=vif.pc;
                    t.addr=vif.paddr; t.wr=(vif.pwrite===1'b1);
                    t.region=region(t.addr); t.index=-1;
                    if (t.region==ARRAY_WORD) t.index=int'((t.addr-BASE)>>2);
                    t.value=t.wr ? vif.pwdata : vif.prdata;
                    t.before_word=ram_word(t.addr); t.sp=vif.sp;
                    t.ok=pending && sp_started && !sp_bad &&
                        t.region!=INVALID_WORD &&
                        !$isunknown({vif.paddr,vif.pwrite,t.value}) &&
                        vif.paddr===setup_addr && vif.pwrite===setup_wr &&
                        vif.itype===3'b010 && vif.itype===setup_type &&
                        vif.mem===1'b1 && vif.rf_we===1'b0 &&
                        vif.cpu_ready===1'b1;
                    if (t.wr) t.ok=t.ok && (vif.pwdata===setup_data);
                    else t.ok=t.ok && (vif.prdata===t.before_word) &&
                                       (vif.cpu_rdata===vif.prdata);
                    pending=0;
                    #1; // Observe physical RAM after the completing edge's NBA.
                    t.after_word=ram_word(t.addr);
                    if (t.wr) t.ok=t.ok && (t.after_word===t.value);
                    else t.ok=t.ok && (t.after_word===t.before_word);
                    if (!t.ok) error_seen($sformatf("Bad transfer addr=%08h pc=%08h",t.addr,t.pc));
                    vif.trace_index=t.index; vif.trace_write=t.wr;
                    vif.trace_data=t.value; vif.mon_count++;
                    ap.write(t);
                    if (t.region==DONE_WORD && t.wr) vif.finished=1;
                end else error_seen("Unknown PENABLE");
            end
        endtask
    endclass

    class bubble_scoreboard extends uvm_subscriber #(bubble_item);
        `uvm_component_utils(bubble_scoreboard)
        virtual bubble_if vif;
        bubble_plan plan;
        logic [31:0] shadow[32];
        int checks=0, errors=0, init_count=0, array_reads=0, array_writes=0;
        int stack_reads=0, stack_writes=0, final_pass=0;
        bit done_ok=0;
        function new(string name="bubble_scoreboard",uvm_component parent=null);
            super.new(name,parent);
        endfunction
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            if (!uvm_config_db#(virtual bubble_if)::get(this,"","vif",vif) ||
                !uvm_config_db#(bubble_plan)::get(this,"","plan",plan))
                `uvm_fatal("CONFIG","Scoreboard configuration missing")
        endfunction
        function void scb_check(bit ok,string label);
            checks++;
            if (!ok) begin
                errors++;
                `uvm_error("SCB",label)
            end
        endfunction
        function logic [31:0] word_at(int k);
            return {vif.ram[k+3],vif.ram[k+2],vif.ram[k+1],vif.ram[k]};
        endfunction
        function void write(bubble_item t);
            int i;
            int old_errors;
            old_errors=errors;
            vif.scb_count++;
            vif.trace_expected='x; vif.trace_actual=t.value;
            scb_check(t.ok,"APB/RAM transfer failed");
            case (t.region)
                ARRAY_WORD: begin
                    i=t.index;
                    if (t.wr) begin
                        array_writes++;
                        if (init_count<plan.n) begin
                            vif.trace_expected=plan.input_word[init_count];
                            scb_check(i==init_count && t.value===plan.input_word[init_count],
                                  $sformatf("Initial array[%0d]",init_count));
                            init_count++;
                        end
                        shadow[i]=t.value;
                    end else begin
                        array_reads++;
                        vif.trace_expected=shadow[i];
                        scb_check(init_count==plan.n && t.value===shadow[i],
                              $sformatf("Array read[%0d]",i));
                    end
                    vif.trace_actual=t.value;
                end
                STACK_WORD: begin
                    if (t.wr) stack_writes++; else stack_reads++;
                end
                DONE_WORD: begin
                    scb_check(t.wr && t.value===32'd1 && word_at('h80)===32'd1 &&
                          t.sp===STACK_TOP,"Completion after main and restored SP");
                    scb_check(init_count==plan.n,"Initial array length");
                    scb_check(array_reads==2*(plan.comparisons+plan.swaps),"Array read count");
                    scb_check(array_writes==plan.n+2*plan.swaps,"Array write count");
                    for (int k=0;k<plan.n;k++) begin
                        bit ok;
                        logic [31:0] actual;
                        actual=word_at(4*k);
                        ok=(actual===plan.expected_word[k]);
                        if (ok) final_pass++;
                        scb_check(ok,$sformatf("Final array[%0d]",k));
                        $display("BUBBLE_WORD %0d %0d %08h %08h %0d",
                                 plan.id,k,plan.expected_word[k],actual,ok);
                    end
                    done_ok=(errors==0);
                end
                default: scb_check(0,"Unexpected address");
            endcase
            vif.trace_pass=(errors==old_errors);
        endfunction
    endclass

    class bubble_coverage extends uvm_subscriber #(bubble_item);
        `uvm_component_utils(bubble_coverage)
        virtual bubble_if vif;
        bubble_plan plan;
        bit seen_read[32], seen_write[32];
        int read_words=0, write_words=0;
        covergroup access_cg with function sample(bit wr);
            option.per_instance = 1;
            option.goal = 100;
            cp_direction: coverpoint wr {
                option.at_least = 1;
                bins load={0};
                bins store={1};
            }
        endgroup
        function new(string name="bubble_coverage",uvm_component parent=null);
            super.new(name,parent); access_cg=new();
        endfunction
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            if (!uvm_config_db#(virtual bubble_if)::get(this,"","vif",vif) ||
                !uvm_config_db#(bubble_plan)::get(this,"","plan",plan))
                `uvm_fatal("CONFIG","Coverage configuration missing")
        endfunction
        function void write(bubble_item t);
            if (t.ok && t.region==ARRAY_WORD) begin
                vif.cov_count++;
                access_cg.sample(t.wr);
                // Diagnostic only: first actual store and first actual load.
                // No additional/dummy coverage samples are injected.
                if ((t.wr && write_words==0) || (!t.wr && read_words==0))
                    $display("BUBBLE_COV_EVENT case=%0d write=%0d samples=%0d inst=%0.2f type=%0.2f",
                        plan.id,t.wr,vif.cov_count,access_cg.get_inst_coverage(),
                        access_cg.get_coverage());
                if (t.wr && !seen_write[t.index]) begin
                    seen_write[t.index]=1; write_words++;
                end
                if (!t.wr && !seen_read[t.index]) begin
                    seen_read[t.index]=1; read_words++;
                end
            end
        endfunction
    endclass

    class bubble_test extends uvm_test;
        `uvm_component_utils(bubble_test)
        virtual bubble_if vif;
        bubble_plan plan;
        bubble_monitor mon;
        bubble_scoreboard scb;
        bubble_coverage cov;
        bit timeout=0;
        function new(string name="bubble_test",uvm_component parent=null);
            super.new(name,parent);
        endfunction
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            if (!uvm_config_db#(virtual bubble_if)::get(this,"","vif",vif))
                `uvm_fatal("CONFIG","Missing interface")
            plan=bubble_plan::type_id::create("plan"); plan.load();
            uvm_config_db#(bubble_plan)::set(this,"*","plan",plan);
            mon=bubble_monitor::type_id::create("mon",this);
            scb=bubble_scoreboard::type_id::create("scb",this);
            cov=bubble_coverage::type_id::create("cov",this);
        endfunction
        function void connect_phase(uvm_phase phase);
            super.connect_phase(phase);
            mon.ap.connect(scb.analysis_export);
            mon.ap.connect(cov.analysis_export);
        endfunction
        task run_phase(uvm_phase phase);
            phase.raise_objection(this);
            repeat (2) @(negedge vif.clk);
            #1; vif.rst_n=1;
            fork
                begin wait(vif.finished); #1; end
                begin
                    repeat (MAX_CYCLES) @(posedge vif.clk);
                    #2;
                    if (!vif.finished) begin
                        timeout=1; `uvm_error("TIMEOUT","No completion signature")
                    end
                end
            join_any
            disable fork;
            phase.drop_objection(this);
        endtask
        function void report_phase(uvm_phase phase);
            bit pass;
            super.report_phase(phase);
            pass=vif.finished && !timeout && scb.done_ok &&
                mon.errors==0 && scb.errors==0 &&
                mon.setups==mon.accesses &&
                cov.read_words==plan.n && cov.write_words==plan.n &&
                vif.mon_count==vif.scb_count &&
                vif.cov_count==scb.array_reads+scb.array_writes;
            $display("BUBBLE_SUMMARY %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d",
                plan.id,plan.n,pass,timeout,mon.cycle,scb.final_pass,scb.init_count,
                scb.array_reads,scb.array_writes,scb.stack_reads,scb.stack_writes,
                cov.read_words,cov.write_words,mon.setups,mon.accesses,mon.errors,
                scb.errors,int'(STACK_TOP-mon.min_sp));
            $display("BUBBLE_COVERAGE direction=%0.2f%% read_words=%0d/%0d write_words=%0d/%0d",
                cov.access_cg.get_inst_coverage(),cov.read_words,plan.n,cov.write_words,plan.n);
            $display("BUBBLE_NATIVE_COV case=%0d inst=%0.2f type=%0.2f samples=%0d reads=%0d writes=%0d",
                plan.id,cov.access_cg.get_inst_coverage(),cov.access_cg.get_coverage(),
                vif.cov_count,scb.array_reads,scb.array_writes);
            if (!pass) `uvm_error("BUBBLE","Scenario failed")
        endfunction
    endclass
endpackage

module tb_bubble_uvm;
    import uvm_pkg::*;
    import rv32i_pkg::*;
    import bubble_pkg::*;
    logic clk=0;
    wire rst_n;
    logic [7:0] GPI=0, GPO;
    bubble_if obs_if(clk);
    assign rst_n=obs_if.rst_n;
    rv32i_top dut(.*);
    always #5 clk=~clk;

    assign obs_if.pc=dut.instr_addr;
    assign obs_if.instr=dut.instr;
    assign obs_if.sp=dut.U_RV32I_CPU.U_RV32I_DATAPATH.U_REG_FILE.register_file[2];
    assign obs_if.mem=(dut.U_RV32I_CPU.U_RV32I_CONTROL_UNIT.c_state==MEM);
    assign obs_if.rf_we=dut.U_RV32I_CPU.rf_we;
    assign obs_if.psel=dut.PSELx;
    assign obs_if.penable=dut.PENABLE;
    assign obs_if.pwrite=dut.PWRITE;
    assign obs_if.pready=dut.PREADY[0];
    assign obs_if.cpu_ready=dut.READY;
    assign obs_if.paddr=dut.PADDR;
    assign obs_if.pwdata=dut.PWDATA;
    assign obs_if.prdata=dut.PRDATA0;
    assign obs_if.cpu_rdata=dut.rdata;
    assign obs_if.itype=dut.itype;
    for(genvar i=0;i<256;i++) begin : g_ram
        assign obs_if.ram[i]=dut.U_APB_DATA_MEM.data_ram[i];
    end
    initial begin
        string path;
        $timeformat(-9,0," ns",8);
        if ($value$plusargs("FSDB=%s",path)) begin
            $fsdbDumpfile(path); $fsdbDumpvars(0,tb_bubble_uvm,"+all");
        end
        uvm_config_db#(virtual bubble_if)::set(null,"*","vif",obs_if);
        run_test("bubble_test");
    end
endmodule

`timescale 1ns/1ps
`include "uvm_macros.svh"

interface reset_if(input logic clk);
    logic rst_n=0;
    logic fetch,decode,mem,wb,req_idle,rf_we;
    logic wreq,rreq,ready,penable,pwrite,ram_enable;
    logic [5:0] psel,pready;
    logic [31:0] pc,paddr,pwdata,word,x10;
    int remaining;
    bit trigger_reset,finished;
    int trace_stage;
endinterface

package reset_pkg;
    import uvm_pkg::*;
    class reset_sample extends uvm_sequence_item;
        `uvm_object_utils(reset_sample)
        int stage,seed_pre,target_pre,seed_post,target_post,errors;
        time sample_time;
        logic rst_n,fetch,decode,mem,wb,req_idle,rf_we,wreq,rreq,ready,penable,pwrite,ram_enable;
        logic [5:0] psel,pready;
        logic [31:0] pc,paddr,pwdata,word,x10;
        int remaining;
        function new(string name="reset_sample"); super.new(name); endfunction
    endclass

    class reset_monitor extends uvm_monitor;
        `uvm_component_utils(reset_monitor)
        virtual reset_if vif;
        uvm_analysis_port #(reset_sample) ap;
        int mode,phase_sel;
        int seed_pre,target_pre,seed_post,target_post,errors;
        bit reset_seen;
        function new(string name="reset_monitor",uvm_component parent=null);
            super.new(name,parent);ap=new("ap",this);
        endfunction
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            if(!uvm_config_db#(virtual reset_if)::get(this,"","vif",vif)) `uvm_fatal("CONFIG","vif")
            if(!$value$plusargs("MODE=%d",mode)||!$value$plusargs("PHASE=%d",phase_sel))
                `uvm_fatal("CONFIG","MODE / PHASE required")
        endfunction
        // Observe handshake edges, including the aborted and replayed epochs.
        task watch_bus();
            bit active; logic wr; logic [31:0] addr,data,pc;
            forever begin
                @(posedge vif.clk);
                if(vif.rst_n!==1'b1)begin
                    active=0;
                    if(vif.trigger_reset) reset_seen=1;
                    continue;
                end
                if(!active)begin
                    if(vif.psel===6'b0)begin
                        if(vif.penable!==1'b0)errors++;
                    end else if(vif.psel===6'b1&&vif.penable===1'b0)begin
                        active=1;addr=vif.paddr;data=vif.pwdata;wr=vif.pwrite;pc=vif.pc;
                        if($isunknown({addr,wr,pc})||(wr===1'b1&&$isunknown(data)))errors++;
                    end else errors++;
                end else begin
                    if(vif.psel!==6'b1||vif.penable!==1'b1||vif.paddr!==addr||
                       vif.pwrite!==wr||vif.pc!==pc||(wr===1'b1&&vif.pwdata!==data)||
                       vif.mem!==1'b1||vif.rf_we!==1'b0||vif.ready!==vif.pready[0]||
                       vif.ram_enable!==vif.pready[0]) begin errors++;active=0; end
                    else if(vif.pready[0]===1'b1)begin
                        if(pc===32'h18&&addr===32'h10000004&&wr===1'b1&&data===32'h12345678)begin
                            if(reset_seen)seed_post++;else seed_pre++;
                        end else if(pc===32'h1c&&addr===32'h10000004&&wr===(mode==0)&&
                                        (mode==1||data===32'h89abcdef))begin
                            if(reset_seen)target_post++;else target_pre++;
                        end else errors++;
                        active=0;
                    end else if(vif.pready[0]!==1'b0)errors++;
                end
            end
        endtask
        function void sample_stage(int stage);
            reset_sample t=reset_sample::type_id::create("t");
            t.stage=stage;t.sample_time=$time;
            t.seed_pre=seed_pre;t.target_pre=target_pre;t.seed_post=seed_post;t.target_post=target_post;t.errors=errors;
            t.rst_n=vif.rst_n;t.fetch=vif.fetch;t.decode=vif.decode;t.mem=vif.mem;t.wb=vif.wb;t.req_idle=vif.req_idle;
            t.rf_we=vif.rf_we;t.wreq=vif.wreq;t.rreq=vif.rreq;t.ready=vif.ready;t.penable=vif.penable;
            t.pwrite=vif.pwrite;t.ram_enable=vif.ram_enable;t.psel=vif.psel;t.pready=vif.pready;
            t.pc=vif.pc;t.paddr=vif.paddr;t.pwdata=vif.pwdata;t.word=vif.word;t.x10=vif.x10;t.remaining=vif.remaining;
            vif.trace_stage=stage;
            $display("RESET_OBS %0d %0d %08h %08h %08h %0b %0b %0b %0b %0b %0b %0b %0d %0d %0d %0d %0d",
                stage,t.sample_time,t.pc,t.word,t.x10,t.rst_n,t.fetch,t.mem,t.penable,t.ready,t.rf_we,t.ram_enable,
                t.seed_pre,t.target_pre,t.seed_post,t.target_post,t.errors);
            ap.write(t);
        endfunction
        task observe_reset();
            int wait_samples=0;
            wait(vif.rst_n===1'b1);
            // Negative edge: observe stable SETUP or a stalled ACCESS. Test asserts reset later.
            forever begin
                @(negedge vif.clk);
                if(vif.pc===32'h1c&&vif.psel===6'b1&&vif.ready===1'b0)begin
                    if(vif.penable===1'b0&&phase_sel==0)break;
                    if(vif.penable===1'b1&&phase_sel==1)begin
                        wait_samples++;
                        if(wait_samples==2)break; // one rising wait edge has elapsed
                    end
                end
            end
            sample_stage(0);
            vif.trigger_reset=1;
            wait(vif.rst_n===1'b0);#1;sample_stage(1);
            repeat(2)@(posedge vif.clk);#1;sample_stage(2);
            wait(vif.rst_n===1'b1);
            // Wait for replay target completion. Sample after NBA, then WB if load.
            forever begin
                @(posedge vif.clk);
                if(vif.pc===32'h1c&&vif.psel===6'b1&&vif.penable===1'b1&&vif.pready[0]===1'b1)break;
            end
            #1;sample_stage(3);
            if(mode==1)begin
                @(posedge vif.clk);#1;
            end
            sample_stage(4);
            wait(vif.pc===32'h20&&vif.decode===1'b1);#1;
            sample_stage(5);
            vif.finished=1;
        endtask
        task run_phase(uvm_phase phase);
            fork watch_bus();observe_reset();join
        endtask
    endclass

    class reset_scoreboard extends uvm_subscriber #(reset_sample);
        `uvm_component_utils(reset_scoreboard)
        int mode,phase_sel,received,failed;
        bit abort_ok,reset_ok,held_ok,access_ok,commit_ok,recovery_ok;
        function new(string name="reset_scoreboard",uvm_component parent=null);super.new(name,parent);endfunction
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            if(!$value$plusargs("MODE=%d",mode)||!$value$plusargs("PHASE=%d",phase_sel))
                `uvm_fatal("CONFIG","MODE / PHASE")
        endfunction
        function bit reset_clean(reset_sample t);
            return t.rst_n===1'b0&&t.fetch===1'b1&&t.pc===32'b0&&t.req_idle===1'b1&&
                t.psel===6'b0&&t.penable===1'b0&&t.pready[0]===1'b0&&t.ready===1'b0&&
                t.wreq===1'b0&&t.rreq===1'b0&&t.rf_we===1'b0&&t.ram_enable===1'b0&&
                t.paddr===32'b0&&t.pwdata===32'b0&&t.pwrite===1'b0&&t.remaining==0&&
                t.word===32'h12345678&&t.x10===32'h55&&t.seed_pre==1&&t.target_pre==0&&
                t.seed_post==0&&t.target_post==0&&t.errors==0;
        endfunction
        function bit replay_counts(reset_sample t);
            return t.seed_pre==1&&t.target_pre==0&&t.seed_post==1&&t.target_post==1&&t.errors==0;
        endfunction
        function void write(reset_sample t);
            bit ok;
            logic [31:0] exp_word,exp_rd;
            exp_word=(mode==0)?32'h89abcdef:32'h12345678;
            exp_rd=(mode==0)?32'h55:32'h12345678;
            ok=0;
            case(t.stage)
                0: begin
                    abort_ok=t.rst_n===1'b1&&t.pc===32'h1c&&t.mem===1'b1&&t.psel===6'b1&&
                        t.penable===(phase_sel==1)&&t.ready===1'b0&&t.pready[0]===1'b0&&
                        t.rf_we===1'b0&&t.ram_enable===1'b0&&t.paddr===32'h10000004&&
                        t.pwrite===(mode==0)&&(mode==1||t.pwdata===32'h89abcdef)&&
                        t.word===32'h12345678&&t.x10===32'h55&&t.seed_pre==1&&t.target_pre==0&&
                        (phase_sel==0||t.remaining==2)&&t.errors==0;
                    ok=abort_ok;
                end
                1: begin reset_ok=reset_clean(t);ok=reset_ok;end
                2: begin held_ok=reset_clean(t);ok=held_ok;end
                3: begin
                    access_ok=replay_counts(t)&&t.rst_n===1'b1&&t.pc===32'h1c&&
                        t.word===exp_word&&t.x10===32'h55&&
                        ((mode==0&&t.fetch===1'b1)||(mode==1&&t.wb===1'b1));
                    ok=access_ok;
                end
                4: begin commit_ok=replay_counts(t)&&t.rst_n===1'b1&&t.word===exp_word&&t.x10===exp_rd&&t.fetch===1'b1;ok=commit_ok;end
                5: begin recovery_ok=replay_counts(t)&&t.rst_n===1'b1&&t.pc===32'h20&&t.decode===1'b1&&t.word===exp_word&&t.x10===exp_rd;ok=recovery_ok;end
                default: ok=0;
            endcase
            if(t.stage!=received)ok=0;
            received++;
            if(!ok)begin failed++;`uvm_error("RESET_FAIL",$sformatf("stage=%0d",t.stage)) end
            $display("RESET_CHECK %0d %0d",t.stage,ok);
        endfunction
        function void report_phase(uvm_phase phase);
            super.report_phase(phase);
            $display("RESET_SUMMARY %0d %0d %0d %0d %0d %0d %0d %0d %0d",
                mode,phase_sel,received,failed,abort_ok,reset_ok,held_ok,access_ok,commit_ok&&recovery_ok);
        endfunction
    endclass

    class reset_coverage extends uvm_subscriber #(reset_sample);
        `uvm_component_utils(reset_coverage)
        covergroup abort_cg with function sample(bit wr,bit access_phase);
            cp_wr: coverpoint wr;
            cp_phase: coverpoint access_phase;
            cross cp_wr,cp_phase;
        endgroup
        function new(string name="reset_coverage",uvm_component parent=null);super.new(name,parent);abort_cg=new();endfunction
        function void write(reset_sample t);
            if(t.stage==0&&!$isunknown({t.pwrite,t.penable})&&t.psel===6'b1&&t.ready===1'b0)begin
                abort_cg.sample(t.pwrite,t.penable);
                $display("RESET_COV %0b %0b",t.pwrite,t.penable);
            end
        endfunction
    endclass

    class reset_test extends uvm_test;
        `uvm_component_utils(reset_test)
        virtual reset_if vif;
        reset_monitor mon;reset_scoreboard scb;reset_coverage cov;
        function new(string name="reset_test",uvm_component parent=null);super.new(name,parent);endfunction
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            if(!uvm_config_db#(virtual reset_if)::get(this,"","vif",vif)) `uvm_fatal("CONFIG","vif")
            mon=reset_monitor::type_id::create("mon",this);
            scb=reset_scoreboard::type_id::create("scb",this);
            cov=reset_coverage::type_id::create("cov",this);
        endfunction
        function void connect_phase(uvm_phase phase);
            super.connect_phase(phase);
            mon.ap.connect(scb.analysis_export);mon.ap.connect(cov.analysis_export);
        endfunction
        task run_phase(uvm_phase phase);
            phase.raise_objection(this);
            fork
                begin
                    repeat(2)@(negedge vif.clk);#1;vif.rst_n=1;
                    wait(vif.trigger_reset);#1;vif.rst_n=0;
                    repeat(2)@(negedge vif.clk);#1;vif.rst_n=1;
                    wait(vif.finished);
                end
                begin
                    #10000;`uvm_error("RESET_TIMEOUT","No completed reset/recovery")
                end
            join_any
            disable fork;
            phase.drop_objection(this);
        endtask
    endclass
endpackage

module tb_apb_reset_uvm;
    import uvm_pkg::*;import rv32i_pkg::*;import reset_pkg::*;
    logic clk=0;wire rst_n;logic [7:0] GPI=0,GPO;
    reset_if obs_if(clk);
    assign rst_n=obs_if.rst_n;
    rv32i_wait_top dut(.*);
    always #5 clk=~clk;
    assign obs_if.fetch=(dut.U_RV32I_CPU.U_RV32I_CONTROL_UNIT.c_state==FETCH);
    assign obs_if.decode=(dut.U_RV32I_CPU.U_RV32I_CONTROL_UNIT.c_state==DECODE);
    assign obs_if.mem=(dut.U_RV32I_CPU.U_RV32I_CONTROL_UNIT.c_state==MEM);
    assign obs_if.wb=(dut.U_RV32I_CPU.U_RV32I_CONTROL_UNIT.c_state==WB);
    assign obs_if.req_idle=(dut.U_APB_REQ.c_state==0);
    assign obs_if.rf_we=dut.U_RV32I_CPU.rf_we;
    assign obs_if.wreq=dut.wreq;assign obs_if.rreq=dut.rreq;assign obs_if.ready=dut.READY;
    assign obs_if.psel=dut.PSELx;assign obs_if.pready=dut.PREADY;assign obs_if.penable=dut.PENABLE;
    assign obs_if.pwrite=dut.PWRITE;assign obs_if.pc=dut.instr_addr;
    assign obs_if.paddr=dut.PADDR;assign obs_if.pwdata=dut.PWDATA;
    assign obs_if.ram_enable=dut.U_APB_DATA_MEM.ram_enable;
    assign obs_if.remaining=dut.U_APB_DATA_MEM.remaining;
    assign obs_if.word={dut.U_APB_DATA_MEM.U_ORIGINAL_RAM.data_ram[7],
        dut.U_APB_DATA_MEM.U_ORIGINAL_RAM.data_ram[6],dut.U_APB_DATA_MEM.U_ORIGINAL_RAM.data_ram[5],
        dut.U_APB_DATA_MEM.U_ORIGINAL_RAM.data_ram[4]};
    assign obs_if.x10=dut.U_RV32I_CPU.U_RV32I_DATAPATH.U_REG_FILE.register_file[10];
    initial begin
        string path;
        $timeformat(-9,0," ns",8);
        if($value$plusargs("FSDB=%s",path))begin
            $fsdbDumpfile(path);$fsdbDumpvars(0,tb_apb_reset_uvm,"+all");
        end
        uvm_config_db#(virtual reset_if)::set(null,"*","vif",obs_if);
        run_test("reset_test");
    end
endmodule

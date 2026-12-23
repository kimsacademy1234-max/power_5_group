`timescale 1ns / 1ps

 module rv32i_cpu (
    input               clk,
    input               rst_n,
    //instruction rom
    input        [31:0] instr,
    output logic [31:0] instr_addr,
    // APB BUS DATAPATH SIGNAL
	input  logic [31:0] rdata,      // from data memory
    output logic [31:0] addr,		// to APB REQUESTER
    output logic [31:0] wdata,		// to APB REQUESTER
	// APB BUS CONTORL  SIGNAL
	input  logic	   READY,		// from APB requester
    output logic [ 2:0] itype,       // APB data memory command for stype, Ltype
	output logic	   wreq,		// to APB requester
	output logic	   rreq			// to APB requester
);


    logic		pc_en;
	logic       rf_we;
    logic       branch;
    logic		jal;
	logic		jalr;
	logic [3:0] alu_control;
    logic       alusrc;
    logic  [2:0]wbsrc;  // "

    rv32i_control_unit U_RV32I_CONTROL_UNIT (
        .opcode(instr[6:0]),
        .funct3(instr[14:12]),
        .funct7(instr[31:25]),
        .*
        //.rf_we(),  // register file write enable
        //.alu_control()  // alu control

    );

    rv32i_datapath U_RV32I_DATAPATH (
        .instr(instr),
        .pc(instr_addr),
        //.rf_we(),
        //.alu_control(),
        .*
    );
endmodule

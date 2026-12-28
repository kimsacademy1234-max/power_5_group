// Simulation-only copy of the verified rv32i_top; only RAM adapter and ROM selection differ.
`timescale 1ns / 1ps

module rv32i_wait_top (
    input clk,
    input rst_n,
	input  [7:0] GPI,
	output [7:0] GPO
);
	parameter RAM_DEPTH = 256;
	parameter RAM_A_WIDTH = $clog2(RAM_DEPTH) -1;
    
	logic [31:0] instr, instr_addr;
    //logic        dwe;
    logic [ 2:0] itype;
    logic [31:0] addr;
    logic [31:0] wdata;
    logic [31:0] rdata;


	//APB BUS SIGNAL
	 logic [31:0] PADDR;	 // to completer
	 logic [ 5:0] PSELx;	 // to select completer chip select
	 logic	    PENABLE; // APB enable
	 logic		PWRITE; // write enable
	 logic [31:0] PWDATA;  // from cpu
	 logic [ 5:0] PREADY;  // from completer
	 logic [31:0] PRDATA0;
	 logic [31:0] PRDATA1;
	 logic [31:0] PRDATA2;
	//from / to cpu
	logic 	   wreq; //write transfer
	logic		   rreq; // read transfer
	 logic	   READY;


    rv32i_cpu U_RV32I_CPU (.*);
    instruction_mem_wait U_INSTR_ROM (.*);
    //data_mem U_DATA_MEM (.*);

apb_requester U_APB_REQ(

	. PCLK(clk),
	. PRESETn(rst_n),

	//APB REQUESTER
	.*,
	.PSELx(PSELx),
	.PREADY({3'b000,PREADY[2:0]}),  // from completer
	.PRDATA0(PRDATA0), // from completer
	.PRDATA1(PRDATA1),
	.PRDATA2(PRDATA2),
	.PRDATA3(),
	.PRDATA4(),
	.PRDATA5()
);
apb_wait_ram  #(
	.DEPTH(RAM_DEPTH),
	.A_WIDTH(RAM_A_WIDTH)
)U_APB_DATA_MEM(
    .PCLK(clk),
    .PRESETn(rst_n),
	.PADDR (PADDR[RAM_A_WIDTH:0]),
	.PSEL(PSELx[0]),	 // from requester
	.PREADY(PREADY[0]),  // 
	.PRDATA(PRDATA0),
	.*


);
apb_gpo U_APB_GPO (
	//APB COMPLETER
	.*,
	.PCLK(clk),
	.PRESETn(rst_n),
	.PSEL(PSELx[1]),	 // from requester
	.PREADY(PREADY[1]),  // 
	.PRDATA(PRDATA1),
	.GPO(GPO)
);

apb_gpi U_APB_GPI (
	.*,
	.PCLK(clk),
	.PRESETn(rst_n),
	//APB COMPLETER
	.PSEL(PSELx[2]),	 // from requester
	.PREADY(PREADY[2]),  // 
	.PRDATA(PRDATA2),
	//GPO output port to TOP
	.GPI(GPI)
);


endmodule


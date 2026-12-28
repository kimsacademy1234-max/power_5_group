// GPO, GPI, GPIO 반영된 TOP




`timescale 1ns / 1ps

module rv32i_top (
    input clk,
    input rst,  //  2026 
	input  [7:0] GPI,
	output [7:0] GPO,

	inout wire [7:0] GPIO   // GPIO[7:4] = sw[8:11]  // (input) GPI
                        // GPIO[3:0] = led[8:11] // (output)GPO 
);
	logic rst_n;  // 2026
	assign rst_n = ~rst; // 2026 
	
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
	 logic [31:0] PRDATA3;
	//from / to cpu
	logic 	   wreq; //write transfer
	logic		   rreq; // read transfer
	 logic	   READY;


    rv32i_cpu U_RV32I_CPU (.*);
    instruction_mem U_INSTR_ROM (.*);
    //data_mem U_DATA_MEM (.*);

apb_requester U_APB_REQ(

	. PCLK(clk),
	. PRESETn(rst_n),

	//APB REQUESTER
	.*,
	.PSELx(PSELx),
	.PREADY({2'b00,PREADY[3:0]}),  // from completer
	.PRDATA0(PRDATA0), // from completer
	.PRDATA1(PRDATA1),
	.PRDATA2(PRDATA2),
	.PRDATA3(PRDATA3),
	.PRDATA4(),
	.PRDATA5()
);
apb_data_mem  #(
	.DEPTH(RAM_DEPTH),
	.A_WIDTH(RAM_A_WIDTH)
)U_APB_DATA_MEM(
    .PCLK(clk),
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

	apb_gpio U_APB_GPIO(
    .*,
	.PCLK(clk),
    .PRESETn(rst_n),

	.PSEL(PSELx[3]),	 // from requester
	.PREADY(PREADY[3]),  // 
	.PRDATA(PRDATA3),
	.GPIO(GPIO)     // wire : able to z state
                                 // GPIO[7:4] = sw[8:11]  // (input) GPI
                                 // GPIO[3:0] = led[8:11] // (output)GPO
    );

endmodule


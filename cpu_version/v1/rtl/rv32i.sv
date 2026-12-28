`timescale 1ns / 1ps

module rv32i_top (
    input  logic       clk,
    input  logic       rst,        // active high (Basys3 button)
	input  logic [7:0] gpi,
	output wire  [7:0] gpo,
	inout  wire  [7:0] gpio,       // [7:4] input, [3:0] output
	output logic [7:0] fnd_font,
	output logic [3:0] fnd_com,
	input  logic       rx,
	output logic       tx
);
	logic rst_n;
	assign rst_n = !rst;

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
	 logic [31:0] PRDATA4;
	 logic [31:0] PRDATA5;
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
	.PREADY(PREADY),  // from completer
	.PRDATA0(PRDATA0), // from completer
	.PRDATA1(PRDATA1),
	.PRDATA2(PRDATA2),
	.PRDATA3(PRDATA3),
	.PRDATA4(PRDATA4),
	.PRDATA5(PRDATA5)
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
	.GPO(gpo)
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
	.GPI(gpi)
);

// APB SLAVE 3 : GPIO (0x2000_2000)
apb_gpio U_APB_GPIO (
	.PCLK(clk),
	.PRESETn(rst_n),
	.PADDR(PADDR),
	.PSEL(PSELx[3]),
	.PENABLE(PENABLE),
	.PWRITE(PWRITE),
	.PWDATA(PWDATA),
	.PREADY(PREADY[3]),
	.PRDATA(PRDATA3),
	.GPIO(gpio)
);

// APB SLAVE 4 : FND (0x2000_3000)
APB_FND U_APB_FND (
	.PCLK(clk),
	.PRESET_n(rst_n),
	.PADDR(PADDR),
	.PSEL4(PSELx[4]),
	.PENABLE(PENABLE),
	.PWRITE(PWRITE),
	.PWDATA(PWDATA),
	.PREADY(PREADY[4]),
	.PRDATA(PRDATA4),
	.fnd_font(fnd_font),
	.fnd_com(fnd_com)
);

// APB SLAVE 5 : UART (0x2000_4000)
apb_uart U_APB_UART (
	.PCLK(clk),
	.PRESETn(rst_n),
	.PADDR(PADDR),
	.PSEL(PSELx[5]),
	.PENABLE(PENABLE),
	.PWRITE(PWRITE),
	.PWDATA(PWDATA),
	.PREADY(PREADY[5]),
	.PRDATA(PRDATA5),
	.rx(rx),
	.tx(tx)
);

endmodule

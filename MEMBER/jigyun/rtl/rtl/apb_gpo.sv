module apb_gpo (
    input  logic        PCLK,
    input  logic 		PRESETn,
	//APB COMPLETER
	input  logic [31:0] PADDR,	 // from requester
	input  logic 		PSEL,	 // from requester
	input  logic	    PENABLE, // 
	input  logic		PWRITE,  // 
	input  logic [31:0] PWDATA,  // 
	output logic		PREADY,  // 
	output logic [31:0] PRDATA,
	//GPO output port to TOP
	output logic [7:0] GPO
);

	logic [7:0] DDR;
	logic [7:0] ODR;

	// APB response
	assign PREADY = PENABLE & PSEL;
	assign PRDATA = (PADDR[7:0] == 8'h00)? {24'h00_0000,DDR} :
					(PADDR[7:0] == 8'h04)? {24'h00_0000,ODR} : 32'h0000_0000; 
	
	// GPO output control
	genvar i;
	generate
		for(i = 0; i<8; i=i+1)
			assign GPO[i] = (DDR[i]) ? ODR[i]: 1'bz;
	endgenerate

	// write SL
	always_ff @(posedge PCLK) begin
		if(!PRESETn) begin
			DDR <= 8'd0;
			ODR <= 8'd0;
		end else begin
			if(PREADY&PWRITE) begin
			case(PADDR[7:0])
				8'h00 :  DDR <= PWDATA[7:0]; // offset addr : 0x00
				8'h04 :  ODR <= PWDATA[7:0]; // offset addr : 0x04
			endcase
			end
			
			end
		end



endmodule

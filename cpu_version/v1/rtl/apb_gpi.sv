module apb_gpi (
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
	//GPi intput port to TOP
	input logic [7:0] GPI
);

	logic [7:0] DDR;
	logic [7:0] IDR;
	logic [7:0] gpi_sync_ff0, gpi_sync_ff1;

	// APB response
	assign PREADY = PENABLE & PSEL;
	assign PRDATA = (PADDR[7:0] == 8'h00)? {24'h00_0000,DDR} :
					(PADDR[7:0] == 8'h04)? {24'h00_0000,IDR} : 32'h0000_0000; 
	
	//GPI
	genvar i;
	generate
		for(i = 0; i<8; i=i+1)
			assign gpi_sync_ff0[i] = (DDR[i]) ? GPI[i]: 1'b0;
	endgenerate

	// input syncronizer
	always_ff @(posedge PCLK) begin
		if(!PRESETn) begin
			IDR 		 <= 8'h00;
			gpi_sync_ff1 <= 8'h00;
		end else begin
			gpi_sync_ff1 <= gpi_sync_ff0;
			IDR 	 	 <= gpi_sync_ff1;
		end

		end

	// write SL
	always_ff @(posedge PCLK) begin
		if(!PRESETn) begin
			DDR <= 8'd0;
			//IDR <= 8'd0;
		end else begin
			if(PREADY & PWRITE) begin
			case(PADDR[7:0])
				8'h00 : DDR <= PWDATA[7:0]; // offset addr : 0x00
			endcase
			end			
			end
		end


endmodule

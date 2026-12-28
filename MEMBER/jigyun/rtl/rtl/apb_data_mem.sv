`timescale 1ns / 1ps
module apb_data_mem #(
    parameter DEPTH = 256,
	parameter A_WIDTH = $clog2(DEPTH) - 1
) (
    input  logic        PCLK,
    input  logic [ 2:0] itype,

	//APB COMPLETER
	input  logic [A_WIDTH :0] PADDR,	 // from requester
	input  logic 		PSEL,	 // from requester
	input  logic	    PENABLE, // 
	input  logic		PWRITE,  // 
	input  logic [31:0] PWDATA,  // 
	output logic		PREADY,  // 
	output logic [31:0] PRDATA


);

    logic [7:0] data_ram[0:(DEPTH-1)];

	assign PREADY = (PSEL&PENABLE);

    //store
    always_ff @(posedge PCLK) begin
        if (PREADY&PWRITE) begin
            case (itype)
                3'b000: begin  //SB
                    data_ram[PADDR] <= PWDATA[7:0];
                end
                3'b001: begin  //SH
                    data_ram[PADDR+1] <= PWDATA[15:8];
                    data_ram[PADDR]   <= PWDATA[7:0];
                end
                3'b010: begin  //SW
                    data_ram[PADDR+3] <= PWDATA[31:24];
                    data_ram[PADDR+2] <= PWDATA[23:16];
                    data_ram[PADDR+1] <= PWDATA[15:8];
                    data_ram[PADDR]   <= PWDATA[7:0];
                end

            endcase

        end
    end

		// load
			always_comb begin
					PRDATA = 32'd0;
					case (itype)
							3'b000: begin  // LB
									PRDATA  = {
											{24{data_ram[PADDR][7]}},
											data_ram[PADDR]
									};
							end
							3'b001: begin  // LH
									PRDATA = {
											{16{data_ram[PADDR+1][7]}},
											data_ram[PADDR+1], data_ram[PADDR]
									};
							end
							3'b010: begin  // LW
									PRDATA = {
											data_ram[PADDR+3],
											data_ram[PADDR+2],
											data_ram[PADDR+1],
											data_ram[PADDR]
									};
							end
							3'b100: begin  // LBU
   									 PRDATA = {24'b0, data_ram[PADDR]};
									end

							3'b101: begin  // LHU
    								PRDATA = {16'b0, data_ram[PADDR+1], data_ram[PADDR]};
									end
				 			default: PRDATA = 32'd0;
				endcase
			end

		endmodule

// module data_mem (
//     input         clk,
//     input         dwe,
//     input  [ 2:0] itype,
//     input  [31:0] daddr,
//     input  [31:0] dwdata,
//     output [31:0] drdata
// );

//     logic [31:0] data_mem[0:63];


// store//     always_ff @(posedge clk) begin
//         if (dwe) begin
//             case (itype)
//                 3'b000: begin //SB
//                     case(daddr[1:0])
//                     2'b00 : begin
//                         data_mem[daddr[31:2]][7:0]  <= dwdata[7:0];  
//                     end
//                     2'b01 : begin
//                         data_mem[daddr[31:2]][15:8]  <= dwdata[7:0];
//                     end
//                     2'b10 : begin
//                         data_mem[daddr[31:2]][23:16]  <= dwdata[7:0]; 
//                     end
//                     2'b11 : begin
//                         data_mem[daddr[31:2]][31:24]  <= dwdata[7:0]; 
//                     end
//                     endcase
//                 end
//                 3'b001: begin //SH
//                     case(daddr[1:0])
//                     2'b00 : begin
//                     data_mem[daddr[31:2]][15:0] <= dwdata[15:0];
//                     end
//                     2'b10 : begin
//                     data_mem[daddr[31:2]][31:16] <= dwdata[15:0];
//                 ndmo end
//                     endcase
//                 end
//                 3'b010: begin //SW
//                     data_mem[daddr[31:2]] <=dwdata;
//                 end

//                 default : begin

//                 end
//             endcase

//         end
//     end
// endmodule

module apb_requester(

        input logic PCLK,
        input logic PRESETn,

        //APB REQUESTER
        output logic [31:0] PADDR,       // to completer
        output logic [ 5:0] PSELx,       // to select completer chip select
        output logic        PENABLE, // APB enable
        output logic            PWRITE,  // write enable
        output logic [31:0] PWDATA,  // from cpu
        input  logic [ 5:0] PREADY,  // from completer
        input  logic [31:0] PRDATA0,
        input  logic [31:0] PRDATA1,
        input  logic [31:0] PRDATA2,
        input  logic [31:0] PRDATA3,
        input  logic [31:0] PRDATA4,
        input  logic [31:0] PRDATA5,


        //from / to cpu
        input logic [31:0] addr, // to apb requester address
        input logic     [31:0] wdata,
        input logic        wreq, //write transfer
        input logic                rreq, // read transfer
        output logic       READY,
        output logic[31:0] rdata // to cpu
);
        
        //data path
        logic [2:0] mux_sel;
        
        //fsm
        typedef enum logic[1:0] {
                IDLE,
                SETUP,
                ACCESS

        } state_e;      

        state_e c_state, n_state;

        logic [31:0] PADDR_next;
        logic [31:0] PWDATA_next;
		logic		PWRITE_next;
        logic psel_enable;
        //// address/ write data register
        //always_ff @(posedge PCLK, negedge PRESETn) begin
        //      if(!PRESETn) begin
        //              PADDR <= 32'd0;
        //              PWDATA <= 32'd0;
        //              end
        //      else if (c_state == IDLE && (wreq||rreq)) begin
        //              PADDR <= addr;
        //              PWDATA <= wdata;
        //      end


        //end
        
        


        always_ff @(posedge PCLK, negedge PRESETn) begin
                if(!PRESETn) begin
                        c_state <= IDLE;
                        PADDR <= 32'd0;
                        PWDATA <= 32'd0;
						PWRITE <= 1'b0;
                        end
                else begin
                        c_state <= n_state;
                        PADDR <= PADDR_next;
                        PWDATA <= PWDATA_next;
						PWRITE <= PWRITE_next;
                end
        end

        //next
        always_comb begin
         n_state = c_state;
         		 case (c_state)
                IDLE : begin
                        if(wreq|rreq) begin
						n_state = SETUP;
                        end
                end
                SETUP: begin
                        n_state = ACCESS;
                end
                ACCESS : begin
                 if(READY) begin
				 	if(!(wreq|rreq)) begin
                                n_state = IDLE;
                                end else begin
                                 n_state = SETUP;
                                end
								end
                end
         endcase
        end

        //output
        always_comb begin
                PWRITE_next  = PWRITE;
                PADDR_next = PADDR;
         		PWDATA_next = PWDATA;
				PENABLE = 1'b0;
                psel_enable = 1'b0;
         		case (c_state)
                		IDLE : begin
							PWRITE_next = 1'b0;
                        	if(wreq|rreq) begin
								PADDR_next = addr;
								PWDATA_next = wdata;
								if(wreq)
									PWRITE_next = 1'b1;
                        	end
                		end
                		SETUP: begin
								PENABLE = 1'b0;
                        		psel_enable = 1'b1;
                			end
                		ACCESS : begin
                				PENABLE = 1'b1;
						psel_enable = 1'b1;
					end
            endcase
        end


        //datapath
        addr_dec U_ADDR_DEC (
        .*,
        .enable (psel_enable),
        .mux_sel(mux_sel)
        );


        mux_8x1 U_MUX_8X1(

        .sel(mux_sel),
        //PRDATA
        .in0(PRDATA0), // from completer
        .in1(PRDATA1),
        .in2(PRDATA2),
        .in3(PRDATA3),
        .in4(PRDATA4),
        .in5(PRDATA5),
        .in6(32'd0),
        .in7(32'd0),
        .mux_out(rdata),
        //PREADY
        .PREADY({2'b0,PREADY}), // from completer
        .READY(READY)  // to cpu
);
endmodule

module addr_dec (
        input logic                     enable,
        input logic [31:0] PADDR,
        output logic [5:0] PSELx,
        output logic [2:0] mux_sel
);

                always_comb begin
                        PSELx = 6'b000000;
                        mux_sel = 3'b000;
                        if(enable) begin
                        case (PADDR[31:28])
                                4'b0001: begin
                                PSELx[0] = 1'b1;
                                mux_sel = 3'b000;
                                end
                                4'b0010: begin
                                        case(PADDR[15:12])
                                                4'b0000: begin
                                                        PSELx[1] = 1'b1;
                                                        mux_sel = 3'b001;
                                                end

                                                4'b0001: begin
                                                        PSELx[2] = 1'b1;
                                                        mux_sel = 3'b010;
                                                end

                                                4'b0010: begin
                                                        PSELx[3] = 1'b1;
                                                        mux_sel = 3'b011;
                                                end

                                                4'b0011: begin
                                                        PSELx[4] = 1'b1;
                                                        mux_sel = 3'b100;
                                                end

                                                4'b0100: begin
                                                        PSELx[5] = 1'b1;
                                                        mux_sel = 3'b101;
                                                end
                                        endcase
                                end
                        endcase
                end
                end


endmodule

module mux_8x1(
        input logic [2:0] sel,
        // PRDATA
        input logic [31:0] in0, // from completer
        input logic [31:0] in1,
        input logic [31:0] in2,
        input logic [31:0] in3,
        input logic [31:0] in4,
        input logic [31:0] in5,
        input logic [31:0] in6,
        input logic [31:0] in7,
        output logic [31:0] mux_out,
        //PREADY
        input logic [7:0]  PREADY, // from completer
        output logic       READY  // to cpu
);

        always_comb begin
                case(sel)
                 3'b000 : begin
                        mux_out = in0;
                        READY = PREADY[0];
                 end
                 3'b001 : begin
                        mux_out = in1;
                        READY = PREADY[1];
                 end
                 3'b010 : begin
                        mux_out = in2;
                        READY = PREADY[2];
                 end
                 3'b011 : begin
                        mux_out = in3;
                        READY = PREADY[3];
                 end
                 3'b100 : begin
                        mux_out = in4;
                        READY = PREADY[4];
                 end
                 3'b101 : begin
                        mux_out = in5;
                        READY = PREADY[5];
                 end
                 3'b110 : begin
                        mux_out = in6;
                        READY = PREADY[6];
                 end
                 3'b111 : begin
                        mux_out = in7;
                        READY = PREADY[7];
                 end
                endcase

        end


endmodule

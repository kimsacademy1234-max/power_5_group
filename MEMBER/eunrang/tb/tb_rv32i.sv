`timescale 1ns / 1ps

import rv32i_pkg::*;

module tb_rv32i(   );

    logic clk = 0, rst_n =0;
	logic [7:0] GPI, GPO;
	logic rx = 1, tx;
	logic [7:0] rx_data;

	localparam BIT_TIME = 104167;

    always #5 clk = ~clk;
 
	/*	`ifdef VCS
			initial begin
			$fsdbDumpfile("wave.fsdb");     
			//$fsdbDumpvars(0, tb_rv32i,"+mda"); 
			$fsdbDumpvars(0, tb_rv32i); 
			end
		`endif */

	task send(input [7:0] data);
		rx = 0;
		#(BIT_TIME);
		for(int i = 0; i < 8; i++) begin
			rx = data[i];
			#(BIT_TIME);
		end
		rx = 1;
		#(BIT_TIME);
		$display("%0t  PC -> board : %c", $time, data);
	endtask

	initial begin
		forever begin
			@(negedge tx);
			#(BIT_TIME/2);
			for(int j = 0; j < 8; j++) begin
				#(BIT_TIME);
				rx_data[j] = tx;
			end
			#(BIT_TIME);
			$display("%0t  board -> PC : %c", $time, rx_data);
		end
	end

	always @(GPO) $display("%0t  LED = %h", $time, GPO);
 
		initial begin
		GPI = 8'h00;
        #1;
		for(int n = 0; n < 256; n++) begin
			if(dut.U_INSTR_ROM.instr_rom[n] === 32'h3e800513)
				dut.U_INSTR_ROM.instr_rom[n] = 32'h00000513;
		end
        #9;
        rst_n = 1;

        #25000;
		send("7");
		#(BIT_TIME*15);
		send("A");
		#(BIT_TIME*15);
		send("a");
		#(BIT_TIME*15);
		send("!");
		#(BIT_TIME*15);
        $finish;
    end

	rv32i_top dut(
	    .clk(clk),
	    .rst(~rst_n),
	    .GPI(GPI),
	    .rx(rx),
	    .GPO(GPO),
	    .tx(tx)
	);

endmodule

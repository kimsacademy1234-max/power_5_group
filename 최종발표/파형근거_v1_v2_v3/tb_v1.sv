`timescale 1ns/1ps
module tb; logic clk=0,rst=1; wire [7:0] gpo,gpio; logic [7:0] ff; logic [3:0] fc; logic tx;
rv32i_top dut(.clk(clk),.rst(rst),.gpi(8'h0),.gpo(gpo),.gpio(gpio),.fnd_font(ff),.fnd_com(fc),.rx(1'b1),.tx(tx));
always #5 clk=~clk;
initial begin repeat(3) @(negedge clk); rst=0;
 repeat(80) @(negedge clk);
 for(int k=1;k<14;k++) $display("x%0d=%h",k,dut.U_RV32I_CPU.U_RV32I_DATAPATH.U_REG_FILE.register_file[k]);
 $finish; end
endmodule

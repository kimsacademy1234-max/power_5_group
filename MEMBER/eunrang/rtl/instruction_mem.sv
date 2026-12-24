`timescale 1ns / 1ps

module instruction_mem (
    input  logic [31:0] instr_addr,
    output logic [31:0] instr
);

    logic [31:0] instr_rom[0:255];

    initial begin
			$readmemh("rv32i_instr.mem", instr_rom);
    end
    assign instr = instr_rom[instr_addr[31:2]];

endmodule

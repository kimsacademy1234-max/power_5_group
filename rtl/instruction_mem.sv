`timescale 1ns / 1ps

module instruction_mem (
    input  logic [31:0] instr_addr,
    output logic [31:0] instr
);

    logic [31:0] instr_rom[0:127];

    initial begin
	
		`ifdef SIM_ROM
			$readmemh("rv32i_instr.rom", instr_rom);
		`endif
    end
    assign instr = instr_rom[instr_addr[31:2]];

endmodule

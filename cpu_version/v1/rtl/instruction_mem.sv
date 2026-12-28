`timescale 1ns / 1ps

module instruction_mem (
    input  logic [31:0] instr_addr,
    output logic [31:0] instr
);

    logic [31:0] instr_rom[0:1023];

    initial begin
		// 합성에서도 항상 읽도록 `ifdef SIM_ROM 제거 (Vivado 에는 매크로가 전달되지 않아 ROM 이 비게 됨)
		$readmemh("rv32i_instr.rom", instr_rom);
    end
    assign instr = instr_rom[instr_addr[31:2]];

endmodule

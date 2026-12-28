// Simulation-only replacement of instruction_mem. Do not copy into rtl/.
// Port interface matches the previously supplied professor ROM.
`timescale 1ns/1ps
module instruction_mem (
    input  logic [31:0] instr_addr,
    output logic [31:0] instr
);
    logic [31:0] instr_rom[0:4095]; // 16 KiB, 4096 words
    string rom_path;
    initial begin
        if (!$value$plusargs("LONG_ROM=%s", rom_path))
            $fatal(1, "Missing +LONG_ROM");
        $readmemh(rom_path, instr_rom);
    end
    // The full PC is used; do not wrap/alias addresses beyond the ROM.
    always_comb begin
        if (!$isunknown(instr_addr) && instr_addr < 32'h00004000 &&
            instr_addr[1:0] == 2'b00)
            instr = instr_rom[instr_addr[13:2]];
        else
            instr = 32'hxxxxxxxx;
    end
endmodule

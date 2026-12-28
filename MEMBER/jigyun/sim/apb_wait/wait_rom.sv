// Simulation-only 512-byte ROM; original ROM file is never overwritten.
`timescale 1ns/1ps
module instruction_mem_wait (
    input logic [31:0] instr_addr,
    output logic [31:0] instr
);
    logic [31:0] instr_rom[0:127];
    string path;
    initial begin
        if (!$value$plusargs("WAIT_ROM=%s",path))
            $fatal(1,"Missing +WAIT_ROM");
        $readmemh(path,instr_rom);
    end
    assign instr = instr_rom[instr_addr[31:2]];
endmodule

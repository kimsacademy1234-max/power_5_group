// Simulation-only adapter; original apb_data_mem is instantiated unchanged.
// Delay the ACCESS enable reaching the original RAM, not just its response.
// Thus the real RAM's PREADY&PWRITE condition can write only at completion.
`timescale 1ns/1ps
module apb_wait_ram #(
    parameter DEPTH=256,
    parameter A_WIDTH=$clog2(DEPTH)-1
)(
    input logic PCLK, PRESETn,
    input logic [2:0] itype,
    input logic [A_WIDTH:0] PADDR,
    input logic PSEL, PENABLE, PWRITE,
    input logic [31:0] PWDATA,
    output logic PREADY,
    output logic [31:0] PRDATA
);
    int wait_cycles, remaining;
    logic ram_enable;

    initial begin
        if (!$value$plusargs("WAIT=%d",wait_cycles))
            $fatal(1,"Missing +WAIT");
        if (!(wait_cycles inside {0,1,3,8}))
            $fatal(1,"Unsupported wait length");
    end

    always_ff @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) remaining <= 0;
        else if (PSEL && !PENABLE) remaining <= wait_cycles;
        else if (PSEL && PENABLE && remaining>0) remaining <= remaining-1;
    end
    assign ram_enable = PRESETn && PSEL && PENABLE && (remaining==0);

    apb_data_mem #(.DEPTH(DEPTH),.A_WIDTH(A_WIDTH)) U_ORIGINAL_RAM (
        .PCLK(PCLK), .itype(itype), .PADDR(PADDR), .PSEL(PSEL),
        .PENABLE(ram_enable), .PWRITE(PWRITE), .PWDATA(PWDATA),
        .PREADY(PREADY), .PRDATA(PRDATA)
    );
endmodule

`timescale 1ns / 1ps

module instruction_mem (
    input  logic [31:0] instr_addr,
    output logic [31:0] instr
);

    logic [31:0] instr_rom[0:127];

    initial begin
	// `ifdef SIM_DEBUG
    //     //for test bench stimulus
    //     // instruction
    //     // R-type

    //     // X7 = X5 + X6
    //     // funct7  : rs2 :  rs1 : funct3: rd : opcode
    //     // 0000000, 00110, 00101, 000 , 00111, 0110011
    //     instr_rom[0] = 32'h006283b3;

    //     // X8 = X5 - X6
    //     // funct7  : rs2 :  rs1 : funct3: rd : opcode
    //     // 0100000, 00110, 00101, 000 , 01000, 0110011
    //     instr_rom[1] = 32'h40628433;

    //     // X9 = X2 ^ X8
    //     // funct7  : rs2 :  rs1 : funct3: rd : opcode
    //     // 0000000, 01000, 00010, 100 , 01001, 0110011
    //     instr_rom[2] = 32'h008144B3;

    //     // X10 = X1 << X31
    //     instr_rom[3] = 32'h01f09533;


    //     // X11 = X10 >>> X4
    //     instr_rom[4] = 32'h404555B3;


    //     // X12 = X4 >>> X2
    //     instr_rom[5] = 32'h40225633;

    //     //Stype
    //     //M[x3+9] = x11,mem addr: 12
    //     instr_rom[6] = 32'h00b1a4a3;
 
    //     //IL type LW
    //     //rd = M[rs1+imm][31:0]
    //     instr_rom[7] = 32'h0091a603;

	// 	// U type LUI
	// 	// lui x14, 0x12345;
	// 	instr_rom[8] = 32'h1234_5737;

    //     // U type AUIPC
	// 	// lui x15, 0x2000_1;
	// 	instr_rom[9] = 32'h2000_1797;
				
	// 	// J  type JAL:
	// 	// jal x1, 8
 	// 	instr_rom[10] = 32'h0080_00ef;
				
	// 	// NOP
	// 	//ADDI, x0, x0, 8
 	// 	instr_rom[11] = 32'h0000_0013;
				
	// 	// NOP
	// 	//ADDI, x0, x0, 8
 	// 	instr_rom[12] = 32'h0000_0013;
				

    //     // B type BEQ
	// 	// if(x4 == x3) imm = -8;
	// 	instr_rom[13] = 32'hfe320ce3;

	// 	// B type BNE
	// 	// if(x4 != x3) imm = -12;
	// 	instr_rom[14] = 32'hfe321ae3;
	// 	`endif
	//	`ifdef SIM_ROM
			$readmemh("./rtl/rv32i_instr.rom", instr_rom);
	//	`endif
    end
    assign instr = instr_rom[instr_addr[31:2]];

endmodule

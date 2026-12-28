package rv32i_pkg;
	//`define SIM_DEBUG
	`define SIGNAL_DEBUG
	`define SIM_ROM
	`define VCS
    
	//OPCODE
    typedef enum logic [6:0] {
        OP_RTYPE  = 7'b011_0011,
        OP_BTYPE  = 7'b110_0011,
        OP_STYPE  = 7'b010_0011,
        OP_ILTYPE = 7'b000_0011,
        OP_ITYPE  = 7'b001_0011,	
        OP_ULTYPE  = 7'b011_0111, //LUI
        OP_UATYPE  = 7'b001_0111, //AUIPC
        OP_JTYPE  = 7'b110_1111, //JAL
        OP_JLTYPE  = 7'b110_0111 //JALR
				
    } opcode_e;

    //R-type, I-type
    typedef enum logic [3:0] {
        ADD  = 4'b0_000,
        SUB  = 4'b1_000,
        XOR  = 4'b0_100,
        OR   = 4'b0_110,
        AND  = 4'b0_111,
        SLL  = 4'b0_001,
        SRL  = 4'b0_101,
        SRA  = 4'b1_101,
        SLT  = 4'b0_010,
        SLTU = 4'b0_011
    } rtype_e;

    //S-type
    typedef enum logic [2:0] {
        SB = 3'b000,
        SH = 3'b001,
        SW = 3'b010
    } stype_e;

    //IL_type
    typedef enum logic [2:0] {
        LB  = 3'b000,
        LH  = 3'b001,
        LW  = 3'b010,
        LBU = 3'b100,
        LHU = 3'b101
    } iltype_e;
		//B -type
     typedef enum logic [2:0] {
        BEQ  = 3'b000,
        BNE  = 3'b001,
        BLT  = 3'b100,
				BGE  = 3'b101,
        BLTU = 3'b110,
        BGEU = 3'b111
    } btype_e;

	//Control unit FSM state
	typedef enum logic [2:0] {
	 FETCH,
	 DECODE,
	 EXECUTE,
	 MEM,
	 WB
	} state_e;

endpackage

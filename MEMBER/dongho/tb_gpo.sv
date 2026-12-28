`timescale 1ns / 1ps
// GPO 테스트벤치 (부록 1~5쪽 파형)

module tb_gpo;

    logic        PCLK;
    logic        PRESETn;
    logic [31:0] PADDR;
    logic        PSEL;
    logic        PENABLE;
    logic        PWRITE;
    logic [31:0] PWDATA;
    wire         PREADY;
    wire  [31:0] PRDATA;
    wire  [7:0]  GPO;

    integer i;
    integer pass;

    apb_gpo dut (
        .PCLK   (PCLK),
        .PRESETn(PRESETn),
        .PADDR  (PADDR),
        .PSEL   (PSEL),
        .PENABLE(PENABLE),
        .PWRITE (PWRITE),
        .PWDATA (PWDATA),
        .PREADY (PREADY),
        .PRDATA (PRDATA),
        .GPO    (GPO)
    );

    // 클럭 : 주기 10ns (100MHz)
    initial PCLK = 0;
    always #5 PCLK = ~PCLK;

    // APB 쓰기 (30ns)
    task apb_write(input [31:0] addr, input [31:0] data);
        PSEL = 1; PENABLE = 0; PWRITE = 1; PADDR = addr; PWDATA = data;  // SETUP
        #10;
        PENABLE = 1;                                                     // ACCESS
        #10;
        PSEL = 0; PENABLE = 0; PWRITE = 0;                               // IDLE
        #10;
    endtask

    // APB 읽기 (30ns) : 읽은 값은 PRDATA 파형으로 확인
    task apb_read(input [31:0] addr);
        PSEL = 1; PENABLE = 0; PWRITE = 0; PADDR = addr; PWDATA = 0;     // SETUP
        #10;
        PENABLE = 1;                                                     // ACCESS
        #10;
        $display("read  addr = %h, PRDATA = %h", PADDR, PRDATA);
        PSEL = 0; PENABLE = 0;                                           // IDLE
        #10;
    endtask

    initial begin
        // [1쪽] 리셋, 기본 출력 (0 ~ 170ns)
        PRESETn = 0;
        PSEL = 0; PENABLE = 0; PWRITE = 0; PADDR = 0; PWDATA = 0;
        #26;
        PRESETn = 1;
        #40;
        apb_write(32'h2000_0000, 32'hFF);   // DDR = 0xFF : 8비트 모두 출력
        apb_write(32'h2000_0004, 32'h55);   // ODR = 0x55
        apb_write(32'h2000_0004, 32'hAA);   // ODR = 0xAA
        #30;

        // [2쪽] 비트별 출력 제어 (186 ~ 350ns)
        apb_write(32'h2000_0004, 32'hFF);   // ODR = 0xFF 고정
        apb_write(32'h2000_0000, 32'h0F);   // GPO = ZZZZ_1111
        apb_write(32'h2000_0000, 32'hF0);   // GPO = 1111_ZZZZ
        apb_write(32'h2000_0000, 32'h00);   // GPO = ZZZZ_ZZZZ
        apb_write(32'h2000_0000, 32'hFF);   // GPO = 1111_1111

        // [3쪽] 저장 조건 (390 ~ 500ns)
        apb_write(32'h2000_0004, 32'h11);   // ODR = 0x11 로 시작
        #30;
        PSEL = 0; PENABLE = 1; PWRITE = 1; PWDATA = 32'hE1;   // PSEL = 0    -> 저장 안 됨
        #10;
        PSEL = 0; PENABLE = 0; PWRITE = 0;
        #10;
        PSEL = 1; PENABLE = 0; PWRITE = 1; PWDATA = 32'hE2;   // PENABLE = 0 -> 저장 안 됨
        #10;
        PSEL = 0; PENABLE = 0; PWRITE = 0;
        #10;
        PSEL = 1; PENABLE = 1; PWRITE = 0; PWDATA = 32'hE3;   // PWRITE = 0  -> 저장 안 됨
        #10;
        PSEL = 0; PENABLE = 0; PWRITE = 0;
        #10;
        apb_write(32'h2000_0004, 32'h77);                     // 모두 1      -> 저장

        // [4쪽] 레지스터 읽기 (570 ~ 705ns)
        apb_write(32'h2000_0000, 32'h3C);   // DDR = 0x3C
        apb_write(32'h2000_0004, 32'hA5);   // ODR = 0xA5
        #30;
        apb_read (32'h2000_0000);           // PRDATA = 0x3C
        apb_read (32'h2000_0004);           // PRDATA = 0xA5
        apb_read (32'h2000_0008);           // 없는 주소 : PRDATA = 0
        apb_write(32'h2000_0008, 32'hFF);   // 없는 주소 : DDR, ODR 그대로

        // [5쪽] 한 비트씩 출력 (786 ~ 1040ns)
        apb_write(32'h2000_0004, 32'h00);
        apb_write(32'h2000_0000, 32'hFF);
        #30;
        pass = 0;
        for (i = 0; i < 8; i = i + 1) begin
            apb_write(32'h2000_0004, 1 << i);   // 0x01, 0x02, 0x04 ... 0x80
            if (GPO === (1 << i)) pass = pass + 1;
        end
        $display("GPO 1bit shift : %0d / 8 PASS", pass);

        // [5쪽 표 4번] 0x00 ~ 0xFF 전부 출력
        pass = 0;
        for (i = 0; i < 256; i = i + 1) begin
            apb_write(32'h2000_0004, i);
            if (GPO === i) pass = pass + 1;
        end
        $display("GPO 0x00~0xFF  : %0d / 256 PASS", pass);

        $finish;
    end

endmodule

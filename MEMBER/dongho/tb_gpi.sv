`timescale 1ns / 1ps
// GPI 테스트벤치 (부록 6~8쪽 파형)

module tb_gpi;

    logic        PCLK;
    logic        PRESETn;
    logic [31:0] PADDR;
    logic        PSEL;
    logic        PENABLE;
    logic        PWRITE;
    logic [31:0] PWDATA;
    wire         PREADY;
    wire  [31:0] PRDATA;
    logic [7:0]  GPI;      // 스위치 입력

    integer i;
    integer pass;

    apb_gpi dut (
        .PCLK   (PCLK),
        .PRESETn(PRESETn),
        .PADDR  (PADDR),
        .PSEL   (PSEL),
        .PENABLE(PENABLE),
        .PWRITE (PWRITE),
        .PWDATA (PWDATA),
        .PREADY (PREADY),
        .PRDATA (PRDATA),
        .GPI    (GPI)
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
        // [6쪽] 기본 입력 읽기 (0 ~ 255ns)
        PRESETn = 0;
        PSEL = 0; PENABLE = 0; PWRITE = 0; PADDR = 0; PWDATA = 0;
        GPI = 8'hFF;                        // 스위치가 켜져 있어도 DDR = 0 이라 IDR = 0
        #26;
        PRESETn = 1;
        #40;
        GPI = 8'h00;
        #30;
        apb_write(32'h2000_1000, 32'hFF);   // DDR = 0xFF : 8비트 모두 입력
        GPI = 8'hA5;
        #30;                                // 2-FF 를 지나 IDR 에 들어올 때까지 대기
        apb_read (32'h2000_1004);           // PRDATA = 0xA5
        GPI = 8'h3C;
        #30;
        apb_read (32'h2000_1004);           // PRDATA = 0x3C
        GPI = 8'h00;
        #180;                               // 부록 파형과 시간을 맞추기 위한 대기

        // [7쪽] 비트별 입력 제어 (450 ~ 665ns)
        GPI = 8'hFF;                        // GPI = 0xFF 고정
        #30;
        apb_write(32'h2000_1000, 32'h0F);   // IDR = 0000_1111
        #20;
        apb_write(32'h2000_1000, 32'hF0);   // IDR = 1111_0000
        #20;
        apb_write(32'h2000_1000, 32'h00);   // IDR = 0000_0000
        #20;
        apb_write(32'h2000_1000, 32'hFF);   // IDR = 1111_1111
        #20;
        GPI = 8'h5A;
        #150;                               // 부록 파형과 시간을 맞추기 위한 대기

        // [8쪽] 한 비트씩 입력 (836 ~ 1090ns)
        GPI = 8'h00;
        #30;
        pass = 0;
        for (i = 0; i < 8; i = i + 1) begin
            GPI = 1 << i;                   // 0x01, 0x02, 0x04 ... 0x80
            #30;
            if (dut.IDR === (1 << i)) pass = pass + 1;
        end
        $display("GPI 1bit shift : %0d / 8 PASS", pass);

        // [8쪽 표 4번] 0x00 ~ 0xFF 전부 입력
        PSEL = 1; PENABLE = 1; PWRITE = 0; PADDR = 32'h2000_1004;   // IDR 을 계속 읽는 상태
        pass = 0;
        for (i = 0; i < 256; i = i + 1) begin
            GPI = i;
            #30;
            if (PRDATA === i) pass = pass + 1;
        end
        $display("GPI 0x00~0xFF  : %0d / 256 PASS", pass);

        $finish;
    end

endmodule

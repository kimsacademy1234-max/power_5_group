`timescale 1ns / 1ps
// GPIO 테스트벤치 (부록 9~10쪽 파형)

module tb_gpio;

    logic        PCLK;
    logic        PRESETn;
    logic [31:0] PADDR;
    logic        PSEL;
    logic        PENABLE;
    logic        PWRITE;
    logic [31:0] PWDATA;
    wire         PREADY;
    wire  [31:0] PRDATA;
    wire  [7:0]  GPIO;
    logic [3:0]  sw;       // 스위치 SW11~8
    wire  [3:0]  led;      // LED11~8

    apb_gpio dut (
        .PCLK   (PCLK),
        .PRESETn(PRESETn),
        .PADDR  (PADDR),
        .PSEL   (PSEL),
        .PENABLE(PENABLE),
        .PWRITE (PWRITE),
        .PWDATA (PWDATA),
        .PREADY (PREADY),
        .PRDATA (PRDATA),
        .GPIO   (GPIO)
    );

    assign GPIO[7:4] = sw;          // GPIO[7:4] : 스위치 입력
    assign led       = GPIO[3:0];   // GPIO[3:0] : LED 출력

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
        // [9쪽] 입력과 출력 동시 동작 (0 ~ 265ns)
        PRESETn = 0;
        PSEL = 0; PENABLE = 0; PWRITE = 0; PADDR = 0; PWDATA = 0;
        sw = 4'b0110;
        #26;
        PRESETn = 1;
        #30;
        sw = 4'b0000;
        #30;
        apb_write(32'h2000_2000, 32'h0F);   // DDR = 0x0F : [7:4] 입력, [3:0] 출력

        sw = 4'b1010;
        apb_write(32'h2000_2004, 32'h05);   // ODR = 0x05 -> GPIO = 1010_0101
        #10;
        apb_read (32'h2000_2008);           // IDR 읽기   -> PRDATA = 0xA0

        sw = 4'b0101;
        apb_write(32'h2000_2004, 32'h0A);   // ODR = 0x0A -> GPIO = 0101_1010
        #10;
        apb_read (32'h2000_2008);           // IDR 읽기   -> PRDATA = 0x50
        #1310;                              // 부록 파형과 시간을 맞추기 위한 대기

        // [10쪽] DDR[3:0] 출력 제어 (1620 ~ 1760ns)
        sw = 4'b0000;
        apb_write(32'h2000_2004, 32'h0F);   // ODR = 0x0F 고정
        #30;
        apb_write(32'h2000_2000, 32'h03);   // LED = ZZ11
        apb_write(32'h2000_2000, 32'h0C);   // LED = 11ZZ
        apb_write(32'h2000_2000, 32'h00);   // LED = ZZZZ
        apb_write(32'h2000_2000, 32'h0F);   // LED = 1111
        sw = 4'b1111;
        #50;

        $finish;
    end

endmodule

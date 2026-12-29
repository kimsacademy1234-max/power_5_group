# RV32I Multi-Cycle CPU + APB Requester + RAM

곽지균 담당: 공용 CPU(RV32I Multi-Cycle)를 기준으로 APB Requester 및 데이터 RAM을 통합하고, 명령어 단위부터 실제 프로그램 실행까지 기능 및 타이밍을 검증했습니다.

- **검증 대상:** `rv32i_top`의 CPU · Instruction Memory · APB Requester · APB RAM
- **구현 범위:** RV32I 명령어 37종 및 NOP, 256-byte RAM, 정상 정렬된 Load / Store
- **개발·검증 환경:** SystemVerilog, C / UVM 1.2, Synopsys VCS / Verdi, Vivado 2020.2, Basys-3 (xc7a35tcpg236-1)
- **기준일:** 2026-12-29 — 12월 26일 최종 기능 검증 및 STA 완료, 12월 29일 팀 최종 발표 완료

| Main ISA | 참조 Functional Coverage | APB Wait / Reset | Bubble Sort | 검증용 CPU STA |
|---:|---:|---:|---:|---:|
| **8,840 / 8,840 PASS** | **10,487 / 10,487 bins** | **32 / 32 · 4 / 4 PASS** | **7 / 7 PASS** | **WNS 0.000 ns** |

> **검증 버전 구분:** 아래 ISA 및 APB 검증 결과는 [12월 26일 검증용 RTL](rtl/rtl)과 각 테스트 ROM에 대한 실측 결과입니다. 팀의 [최종 통합 RTL v3](../../cpu_version/v3/rtl)는 별도 최적화 버전입니다. v3에 같은 ISA 전건 검증을 수행한 것으로 간주하지 않습니다.

[최종 검증 보고서 (PDF)](03_Final_Verification_Report_2026-12-26.pdf) · [팀 최종 발표자료 (PPTX)](../../최종발표/5조_RV32I_APB_1229.pptx) · [검증용 RTL](rtl/rtl) · [C + SV UVM 소스](sim) · [팀 타이밍 최적화](../../cpu_version/README.md)

## 구조

```mermaid
flowchart LR
    ROM["Instruction ROM<br/>128 × 32 bit"] -->|"instr"| CPU
    CPU -->|"instr_addr"| ROM
    subgraph CPU["RV32I Multi-Cycle CPU"]
        direction TB
        CU["Control Unit<br/>FSM"]
        DP["Datapath<br/>PC / Register File / ALU / MUX"]
        CU <-->|"제어 / 상태"| DP
    end
    CPU -->|"addr, wdata, wreq, rreq"| REQ["APB Requester<br/>FSM / Address Decoder / MUX"]
    REQ -->|"rdata, READY"| CPU
    REQ -->|"PADDR, PWDATA, PSELx[0], PENABLE, PWRITE"| RAM["APB RAM<br/>256 × 8 bit"]
    RAM -->|"PRDATA0, PREADY[0]"| REQ
    CPU -->|"itype"| RAM
```

| 모듈 | 역할 |
|---|---|
| `instruction_mem` | PC 주소에 해당하는 32-bit 명령어 출력 |
| `rv32i_control_unit` | FETCH / DECODE / EXECUTE / MEM / WB 상태 제어 |
| `rv32i_datapath` | 레지스터 읽기, 즉치값 확장, ALU, PC 갱신 및 Write-back |
| `apb_requester` | CPU 요청 저장, APB 전송 및 선택된 Completer의 응답 반환 |
| `apb_data_mem` | 바이트 단위 RAM 접근, Load 확장 및 Store byte lane 처리 |

### Multi-Cycle CPU 동작

APB RAM의 추가 Wait-state가 0인 기준입니다.

| 명령어 유형 | 실행 흐름 | Cycle | 확인 항목 |
|---|---|---:|---|
| R / I-type ALU | FETCH → DECODE → EXECUTE | 3 | 연산 결과 및 목적 레지스터 갱신 |
| I-type Load | FETCH → DECODE → EXECUTE → MEM → WB | 7 | 주소 계산, APB 읽기, 데이터 확장, WB 시점 |
| S-type | FETCH → DECODE → EXECUTE → MEM | 6 | 주소 및 쓰기 데이터, APB 완료, 나머지 바이트 보존 |
| B-type | FETCH → DECODE → EXECUTE | 3 | 분기 조건, taken / not taken, PC 갱신 |
| U-type | FETCH → DECODE → EXECUTE | 3 | LUI 즉치값 및 AUIPC의 PC 상대 연산 |
| J-type | FETCH → DECODE → EXECUTE | 3 | JAL / JALR 목표 주소 및 link 주소 |

CPU의 MEM은 `READY=0` 동안 유지됩니다. Store는 APB 완료 상승 에지에서 RAM을 갱신하고, Load는 응답 데이터를 확보한 후 WB 종료 상승 에지에서 목적 레지스터에 기록합니다. MEM의 3 Cycle은 Requester의 IDLE 요청 캡처 1 Cycle과 APB SETUP / ACCESS 각 1 Cycle을 포함합니다. 추가 Wait-state만큼 실행 시간이 증가합니다.

### APB Requester / RAM 동작

- **Requester FSM:** IDLE → SETUP → ACCESS. IDLE에서 `wreq | rreq`가 1이면 요청의 주소·데이터·방향을 저장하고 SETUP으로 천이합니다.
- **APB 프로토콜:** SETUP은 반드시 1 PCLK (`PSELx[0]=1`, `PENABLE=0`), 다음 상승 에지부터 ACCESS (`PSELx[0]=1`, `PENABLE=1`)입니다. `PREADY=0`이면 ACCESS를 유지하고, `PREADY=1`인 ACCESS 종료 상승 에지에서 전송을 완료합니다. 따라서 APB 자체는 추가 대기가 없을 때 최소 2 PCLK를 사용합니다. 주소·제어 및 쓰기 데이터는 SETUP과 ACCESS 동안 유지합니다.
- **CPU handshake:** RAM의 `PREADY[0]`가 응답 MUX를 통해 CPU `READY`로 전달되면 CPU의 req가 조합 논리로 해제됩니다. ACCESS 완료 후 일반적인 CPU 요청은 IDLE로 복귀합니다. Requester에는 후속 요청 유지 시 SETUP으로 가는 천이 조건도 있으나 독립적인 연속 payload 갱신은 본 검증 범위가 아닙니다.
- **RAM 선택:** 주소의 상위 영역을 해석하여 `PSELx[0]`을 활성화합니다. 실제 RAM은 `PADDR[7:0]`을 사용하는 256-byte 바이트 주소형 메모리입니다.
- **응답:** 기본 RAM의 `PREADY = PSEL & PENABLE`, Store는 `PREADY & PWRITE`일 때 상승 에지에서 수행합니다.
- **Load / Store:** LB / LH는 sign extension, LBU / LHU는 zero extension, LW는 32-bit word를 반환합니다. SB / SH / SW는 little-endian 방식으로 저장합니다.

| CPU ↔ Requester | Requester ↔ RAM |
|---|---|
| `addr[31:0]`, `wdata[31:0]` | `PADDR[31:0]` (RAM local `PADDR[7:0]`), `PWDATA[31:0]` |
| `wreq`, `rreq` | `PSELx[0]`, `PENABLE`, `PWRITE` |
| `rdata[31:0]`, `READY` | `PRDATA0[31:0]`, `PREADY[0]` |

`itype[2:0]`은 CPU에서 RAM으로 직접 전달되는 교육용 설계의 별도 신호입니다(표준 APB 신호 아님). GPO / GPI 등 주변장치의 개별 검증은 본 담당 범위에서 제외합니다.

## RTL 보완 및 회귀검증

공용 CPU의 RTL 구조를 유지하면서 검증 범위에 필요한 기능과 제어 타이밍을 보완했습니다.

| 항목 | 보완 내용 | 결과 |
|---|---|---|
| LBU / LHU 구현 범위 확장 | unsigned Load의 zero extension 추가 (기존 의도적 미구현 항목) | 집중 테스트 4/4 PASS |
| JALR 목표 주소 | `(rs1 + imm) & ~1`로 bit 0을 제거 | 기능 테스트 PASS |
| Load Write-back 타이밍 | EXECUTE / MEM에서 `rf_we=0`, WB에서만 활성화 | 10/10 PASS, 조기 write 0건 |

집중 기능 회귀검증 11/11 PASS 후 전체 검증을 수행했습니다. LBU / LHU는 기존 미구현 기능 보완으로 구분하며 트러블슈팅 사례로 집계하지 않습니다.

## 검증 방법

```mermaid
flowchart LR
    C["C Test Generator<br/>Edge Case / Machine Code"] -->|"rom.hex"| DUT["DUT<br/>CPU + APB + RAM"]
    C -->|"cases.txt"| PLAN["SV 공유 검증 조건"]
    PLAN --> MON["UVM Monitor"]
    PLAN --> SCB["UVM Scoreboard<br/>SV Reference Model / 비교"]
    DUT -->|"실제 신호"| MON
    MON -->|"in_ap / out_ap"| SCB
    MON -->|"out_ap"| COV["Coverage Subscriber"]
    SCB --> RESULT["CASE_RESULT / PASS·FAIL"]
    COV --> HIT["COV_OBS / Bin Witness"]
```

- [`gen_ctp.c`](sim/ctp_full/gen_ctp.c)는 Host C에서 경계값·레지스터·immediate 조합을 생성하고, opcode/funct/register/immediate 비트를 shift와 OR로 인코딩하여 `rom.hex`와 판정용 `cases.txt`를 생성합니다. CPU는 ROM을 직접 Fetch합니다. 이 과정이 입력 생성·주입 역할을 하며 별도 UVM Sequence/Driver 클래스는 사용하지 않았습니다.
- [`tb_ctp_uvm.sv`](sim/ctp_full/tb_ctp_uvm.sv)는 UVM 1.2 Monitor, Scoreboard, Coverage Subscriber를 사용합니다. Scoreboard는 공유 입력 조건을 바탕으로 SV의 `result_ref()`, `pc_ref()`에서 독립 기대값을 계산하고 DUT의 실제 결과와 입력·제어·데이터·APB·Timing을 비교합니다.
- PASS 판정과 Coverage는 별개의 지표입니다. 실제 `COV_OBS`와 PASS에 해당하는 `CASE_RESULT`를 대조하여 ACT4 참조 coverage bin과 witness를 연결합니다.

| 참조 기준 | 적용 |
|---|---|
| RV32I ISA Manual v2.1 | 명령어 인코딩과 기대 동작 |
| [Certification Test Plan (CTP)](https://riscv.github.io/riscv-arch-test/ctp.html) | Edge Case·입력 조합·Coverpoint 선정 (참조 당시 v0.1 Draft) |
| [riscv-arch-test / ACT4](https://github.com/riscv/riscv-arch-test) | 명령어별 coverage bin 정의·실제 PASS witness 매핑 |
| [Arm AMBA APB Protocol Specification](https://documentation-service.arm.com/static/63fe2c1356ea36189d4e79f3) | SETUP / ACCESS / PREADY / Wait-state 규칙 |

검증 규모 산출 예: ADD의 304 Test Case = operand Edge 12×12(144) + register 배치 5×32(160). 393 Coverage Bin = register 번호·동일 관계 7×32(224) + operand edge 2×12(24) + edge cross 12×12(144) + 실행 여부 1. 한 번의 Test Case로 여러 Bin을 충족할 수 있습니다.

### ISA 메인 검증 (VCS)

| 유형 | 명령어 수 | 테스트 PASS / 전체 | ACT4 참조 bin hit / 전체 |
|---|---:|---:|---:|
| R-type | 10 | 3,040 / 3,040 | 3,922 / 3,922 |
| I-type ALU | 9 | 2,292 / 2,292 | 2,822 / 2,822 |
| I-type Load | 5 | 555 / 555 | 626 / 626 |
| S-type | 3 | 423 / 423 | 302 / 302 |
| B-type | 6 | 2,208 / 2,208 | 2,514 / 2,514 |
| U-type | 2 | 122 / 122 | 120 / 120 |
| J-type | 2 | 199 / 199 | 180 / 180 |
| **합계 (37종)** | **37** | **8,839 / 8,839** | **10,486 / 10,486** |
| **NOP alias 포함** | **37 + NOP** | **8,840 / 8,840** | **10,487 / 10,487** |

전체 primary 사례에서 FAIL 및 TIMEOUT 0건입니다. Long branch / jump 28건과 U-type 보충 2건을 포함하며, 이전 집중 회귀 및 별도 marker 관측은 중복 합산하지 않았습니다. Long transfer 검증은 시뮬레이션용 확장 ROM에서 수행했습니다.

ACT4 참조 bin 100%는 선정한 조건을 실제 PASS 로그로 충족한 **참조 functional coverage**이며, 공식 ACT4 인증 또는 RTL code coverage, 전체 입력 조합의 전수검사를 뜻하지 않습니다.

### APB 통합 및 경계 조건

| 검증 항목 | 결과 |
|---|---|
| 기본 APB SETUP / ACCESS | 각 1,956건, protocol error 0 |
| Wait-state | 32/32 PASS (8개 memory 명령어 × 0 / 1 / 3 / 8 wait cycle) |
| Reset abort / replay | 4/4 PASS (SW / LW × SETUP / stalled ACCESS) |
| Reset 단계별 확인 | 24/24 PASS |

Wait / Reset 시험은 별도 지연 모듈 및 검증 환경을 사용했습니다. 실제 RAM의 기본 응답 특성과 구분합니다.

### Bubble Sort 응용 검증

[C Application](sim/bubble_sort_cov_review/main.c)과 [RAM HAL](sim/bubble_sort_cov_review/ram_hal.c)을 분리하고 대응 [RV32I Assembly](sim/bubble_sort_cov_review/bubble_rv32i.S)를 작성한 뒤 [Python 자체 인코더](sim/bubble_sort_cov_review/tools/gen_rom.py)로 ROM을 생성했습니다. RISC-V Cross Compiler/외부 Assembler가 생성한 기계어가 아닙니다. 7개 실행 ROM과 입력·예상 결과는 각각 [build/](sim/bubble_sort_cov_review/build), [plans/](sim/bubble_sort_cov_review/plans)에 보존되어 있습니다.

| Case | 입력 조건 | 데이터 수 | Cycle | APB transfer | 결과 |
|---:|---|---:|---:|---:|---|
| 1 | 비정렬 | 16 | 21,144 | 1,079 | PASS |
| 2 | 오름차순 | 16 | 8,892 | 275 | PASS |
| 3 | 내림차순 | 16 | 30,492 | 1,715 | PASS |
| 4 | 중복값 | 16 | 19,788 | 995 | PASS |
| 5 | signed 혼합 | 16 | 18,264 | 887 | PASS |
| 6 | signed 극값 | 16 | 26,274 | 1,415 | PASS |
| 7 | 내림차순 부하 | 32 | 123,524 | 6,995 | PASS |
| **합계** | | **128** | **248,378** | **13,361** | **7/7 PASS** |

- 최종 정렬 결과: 128/128 words 일치
- Native UVM covergroup: Read / Write 방향 bin 14/14 (각 시나리오 2/2, 100%)
- APB transaction 오류 0건, 배열 접근 coverage sample 6,116회
- 32-word 부하 시험: 종료 flag `0x10000080 = 1`, Stack Pointer 복귀 확인

### UVM Analysis Port 타이밍

실제 로그를 재분석하여 8,900 transactions × 6 events = **53,400 events**의 전달 순서 및 시각을 확인했습니다. 오류 0건입니다.

| LW 대표 Case 5562 | 시뮬레이션 시각 | 관찰 내용 |
|---|---:|---|
| MON_IN → SCB_RX_IN | 345 ns | 입력 및 기대값 전달 |
| APB 완료 | 375 ns | 읽기 응답 |
| WB commit | 385 ns | Load 목적 레지스터 갱신 |
| MON_OUT → COV_SAMPLE → SCB_RX_OUT → SCB_CHECK | 405 ns | 결과 관측, coverage 및 기대값 비교 |

- Monitor는 상승 에지에서 입력 및 APB 신호를 관측하고, 레지스터/RAM 갱신 후 `#1 ns`에 갱신 값을 관측합니다. 이후 검증 대상의 처리가 끝난 시점에 완성 transaction을 발행할 수 있습니다. LW 대표 Case의 WB 갱신은 385 ns, 결과값 관측은 386 ns, 최종 결과 전달 및 SCB 판정은 405 ns입니다.
- Scoreboard는 Monitor의 `analysis_port.write()` 호출 시 같은 시뮬레이션 시각에 즉시 수신합니다. Analysis Port callback 순서는 별도의 하드웨어 클럭 단계가 아닙니다.

## FPGA Static Timing Analysis (STA)

Vivado 2020.2의 Basys-3 대상 `rv32i_top` post-route report (고정 Bubble Sort Case 1 ROM, 100 MHz, 10 ns)입니다.

| 지표 | 결과 |
|---|---:|
| WNS (Setup) | 0.000 ns |
| WHS (Hold) | +0.054 ns |
| TNS / THS | 0.000 / 0.000 ns |
| WPWS | +3.750 ns |
| Setup / Hold 실패 endpoint | 0 / 0 |
| Routed nets | 10,675 / 10,675 |

- **Setup critical path:** PC register bit 4 → Register File RAM 입력, data path 9.684 ns (logic 2.793 ns, routing 6.891 ns; 71.157%), 14 logic levels.
- **Hold worst path:** EXEALU register bit 29 → APB PADDR register bit 29, data path 0.392 ns.
- 내부 클럭의 보고된 timing constraint를 만족했으나 Setup 여유는 표시 정밀도에서 0입니다. 외부 I/O delay 미설정 17건(입력 9, 출력 8)이므로 전체 I/O timing sign-off 또는 보드 검증 완료를 뜻하지 않습니다.

## 팀 최종 RTL 및 STA 개선 결과 (별도 버전)

팀원 타이밍 최적화의 최종 결과는 [cpu_version/README.md](../../cpu_version/README.md) 및 [팀 최종 PPT 47–54쪽, 부록 86–92쪽](../../최종발표/5조_RV32I_APB_1229.pptx)에 기록되어 있습니다. 아래는 팀원 별도 개선 분기의 Vivado 100 MHz post-implementation 결과이며, 위 검증용 CPU의 WNS 0.000 ns와 동일한 실험이 아닙니다.

| 항목 | v1 | v2 | v3 |
|---|---:|---:|---:|
| WNS | −1.171 ns | +0.227 ns | **+1.023 ns** |
| Critical path delay | 10.697 ns | 9.736 ns | 8.752 ns |
| 최대 주파수 (STA 환산) | 89.5 MHz | 102.3 MHz | 111.4 MHz |
| LUT | 12,128 | 1,964 | 1,976 |
| FF | 2,867 | 646 | 651 |

v2는 IR 배치, Requester 요청 신호 FF 출력을 포함한 구조 변경 및 RAM 4-bank 분할을 적용하고, v3는 ALU 제어 신호(5bit)를 DECODE에서 FF에 저장합니다. v1 대비 v3의 최대 주파수 +24.4%, LUT −83.7%, FF −77.3%. 해당 개선은 팀원의 작업이며 v3에 대한 전체 ISA 회귀검증은 별도 과제입니다.

## 자료 및 진행 상태

| 자료 | 상태 및 용도 |
|---|---|
| [03_Final_Verification_Report_2026-12-26.pdf](03_Final_Verification_Report_2026-12-26.pdf) | 개인 담당 최종 검증 결과 보고서 |
| [RV32I_MultiCycle_APB_Block_Diagram_Rev2.drawio](RV32I_MultiCycle_APB_Block_Diagram_Rev2.drawio) | 검증용 CPU / Requester / RAM 등 편집 가능한 블록도 |
| [rtl/](rtl) · [SHA256SUMS.txt](rtl/SHA256SUMS.txt) | 12월 26일 검증에 사용한 RTL 및 ADD Pilot ROM 배포본 |
| [sim/](sim) · [SHA256SUMS.txt](sim/SHA256SUMS.txt) | C generator, SV UVM TB, Wait/Reset harness, Bubble Sort 검증 소스 및 실행 ROM |
| [RV32I_APB_발표_초안_v1.pptx](RV32I_APB_발표_초안_v1.pptx) · [ppt plan.txt](ppt%20plan.txt) | 초기 발표 준비 자료 (최종본 아님) |
| [5조_RV32I_APB_1229.pptx](../../최종발표/5조_RV32I_APB_1229.pptx) | **12월 29일 팀 최종 발표자료 (110 slides)** |

### 최종 발표자료에서 확인할 위치

| 슬라이드 | 내용 |
|---|---|
| 3–6 | 전체 시스템, Single/Multi-Cycle, CPU/Requester FSM, ISA 유형별 실행 Cycle |
| 8–15 | 검증 대상, APB Read/Write Timing, 기준·Case 선정, C + UVM, LB 코드/파형 |
| 16–21 | Main 통계, Wait 32건, Reset 4건, Bubble Sort, 검증용 CPU STA |
| 47–55, 86–92 | 팀원 v1~v3 타이밍·면적 개선 (별도 검증 범위) |
| 93–110 | 본인 부록 E: 실제 추가 파형, Machine Code, BUBBLE_SUMMARY, VCS/UVM 로그, Coverage witness 및 검증 범위 |

본편 5개와 부록 11개로 실제 원본 Waveform 총 16개를 배치했습니다(Reset overview/확대 포함). 전체 원본 실행 로그, FSDB 파일 및 전체 실행 스크립트는 별도 보존하며 이 공개 폴더의 소스만으로 완전한 검증을 바로 재실행할 수 있는 것은 아닙니다. 대표 파형과 판정 근거는 최종 보고서 및 발표자료에서 확인할 수 있습니다.

### 현재 GitHub 폴더와 검증 아카이브의 일치 여부

2026-12-29 기준, [rtl/](rtl) 및 [sim/](sim)의 각각 13개·45개 파일(README 및 SHA256 manifest 포함)을 12월 26일 최종 배포 ZIP 내부 파일과 Git blob SHA로 대조한 결과 **58/58 일치**했습니다. 원본 ZIP을 풀어 올린 상태이며 현재 이 폴더에는 검증 ZIP 자체가 없습니다. 결과 보고서와 Draw.io 파일 역시 12월 27일 공유 패키지와 동일합니다.

| RTL 위치 | 성격 | 검증 범위 |
|---|---|---|
| [MEMBER/jigyun/rtl/rtl](rtl/rtl) | 개인 담당 12월 26일 검증용 RTL | 본 README의 8,840 ISA / 10,487 bins 실제 결과 |
| [공용 rtl/](../../rtl) | 초기 공용 RTL | 검증용 10개 SV 중 6개 동일; `apb_data_mem.sv`, `rv32i_datapath.sv`, `rv32i_control_unit.sv`, `instruction_mem.sv` 및 ROM은 차이 있음 |
| [cpu_version/v_exp/rtl](../../cpu_version/v_exp/rtl) | 별도 실험 버전 | 검증용 10개 SV 중 8개 동일; `instruction_mem.sv`, `rv32i.sv` 및 ROM 차이 있음 |
| [cpu_version/v3/rtl](../../cpu_version/v3/rtl) | 팀 최종 통합 RTL | 별도 구조/ROM; 팀원 STA 및 주변장치 통합 결과와 개인 ISA 검증을 구분 |

위 비교는 현재 GitHub blob 내용의 동일성 확인이며 새로운 VCS/Vivado 재실행은 아닙니다. 검증 대상 RTL의 기본 ROM은 ADD Pilot(128 words)입니다. Main, Long, Wait/Reset, Bubble Sort의 각 테스트 ROM 및 harness와 STA의 고정 Bubble Sort Case1 ROM을 구분해야 합니다.

### 검증 소스 안내

| 폴더 | 내용 |
|---|---|
| [sim/ctp_full](sim/ctp_full) | Main ISA C generator + SV UVM Testbench |
| [sim/ctp_long](sim/ctp_long) | 장거리 Branch / JAL 보충, simulation-only 확장 ROM |
| [sim/ctp_u20](sim/ctp_u20) | U-type immediate 보충 (Main TB 재사용) |
| [sim/apb_wait](sim/apb_wait) | Wait-state C generator / UVM / 지연용 RAM·Top·ROM |
| [sim/apb_reset](sim/apb_reset) | APB Reset abort / replay |
| [sim/bubble_sort_cov_review](sim/bubble_sort_cov_review) | C/HAL, Assembly, Python 인코더, 7개 입력·ROM, SV UVM TB |

검증용 RTL은 [rtl/README.md](rtl/README.md), 검증 코드의 역할 및 실행 제약은 [sim/README.md](sim/README.md) 참조. 소스의 SHA256 무결성 확인은 각 폴더에서 `sha256sum -c SHA256SUMS.txt`로 수행할 수 있습니다. 전체 재검증은 원본 실행 스크립트, 동일한 VCS/UVM 환경 및 ROM/TB 구성이 필요합니다.

## 검증 범위 및 향후 보완

- 합의된 RV32I 정수 명령어 37종 + NOP와 정상 정렬 256-byte RAM 접근이 검증 범위입니다. 정식 ACT4 인증 및 RTL code coverage, formal 또는 전수 검증이 아닙니다.
- 미정렬·범위 밖 메모리 접근, 예외/특권/CSR/확장 ISA, 독립 Requester의 연속 payload 변경, reset과 전송 완료가 겹치는 상황은 본 검증 범위에 포함하지 않습니다.
- 팀 최종 v3 및 새 ROM/Peripheral의 전체 ISA 회귀검증, 실제 타깃 Board와 외부 I/O를 포함한 타이밍 sign-off 등은 별도 검증 대상입니다. 이 README의 개인 검증 결과를 v3에 적용하지 않습니다.

## 실제 폴더 구조

```text
MEMBER/jigyun/
├── .gitkeep
├── README.md
├── 03_Final_Verification_Report_2026-12-26.pdf
├── RV32I_MultiCycle_APB_Block_Diagram_Rev2.drawio
├── RV32I_APB_발표_초안_v1.pptx
├── ppt plan.txt
├── rtl/
│   ├── README.md
│   ├── SHA256SUMS.txt
│   └── rtl/                     # 실제 SV 10개 + ADD pilot ROM
│       ├── pkg/
│       └── *.sv / rv32i_instr.rom
└── sim/
    ├── README.md
    ├── SHA256SUMS.txt
    ├── ctp_full/
    ├── ctp_long/
    ├── ctp_u20/
    ├── apb_wait/
    ├── apb_reset/
    └── bubble_sort_cov_review/
        ├── build/                # case1~7 ROM 및 symbols
        ├── plans/                # 입력/예상 결과
        ├── tools/                # 자체 인코더 및 보조 검증
        └── C/HAL, ASM, UVM TB
```

팀 최종 발표자료는 저장소 루트의 [최종발표/](../../최종발표)에, 팀 최종 RTL은 [cpu_version/v3/rtl](../../cpu_version/v3/rtl)에 있습니다.

# RV32I Multi-Cycle CPU + APB Requester + RAM

곽지균 담당: 교수님 제공 RV32I Multi-Cycle CPU를 기준으로 APB Requester 및 데이터 RAM을 통합하고, 명령어 단위부터 실제 프로그램 실행까지 기능 및 타이밍을 검증했습니다.

- **검증 대상:** `rv32i_top`의 CPU · Instruction Memory · APB Requester · APB RAM
- **구현 범위:** RV32I 명령어 37종 및 NOP, 256-byte RAM, 정상 정렬된 Load / Store
- **개발·검증 환경:** SystemVerilog, C / UVM 1.2, Synopsys VCS / Verdi, Vivado 2020.2, Basys-3 (xc7a35tcpg236-1)
- **기준일:** 2026-12-27 — 메인 검증, Bubble Sort, UVM 타이밍, FPGA STA 및 발표용 대표 Waveform 정리 완료

> 아래 결과는 2026-12-26 최종 검증용 RTL과 해당 테스트 ROM에 대한 실측 결과입니다. 저장소 공용 [`rtl/`](../../rtl)의 2026-12-27 확인 버전은 검증용 RTL과 일부 파일이 다르므로, 공용 소스에 대한 검증 완료 주장으로 간주하지 않습니다.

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

| 명령어 유형 | 실행 흐름 | 확인 항목 |
|---|---|---|
| R / I-type ALU | FETCH → DECODE → EXECUTE | 연산 결과 및 목적 레지스터 갱신 |
| I-type Load | FETCH → DECODE → EXECUTE → MEM → WB | 주소 계산, APB 읽기, 데이터 확장, WB 시점 |
| S-type | FETCH → DECODE → EXECUTE → MEM | 주소 및 쓰기 데이터, APB 완료, 나머지 바이트 보존 |
| B-type | FETCH → DECODE → EXECUTE | 분기 조건, taken / not taken, PC 갱신 |
| U-type | FETCH → DECODE → EXECUTE | LUI 즉치값 및 AUIPC의 PC 상대 연산 |
| J-type | FETCH → DECODE → EXECUTE | JAL / JALR 목표 주소 및 link 주소 |

MEM 상태는 `READY=0` 동안 유지됩니다. Load는 APB 응답 완료 후 WB에서 레지스터에 기록합니다.

### APB Requester / RAM 동작

- **Requester FSM:** IDLE → SETUP → ACCESS. ACCESS에서 READY가 0이면 대기하며, 완료 후 CPU 요청 상태에 따라 IDLE 또는 SETUP으로 이동합니다.
- **RAM 선택:** 주소의 상위 영역을 해석하여 `PSELx[0]`을 활성화합니다. 실제 RAM은 `PADDR[7:0]`을 사용하는 256-byte 바이트 주소형 메모리입니다.
- **응답:** 기본 RAM의 `PREADY = PSEL & PENABLE`, Store는 `PREADY & PWRITE`일 때 상승 에지에서 수행합니다.
- **Load / Store:** LB / LH는 sign extension, LBU / LHU는 zero extension, LW는 32-bit word를 반환합니다. SB / SH / SW는 little-endian 방식으로 저장합니다.

| CPU ↔ Requester | Requester ↔ RAM |
|---|---|
| `addr[31:0]`, `wdata[31:0]` | `PADDR[7:0]`, `PWDATA[31:0]` |
| `wreq`, `rreq` | `PSELx[0]`, `PENABLE`, `PWRITE` |
| `rdata[31:0]`, `READY` | `PRDATA0[31:0]`, `PREADY[0]` |

`itype[2:0]`은 CPU에서 RAM으로 직접 전달됩니다. GPO / GPI 등 주변장치의 개별 검증은 본 담당 범위에서 제외합니다.

## RTL 보완 및 회귀검증

교수님 기준 RTL의 구조를 유지하면서 검증 범위에 필요한 기능과 제어 타이밍을 보완했습니다.

| 항목 | 보완 내용 | 결과 |
|---|---|---|
| LBU / LHU 구현 범위 확장 | unsigned Load의 zero extension 추가 (기존 의도적 미구현 항목) | 집중 테스트 4/4 PASS |
| JALR 목표 주소 | `(rs1 + imm) & ~1`로 bit 0을 제거 | 기능 테스트 PASS |
| Load Write-back 타이밍 | EXECUTE / MEM에서 `rf_we=0`, WB에서만 활성화 | 10/10 PASS, 조기 write 0건 |

집중 기능 회귀검증 11/11 PASS 후 전체 검증을 수행했습니다. LBU / LHU는 기존 미구현 기능 보완으로 구분하며 트러블슈팅 사례로 집계하지 않습니다.

## 검증 방법

```mermaid
flowchart LR
    C["C Test Generator<br/>입력 / 기대값 / ROM 생성"] --> DUT["DUT<br/>CPU + APB + RAM"]
    C -->|"독립 기대값"| SCB["UVM Scoreboard"]
    DUT --> MON["UVM Monitor"]
    MON -->|"Analysis Port<br/>입력 / 결과 관측"| SCB
    MON -->|"Analysis Port"| COV["Coverage"]
    SCB --> RESULT["PASS / FAIL"]
    COV --> RESULT
```

- C 기반 테스트 생성기가 명령어 및 테스트 ROM, 기대값을 생성하며 Sequence / Driver 역할을 대체합니다.
- 실제 UVM 라이브러리의 Monitor, Scoreboard 및 Coverage를 사용합니다.
- RISC-V RV32I ISA 명세와 ACT4 CTP / coverpoint를 참고하여 경계값, 연산 조합, 분기 및 메모리 접근 조건을 구성했습니다.
- DUT의 레지스터, PC, APB 신호, RAM 상태를 비교하고 실제 PASS 사례와 참조 coverage bin을 연결했습니다.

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

C Application과 RAM HAL 구조를 분리하고 대응 RV32I assembly를 작성하여 직접 ROM에 인코딩했습니다. RISC-V GCC 미설치 환경이므로 실제 C 컴파일러 출력으로 실행한 결과는 아닙니다.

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

Analysis Port callback 순서는 같은 시뮬레이션 시각 내의 호출 순서이며, 별도의 하드웨어 클럭 단계가 아닙니다.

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

## 자료 및 진행 상태

| 자료 | 상태 |
|---|---|
| [`01_RTL_Final_2026-12-26.zip`](01_RTL_Final_2026-12-26.zip) | 최종 검증용 RTL 및 ROM 확보 |
| [`02_Verification_C_UVM_Final_2026-12-26.zip`](02_Verification_C_UVM_Final_2026-12-26.zip) | C / SV 검증 소스 및 Bubble Sort 자료 확보 |
| [`03_Final_Verification_Report_2026-12-26.pdf`](03_Final_Verification_Report_2026-12-26.pdf) | 최종 검증 결과 보고서 작성 완료 |
| [`RV32I_MultiCycle_APB_Block_Diagram_Rev2.drawio`](RV32I_MultiCycle_APB_Block_Diagram_Rev2.drawio) | 전체 / CPU / Requester / RAM 및 상세 도면 7개 작성, 배선 수정 |
| Verdi 대표 Waveform | 15종 캡처 완료 (Reset 확대 포함 16장) |
| 팀 최종 ROM 및 Peripheral 통합, FPGA 보드 동작 | 별도 검증 필요 |

RTL 및 검증 소스는 각각 ZIP 파일로 보관하며, 압축 해제 후 확인할 수 있습니다. 전체 실행 로그 및 FSDB 원본, Waveform 이미지 원본은 별도 보관합니다. Draw.io 파일은 diagrams.net에서 열어 편집할 수 있습니다.

### 공용 RTL과 최종 검증 RTL

공용 [`rtl/`](../../rtl)의 확인 버전(커밋 `930212d`, 2026-12-27)과 최종 검증용 패키지를 비교한 결과, SV 소스 10개 중 6개는 동일하고 아래 4개 파일 및 ROM은 내용이 다릅니다.

| 파일 | 검증본의 내용 |
|---|---|
| [`apb_data_mem.sv`](../../rtl/apb_data_mem.sv) | LBU / LHU 포함 |
| [`rv32i_datapath.sv`](../../rtl/rv32i_datapath.sv) | JALR 목표 주소 bit 0 처리 |
| [`rv32i_control_unit.sv`](../../rtl/rv32i_control_unit.sv) | Load 조기 RF write 제거 |
| [`instruction_mem.sv`](../../rtl/instruction_mem.sv) | 검증용 ROM 로딩 구성 |
| [`rv32i_instr.rom`](../../rtl/rv32i_instr.rom) | 검증용 ROM과 공용 ROM 구분 |

검증 결과는 최종 검증용 소스에 한정합니다. 새 ROM 및 팀원 Peripheral을 통합한 이후에는 기능 검증과 STA를 다시 수행해야 합니다. 미정렬 / 범위 밖 접근, 예외, 특권 명령어, CSR 및 확장 ISA, 독립 Requester의 연속 payload 변경, 외부 I/O 타이밍은 본 검증 범위에 포함하지 않습니다.

## 폴더 구조

```text
MEMBER/
└── jigyun/
    ├── .gitkeep
    ├── README.md    # CPU / APB / RAM 담당 작업 및 검증 결과
    ├── 01_RTL_Final_2026-12-26.zip
    ├── 02_Verification_C_UVM_Final_2026-12-26.zip
    ├── 03_Final_Verification_Report_2026-12-26.pdf
    └── RV32I_MultiCycle_APB_Block_Diagram_Rev2.drawio
```

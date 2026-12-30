# RV32I Multi-Cycle CPU 기반 APB SoC

RV32I CPU에 RAM, GPO, GPI, GPIO, FND, UART를 APB 버스로 연결하고 C 코드로 구동하는 SoC 설계 및 검증 프로젝트

| ISA 검증 (검증용 RTL) | WNS (v1 → v3) | 최대 주파수 (v1 → v3) | LUT (v1 → v3) |
|:---:|:---:|:---:|:---:|
| 8,840 / 8,840 PASS | −1.171 → **+1.023 ns** | 89.5 → **111.4 MHz** | 12,128 → **1,976** |

최종 RTL: [`cpu_version/v3/rtl`](cpu_version/v3/rtl) · 발표 자료: [`5조_RV32I_APB_1229.pptx`](최종발표/5조_RV32I_APB_1229.pptx)

## 목차

[시연 영상](#시연-영상)

1. [프로젝트 목표](#1-프로젝트-목표)
2. [RV32I_TOP 구성](#2-rv32i_top-구성)
   - [CPU](#2-2-cpu) · [APB Requester](#2-3-apb-requester) · [Peripheral](#2-4-peripheral)
3. [검증 기준과 결과](#3-검증-기준과-결과)
4. [트러블 슈팅](#4-트러블-슈팅)
5. [결론 및 고찰](#5-결론-및-고찰)
6. [폴더 구조와 상세 문서](#6-폴더-구조와-상세-문서)

---

## 시연 영상

### 1. GPIO

| LED 순차 점등 (SW11 ON) | LED 토글 (SW10 ON) |
|:---:|:---:|
| [![SW11을 켜면 LED11부터 LED0까지 차례로 켜지는 영상](docs/demo/gpio_led_shift.gif)](MEMBER/dongho/시연영상/GPIO_LED순차점등.mp4) | [![SW10을 켜면 LED11~6과 LED5~0이 번갈아 켜지는 영상](docs/demo/gpio_led_toggle.gif)](MEMBER/dongho/시연영상/GPIO_LED토글점등.mp4) |
| LED11 → LED0 방향으로 한 칸씩 이동 | LED11~6과 LED5~0 교대 점등 |



### 2. UART

| PC 터미널 화면 | 보드 + PC 터미널 |
|:---:|:---:|
| [![PC 터미널에서 보낸 문자가 수신 창에 그대로 돌아오는 영상](docs/demo/uart_terminal.gif)](MEMBER/eunrang/시연영상/comportmaster만.mp4) | [![Basys-3 보드와 PC 터미널을 함께 촬영한 UART 송수신 영상](docs/demo/uart_board.gif)](MEMBER/eunrang/시연영상/보드%2Bcomportmaster.mp4) |
| `a` `A` `z` `Z` `123456789` `!` `@` 전송, 같은 문자 수신 | Basys-3 보드에서 같은 시험 수행 (9600 baud) |




### 3. FND

https://github.com/user-attachments/assets/a99f9ee9-5c55-4a30-ad1e-d42caee5c17b

| 시간 | 내용 |
|:---:|---|
| 0:00 | 스위치로 자리별 · 전체 화면 ON / OFF, 표시 화면 전환 |
| 0:17 | PC에서 보낸 문자를 UART로 받아 FND에 표시 |
| 0:33 | 시계를 표시하면서 1초마다 PC로 시각 전송 |
| 0:44 | 시계 화면에서 받은 문자를 RX FIFO에 보관했다가 표시 |




---

## 1. 프로젝트 목표

RV32I 기반 SoC 하드웨어 설계 및 임베디드 펌웨어 구현

| 목표 | 달성 기준 | 결과 |
|---|---|---|
| CPU 명령어 검증 | RV32I 37종 + NOP 전체 PASS | 달성 (검증용 RTL 기준) |
| APB 통합 | RAM과 Peripheral 5종 연결, C 코드로 제어 | 달성 |
| 100 MHz 동작 | Setup WNS 0 ns 이상 | 달성 (v3, +1.023 ns) |

### 개발 환경

| 구분 | 내용 |
|---|---|
| RTL 설계 | SystemVerilog |
| 기능 검증 | VCS / Verdi (UVM 1.2), Vivado 2020.2 |
| 합성 · STA | Vivado 2020.2 |
| 검증 코드 · 펌웨어 | C, Python |
| FPGA 보드 | Basys-3 (Artix-7), 100 MHz |

### 팀 구성

| 이름 | 담당 |
|---|---|
| 곽지균 | CPU · APB Requester · RAM 통합 및 검증 |
| 신동호 | GPO · GPI · GPIO |
| 서은랑 | UART TX / RX · FIFO |
| 정안성 | FND, 타이밍 · 면적 개선 |

---

## 2. RV32I_TOP 구성

최종 버전 v3 기준. 이미지를 누르면 원본 크기로 확인 가능

### 2-1. TOP 전체

[![RV32I_TOP 전체 블록도](block_diagram_img/RV32I_SOC_Block_Diagram.png)](block_diagram_img/RV32I_SOC_Block_Diagram.png)

- CPU의 load / store 요청을 APB Requester가 APB 전송으로 변환
- 주소에 따라 `PSELx[5:0]` 중 하나를 선택하고, 해당 장치의 `PRDATA`와 `PREADY`를 CPU로 전달
- 명령어는 APB를 거치지 않고 전용 ROM(1024 × 32 bit)에서 직접 읽기

| Slave | 장치 | 주소 범위 | 기능 |
|:---:|---|---|---|
| 0 | RAM | `0x1000_0xxx` | 256 byte, byte / halfword / word 접근 |
| 1 | GPO | `0x2000_0xxx` | 8 bit 출력 (LED) |
| 2 | GPI | `0x2000_1xxx` | 8 bit 입력 (스위치) |
| 3 | GPIO | `0x2000_2xxx` | 입력 4 bit + 출력 4 bit |
| 4 | FND | `0x2000_3xxx` | 시계, UART 문자, 소프트웨어 폰트 표시 |
| 5 | UART | `0x2000_4xxx` | 송수신, FIFO, baud rate 설정 |

### 2-2. CPU

[![RV32I_CPU 상세 블록도](block_diagram_img/RV32I_CPU_Block_Diagram_Detail.png)](block_diagram_img/RV32I_CPU_Block_Diagram_Detail.png)

- FETCH → DECODE → EXECUTE → MEM → WB의 5단계 FSM
- 명령어당 cycle: 연산 · 분기 · 점프 3, store 6, load 7 (추가 대기 0 기준)
- `PREADY`가 0이면 MEM 상태 유지

### 2-3. APB Requester

[![APB_REQUESTER 상세 블록도](block_diagram_img/APB_REQUESTER_Block_Diagram_Detail.png)](block_diagram_img/APB_REQUESTER_Block_Diagram_Detail.png)

- IDLE → SETUP → ACCESS FSM으로 전송 제어
- 요청 시점의 주소와 데이터를 FF에 저장해 전송이 끝날 때까지 유지

### 2-4. Peripheral

#### RAM (Slave 0, `0x1000_0000`)

[![APB_RAM 상세 블록도](block_diagram_img/APB_RAM_Block_Diagram_Detail.png)](block_diagram_img/APB_RAM_Block_Diagram_Detail.png)

- 64 × 8 bit bank 4개로 구성한 256 byte 메모리
- SB / SH / SW는 필요한 byte만 쓰기, LB / LH는 부호 확장, LBU / LHU는 0 확장

#### GPO (Slave 1, `0x2000_0000`)

[![GPO 상세 블록도](block_diagram_img/APB_GPO_Block_Diagram_Detail.png)](block_diagram_img/APB_GPO_Block_Diagram_Detail.png)

- LED 제어용 8 bit 출력 포트
- DDR로 비트마다 출력 또는 High-Z 선택

| Offset | 이름 | 접근 | 설명 |
|:---:|---|:---:|---|
| `0x00` | DDR | R/W | 1: 출력, 0: High-Z |
| `0x04` | ODR | R/W | 출력 데이터 |

#### GPI (Slave 2, `0x2000_1000`)

[![GPI 상세 블록도](block_diagram_img/APB_GPI_Block_Diagram_Detail.png)](block_diagram_img/APB_GPI_Block_Diagram_Detail.png)

- 스위치 입력용 8 bit 입력 포트
- 2-FF 동기화를 거친 값을 IDR로 읽기

| Offset | 이름 | 접근 | 설명 |
|:---:|---|:---:|---|
| `0x00` | DDR | R/W | 1: 입력 사용, 0: 0으로 읽힘 |
| `0x04` | IDR | R | 동기화된 입력 데이터 |

#### GPIO (Slave 3, `0x2000_2000`)

[![GPIO 상세 블록도](block_diagram_img/APB_GPIO_Block_Diagram_Detail.png)](block_diagram_img/APB_GPIO_Block_Diagram_Detail.png)

- 8 bit 포트 하나를 입력 `[7:4]`(스위치)과 출력 `[3:0]`(LED)으로 나눠 사용

| Offset | 이름 | 접근 | 설명 |
|:---:|---|:---:|---|
| `0x00` | DDR | R/W | 1: 출력, 0: 입력 |
| `0x04` | ODR | R/W | 출력 데이터 |
| `0x08` | IDR | R | 동기화된 입력 데이터 |

#### FND (Slave 4, `0x2000_3000`)

[![APB_FND 상세 블록도](block_diagram_img/APB_FND_Block_Diagram_Detail_v2.png)](block_diagram_img/APB_FND_Block_Diagram_Detail_v2.png)

- 시계, UART 문자, 소프트웨어 폰트 중 하나를 4자리 7-segment에 표시
- 시계는 표시 화면과 관계없이 계속 동작
- APB 전송마다 wait state 1개 발생

| Offset | 이름 | 접근 | 설명 |
|:---:|---|:---:|---|
| `0x00` | DDR_UART | W | 표시할 문자, 쓸 때마다 1글자 추가 |
| `0x04` | DDR_UART_STATUS | W | UART FIFO 상태 (`[2]` EMPTY) |
| `0x08` | CTR | W | 화면 선택, 자리별 점등, 전체 ON / OFF |
| `0x0C` | IDR | R | 현재 시각 또는 최근 문자 4개 |
| `0x10` | DDR_SW | W | 소프트웨어 폰트 4자리 |

레지스터 상세: [`MEMBER/anseong/README.md`](MEMBER/anseong/README.md)

#### UART (Slave 5, `0x2000_4000`)

[![APB_UART 상세 블록도](block_diagram_img/APB_UART_Block_Diagram_Detail.png)](block_diagram_img/APB_UART_Block_Diagram_Detail.png)

- TX / RX FIFO 각 32 byte, 기본 9600 baud
- 수신 문자는 RX FIFO에 저장, CPU가 STS를 확인한 뒤 RXD로 읽기

| Offset | 이름 | 접근 | 설명 |
|:---:|---|:---:|---|
| `0x00` | STS | R | `{rx_full, rx_empty, tx_full, tx_empty}` |
| `0x04` | TXD | W | 송신 데이터, 쓰면 TX FIFO에 저장 |
| `0x08` | RXD | R | 수신 데이터, 읽으면 RX FIFO에서 꺼냄 |
| `0x0C` | BRD | R/W | 100 MHz ÷ (baud × 16), 9600 baud는 651 |

---

## 3. 검증 기준과 결과

| 구분 | 검증 대상 | 방법 |
|---|---|---|
| 3-2. CPU · APB · RAM | [`MEMBER/jigyun/rtl`](MEMBER/jigyun/rtl) (검증용 RTL) | C + UVM (VCS) |
| 3-3. Peripheral | 장치별 RTL, SoC 통합 RTL | 시뮬레이션, 보드 |

> 3-2는 검증용 RTL의 결과이며 최종본 v3의 결과가 아님. v3는 CPU와 RAM 구조가 달라 같은 항목의 재검증 필요

### 3-1. 기준과 근거

| 참조 자료 | 적용 내용 |
|---|---|
| RISC-V ISA Manual (RV32I v2.1) | 명령어 인코딩, 기대 동작 (Reference Model) |
| Certification Test Plan (CTP) | 경계값과 입력 조합 선정 |
| riscv-arch-test (ACT4) | 명령어별 coverage bin 매핑 |
| AMBA 3 APB 규격 | SETUP / ACCESS 절차, wait state 동작 |

**테스트 수 산출 예: ADD 304건**

- 피연산자 경계값 12종 × 12종 = 144건
- 레지스터 배치 5종 × 레지스터 32개 = 160건

**검증 흐름**

```mermaid
flowchart LR
    C["C Test Generator<br/>경계값 · 기계어 생성"] -->|ROM| DUT["DUT<br/>CPU + APB + RAM"]
    C -->|입력 조건| SCB["Scoreboard<br/>독립 기대값 계산 · 비교"]
    DUT --> MON["Monitor"]
    MON --> SCB
    MON --> COV["Coverage"]
```

### 3-2. CPU · APB · RAM 결과

| 유형 | 명령어 수 | 테스트 PASS | Coverage bin |
|---|---:|---:|---:|
| R-type | 10 | 3,040 / 3,040 | 3,922 / 3,922 |
| I-type 연산 | 9 | 2,292 / 2,292 | 2,822 / 2,822 |
| I-type Load | 5 | 555 / 555 | 626 / 626 |
| S-type | 3 | 423 / 423 | 302 / 302 |
| B-type | 6 | 2,208 / 2,208 | 2,514 / 2,514 |
| U-type | 2 | 122 / 122 | 120 / 120 |
| J-type | 2 | 199 / 199 | 180 / 180 |
| NOP | - | 1 / 1 | 1 / 1 |
| **합계** | **37 + NOP** | **8,840 / 8,840** | **10,487 / 10,487** |

| 추가 검증 | 조건 | 결과 |
|---|---|---:|
| APB 프로토콜 | SETUP / ACCESS 각 1,956건 | 오류 0건 |
| 응답 지연 | load / store 8종 × 대기 0 · 1 · 3 · 8 cycle | 32 / 32 PASS |
| 전송 중 Reset | SW / LW × SETUP / ACCESS 대기 | 4 / 4 PASS |
| Bubble Sort | 비정렬, 역순, 중복, 부호 혼합 등 7종 | 7 / 7 PASS |

- Coverage: ACT4 조건을 참조한 자체 functional coverage. 공식 ACT4 인증이나 RTL code coverage와 다름
- Bubble Sort: C 코드를 바탕으로 직접 작성한 assembly로 실행. 컴파일러 출력이 아님
- 상세 결과: [`MEMBER/jigyun/README.md`](MEMBER/jigyun/README.md)

### 3-3. Peripheral 결과

| 장치 | 시뮬레이션 | 보드 |
|---|---|---|
| GPO · GPI · GPIO | GPO, GPI 각 256 / 256 PASS, GPIO 입출력 동시 동작 확인 | LED 순차 점등과 토글 |
| UART | `7`, `A`, `a`, `!` 송수신 값 일치 | PC 터미널 송수신 문자 일치 (9600 baud) |
| FND + SoC 통합 | 12 / 12 PASS (v2, v3), APB 규칙 위반 0건 | 화면 전환, 문자 표시, 시각 전송, FIFO 보관 |

- FND 통합 시험은 `RV32I_TOP` 전체를 실행해 GPI → UART → FND 전송 7회를 자동 판정. v3는 선언 type 1줄을 수정해 실행
- 의도적 오류 4종을 주입한 RTL은 모두 FAIL로 검출해 testbench의 판정 능력 확인
- UART 결과는 FND 통합 전 단독 시험 기준

### 3-4. 검증 범위 밖

- v3 기준 ISA 전체 회귀 검증
- 범위 밖 주소 접근, 미정렬 접근, 예외, CSR
- UART frame 오류, RX FIFO 32 byte 초과 수신
- 외부 I/O 타이밍

---

## 4. 트러블 슈팅

| # | 문제 | 원인 | 해결 | 결과 |
|:---:|---|---|---|---|
| 1 | 100 MHz 타이밍 위반 | ROM read부터 write-back까지 한 cycle에 연결 | IR 추가, ALU 제어 신호 FF 저장 | WNS −1.171 → +1.023 ns |
| 2 | LUT 58.3 % 사용 | 256 byte RAM이 FF 2,048개로 합성 | byte 단위 4 bank로 분할 | LUT 12,128 → 1,964 (v2) |
| 3 | FND 전체 소등, CPU 정지 | `-O1`이 만든 점프 표를 ROM에서 `lw`로 읽기 시도 | `-O0`으로 ROM 재생성 | 보드 정상 표시 |
| 4 | Load의 이른 레지스터 기록 | WB 이전 단계에서도 `rf_we = 1` | WB에서만 `rf_we` 활성화 | 10 / 10 PASS, 이른 기록 0건 |

### 4-1. 타이밍 · 면적 개선 (v1 → v3)

![v1, v2, v3 결과 비교](cpu_version/images/timing/result_chart.png)

| 항목 | v1 | v2 | v3 | v1 → v3 |
|---|---:|---:|---:|---:|
| WNS | −1.171 ns | +0.227 ns | **+1.023 ns** | +2.194 ns |
| Critical path | 10.697 ns | 9.736 ns | **8.752 ns** | −18.2 % |
| 최대 주파수 | 89.5 MHz | 102.3 MHz | **111.4 MHz** | +24.4 % |
| LUT | 12,128 | 1,964 | **1,976** | −83.7 % |
| FF | 2,867 | 646 | **651** | −77.3 % |

- **v2:** ROM 출력에 IR을 추가해 긴 조합 경로 분할, RAM을 4 bank LUTRAM으로 변경
- **v3:** `alu_src`, `alu_control`을 DECODE에서 미리 계산해 FF에 저장
- **원인 분리 실험:** v1에서 RAM만 교체하면 LUT는 1,993개로 감소하지만 WNS는 −1.287 ns로 여전히 위반. 타이밍과 면적의 원인이 서로 다름을 확인
- 명령어당 cycle 수는 세 버전 모두 동일
- 측정 조건: Vivado 2020.2, post-implementation, clock 주기 10 ns

### 4-2. FND 화면 미출력

![ROM 주소로 나간 lw에 응답할 slave가 없는 버스 구조](cpu_version/images/fnd/bus_structure.png)

- ROM은 명령어 전용이라 `lw`로 읽을 경로가 없음
- ROM 주소를 담당하는 slave가 없어 `PREADY`가 오지 않고 CPU가 무한 대기
- 재발 방지: 컴파일 후 `size -A`로 `.rodata` 유무 확인

구간별 지연, 회로도, 파형: [`cpu_version/README.md`](cpu_version/README.md)

---

## 5. 결론 및 고찰

### 5-1. 결론

| 항목 | 결과 |
|---|---|
| SoC 통합 | RV32I CPU에 GPIO · UART · FND를 APB로 연결, 스위치 화면 제어와 PC 통신 동작 확인 |
| 명령어 | RV32I 40종 중 37종 구현 (`FENCE` · `ECALL` · `EBREAK` 제외) |
| C 코드 | HAL과 Application 계층 분리, 레지스터 구조체화로 재사용성 확보 |
| 타이밍 | WNS −1.171 → +1.023 ns, 최대 주파수 24.4 % 향상 (v3 Vivado 분석 기준) |
| 면적 | LUT 83.7 %, FF 77.3 % 절감 |

**명령어 3종을 구현하지 않은 이유**

OS 없이 단일 core에서 펌웨어 하나를 실행하는 구조라 필요하지 않습니다. 실제로 보드에 올린 펌웨어 886개 명령어에도 세 명령어는 없습니다.

| 명령어 | 역할 | 제외 이유 |
|---|---|---|
| `FENCE` | 다른 core나 장치가 보는 메모리 접근 순서 보장 | 단일 core이고 cache가 없으며, 명령어를 하나씩 순서대로 끝내므로 접근 순서가 바뀌지 않음 |
| `ECALL` | OS 등 상위 실행 환경에 서비스 요청 | 호출할 OS가 없고, 처리에 필요한 trap · CSR 구조가 없음 |
| `EBREAK` | 실행을 멈추고 디버거로 전환 | 연결된 디버거가 없고, 처리에 필요한 trap · CSR 구조가 없음 |

### 5-2. 고찰 및 향후 개선 방향

| 항목 | 현재 한계 | 개선 방향 |
|---|---|---|
| Opcode 오류 | 정의되지 않은 opcode 미검출, 다음 명령어로 진행하거나 MEM에서 정지 | Control Unit에 illegal opcode 검출 추가, APB 요청 차단 |
| 미구현 명령어 | `FENCE` · `ECALL` · `EBREAK`도 정의되지 않은 opcode로 처리 | `FENCE`는 NOP으로 처리, `ECALL` · `EBREAK`는 trap · CSR 추가 후 구현 |
| 주소 오류 | 할당되지 않은 주소 접근 시 `PREADY` 무한 대기 | `PSLVERR` 응답 또는 timeout 추가 |
| RAM 접근 | RAM이 APB에 연결되어 load 7 cycle, store 6 cycle 소요 | RAM을 CPU에 직접 연결, APB는 Peripheral 전용으로 사용 |
| UART 수신 | 시계 화면에서 수신 문자를 읽지 않아 FIFO 32 byte 초과분 유실 | 수신 interrupt와 overrun flag 추가 |
| 검증 범위 | ISA 전체 검증이 검증용 RTL에 한정 | v3 대상 회귀 검증 수행 |

---

## 6. 폴더 구조와 상세 문서

```text
power_5_group/
├── cpu_version/          # 버전별 RTL과 개선 기록
│   ├── v1/ v2/           # 개선 전, 중간 버전
│   ├── v3/rtl/           # 최종 RTL
│   └── v_exp/            # 검증용 RTL 기반 실험 버전
├── MEMBER/               # 팀원별 작업 자료
├── block_diagram_img/    # v3 블록도
├── 최종발표/             # 발표 자료
├── docs/                 # 시연 GIF, 초기 버전 블록도
└── rtl/                  # 초기 공용 RTL (최종본 아님)
```

| 문서 | 내용 |
|---|---|
| [`cpu_version/README.md`](cpu_version/README.md) | 타이밍 · 면적 개선, FND 미출력 원인 분석 |
| [`MEMBER/jigyun/README.md`](MEMBER/jigyun/README.md) | CPU · APB · RAM 검증 방법과 전체 결과 |
| [`MEMBER/anseong/README.md`](MEMBER/anseong/README.md) | FND 레지스터, C 코드, 시연 |
| [`MEMBER/dongho`](MEMBER/dongho) | GPO · GPI · GPIO RTL, testbench, C 코드 |
| [`MEMBER/eunrang`](MEMBER/eunrang) | UART RTL, testbench, C 코드 |

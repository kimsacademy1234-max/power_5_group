# RV32I + APB 프로젝트

RV32I CPU에 RAM, GPIO, UART, FND를 APB 버스로 연결한 시스템을 설계하고, C Code를 실행해 시뮬레이션과 FPGA 보드에서 검증하는 팀 프로젝트입니다. CPU는 교수님이 제공한 RTL을 기준으로 통합합니다.

## 시스템 구조

```mermaid
flowchart LR
    subgraph TOP["RV32I_TOP"]
        direction LR
        IMEM["Instruction Memory"] --> CPU["RV32I_CPU"]
        CPU <-->|"요청 / 응답"| REQ["APB_REQUESTER"]
        REQ <-->|APB| RAM["Slave 0: RAM"]
        REQ <-->|APB| GPO["Slave 1: GPO"]
        REQ <-->|APB| GPI["Slave 2: GPI"]
        REQ <-->|APB| GPIO["Slave 3: GPIO"]
        REQ <-->|APB| FND["Slave 4: FND"]
        REQ <-->|APB| UART["Slave 5: UART"]
    end
    GPO --> LED["LED"]
    SW["Switch"] --> GPI
    FND --> SEG["FND 표시"]
    UART <--> PC["PC 터미널"]
```

CPU가 메모리 접근을 요청하면 APB Requester가 주소를 해석해 Slave 하나를 선택하고, 읽은 데이터와 완료 신호를 CPU에 돌려줍니다.

- **요청 신호:** `addr`, `wdata`, `wreq`, `rreq` (`itype`은 RAM에 직접 연결)
- **응답 신호:** `rdata`, `READY`

### 전체 블록 다이어그램

현재 `rtl/` 코드를 기준으로 그린 구조입니다. 이미지를 누르면 크게 볼 수 있습니다. 회색 점선으로 표시한 Slave 3~5는 주소만 배정되어 있고 아직 연결되지 않았습니다.

[![전체 블록 다이어그램](docs/block_diagram.svg)](docs/block_diagram.svg)

### 상세 블록 다이어그램

#### CPU

Control Unit의 FSM이 실행 단계를 진행하고, Datapath가 레지스터 읽기, 연산, PC 갱신, Write-back을 처리합니다.

[![CPU 내부 구조](docs/block/cpu.svg)](docs/block/cpu.svg)

#### APB Requester

CPU 요청을 저장해 `IDLE → SETUP → ACCESS` 순서로 전송하고, 선택된 Slave의 `PRDATA`와 `PREADY`를 CPU로 돌려줍니다.

[![APB Requester 내부 구조](docs/block/apb_requester.svg)](docs/block/apb_requester.svg)

#### APB Completer

세 장치 모두 `PSEL & PENABLE`이면 바로 `PREADY`로 응답하고, 여기에 `PWRITE`까지 1이면 값을 씁니다.

[![APB Completer 내부 구조](docs/block/apb_completer.svg)](docs/block/apb_completer.svg)

### APB Requester 구성

| 블록 | 역할 |
|---|---|
| APB Controller | `IDLE → SETUP → ACCESS` FSM, 요청 신호 래치 |
| Address Decoder | 주소로 `PSELx`와 `mux_sel` 생성 |
| Read Data MUX | 선택된 Slave의 `PRDATA` 전달 |
| PREADY 조합 로직 | 각 Slave의 `PREADY`를 하나로 합침 |

## RTL 폴더 구조

```text
rtl/
├── rv32i.sv                 # 최상위(rv32i_top): CPU, ROM, APB 장치 연결
├── rv32i_cpu.sv             # CPU: Control Unit과 Datapath 연결
├── rv32i_control_unit.sv    # 멀티사이클 FSM, 명령어별 제어 신호와 APB 요청 생성
├── rv32i_datapath.sv        # Register File, ALU, 즉치 확장, PC, Write-back MUX
├── instruction_mem.sv       # 명령어 ROM (32bit × 128)
├── rv32i_instr.rom          # ROM에 올릴 기계어 (GPO 출력 테스트)
├── apb_requester_prof.sv    # APB FSM, 주소 디코더, 읽기 데이터·READY MUX
├── apb_data_mem.sv          # Slave 0: 데이터 RAM (256 byte)
├── apb_gpo.sv               # Slave 1: 8bit 출력 포트 (DDR, ODR)
├── apb_gpi.sv               # Slave 2: 8bit 입력 포트, 2단 동기화 (DDR, IDR)
└── pkg/
    └── rv32i_pkg.sv         # opcode, funct, FSM 상태 등 공통 정의
```

## 주소 맵

| Slave | 장치 | 주소 범위 |
|:---:|---|---|
| 0 | RAM | `0x1000_0xxx` |
| 1 | GPO | `0x2000_0xxx` |
| 2 | GPI | `0x2000_1xxx` |
| 3 | GPIO | `0x2000_2xxx` |
| 4 | FND | `0x2000_3xxx` |
| 5 | UART | `0x2000_4xxx` |

## 주변장치

모든 주변장치는 APB Completer가 버스 신호를 받아 내부 레지스터나 메모리에 접근하는 구조입니다.

| 장치 | 내부 구성 | 레지스터 | C 드라이버 |
|---|---|---|---|
| RAM | Data RAM (byte / halfword / word 접근) | 없음 | 없음 |
| GPO | Tri-State 출력 버퍼 | DDR, ODR | `gpo_init`, `gpo_write`, `gpo_read` |
| GPI | 2-FF Synchronizer, DDR 마스킹 | DDR, IDR | `gpi_init`, `gpi_read` |
| UART | Baudrate Generator, TX / RX, FIFO | TX Data, RX Data, Status, Control·Baudrate | 초기화, 송신, 수신, 상태 폴링 |
| FND | Counter / Timer, FND 디코더, 자리수 스캔 | 출력 데이터, Counter / Timer 제어·분주·카운트 | 설정, 시작, 정지, 숫자 출력 |

<details>
<summary>GPO / GPI 레지스터 상세</summary>

| 장치 | Offset | 이름 | 접근 | 설명 |
|---|:---:|---|:---:|---|
| GPO | `0x0` | DDR | R/W | 출력 방향 |
| GPO | `0x4` | ODR | R/W | 출력 데이터 |
| GPI | `0x0` | DDR | R/W | 입력 마스크 |
| GPI | `0x4` | IDR | RO | 동기화된 입력 데이터 |

</details>

## 검증

```mermaid
flowchart LR
    C["C 소스"] --> ELF["RISC-V 컴파일 (.elf)"] --> ROM["Instruction ROM 로딩"]
    ROM --> SIM["시뮬레이션"]
    ROM --> FPGA["FPGA 보드"]
```

| 파트 | 시뮬레이션 확인 항목 | 보드 확인 항목 |
|---|---|---|
| CPU · APB · RAM | 명령어 실행, APB Write / Read, RAM 저장·로드 | 추가 예정 |
| GPIO | ODR 쓰기와 출력, 입력 동기화와 IDR 읽기 | LED 패턴, Switch 입력 |
| UART | Baudrate 타이밍, TX / RX 프레임, FIFO 동작 | PC 터미널 송수신 |
| FND | Counter / Timer 카운트, 세그먼트·자리 선택 | FND 숫자 표시 |

## 팀 구성

| 이름 | 담당 |
|---|---|
| 곽지균 | CPU · APB · RAM · Requester 통합, C Code 검증 |
| 신동호 | GPIO (GPO / GPI) |
| 서은랑 | UART |
| 정안성 | FND (Counter / Timer) |

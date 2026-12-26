# APB_FND 모듈

APB 버스에 Slave 4로 연결되는 4자리 FND(7-segment) 컨트롤러입니다. 내부 시계의 시간 또는 UART로 받은 문자 4개를 Basys-3 FND에 표시합니다.

- **베이스 주소:** `0x2000_3000`
- **동작 클럭:** 100 MHz
- **소스:** [`rtl/APB_FND.sv`](rtl/APB_FND.sv), [`rtl/watch_datapath.v`](rtl/watch_datapath.v)

## 구조

```mermaid
flowchart LR
    APB["APB 버스"] <--> COMP["FND_COMPLETER<br/>레지스터"]
    subgraph CTRL["FND_CONTROLER"]
        direction LR
        WATCH["watch<br/>시계"] --> MUX["표시 선택 MUX"]
        UART["FND_UART<br/>문자 4개 저장"] --> MUX
        SCAN["counter_4 + decoder_2x4<br/>자리 스캔"]
    end
    COMP -->|"제어 / 문자"| CTRL
    CTRL -->|"RDATA / READY"| COMP
    T100["100 Hz tick"] --> WATCH
    T4K["4 kHz tick"] --> SCAN
    MUX --> FONT["fnd_font[7:0]"]
    SCAN --> COM["fnd_com[3:0]"]
```

| 모듈 | 역할 |
|---|---|
| `FND_COMPLETER` | APB 신호를 받아 레지스터를 쓰고 읽기 데이터를 돌려줌 |
| `FND_CONTROLER` | 시계와 UART 표시 중 하나를 선택하고 자리 스캔, `READY` 생성 |
| `watch` | 시 / 분 / 초 / 1/100초를 자리별로 나눠 세그먼트 값으로 변환 |
| `watch_datapath` | 100 Hz tick으로 시간을 세는 카운터 |
| `FND_UART` | 최근 문자 4개를 저장하고 `empt` 메시지를 2초간 표시 |
| `ASCII_TO_FND` | ASCII 문자를 세그먼트 값으로 변환 |
| `clock_tick_generator` | 100 MHz에서 4 kHz, 100 Hz tick 생성 |

## 포트

| 포트 | 방향 | 폭 | 설명 |
|---|:---:|:---:|---|
| `PCLK` | in | 1 | 클럭 |
| `PRESET_n` | in | 1 | 비동기 리셋 (active-low) |
| `PSEL4`, `PENABLE`, `PWRITE` | in | 1 | APB 제어 신호 |
| `PADDR`, `PWDATA` | in | 32 | APB 주소(하위 8bit만 사용), 쓰기 데이터 |
| `PREADY` | out | 1 | 전송 완료 |
| `PRDATA` | out | 32 | 읽기 데이터 |
| `fnd_font` | out | 8 | 세그먼트 `{dp,g,f,e,d,c,b,a}` (active-low) |
| `fnd_com` | out | 4 | 자리 선택 (active-low, `[0]`이 맨 오른쪽) |

## 레지스터

| Offset | 이름 | 접근 | 리셋 값 | 설명 |
|:---:|---|:---:|:---:|---|
| `0x00` | DATA | WO | `0x00` | `[7:0]` 표시할 ASCII 문자 |
| `0x04` | STATUS | WO | `0x00` | `[3]` EMPTY |
| `0x08` | CTR | WO | `0xF0` | 표시 제어 |
| `0x0C` | RDATA | RO | - | 현재 시간 또는 저장된 문자 4개 |

`0x0C` 이외의 주소를 읽으면 0이 나옵니다.

### CTR

| 비트 | 이름 | 0 | 1 |
|:---:|---|---|---|
| `[0]` | UART_SEL | 시계 표시 | UART 문자 표시 |
| `[1]` | WATCH_SEL | 초 . 1/100초 | 시 . 분 |
| `[2]` | DISPLAY_EN | 전체 꺼짐 | 켜짐 |
| `[3]` | - | 사용 안 함 | 사용 안 함 |
| `[7:4]` | ANODE_SEL | 해당 자리 꺼짐 | 해당 자리 켜짐 |

리셋 직후에는 `DISPLAY_EN`이 0이라 FND가 꺼져 있습니다.

| 설정값 | 화면 |
|:---:|---|
| `0xF4` | 시계: 초 . 1/100초 |
| `0xF6` | 시계: 시 . 분 |
| `0xF5` | UART 문자 4개 |

### RDATA

| `UART_SEL` | `[31:24]` | `[23:16]` | `[15:8]` | `[7:0]` |
|:---:|---|---|---|---|
| 0 | 시 | 분 | 초 | 1/100초 |
| 1 | 가장 오래된 문자 | | | 최근 문자 |

## 동작

- **시계:** 리셋하면 12:00:00.00에서 시작하고 항상 동작합니다. 시간을 설정하는 레지스터는 없습니다.
- **문자 표시:** DATA에 쓸 때마다 기존 문자가 왼쪽으로 한 칸 밀리고 새 문자가 맨 오른쪽에 들어옵니다. 초기 화면은 `----`입니다.
- **EMPTY 표시:** `STATUS[3]`이 1일 때 DATA에 쓰면 문자는 저장되지 않고 `empt`가 2초간 표시된 뒤 이전 문자로 돌아옵니다.
- **자리 스캔:** 4 kHz로 자리를 바꾸므로 4자리 전체는 1 kHz로 갱신됩니다.
- **APB 응답:** 읽기와 쓰기 모두 ACCESS에서 2클럭이 걸립니다 (wait state 1개).

`K`, `M`, `V`, `W`, `X`처럼 변환표에 없는 문자는 `-`로 표시됩니다. 그래서 `empt`도 실제로는 `E-Pt`로 보입니다.

## C 사용 예시

```c
#include <stdint.h>

#define FND_DATA   (*(volatile uint32_t *)0x20003000)
#define FND_STATUS (*(volatile uint32_t *)0x20003004)
#define FND_CTR    (*(volatile uint32_t *)0x20003008)
#define FND_RDATA  (*(volatile uint32_t *)0x2000300C)

// 시계를 시 . 분으로 표시
void fnd_show_clock(void) {
    FND_CTR = 0xF6;
}

// 문자 하나를 맨 오른쪽에 추가
void fnd_put_char(char c) {
    FND_CTR    = 0xF5;
    FND_STATUS = 0x00;
    FND_DATA   = (uint8_t)c;
}

// 현재 시(hour) 읽기: 시계 모드(UART_SEL = 0)에서만 유효
uint32_t fnd_get_hour(void) {
    return FND_RDATA >> 24;
}
```

현재 `rtl/rv32i_inst.rom`은 GPIO 테스트 프로그램이라 FND 레지스터에 접근하지 않습니다. FND를 켜려면 위와 같은 코드로 ROM을 다시 만들어야 합니다.

## 검증

Verilator로 `APB_FND`만 따로 시뮬레이션해 확인한 항목입니다. 보드 동작 결과는 포함하지 않습니다.

| 항목 | 결과 |
|---|---|
| 리셋 직후 | FND 꺼짐, RDATA `0x0C000000` (12시) |
| `CTR = 0xF6` | `1200` 표시 |
| `A`, `B`, `1`, `2` 쓰기 | `Ab12` 표시, RDATA `0x41423132` |
| `CTR = 0x35` | 오른쪽 두 자리만 표시 |
| EMPTY 상태에서 DATA 쓰기 | `E-Pt` 2.000초 표시 후 `Ab12` 복귀 |
| APB 전송 | 읽기 / 쓰기 모두 ACCESS 2클럭 |

## 폴더 구조

```text
anseong/
├── APB_FND/
│   └── APB_FND.sv           # FND 모듈 단독 보관용 (rtl/APB_FND.sv와 동일)
├── rtl/
│   ├── RV32I_TOP.sv         # 최상위: CPU, ROM, APB 장치 연결
│   ├── RV32I_CPU.sv         # RV32I CPU
│   ├── INSTRUCTION_MEM.sv   # 명령어 ROM
│   ├── rv32i_inst.rom       # ROM에 올릴 기계어 (GPIO 테스트)
│   ├── rv32i_pkg.sv         # 공통 타입, 주소 디코딩 값
│   ├── APB_REQUESTER.sv     # APB FSM, 주소 디코더, 읽기 MUX
│   ├── APB_RAM.sv           # Slave 0: 데이터 RAM (256 byte)
│   ├── GPO.sv               # Slave 1: 8bit 출력 (LED)
│   ├── GPI.sv               # Slave 2: 8bit 입력 (Switch)
│   ├── APB_FND.sv           # Slave 4: FND
│   └── watch_datapath.v     # FND 시계 카운터
└── xdc/
    └── Basys-3-Master.xdc   # Basys-3 핀 배치
```

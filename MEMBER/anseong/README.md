
https://github.com/user-attachments/assets/71c8d113-4d47-46cf-92f2-9c549f068ef4


https://github.com/user-attachments/assets/b312c1d2-d77c-4311-9d76-251c2f836ce6

# APB_FND 모듈

APB 버스에 Slave 4로 연결되는 4자리 FND(7-segment) 컨트롤러입니다. 내부 시계, UART로 받은 문자, 소프트웨어가 직접 만든 폰트 중 하나를 Basys-3 FND에 표시합니다.

- **베이스 주소:** `0x2000_3000`
- **동작 클럭:** 100 MHz
- **RTL:** [`rtl/APB_FND.sv`](rtl/APB_FND.sv), [`rtl/watch_datapath.v`](rtl/watch_datapath.v)
- **C 코드:** [`sw/rv32i_soc.c`](sw/rv32i_soc.c)

## 시연 영상

Basys-3 보드에서 실제로 동작하는 모습입니다 (1분). 이미지를 누르면 영상으로 이동합니다.



https://github.com/user-attachments/assets/a69733d4-206a-4afa-a1cd-47ec447379f8




| 시간 | 시연 | 내용 |
|:---:|---|---|
| 0:00 | GPI-Controlled FND Display | 스위치로 자리별 / 전체 화면을 끄고 켜기, UART 문자 ↔ 시계, 초 . 1/100초 ↔ 시 . 분 전환 |
| 0:17 | UART-to-FND Character Display | UART 모드 진입 시 `PUSH` → `empt` 표시, PC에서 보낸 문자를 FND에 표시 |
| 0:33 | Real-Time Clock with UART Output | FND에 시계를 표시하면서 1초마다 PC 터미널로 시간 전송 |
| 0:44 | RX FIFO Buffering | 시계 모드에서 받은 문자를 RX FIFO에 보관했다가 SW0을 켜면 FND에 표시 |

## 블록도

### 전체 구조

CPU가 APB로 레지스터에 값을 쓰면 FND Controller가 그 값에 따라 표시할 데이터를 고릅니다. 이미지를 누르면 크게 볼 수 있습니다.

[![APB_FND 블록도](img/APB_FND_Block_Diagram.png)](img/APB_FND_Block_Diagram.png)

### 상세 구조

[![APB_FND 상세 블록도](img/APB_FND_Block_Diagram_Detail.png)](img/APB_FND_Block_Diagram_Detail.png)

| 모듈 | 역할 |
|---|---|
| `FND_COMPLETER` | APB 주소를 해석해 레지스터를 쓰고, 읽기 데이터를 돌려줌 |
| `FND_CONTROLER` | 표시할 폰트 선택, 자리 스캔, `FND_READY` 생성 |
| `watch` | 시 / 분 / 초 / 1/100초를 자리별로 나눠 폰트로 변환, 1초마다 점(dot) 토글 |
| `watch_datapath` | 100 Hz tick으로 시간을 세는 카운터 |
| `FND_UART` | 최근 문자 4개 저장, `empt` 메시지를 2초간 표시 |
| `ASCII_TO_FND` | ASCII 문자를 폰트로 변환 |
| `counter_4`, `decoder_2x4` | 켤 자리를 순서대로 선택 |
| `counter_8` | 시계용 8단계 스캔 (숫자 4단계 + 점 1단계 + 빈 단계 3개) |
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

| Offset | RTL 이름 | C 구조체 멤버 | 접근 | 리셋 값 | 설명 |
|:---:|---|---|:---:|:---:|---|
| `0x00` | `DDR_UART` | `DDR_UART` | WO | `0x00` | 표시할 ASCII 문자 1개 |
| `0x04` | `DDR_UART_STATUS` | `DDR_UART_STATUS` | WO | `0x00` | UART 상태 (EMPTY만 사용) |
| `0x08` | `CTR` | `CTR` | WO | `0x00` | 표시 제어 |
| `0x0C` | `RDATA` | `IDR` | RO | - | 현재 시간 또는 저장된 문자 4개 |
| `0x10` | `DDR_SW` | `DDR_SW` | WO | `0xFFFF_FFFF` | 소프트웨어가 만든 4자리 폰트 |

읽기는 `0x0C`만 됩니다. 나머지 주소는 값을 써 둔 뒤에 읽어도 0이 나옵니다. 이름의 DDR은 GPIO의 방향 레지스터가 아니라 **데이터 레지스터**입니다.

### `0x08` CTR: 표시 제어

무엇을 어느 자리에 표시할지 정하는 핵심 레지스터입니다.

| 비트 | 이름 | 0 | 1 | 연결된 회로 |
|:---:|---|---|---|---|
| `[0]` | `UART_SEL` | 시계 | UART 문자 | Font MUX, **RDATA MUX** |
| `[1]` | `WATCH_SEL` | 초 . 1/100초 | 시 . 분 | `watch` 출력 MUX |
| `[2]` | `DISPLAY_EN` | 전체 꺼짐 | 켜짐 | COM MUX (0이면 `fnd_com = 4'hF`) |
| `[3]` | `SW_SEL` | `[0]`에 따라 선택 | `DDR_SW` 폰트 | Font MUX |
| `[7:4]` | `ANODE_SEL` | 해당 자리 꺼짐 | 해당 자리 켜짐 | Anode Mask (`DEC_FND_COM \| ~ANODE_SEL`) |

`ANODE_SEL`은 `[4]`가 맨 오른쪽, `[7]`이 맨 왼쪽 자리입니다.

Font MUX는 `{SW_SEL, UART_SEL}`로 선택하므로 `SW_SEL`이 1이면 `UART_SEL`과 관계없이 `DDR_SW`가 표시됩니다. 단, `RDATA`에는 `SW_SEL`이 영향을 주지 않습니다.

| `SW_SEL` | `UART_SEL` | FND 표시 | `RDATA` 내용 |
|:---:|:---:|---|---|
| 0 | 0 | 시계 | 시간 |
| 0 | 1 | UART 문자 | 문자 4개 |
| 1 | 0 | `DDR_SW` 폰트 | 시간 |
| 1 | 1 | `DDR_SW` 폰트 | 문자 4개 |

| 설정 예 | 화면 |
|:---:|---|
| `0xF4` | 시계: 초 . 1/100초 |
| `0xF6` | 시계: 시 . 분 |
| `0xF5` | UART 문자 4개 |
| `0xFC` | `DDR_SW` 폰트 |
| `0x36` | 시계의 오른쪽 두 자리(분)만 표시 |

리셋 값이 `0x00`이라 전원을 켠 직후에는 FND가 꺼져 있습니다. 켜려면 `DISPLAY_EN`과 `ANODE_SEL`을 모두 설정해야 합니다.

### `0x00` DDR_UART: 문자 입력

| 비트 | 설명 |
|:---:|---|
| `[7:0]` | ASCII 문자 |
| `[31:8]` | 무시 |

단순한 저장 공간이 아니라 **쓰는 동작 자체가 문자를 추가하는 명령**입니다. 쓸 때마다 `UART_EN` 펄스가 한 번 나오고, `STATUS[2]` 값에 따라 동작이 달라집니다.

| `EMPTY` | 동작 |
|:---:|---|
| 0 | 기존 문자를 왼쪽으로 한 칸 밀고 새 문자를 맨 오른쪽에 넣음 |
| 1 | 문자는 저장하지 않고 `empt`를 2초간 표시 |

초기 문자는 `----`입니다. `K`, `M`, `V`, `W`, `X`처럼 변환표에 없는 문자는 `-`로 표시되므로 `empt`도 실제로는 `E-Pt`로 보입니다.

### `0x04` DDR_UART_STATUS: UART 상태

| 비트 | 이름 | 설명 |
|:---:|---|---|
| `[2]` | `EMPTY` | 1이면 UART RX FIFO가 비어 있음 |
| 그 외 | - | FND에서 사용하지 않음 |

FND와 UART는 하드웨어로 연결되어 있지 않아 **CPU가 UART의 STS 값을 여기에 복사**해야 합니다. 비트 위치가 UART STS의 `rx_empty`(`[2]`)와 같아 읽은 값을 그대로 쓰면 됩니다. 이 레지스터만 써서는 화면이 바뀌지 않고, 이후 `0x00`에 쓸 때 반영됩니다.

### `0x10` DDR_SW: 소프트웨어 폰트

| 비트 | 자리 |
|:---:|---|
| `[31:24]` | digit3 (맨 왼쪽) |
| `[23:16]` | digit2 |
| `[15:8]` | digit1 |
| `[7:0]` | digit0 (맨 오른쪽) |

각 바이트는 ASCII가 아닌 **세그먼트 값** `{dp,g,f,e,d,c,b,a}`이며 0인 세그먼트가 켜집니다. 하드웨어 디코더를 거치지 않으므로 원하는 모양을 직접 만들 수 있습니다. 예를 들어 `0x8CC19289`는 `PUSH`입니다.

### `0x0C` RDATA (C에서는 `IDR`): 읽기 데이터

| `UART_SEL` | `[31:24]` | `[23:16]` | `[15:8]` | `[7:0]` |
|:---:|---|---|---|---|
| 0 | 시 (0~23) | 분 (0~59) | 초 (0~59) | 1/100초 (0~99) |
| 1 | 가장 오래된 문자 | | | 최근 문자 |

시간은 BCD가 아닌 2진수입니다. `empt`가 표시되는 동안에도 저장된 문자가 그대로 읽힙니다.

## 하드웨어 동작

- **시계:** 리셋하면 12:00:00.00에서 시작하고, 표시 모드와 관계없이 계속 동작합니다. 시간을 설정하는 레지스터는 없습니다. 가운데 점은 1초 켜짐, 1초 꺼짐을 반복합니다.
- **자리 스캔:** 4 kHz로 자리를 바꿉니다. UART와 `DDR_SW` 화면은 1 kHz로 갱신됩니다. 시계는 8단계 스캔이라 숫자가 500 Hz로 갱신되고, 켜지는 시간도 절반(12.5 %)이라 상대적으로 어둡습니다.
- **APB 응답:** 읽기와 쓰기 모두 ACCESS에서 2클럭이 걸립니다 (wait state 1개). 첫 클럭에 `DDR_UART`가 저장되고 둘째 클럭에 `UART_EN`이 나오므로 새 문자가 정확히 한 번만 추가됩니다.

## C 코드 해석

### 전체 흐름

스위치 값을 FND의 `CTR`에 그대로 넘겨, **스위치로 표시 모드를 바꾸는 프로그램**입니다. SW0이 꺼져 있으면 시계, 켜져 있으면 UART 문자 화면입니다.

```mermaid
flowchart TD
    INIT["sys_init()<br/>GPO, GPI, FND 초기화"] --> WAIT["delay(1000)<br/>LED 끄기"]
    WAIT --> READ["gpi = 스위치 & 0xF7"]
    READ --> SW0{"SW0?"}
    SW0 -->|"0: 시계"| CLK["CTR = gpi<br/>IDR에서 시간 읽기"]
    CLK --> SEC{"초가 바뀜?"}
    SEC -->|예| TXT["UART로 HH:MM:SS 전송"] --> READ
    SEC -->|아니오| READ
    SW0 -->|"1: UART"| FIRST{"UART 모드<br/>첫 진입?"}
    FIRST -->|예| PUSH["PUSH 표시, delay(500)<br/>CTR = gpi, STATUS = STS<br/>RX가 비었으면 empt 표시"] --> RX
    FIRST -->|아니오| RX{"받은 문자 있음?"}
    RX -->|예| CHAR["DDR_UART에 문자 쓰기<br/>IDR의 문자 4개를 UART로 전송"] --> READ
    RX -->|아니오| READ
```

### 스위치와 CTR

| 스위치 | `CTR` 비트 | 기능 |
|:---:|:---:|---|
| SW0 | `[0]` `UART_SEL` | 꺼짐: 시계 / 켜짐: UART |
| SW1 | `[1]` `WATCH_SEL` | 꺼짐: 초 . 1/100초 / 켜짐: 시 . 분 |
| SW2 | `[2]` `DISPLAY_EN` | 표시 켜기 |
| SW3 | `[3]` `SW_SEL` | 무시 (`& 0xF7`로 제거) |
| SW4~SW7 | `[7:4]` `ANODE_SEL` | 자리별 켜기 (SW4가 맨 오른쪽) |

SW3을 막는 이유는 `DDR_SW` 화면을 `PUSH` 표시 전용으로 쓰기 때문입니다. FND를 보려면 최소한 SW2와 SW4~SW7을 켜야 합니다.

### 코드 구성

| 계층 | 함수 | 하는 일 |
|---|---|---|
| 시스템 | `sys_init` | GPO / GPI의 DDR을 `0xFF`로 설정하고 FND 레지스터 확인 |
| | `delay` | 빈 반복문으로 대기 |
| 응용 | `app_uart_fnd` | 메인 루프 (시계 / UART 모드 처리) |
| | `app_push_display` | `CTR = 0xFC`로 바꾸고 문자열을 `DDR_SW`와 UART로 출력 |
| | `app_ASCII_SENDER` | 문자 4개를 폰트 4개로 변환해 32bit로 묶음 |
| | `app_ASCII_Decoder` | 문자 1개를 폰트로 변환 (`ASCII_TO_FND`의 C 버전) |
| HAL | `FND_ctr_write`, `FND_ddr_write`, `FND_uart_status_write`, `FND_sw_write` | 각각 `0x08`, `0x00`, `0x04`, `0x10`에 쓰기 |
| | `FND_idr_read` | `0x0C` 읽기 |
| | `UART_putc`, `UART_getc` | FIFO가 가득 참 / 빔 상태가 풀릴 때까지 기다린 뒤 1byte 송신 / 수신 |
| | `UART_put2`, `UART_put4` | 상위 바이트부터 2개 / 4개 문자 전송 |
| | `UART_put_dec2` | 0~99를 두 자리 10진수로 전송 (나눗셈 대신 뺄셈 반복) |

`app_led_blink`와 `app_uart_loopback`은 정의만 있고 호출되지 않습니다.

### 주요 부분

**1. 구조체로 레지스터 접근**

```c
typedef struct {
    __IO unsigned int  DDR_UART;        // 0x00
    __IO unsigned int  DDR_UART_STATUS; // 0x04
    __IO unsigned int  CTR;             // 0x08
    __IO unsigned int  IDR;             // 0x0C
    __IO unsigned int  DDR_SW;          // 0x10
} FND_typedef;

#define FND (FND_typedef *) FND_BASE    // 0x20003000
```

멤버가 4byte씩 이어지므로 선언 순서가 곧 레지스터 주소입니다. `__IO`는 `volatile`로, 컴파일러가 레지스터 접근을 생략하지 못하게 합니다.

**2. PUSH 표시**

```c
app_push_display('push');               // 'push' = 0x70757368
```

작은따옴표에 문자 4개를 넣은 정수 상수로, GCC에서는 첫 문자가 최상위 바이트가 됩니다. 이 값을 폰트로 바꾼 `0x8CC19289`를 `DDR_SW`에 씁니다. `'\r\n'`도 같은 방식이며 값은 `0x0D0A`입니다.

**3. 문자 수신**

```c
FND_ctr_write(FND, gpi);                    // UART 화면 선택
FND_uart_status_write(FND, sts);            // EMPTY = 0
FND_ddr_write(FND, UART_getc(UART0));       // 문자 추가
UART_put4(UART0, FND_idr_read(FND));        // 화면의 문자 4개를 PC로 전송
```

STATUS를 먼저 써야 문자가 저장됩니다. PC에서 `A`, `B`를 차례로 보내면 터미널에 `---A`, `--AB`가 출력됩니다.

**4. 시계 읽기**

```c
FND_ctr_write(FND, gpi);                    // UART_SEL = 0
watch_idr = FND_idr_read(FND);              // {시, 분, 초, 1/100초}
sec       = (watch_idr >> 8) & 0xFF;
```

`UART_SEL`이 0이어야 `IDR`에서 시간이 나오므로 `CTR`을 먼저 씁니다. `prev_sec`과 비교해 초가 바뀔 때만 `12:00:04`처럼 전송합니다.

### 함께 쓰는 UART 레지스터

베이스 주소는 `0x2000_4000`이고 통신 속도는 기본값인 9600 baud입니다.

| Offset | 이름 | 설명 |
|:---:|---|---|
| `0x00` | STS | `[0]` tx_empty, `[1]` tx_full, `[2]` rx_empty, `[3]` rx_full |
| `0x04` | TXD | 쓰면 TX FIFO에 추가 |
| `0x08` | RXD | 읽으면 RX FIFO에서 1byte 꺼냄 |
| `0x0C` | BRR | 분주값, 리셋 값 651 (C 구조체에는 없음) |

### 알아둘 점

- **`delay` 시간이 실제와 다릅니다.** 현재 ROM(`-O0`)에서 `delay(1000)`은 약 3.8초, `delay(500)`은 약 1.9초입니다.
- **UART 모드에서는 스위치 변경이 바로 반영되지 않습니다.** 이 모드에서는 첫 진입 때와 문자를 받을 때만 `CTR`을 쓰므로, SW1~SW7을 바꿔도 다음 문자가 와야 화면이 바뀝니다. SW0을 끄는 것은 바로 반영됩니다.
- **초기화 오류를 제대로 검사하지 못합니다.** `SYS_ERROR`가 `-1`이라 `if(!ret)` 조건에 걸리지 않습니다. 또 `FND_init`이 읽는 `0x00`, `0x04`, `0x08`은 항상 0이라 언제나 성공합니다.
- **변환표에 없는 문자의 모양이 다릅니다.** 하드웨어(`ASCII_TO_FND`)는 `-`, C(`app_ASCII_Decoder`)는 `_`로 표시합니다.
- **`-O2`로 빌드하면 멈춥니다.** `app_ASCII_Decoder`가 점프 테이블로 바뀌는데, CPU가 데이터 버스로 ROM을 읽을 수 없어 첫 `PUSH` 표시에서 응답을 기다리며 멈춥니다. 최적화하려면 `-fno-jump-tables`를 추가해야 합니다.

## 검증

Verilator 시뮬레이션으로 확인한 결과입니다. 보드 동작은 [시연 영상](#시연-영상)에서 볼 수 있습니다.

**`APB_FND` 단독**

| 항목 | 결과 |
|---|---|
| 리셋 직후 | FND 꺼짐, RDATA `0x0C000000` (12시) |
| `CTR = 0xF6` | `12.00` 표시, 점은 1초 간격으로 토글 |
| `CTR = 0x36` | 오른쪽 두 자리만 표시 |
| `CTR = 0xF2` | `DISPLAY_EN = 0`이므로 꺼짐 |
| `CTR = 0xF5` 후 `A`, `B`, `1`, `2` 쓰기 | `Ab12` 표시, RDATA `0x41423132` |
| `DDR_SW = 0x8CC19289`, `CTR = 0xFC` | `PUSH` 표시 |
| `STATUS = 0x04`에서 DATA 쓰기 | `E-Pt` 2초 표시 후 이전 문자로 복귀 |
| APB 전송 | 읽기 / 쓰기 모두 ACCESS 2클럭 |

**`RV32I_TOP` 전체 (C 프로그램 실행)**

| 항목 | 결과 |
|---|---|
| SW = `0xF6` | FND `12.00`, UART로 `12:00:03`부터 1초마다 전송 |
| SW = `0xFF` | `PUSH` → `E-Pt` 2초 → `----` (SW3은 무시됨) |
| PC에서 `A`, `B` 전송 | FND `--Ab`, UART 응답 `---A`, `--AB` |
| `PUSH` 표시 중 `A` 전송 | `empt` 없이 바로 `---A` |
| UART 모드에서 SW = `0x35`로 변경 | 다음 문자를 받은 뒤에 오른쪽 두 자리만 표시 |

UART 모드 시나리오는 시간을 줄이려고 부팅 직후의 `delay(1000)`만 `delay(1)`로 바꾼 ROM으로 실행했습니다.

## 폴더 구조

```text
anseong/
├── APB_FND_Demo_1min.mp4    # 보드 시연 영상 (1분)
├── img/                     # 블록도, 영상 썸네일
├── rtl/
│   ├── RV32I_TOP.sv         # 최상위: CPU, ROM, APB 장치 연결
│   ├── RV32I_CPU.sv         # RV32I CPU
│   ├── INSTRUCTION_MEM.sv   # 명령어 ROM (32bit × 1024)
│   ├── rv32i_instr.rom      # ROM에 올릴 기계어 (sw/rv32i_soc.elf와 동일)
│   ├── rv32i_soc.elf        # 이전 빌드 (현재 ROM과 다름)
│   ├── rv32i_pkg.sv         # 공통 타입, 주소 디코딩 값
│   ├── APB_REQUESTER.sv     # APB FSM, 주소 디코더, 읽기 MUX
│   ├── APB_RAM.sv           # Slave 0: 데이터 RAM (256 byte)
│   ├── GPO.sv               # Slave 1: 8bit 출력 (LED)
│   ├── GPI.sv               # Slave 2: 8bit 입력 (Switch)
│   ├── APB_GPIO/            # Slave 3: 입력 4bit + 출력 4bit
│   ├── APB_FND.sv           # Slave 4: FND
│   ├── watch_datapath.v     # FND 시계 카운터
│   └── APB_UART/            # Slave 5: UART (TX / RX, FIFO)
├── sw/
│   ├── rv32i_soc.c          # C 소스
│   ├── rv32i_soc.elf        # 현재 ROM의 빌드 결과 (-O0)
│   └── rv32i_soc.dump       # 최적화 빌드의 역어셈블 (현재 ROM과 다름)
├── bit_stream/
│   └── RV32I_TOP.bit        # FPGA 비트스트림
├── xdc/
│   └── Basys-3-Master.xdc   # Basys-3 핀 배치
└── APB_FND/
    └── APB_FND.sv           # 이전 버전 (DDR_SW 없음, 현재 RTL과 다름)
```

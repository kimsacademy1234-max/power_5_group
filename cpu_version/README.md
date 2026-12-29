# RV32I CPU 버전별 개선 기록 (v1 → v3)

100 MHz 타이밍을 만족하지 못하던 v1을 원인 분석과 구조 수정으로 v3까지 개선한 과정입니다. 최대 주파수는 89.5 MHz에서 111.4 MHz로 24.4 % 올랐고, LUT는 83.7 %, FF는 77.3 % 줄었습니다.

![v1, v2, v3 결과 비교](images/timing/result_chart.png)

| 항목 | v1 | v2 | v3 | v1 → v3 |
|---|---:|---:|---:|---:|
| WNS | −1.171 ns | +0.227 ns | **+1.023 ns** | +2.194 ns |
| 위반 endpoint | 206 | 0 | 0 | 모두 해소 |
| Critical path | 10.697 ns | 9.736 ns | **8.752 ns** | −18.2 % |
| 최대 주파수 | 89.5 MHz | 102.3 MHz | **111.4 MHz** | +24.4 % |
| LUT | 12,128 | 1,964 | **1,976** | −83.7 % |
| FF | 2,867 | 646 | **651** | −77.3 % |
| 전력 (추정) | 0.133 W | 0.106 W | 0.104 W | −21.8 % |

- 측정 조건: Basys-3 (xc7a35t), Vivado 2020.2, post-implementation, clock 주기 10 ns
- 최대 주파수는 `1 / (10 ns − WNS)`로 환산한 값입니다.
- 전력은 Vivado 추정치이고 Confidence level이 Low라 참고용입니다.

## 버전별 변경 내용

| 버전 | 문제 | 변경 | 코드 |
|---|---|---|---|
| [v1](v1/rtl) | 타이밍 위반, LUT 58 % 사용 | 기준 버전 | - |
| [v2](v2/rtl) | ROM read부터 write-back까지 한 cycle에 연결 | ROM 출력에 IR(명령어 register) 추가, Data RAM을 4 bank로 분할 | [`RV32I_CPU.sv`](v2/rtl/RV32I_CPU.sv#L35-L38), [`APB_RAM.sv`](v2/rtl/APB_RAM.sv#L108-L117) |
| [v3](v3/rtl) | ALU 제어 신호를 EXECUTE에서 생성 | `alu_src`, `alu_control`을 DECODE에서 FF에 저장 | [`RV32I_CPU.sv`](v3/rtl/RV32I_CPU.sv#L475-L476) |

명령어당 cycle 수는 세 버전 모두 같습니다 (연산·분기 3, store 6, load 7).

## 목차

1. [타이밍·면적 개선](#1-타이밍면적-개선)
2. [FND 화면 미출력](#2-fnd-화면-미출력)
3. [부록: 근거 자료](#3-부록-근거-자료)

---

## 1. 타이밍·면적 개선

### 1-1. 문제: v1 타이밍 위반

endpoint 6,265개 중 206개에서 setup 위반이 발생했습니다. 가장 느린 경로는 10.697 ns이고, 이 중 74.2 %가 배선 지연입니다. 면적에서는 256 byte Data RAM이 FF 2,048개로 합성되어 LUT를 58.3 % 사용했습니다.

<img src="images/timing/v1_problem.png" width="700" alt="v1 타이밍 위반과 LUT 58 % 사용을 보여 주는 Vivado 결과">

### 1-2. v1 원인: ROM read부터 write-back까지 이어진 경로

ROM 출력에 register가 없어 `PC → ROM → decode → ALU → WB MUX → Register File`이 하나의 조합 경로가 됩니다. 가장 느린 경로 10개가 모두 PC에서 출발하므로 특정 경로가 아닌 구조의 문제로 판단했습니다.

![v1 critical path 회로도](images/timing/v1_path_schematic.png)

<img src="images/timing/v1_path_block.png" width="760" alt="v1 critical path를 표시한 CPU 블록도">

| 구간 | ① ROM read | ② decode | ③ ALU 입력 MUX | ④ ALU | ⑤ WB MUX | 합계 |
|---|---:|---:|---:|---:|---:|---:|
| 지연 (ns) | 3.125 | 1.020 | 0.822 | 3.772 | 1.958 | **10.697** |

근거: [부록 1](#부록-1-v1-구간별-지연)

### 1-3. v2 해결: ROM 출력에 IR 추가

ROM 출력에 32 bit IR을 두고 FETCH에서 명령어를 저장합니다. v1에서 다음 PC를 임시로 저장하던 EXEPC는 제거했습니다. FETCH cycle을 ROM read에 쓰므로 cycle 수는 늘지 않습니다.

<img src="images/timing/v2_ir_block.png" width="820" alt="IR을 추가하고 EXEPC를 제거한 v2 CPU 구조">

```systemverilog
// v2/rtl/RV32I_CPU.sv
always_ff @(posedge PCLK, negedge PRESET_n) begin
    if (!PRESET_n)  q_instr <= '0;
    else if (ir_en) q_instr <= instr;
end

assign ir_en = (c_cycle==FETCH)? 1 : 0;
```

**결과:** WNS가 −1.171 ns에서 +0.227 ns가 되어 타이밍을 만족했습니다. 새로 생긴 FETCH 경로도 7.000 ns로 여유가 있습니다. v2에서는 APB Requester의 요청 신호도 FF 출력으로 바꿨으므로, 개선 전체가 IR만의 효과는 아닙니다.

### 1-4. v2 원인: EXECUTE에서 만드는 `alu_src`

가장 느린 경로의 출발점이 PC에서 IR로 바뀌었습니다. 이번에는 `alu_src`를 EXECUTE에서 decode하느라 ALU가 늦게 시작합니다. decode와 입력 MUX에 3.015 ns가 걸려 전체의 31 %를 차지하고, `alu_src`의 fan-out도 180으로 큽니다.

![v2 critical path 회로도](images/timing/v2_path_schematic.png)

<img src="images/timing/v2_path_block.png" width="760" alt="v2 critical path를 표시한 CPU 블록도">

| 구간 | ① `alu_src` decode | ② ALU 입력 MUX | ③ ALU 비교 | ④ 분기 판단·PC MUX | 합계 |
|---|---:|---:|---:|---:|---:|
| 지연 (ns) | 1.763 | 1.252 | 2.044 | 4.678 | **9.737** |

근거: [부록 2](#부록-2-v2-구간별-지연)

### 1-5. v3 해결: ALU 제어 신호를 FF에 저장

`alu_src` 1 bit와 `alu_control` 4 bit를 DECODE에서 미리 계산해 FF에 저장합니다. IR 값은 명령어가 끝날 때까지 바뀌지 않으므로 저장한 값을 EXECUTE에서 그대로 쓸 수 있습니다.

<img src="images/timing/v3_ctrl_ff_block.png" width="820" alt="제어 신호 FF를 추가한 v3 CPU 구조">

```systemverilog
// v3/rtl/RV32I_CPU.sv
q_alu_src     <= alu_src;
q_alu_control <= alu_control;
```

**결과:** FF 5개와 LUT 12개를 추가해 WNS가 +0.227 ns에서 +1.023 ns로 늘었습니다.

### 1-6. v3 확인: 경로에서 decode 제거

가장 느린 경로가 `q_imm`에서 출발하고 decode 구간이 사라졌습니다. ALU 입력이 준비되는 시간은 3.015 ns에서 1.697 ns로 43.7 % 줄었습니다. 남은 병목은 ALU 입력 MUX에서 ALU 연산으로 이어지는 구간입니다.

더 줄인다면 ALU 입력 MUX를 DECODE로 옮기고 선택한 값을 FF에 저장하는 방법이 있습니다. cycle 수를 늘리지 않고 EXECUTE 경로에서 MUX 구간을 뺄 수 있습니다. 목표인 100 MHz를 이미 만족하므로 적용하지 않았고, 효과도 합성으로 확인하지 않았습니다.

![v3 critical path 회로도](images/timing/v3_path_schematic.png)

<img src="images/timing/v3_path_block.png" width="760" alt="v3 critical path를 표시한 CPU 블록도">

| 구간 | ① ALU 입력 MUX | ② ALU 비교 | ③ ALU 결과 선택 | ④ WB MUX | 합계 |
|---|---:|---:|---:|---:|---:|
| 지연 (ns) | 1.697 | 3.279 | 2.364 | 1.413 | **8.753** |

근거: [부록 3](#부록-3-v3-구간별-지연)

### 1-7. 면적 개선: Data RAM 4 bank 분할 (v2)

v1의 RAM은 `SW` 한 번에 주소 4개를 동시에 씁니다. Distributed RAM은 write port가 하나라서 이 구조를 만들 수 없고, 전부 FF와 큰 MUX로 합성됩니다. 연속된 4 byte는 항상 서로 다른 bank에 들어가므로, byte 단위 bank 4개로 나눠 bank마다 한 번만 쓰도록 바꿨습니다.

<img src="images/timing/ram_bank.png" width="820" alt="v1의 FF 배열 RAM과 v2의 4 bank LUTRAM 구조 비교">

v1에서 RAM만 교체해 타이밍과 면적의 원인이 서로 다른지 확인했습니다.

| 구성 | LUT | FF | WNS | 판정 |
|---|---:|---:|---:|---|
| v1 | 12,128 | 2,867 | −1.171 ns | - |
| v1 + 4 bank RAM | 1,993 | 680 | −1.287 ns | 면적만 개선 |

면적은 크게 줄었지만 타이밍은 여전히 위반입니다. 타이밍의 원인이 RAM이 아니라 CPU 경로라는 뜻이므로 IR 추가가 따로 필요했습니다.

---

## 2. FND 화면 미출력

FPGA에 올렸을 때 FND의 모든 자리가 꺼진 문제입니다. 회로와 C 코드는 정상이었고, 컴파일 옵션 `-O1`이 SoC 구조와 맞지 않았습니다.

| 현상 | 원인 | 조치 | 결과 |
|---|---|---|---|
| FND 전체 소등, CPU 정지 | `-O1`이 만든 점프 표를 ROM에서 읽으려다 무한 대기 | `-O0`으로 ROM과 비트스트림 재생성 | 보드 정상 표시, 시뮬레이션 16개 항목 통과 |

### 2-1. 원인 1: `-O1`이 만든 점프 표

글자를 폰트로 바꾸는 `app_ASCII_Decoder`의 연속된 `if`문을 `-O1`이 점프 표로 바꿨습니다. 이 표(`.rodata`, 312 byte)는 ROM에 저장되고, CPU는 `lw`로 표를 읽으려 합니다.

![-O0과 -O1의 기계어 비교](images/fnd/asm_compare.png)

### 2-2. 원인 2: ROM에 없는 데이터 읽기 경로

이 SoC의 ROM은 명령어 전용입니다. `lw`는 모두 APB로 나가는데 ROM 주소를 담당하는 slave가 없어 `PREADY`가 오지 않습니다. CPU는 `PC = 0xEC`에서 계속 기다립니다.

![ROM 주소로 나간 lw에 응답할 slave가 없는 버스 구조](images/fnd/bus_structure.png)

파형에서도 `PSELx = 000000`, `PREADY = 0`인 상태로 멈춘 것을 확인했습니다.

![ROM 주소 접근에서 멈춘 파형](images/fnd/wave_rom_hang.png)

### 2-3. 조치

| 컴파일 옵션 | ROM 크기 | `.rodata` | UART 모드 |
|---|---:|---:|---|
| `-O1` | 440 word | 312 byte | 정지 |
| `-O1 -fno-jump-tables -fno-tree-switch-conversion` | 410 word | 없음 | 정상 |
| **`-O0` (채택)** | 807 word | 없음 | 정상 |

v1~v3 폴더의 `rv32i_instr.rom`은 `-O0`에 시각 전송 기능을 더한 886 word이며, 세 버전의 내용이 같습니다.

### 2-4. 보드 결과

![보드의 FND에 PUSH, empt, HELP가 표시된 사진](images/fnd/board_result.jpg)

### 2-5. 재발 방지와 남은 과제

- 컴파일할 때마다 `size -A`로 `.rodata`가 없는지 확인합니다.
- `const` 배열과 문자열은 ROM의 데이터 영역에 저장되므로 쓰지 않습니다.
- 최적화가 필요하면 점프 표 생성을 막는 옵션을 함께 쓰고 `.rodata`를 다시 확인합니다.
- **남은 RTL 과제 (미반영):** 담당 slave가 없는 주소에 에러 응답 추가, ROM 데이터 읽기 경로 추가

---

## 3. 부록: 근거 자료

구간 지연은 Vivado Data Path 표에서 구간 끝의 누적 시간에서 앞 구간 끝의 누적 시간을 뺀 값입니다. 보드 실측이 아니라 배치·배선 후 STA 계산값입니다. 제목을 누르면 이미지가 펼쳐집니다.

### 부록 1. v1 구간별 지연

<details>
<summary>v1 Data Path 원본과 계산 (합계 10.697 ns)</summary>

![v1 구간별 지연 근거](images/appendix/a1_v1_delay.png)

가장 느린 경로 10개

![v1 가장 느린 경로 10개](images/appendix/v1_worst10.png)

</details>

### 부록 2. v2 구간별 지연

<details>
<summary>v2 Data Path 원본과 계산 (합계 9.737 ns, Vivado 9.736 ns, 반올림 차이)</summary>

![v2 구간별 지연 근거](images/appendix/a2_v2_delay.png)

가장 느린 경로 10개

![v2 가장 느린 경로 10개](images/appendix/v2_worst10.png)

</details>

### 부록 3. v3 구간별 지연

<details>
<summary>v3 Data Path 원본과 계산 (합계 8.753 ns, Vivado 8.752 ns, 반올림 차이)</summary>

![v3 구간별 지연 근거](images/appendix/a3_v3_delay.png)

가장 느린 경로 10개

![v3 가장 느린 경로 10개](images/appendix/v3_worst10.png)

</details>

### 부록 4. Critical path 상세

<details>
<summary>v1, v2, v3 경로의 cell별 지연</summary>

![버전별 critical path의 cell 단위 지연](images/appendix/a4_critical_path.png)

</details>

### 부록 5~7. Vivado Report

원본 캡처: [v1](v1/report.png) · [v2](v2/report.png) · [v3](v3/report.png)

<details>
<summary>부록 5. v1 (WNS −1.171 ns)</summary>

![v1 Vivado Report](images/appendix/a5_v1_report.png)

</details>

<details>
<summary>부록 6. v2 (WNS +0.227 ns)</summary>

![v2 Vivado Report](images/appendix/a6_v2_report.png)

</details>

<details>
<summary>부록 7. v3 (WNS +1.023 ns)</summary>

![v3 Vivado Report](images/appendix/a7_v3_report.png)

</details>

### 부록 8. FND 추가 파형

<details>
<summary>전체 파형, RAM 정상 접근, 조치 후 파형</summary>

UART 모드 진입 직후 정지하고, 스위치를 되돌려도 복구되지 않습니다.

![UART 모드 진입 직후 CPU가 멈춘 전체 파형](images/fnd/wave_overall.png)

RAM 주소는 같은 클럭에 `PREADY`로 응답합니다.

![RAM 정상 접근 파형](images/fnd/wave_ram_ok.png)

조치 후에는 폰트 값 기록과 `push` 전송까지 완료됩니다.

![조치 후 정상 동작 파형](images/fnd/wave_fixed.png)

</details>

## 발표 자료

- FND 화면 미출력: [`Troubleshooting_FND_O1_ROM.pptx`](ppt/Troubleshooting_FND_O1_ROM.pptx)

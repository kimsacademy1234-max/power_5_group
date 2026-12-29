# RV32I Multi-Cycle CPU + APB — 검증 기준 RTL

**기준: 2026-12-26 기능 검증용 RTL / 문서 및 근거 보충: 2026-12-29.**

이 폴더는 곽지균 담당 CPU + APB Requester + RAM 검증의 기준 소스입니다. 최종 검증용 RTL 10개와 ADD Pilot ROM을 원본 배포본 그대로 보존합니다. 상위 공용 RTL 또는 팀 최종 v3를 복제하거나 교체하지 않습니다.

## 소스 구성

| 파일 | 역할 |
|---|---|
| [rtl/pkg/rv32i_pkg.sv](rtl/pkg/rv32i_pkg.sv) | opcode, control/state 공통 정의 |
| [rtl/rv32i.sv](rtl/rv32i.sv) | `rv32i_top`, Instruction ROM·CPU·Requester·RAM·GPI/GPO 통합 |
| [rtl/rv32i_cpu.sv](rtl/rv32i_cpu.sv) | CPU 제어기/데이터패스 연결 |
| [rtl/rv32i_control_unit.sv](rtl/rv32i_control_unit.sv) | FETCH/DECODE/EXECUTE/MEM/WB 제어 |
| [rtl/rv32i_datapath.sv](rtl/rv32i_datapath.sv) | PC, Register File, ALU, immediate, write-back |
| [rtl/instruction_mem.sv](rtl/instruction_mem.sv) | 128 × 32-bit Instruction ROM |
| [rtl/apb_requester_prof.sv](rtl/apb_requester_prof.sv) | APB FSM, 주소 디코더, 응답 MUX |
| [rtl/apb_data_mem.sv](rtl/apb_data_mem.sv) | 256-byte RAM, Load/Store 크기·확장·byte lane |
| [rtl/apb_gpi.sv](rtl/apb_gpi.sv), [rtl/apb_gpo.sv](rtl/apb_gpo.sv) | 기존 연결된 GPI/GPO (개별 검증은 본 범위 아님) |
| [rtl/rv32i_instr.rom](rtl/rv32i_instr.rom) | ADD Pilot ROM; 메인/응용/STA ROM과 구분 |

최소 기능 보완: LBU/LHU zero extension, JALR 목표 bit 0 clear, Load WB에서만 register write. VCS에서 사용한 10개 RTL의 SHA256이 실제 7개 build-source manifest와 일치했다는 기존 감사 결과를 보존합니다.

## 기능 검증 재현

[Simulation README](../sim/README.md)와 [실행 가이드](../sim/RUNBOOK.md)를 참조합니다. 원본 scripts의 ROM 교체를 위해 반드시 별도 stage를 생성하세요. **이 저장소의 RTL·ROM에서 직접 실행하지 마세요.**

```bash
# jigyun/rtl 에서 무결성 확인 (READMEs 및 추가 자료 포함)
sha256sum -c SHA256SUMS.txt
# jigyun/sim 에서
python3 prepare_workspace.py --check-only
python3 prepare_workspace.py --dest /tmp/rv32i_apb_repro
```

## 실제 FPGA STA — 별도 실측 자료

Vivado 2020.2, Basys-3 xc7a35tcpg236-1. 실제 `rv32i_top`에 100 MHz / 10 ns 제약, Bubble Sort Case 1 고정 ROM을 사용한 12월 26일 post-route 결과입니다. ADD Pilot ROM이나 팀 v3 결과와 다릅니다.

| 항목 | 2026-12-26 실측 |
|---|---:|
| WNS / WHS | 0.000 ns / +0.054 ns |
| TNS / THS | 0.000 ns / 0.000 ns |
| Setup / Hold failing endpoints | 0 / 0 |
| Setup critical data path | 9.684 ns |
| Routed nets | 10,675 / 10,675 |

- [Timing summary](sta_timing_summary.rpt) · [Utilization](sta_utilization.rpt) · [실제 적용 XDC](sta_applied.xdc)
- [상세 STA 원본 보고서 모음](sta_reports_2026-12-26.zip): setup/hold path, clock, check_timing, route, DRC 등 9개 원본 보고서(+출처/해시 manifest). Host와 개인 로컬 경로만 공개용으로 비식별화했으며 숫자는 변경하지 않았습니다.
- 재검토 시 새 Vivado 프로젝트에서 본 RTL 10개를 사용하고 별도 작업 사본 내 ROM을 [Bubble Case 1](../sim/bubble_sort_cov_review/build/case1/rv32i_instr.rom)로 교체하여 실제 적용 XDC와 tool/part/top 설정을 확인해야 합니다. 기존 보고서는 새 실행의 결과를 보장하지 않습니다. 당시 실제 합성/배치배선 프로젝트 설정 전체를 제공하지 않으므로 정확한 동일 실험 재현까지 단정하지 않습니다.
- Setup 마진은 표시 정밀도상 0이며 외부 I/O delay 미설정 17건이 있어 전체 보드/I/O timing sign-off는 아닙니다. 별도 synthetic `sta_top` 진단 STA 및 팀 v1→v3 개선 결과와 섞지 않습니다.

## 무결성

[SHA256SUMS.txt](SHA256SUMS.txt)는 보충 후 이 폴더의 모든 파일(자기 자신 제외)을 포함합니다. 원래 10개 SV 및 ADD ROM의 SHA256은 12월 26일 최종 RTL 배포본과 동일합니다. 신규 VCS/Vivado 실측은 수행하지 않았습니다.

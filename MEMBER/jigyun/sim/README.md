# RV32I + APB C / SystemVerilog UVM 검증

**2026-12-26 실제 최종 검증 / 2026-12-29 재현·증빙 자료 보충.**

검증 RTL은 [개인 담당 baseline](../rtl/rtl)입니다. 최종 v3 및 팀원 Peripheral의 전체 ISA 검증을 주장하지 않습니다. 기존 C와 SV testbench, 테스트 ROM은 최종 배포본 그대로 유지했습니다.

## 1. 구조 및 실행 코드

| 검증 | C / SV | 실행 및 분석 |
|---|---|---|
| Main ISA | [Generator](ctp_full/gen_ctp.c), [UVM TB V2](ctp_full/tb_ctp_uvm.sv) | [run_ctp.sh](ctp_full/run_ctp.sh), [audit_ctp.py V2](ctp_full/audit_ctp.py) |
| Long Branch/JAL | [Generator](ctp_long/gen_long.c), [UVM TB](ctp_long/tb_ctp_long_uvm.sv), [확장 ROM](ctp_long/instruction_mem_long.sv) | [run_long.sh](ctp_long/run_long.sh), [audit_long.py](ctp_long/audit_long.py) |
| U20 | [Generator](ctp_u20/gen_u20.c), Main TB 재사용 | [run_u20.sh](ctp_u20/run_u20.sh), [audit_u20.py](ctp_u20/audit_u20.py) |
| APB Wait | [Generator](apb_wait/gen_wait.c), [UVM TB](apb_wait/tb_apb_wait_uvm.sv), test harness | [run_wait.sh](apb_wait/run_wait.sh), [audit_wait.py](apb_wait/audit_wait.py) |
| APB Reset | [Generator](apb_reset/gen_reset.c), [UVM TB](apb_reset/tb_apb_reset_uvm.sv), Wait harness 재사용 | [run_reset.sh](apb_reset/run_reset.sh), [audit_reset.py](apb_reset/audit_reset.py) |
| Bubble Sort | [C](bubble_sort_cov_review/main.c), [HAL](bubble_sort_cov_review/ram_hal.c), [Assembly](bubble_sort_cov_review/bubble_rv32i.S), [UVM TB](bubble_sort_cov_review/tb_bubble_uvm.sv) | [run_bubble.sh](bubble_sort_cov_review/run_bubble.sh), [tools/](bubble_sort_cov_review/tools), 7개 [ROM](bubble_sort_cov_review/build) 및 [계획](bubble_sort_cov_review/plans) |

- C Generator는 입력 case 정보와 machine-code ROM을 생성합니다. SV UVM Monitor는 실제 DUT 신호를 관측하고, Scoreboard는 SV reference model의 기대값과 비교합니다. Python은 실행 준비 및 결과 감사/집계 역할입니다.
- Main은 12월 25일 JALR checker 수정 **V2**를 기준으로 TB와 audit script가 일치합니다.
- `stage_support.zip`에는 Bubble 원본 prepared manifest의 누락된 의존 파일(분석용 Python, C host 로그, assembly listing, per-case assembly 등)을 넣었습니다. 기존 source/ROM은 중복 포함하지 않습니다.
- [REPRO_SOURCE_MANIFEST.csv](REPRO_SOURCE_MANIFEST.csv)는 복구한 실행·보조 파일의 원본 ZIP 경로, 기존/배포 SHA256 및 변환을 기록합니다. U20 baseline manifest의 절대 경로 두 곳만 단계별 상대경로로 정규화했습니다. `prepare_workspace.py`는 U20의 비교 방식만 복사된 작업공간에서 경로 독립적으로 변환합니다.

## 2. 실행 방법 — 반드시 별도 작업공간

[RUNBOOK.md](RUNBOOK.md)에 각 suite의 정확한 prepare/compile/run/report 순서를 정리했습니다.

```bash
# 이 sim/ 폴더에서 실행. repository 내 파일 쓰기/RTL 교체 없음.
python3 prepare_workspace.py --check-only
python3 prepare_workspace.py --dest /tmp/rv32i_apb_repro
cd /tmp/rv32i_apb_repro
bash ctp_full/run_ctp.sh prepare
# VCS / UVM 1.2 라이선스가 있는 환경에서만 다음 단계:
bash ctp_full/run_ctp.sh compile
bash ctp_full/run_ctp.sh smoke
```

기존 run script는 정해진 원래 계층(`./rtl/`, `./ctp_full/` 등)을 전제로 합니다. 저장소 내부에서 직접 실행하지 마세요. 새 stage에서만 VCS가 ROM을 바꾸고 빌드 아티팩트를 생성합니다. 원본 로그/결과에는 쓰지 않습니다.

## 3. 실제 검증 결과 및 증빙

| 검증 항목 | 확정 값 (기존 12월 26일 실측) |
|---|---:|
| Main ISA base | 8,810 / 8,810 PASS |
| Long primary / U20 | 28 / 28, 2 / 2 PASS |
| 최종 ISA primary (NOP 포함) | 8,840 / 8,840 PASS |
| ACT4 참조 functional coverage | 10,487 / 10,487 bins |
| APB Wait / Reset | 32 / 32, 4 / 4 PASS |
| Bubble Sort | 7 / 7, 128 / 128 words |
| UVM timing audit | 8,900 transactions, 53,400 events, 오류 0 |

| 결과 파일 | 용도 |
|---|---|
| [isa_type_summary.csv](isa_type_summary.csv) | Main base ISA 통계 (8,810; 보충 전) |
| [act4_instruction_traceability.csv](act4_instruction_traceability.csv) | 최종 ACT4 참조 bin 명령어별 매핑 |
| [final_audit.json](final_audit.json) | 최종 독립 감사·검증 결과 |
| [wait_summary.json](wait_summary.json), [reset_summary.json](reset_summary.json) | 실제 APB wait/reset |
| [bubble_summary.csv](bubble_summary.csv) | 7개 scenario 실측 결과 |
| [uvm_timing_summary.json](uvm_timing_summary.json) | 실제 UVM 이벤트 시각 분석 |
| [verification_evidence_2026-12-26.zip](verification_evidence_2026-12-26.zip) | 실제 결과 503개 sim.log, 결과 CSV/JSON·run_status·확보된 입력 계획/ROM, ACT4 witness·UVM timing 감사 및 원본 파일별 해시·출처 |

공개용 증빙은 개인 PC/센터 경로와 Host 식별자만 비식별화했습니다. 숫자 및 이벤트는 변경하지 않았습니다. 중복 console/Novas 로그, VCS 실행 바이너리, FSDB는 제외했습니다. ACT4 참조 source 파일 자체는 재배포하지 않고 정확한 blob hash와 출처를 기록했습니다. 상세 감사 스크립트는 과거 원본의 구조를 보존한 자료이며 일부는 별도 전체 원본 ZIP과 원본 경로 manifest를 필요로 합니다.

## 4. 범위와 무결성

- 정상 정렬된 RV32I 37종 + NOP, CPU/Requester/256-byte RAM 검증. 공식 ACT4 인증, RTL code coverage, formal, 전수 또는 보드 sign-off는 아님.
- [SHA256SUMS.txt](SHA256SUMS.txt)는 기존 source/ROM과 추가 실행·증빙 자료 자체를 포함합니다. 자체 파일은 제외합니다.
- 이번 저장소 갱신은 원본 소스의 보존과 오프라인 stage 준비/호스트 audit를 위한 것입니다. VCS/Vivado의 신규 실행·새로운 하드웨어 PASS 수치를 만들지 않았습니다.

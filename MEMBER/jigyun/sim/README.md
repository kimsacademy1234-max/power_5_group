# C + UVM 검증 소스 최종본 (2026-12-26)
팀원 공유용 핵심 코드: 실제 실행했던 최종 버전 그대로 제공. 중간 Checkpoint 13개 파일은 내용 동일하며, Bubble Sort 최종 native covergroup 소스와 실행 ROM/계획을 추가했다.

## 먼저 볼 파일
| 폴더 | C | UVM / SV | 역할 |
|---|---|---|---|
| ctp_full | gen_ctp.c | tb_ctp_uvm.sv | 37종 ISA와 NOP 메인 CTP, V2 checker |
| ctp_long | gen_long.c | tb_ctp_long_uvm.sv, instruction_mem_long.sv | 큰 branch/JAL offset, simulation-only ROM |
| ctp_u20 | gen_u20.c | ctp_full의 TB 재사용 | U-type upper immediate 보충 |
| apb_wait | gen_wait.c | tb_apb_wait_uvm.sv, wait_top/ram/rom.sv | 0/1/3/8 cycle wait, 테스트 전용 harness |
| apb_reset | gen_reset.c | tb_apb_reset_uvm.sv | SW/LW reset abort/replay |
| bubble_sort_cov_review | main.c, ram_hal.c/.h | tb_bubble_uvm.sv | C/HAL Bubble Sort, 7 scenarios, native covergroup |

## 검증 방식
- C generator: 입력·예상값·instruction ROM 생성. UVM 1.2 SV: passive Monitor, Scoreboard, Coverage 및 필요한 protocol 검사. 실제 DUT 결과는 C/SV expected와 독립 비교.
- Bubble Sort: C/HAL 알고리즘을 RV32I assembly로 옮기고 tools/gen_rom.py로 직접 인코딩했다. RISC-V GCC 출력이 아니다. build/case1~7/rv32i_instr.rom은 실제 최종 VCS 실행과 동일한 ROM이다.
- tools/host_check.c와 tools/verify_rom.py는 각각 host C 및 instruction model 보조검증이며, DUT PASS 근거 자체가 아니다.
- plans/는 7개 입력 및 예상 결과, symbols.json은 instruction 위치 정보.
- UVM timing 계측은 기존 메인 TB 안의 이벤트 출력으로 구현했다. 별도 새 DUT가 아니다.
- 이 자료는 **팀원 코드 열람용 최소 구성**으로, 전체 실행 스크립트·VCS 바이너리·원시 log/FSDB·별도 STA 프로젝트는 생략했다. 재실행은 원본 검증 패키지의 run 스크립트와 동일한 VCS/ROM/TB 구성을 사용해야 한다.
- SHA256SUMS.txt: 배포 무결성 확인용.

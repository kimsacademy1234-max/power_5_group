# VCS/UVM 재현 가이드 (별도 작업공간)

기준: 2026-12-26 검증 배포본. 기존 실제 결과는 [검증 증빙](verification_evidence_2026-12-26.zip)에 별도 보관합니다. 아래 명령은 재현 절차이고 해당 명령을 신규 VCS에서 실행해 실측했다고 주장하지 않습니다.

## 사전 준비

- Linux, Python 3, GCC, Bash, GNU sha256sum, VCS (실제 W-2024.09-SP1) / UVM 1.2 및 Verdi/FSDB 지원 환경. Tool/license 확인.
- 저장소의 `MEMBER/jigyun/sim`에서 `python3 prepare_workspace.py --check-only`로 RTL/SIM 전체 manifest 검증 후 `python3 prepare_workspace.py --dest /tmp/rv32i_apb_repro` 실행.
- `--dest`는 repository 바깥의 **존재하지 않는 새 경로**여야 합니다. 별도 작업공간의 `rtl/`만 테스트 ROM 교체 대상입니다. 원본 scripts의 .run_lock/기존 log 보존 정책 유지. 강제 kill 후 ROM 복구가 필요한 경우 stage 내부 backup만 확인합니다.

```bash
cd /tmp/rv32i_apb_repro
# Main: GCC/Python host prepare -> VCS compile -> smoke -> all -> report -> pack
bash ctp_full/run_ctp.sh prepare
bash ctp_full/run_ctp.sh compile
bash ctp_full/run_ctp.sh smoke
# smoke 성공 후만 전체 실행. 기존 log는 skip.
bash ctp_full/run_ctp.sh all
bash ctp_full/run_ctp.sh report
bash ctp_full/run_ctp.sh pack

# Long: simulation-only instruction_mem_long
bash ctp_long/run_long.sh prepare
bash ctp_long/run_long.sh compile
bash ctp_long/run_long.sh all
bash ctp_long/run_long.sh pack

# U20: V2 Main의 동일 build와 input digest 검증 후 재사용
bash ctp_u20/run_u20.sh prepare
bash ctp_u20/run_u20.sh run
bash ctp_u20/run_u20.sh pack

# APB Wait: 0 / 1 / 3 / 8 wait
bash apb_wait/run_wait.sh prepare
bash apb_wait/run_wait.sh compile
bash apb_wait/run_wait.sh all
bash apb_wait/run_wait.sh pack

# Reset: 동일 Wait adapter 및 baseline RTL hash 확인
bash apb_reset/run_reset.sh prepare
bash apb_reset/run_reset.sh compile
bash apb_reset/run_reset.sh all
bash apb_reset/run_reset.sh pack

# Bubble: 준비된 7개 ROM / independent model check / native coverage
bash bubble_sort_cov_review/run_bubble.sh prepare
bash bubble_sort_cov_review/run_bubble.sh compile
bash bubble_sort_cov_review/run_bubble.sh all
bash bubble_sort_cov_review/run_bubble.sh pack
```

## 중요한 의존 관계

1. Main audit는 V2 JALR 수정본입니다. 이전 V1 checker로 바꾸지 않습니다.
2. U20은 메인 V2의 기존 `ctp_simv`를 재사용합니다. 저장소 내 U20 원본 실행 스크립트는 그대로 보존합니다. Stage 생성 시에만 기존 절대경로 포함 manifest를 상대경로+digest로 비교하도록 `compare_baseline.py`를 연결합니다. Main과 U20의 RTL/TB/생성 case manifest digest가 달라지면 실행하지 않습니다.
3. Reset은 Wait의 `wait_top.sv`, `wait_rom.sv`, `wait_ram.sv` 원본을 복사한 그대로 사용합니다.
4. Bubble은 C cross compiler나 RISC-V GCC를 사용한 결과가 아닙니다. 출처 archive의 prepared hash 목록을 충족하도록 `stage_support.zip`에서 추가 assembly listing과 보조 스크립트/입력 manifest를 새 stage에만 복구합니다.
5. Verdi .rc는 기보관 설정이며 환경별 FSDB 경로·hierarchy 확인 필요. 최신 도구 설치나 라이선스 발급은 이 저장소의 범위가 아닙니다.

새 실측 결과는 새 stage 내부에서만 생성되며, 원래 증빙 ZIP을 덮어쓰지 않습니다. 참조 coverage는 정식 ACT4 인증이 아닙니다.

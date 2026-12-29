# 2026-12-29 호스트 준비 확인 — DUT 실측 아님

별도의 신규 작업공간에서 Python 3 / GCC 및 original Bash prepare 명령을 사용하여 실제 수행했습니다. VCS / Vivado는 실행하지 않았습니다.

| 점검 | 실제 결과 |
|---|---|
| Shell/Python syntax | 6개 run scripts 및 audit/helper syntax 확인 |
| Main prepare | 8,810 IUT cases, 459 batches 생성·독립 ROM audit 완료; long JAL 10 offset gap을 원래 보충 시험이 담당 |
| Long prepare | 28 primary transfer + 28 marker, 16 KiB ROM/case, host 계획 검사 |
| U20 prepare | LUI/AUIPC encoding/expected 확인; baseline hash 12개 모두 일치 |
| APB Wait prepare | 8 instruction encodings/expected × 4 wait 계획 점검 |
| Reset prepare | 2 ROM / 4 reset case host 계획 검사 |
| Bubble prepare | 원본 prepared manifest 검증, 7개 ROM instruction model 7/7 PASS |
| Wait adapter | Reset용 verified_wait_adapter manifest 3개 SHA256 일치 |
| U20 stage-relative manifest helper | 신규 stage에서 생성한 입력 해시 목록을 원본 기준 manifest와 비교하여 동일함 확인 |

`MODEL_ONLY_PASS` 및 host plan check는 실제 CPU RTL 실행 PASS와 다릅니다. 본 결과는 공개용 파일 보충과 stage 경로 호환성을 확인하는 용도로만 기록합니다.

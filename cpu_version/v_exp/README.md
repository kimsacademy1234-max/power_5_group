# 공용 RV32I + APB RTL 최종본 (2026-12-26)
- 팀원들이 Peripheral을 연동하는 기존 rv32i_top, CPU, Requester, RAM, GPI/GPO 및 package의 실제 검증 RTL이다.
- 중간 Checkpoint와 RTL 10개 및 ROM 내용이 동일하다. 최종 검증에 사용된 7개 VCS source manifest에서 RTL 10개 SHA256 모두 일치했다. 이번 배포에서 RTL을 추가 수정하지 않았다.
- 수정 핵심: LBU/LHU zero extension(apb_data_mem.sv), JALR target bit0 clear(rv32i_datapath.sv), Load WB에서만 register write(rv32i_control_unit.sv).
- rv32i_instr.rom은 기존 ADD pilot ROM (128 words, 512B instruction capacity)이다. 메인/버블 검증 시 각 테스트의 ROM을 사용했다. Bubble 7개 검증 ROM은 02 자료에 있다.
- VCS용 package macro 및 ROM 상대경로를 보존했다. Vivado에서는 환경에 맞게 VCS macro/ROM 경로 및 보드 XDC를 설정한다.
- 실제 Vivado STA는 사용자 확인상 동일 기능 RTL의 rv32i_top, 별도 Bubble 기반 ROM 구성에서 수행했다. 새 ROM/Peripheral을 연동하면 기능 및 STA를 재확인해야 한다.
- 이 ZIP은 RTL 배포용이다. 테스트 전용 wait/reset/long harness는 02 자료에서만 사용한다.
- SHA256SUMS.txt: 배포 무결성 확인용.

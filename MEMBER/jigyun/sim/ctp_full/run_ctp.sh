#!/usr/bin/env bash
# Run from the existing RV32I/APB project root. Never edit RTL or Makefile.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
BASE="$ROOT/ctp_full"
BATCHES="$BASE/batches"
BUILD="$BASE/build"
RESULTS="$BASE/results"
REPORTS="$BASE/reports"
ROM="$ROOT/rtl/rv32i_instr.rom"
action="${1:-help}"
mkdir -p "$BUILD" "$RESULTS" "$REPORTS"
case "$action" in
  prepare)
    if [ -e "$BATCHES/index.txt" ]; then
      echo "Existing batches preserved. Use them, or move the old ctp_full directory aside before regenerating."
      exit 0
    fi
    gcc -std=c11 -Wall -Wextra -Werror -O2 "$BASE/gen_ctp.c" -o "$BUILD/gen_ctp"
    "$BUILD/gen_ctp" "$BATCHES"
    python3 "$BASE/audit_ctp.py" audit "$BATCHES" "$REPORTS/host_audit"
    sha256sum "$BASE/gen_ctp.c" "$BASE/tb_ctp_uvm.sv" "$BATCHES/all_cases.txt" > "$BUILD/plan.sha256"
    ;;
  compile)
    test -f "$BATCHES/index.txt"
    if [ -n "$(find "$RESULTS" -name sim.log -print -quit)" ]; then
      echo "Existing results may belong to an earlier build. Archive ctp_full/build and ctp_full/results before recompiling."
      exit 1
    fi
    printf '%s\n' ./rtl/pkg/*.sv ./rtl/*.sv ./ctp_full/tb_ctp_uvm.sv > "$BUILD/files.f"
    sha256sum ./rtl/pkg/*.sv ./rtl/*.sv "$BASE/tb_ctp_uvm.sv" "$BATCHES/all_cases.txt" > "$BUILD/build_inputs.sha256"
    vcs -full64 -sverilog -timescale=1ns/1ps -debug_access+all -kdb -lca \
        -ntb_opts uvm-1.2 -f "$BUILD/files.f" -top tb_ctp_uvm \
        -l "$BUILD/comp.log" -Mdir="$BUILD/csrc" -o "$BUILD/ctp_simv"
    ;;
  report)
    python3 "$BASE/audit_ctp.py" report "$BATCHES" "$REPORTS" --results "$RESULTS"
    ;;
  pack)
    # Raw logs + CSV + manifest + compilation log. Waveforms included only if
    # individually exported to VCD; large binary FSDB remains on center PC.
    stamp="$(date +%Y%m%d_%H%M%S)"
    out="$ROOT/ctp_result_${stamp}.zip"
    python3 - "$out" "$BASE" <<'PY'
import sys,zipfile
from pathlib import Path
out,base=Path(sys.argv[1]),Path(sys.argv[2])
with zipfile.ZipFile(out,"w",zipfile.ZIP_DEFLATED) as z:
    for sub in ("reports","results"):
        for p in (base/sub).rglob("*"):
            if p.is_file() and (p.suffix in (".log",".csv",".json",".vcd",".txt") or p.name=="run_status"):
                z.write(p,p.relative_to(base.parent))
    for f in ("batches/index.txt","batches/all_cases.txt","batches/constraints.txt","build/comp.log","build/build_inputs.sha256"):
        p=base/f
        if p.exists():z.write(p,p.relative_to(base.parent))
print(out)
PY
    ;;
  smoke|R|I|IL|S|B|U|J|N|all|batch)
    test -f "$ROM"
    test -x "$BUILD/ctp_simv"
    test -f "$BATCHES/index.txt"
    sha256sum -c "$BUILD/build_inputs.sha256" >/dev/null || { echo "Build inputs changed. Do not mix results.";exit 1;}
    mkdir "$BASE/.run_lock" || { echo "Another run is active (or stale lock). Do not run concurrently.";exit 1;}
    tmp="$(mktemp -d "$BASE/rom_backup.XXXXXX")"
    cp -p "$ROM" "$tmp/rv32i_instr.rom"
    cleanup() {
      cp -p "$tmp/rv32i_instr.rom" "$ROM"
      if cmp -s "$tmp/rv32i_instr.rom" "$ROM"; then
        rm -rf "$tmp"
        rmdir "$BASE/.run_lock"
      else echo "ROM restore requires manual recovery from $tmp";fi
    }
    trap cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    selected=0
    while read -r group op batch count used; do
      if [ "$action" = smoke ]; then
        case "$batch" in
          ADD_0000|ADDI_0000|LB_0000|LBU_0000|LHU_0000|SB_0000|SH_0000|SW_0000|BEQ_0000|LUI_0000|AUIPC_0000|JAL_0000|JALR_0000|NOP_0000) ;;
          *) continue ;;
        esac
      elif [ "$action" = batch ]; then
        [ "$batch" = "${2:-}" ] || continue
      elif [ "$action" != all ] && [ "$group" != "$action" ]; then
        continue
      fi
      selected=$((selected+1))
      rd="$RESULTS/$batch";mkdir -p "$rd"
      if [ -e "$rd/sim.log" ]; then echo "Preserving existing $batch; skipped.";continue;fi
      cp "$BATCHES/$batch/rom.hex" "$ROM"
      cmp "$BATCHES/$batch/rom.hex" "$ROM"
      wave=()
      if [ "$action" = smoke ] || [ "${WAVE:-first}" = all ] || { [ "${WAVE:-first}" = first ] && [[ "$batch" == *_0000 ]]; }; then
        wave=("+FSDB=$rd/wave.fsdb")
      fi
      echo "RUN $batch ($count cases)"
      if "$BUILD/ctp_simv" "+PLAN=$BATCHES/$batch/cases.txt" "${wave[@]}" -l "$rd/sim.log" > "$rd/console.log" 2>&1;then
        rc=0
      else rc=$?;fi
      printf '%s\n' "$rc" > "$rd/run_status"
      grep -E '^(BATCH_SUMMARY|BATCH_APB)' "$rd/sim.log" || true
      if [ "$action" = smoke ]; then
        if [ "$rc" -ne 0 ] || ! grep -Eq "^BATCH_SUMMARY $count 0 0 $count$" "$rd/sim.log" ||
          ! grep -Eq '^BATCH_APB [0-9]+ [0-9]+ [0-9]+ 0$' "$rd/sim.log" ||
          ! grep -Eq '^UVM_ERROR[[:space:]]*:[[:space:]]*0[[:space:]]*$' "$rd/sim.log" ||
          ! grep -Eq '^UVM_FATAL[[:space:]]*:[[:space:]]*0[[:space:]]*$' "$rd/sim.log"; then
          echo "Smoke stopped at $batch; preserve logs for diagnosis."
          break
        fi
      fi
    done < "$BATCHES/index.txt"
    [ "$selected" -gt 0 ] || { echo "No matching batches."; exit 1;}
    python3 "$BASE/audit_ctp.py" report "$BATCHES" "$REPORTS" --results "$RESULTS"
    ;;
  *) echo "bash ctp_full/run_ctp.sh {prepare|compile|smoke|R|I|IL|S|B|U|J|N|all|batch NAME|report|pack}" ;;
esac

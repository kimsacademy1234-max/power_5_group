#!/usr/bin/env bash
# Run in project root. Never modifies rtl/, ctp_full/, Makefile or original ROM.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
BASE="$ROOT/ctp_long"
BATCH="$BASE/batches"
BUILD="$BASE/build"
RESULT="$BASE/results"
REPORT="$BASE/reports"
mkdir -p "$BUILD" "$RESULT" "$REPORT"

case "${1:-help}" in
  prepare)
    if [ -e "$BATCH" ]; then
        echo "Existing generated batches preserved. No regeneration."; exit 0
    fi
    gcc -std=c11 -Wall -Wextra -Werror -O2 "$BASE/gen_long.c" -o "$BUILD/gen_long"
    tmp=$(mktemp -d "$BASE/long_prepare.XXXXXX")
    trap 'rm -rf "$tmp"' EXIT
    "$BUILD/gen_long" "$tmp"
    python3 "$BASE/audit_long.py" plan "$tmp" "$REPORT"
    mv "$tmp" "$BATCH"
    trap - EXIT
    ;;
  compile)
    test -f "$BATCH/index.txt"
    if [ -n "$(find "$RESULT" -name sim.log -print -quit)" ]; then
        echo "Existing simulation evidence. Archive the long build/results before recompiling."; exit 1
    fi
    sha256sum -c "$BASE/baseline_rtl.sha256"
    diff -u <(awk '{print $2}' "$BASE/baseline_rtl.sha256" | sort) <(printf '%s\n' ./rtl/pkg/*.sv ./rtl/*.sv | sort)
    { printf '%s\n' ./rtl/pkg/*.sv
      for src in ./rtl/*.sv; do
          [ "$src" = ./rtl/instruction_mem.sv ] || printf '%s\n' "$src"
      done
      printf '%s\n' ./ctp_long/instruction_mem_long.sv ./ctp_long/tb_ctp_long_uvm.sv
    } > "$BUILD/files.f"
    sha256sum ./rtl/pkg/*.sv ./rtl/*.sv ./ctp_long/gen_long.c \
        ./ctp_long/instruction_mem_long.sv ./ctp_long/tb_ctp_long_uvm.sv \
        ./ctp_long/audit_long.py ./ctp_long/run_long.sh ./ctp_long/batches/* > "$BUILD/build_inputs.sha256"
    vcs -full64 -sverilog -timescale=1ns/1ps -debug_access+all -kdb -lca \
        -ntb_opts uvm-1.2 -f "$BUILD/files.f" -top tb_ctp_long_uvm \
        -l "$BUILD/comp.log" -Mdir="$BUILD/csrc" -o "$BUILD/long_simv"
    ;;
  all)
    test -x "$BUILD/long_simv"
    sha256sum -c "$BUILD/build_inputs.sha256" >/dev/null
    mkdir "$BASE/.run_lock" || { echo "Long test is already running or stale lock."; exit 1; }
    trap 'rmdir "$BASE/.run_lock"' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    while read -r batch name id off src dst instr mark marker; do
        rd="$RESULT/$batch"; mkdir -p "$rd"
        if [ -e "$rd/sim.log" ]; then echo "Preserved $batch"; continue; fi
        echo "RUN $batch: $src -> $dst (offset=$off)"
        if "$BUILD/long_simv" "+PLAN=$BATCH/$batch.txt" "+LONG_ROM=$BATCH/$batch.rom" \
               "+FSDB=$rd/wave.fsdb" -l "$rd/sim.log" > "$rd/console.log" 2>&1; then rc=0; else rc=$?; fi
        printf '%s\n' "$rc" > "$rd/run_status"
        grep -E '^(CASE_RESULT|CASE_TIMEOUT|BATCH_SUMMARY|BATCH_APB)' "$rd/sim.log" || true
    done < "$BATCH/index.txt"
    python3 "$BASE/audit_long.py" report "$BATCH" "$REPORT" --results "$RESULT"
    ;;
  report)
    python3 "$BASE/audit_long.py" report "$BATCH" "$REPORT" --results "$RESULT"
    ;;
  pack)
    out="$ROOT/ctp_long_result_$(date +%Y%m%d_%H%M%S).zip"
    python3 - "$out" "$BASE" <<'PY'
import sys,zipfile
from pathlib import Path
out,base=map(Path,sys.argv[1:])
with zipfile.ZipFile(out,"w",zipfile.ZIP_DEFLATED) as z:
    for folder in ("batches","reports","results","build"):
        for p in (base/folder).rglob("*"):
            if p.is_file() and (p.suffix in (".txt",".rom",".csv",".json",".vcd",".log",".sha256",".f") or p.name=="run_status"):
                # Keep compilation inputs and final log, not csrc internal files.
                if folder=="build" and p.parent != base/"build": continue
                z.write(p,p.relative_to(base.parent))
print(out)
PY
    ;;
  *) echo "bash ctp_long/run_long.sh {prepare|compile|all|report|pack}";;
esac

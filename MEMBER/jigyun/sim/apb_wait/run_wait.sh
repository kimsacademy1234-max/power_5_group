#!/usr/bin/env bash
# All new files live under apb_wait/. No changes to rtl/, Makefile or prior evidence.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"; BASE="$ROOT/apb_wait"; BUILD="$BASE/build"; RESULT="$BASE/results"
mkdir -p "$BUILD" "$RESULT" "$BASE/reports"
case "${1:-help}" in
  prepare)
    if [ -e "$BASE/batches" ]; then
        python3 "$BASE/audit_wait.py" plan
        exit 0
    fi
    gcc -std=c11 -Wall -Wextra -Werror -O2 "$BASE/gen_wait.c" -o "$BUILD/gen_wait"
    tmp=$(mktemp -d "$BASE/prepare.XXXXXX")
    trap 'rm -rf "$tmp"' EXIT
    "$BUILD/gen_wait" "$tmp/rom.hex" "$tmp/cases.txt"
    mv "$tmp" "$BASE/batches"
    trap - EXIT
    python3 "$BASE/audit_wait.py" plan
    ;;
  compile)
    test -f "$BASE/batches/cases.txt"
    if [ -n "$(find "$RESULT" -name sim.log -print -quit)" ]; then
        echo "Existing simulation evidence preserved; do not recompile this run."; exit 1
    fi
    sha256sum -c "$BASE/baseline_rtl.sha256"
    diff -u <(awk '{print $2}' "$BASE/baseline_rtl.sha256" | sort) <(printf '%s\n' ./rtl/pkg/*.sv ./rtl/*.sv | sort)
    python3 "$BASE/audit_wait.py" plan
    # Compile original RTL including real RAM; only test top is elaborated.
    printf '%s\n' "$ROOT"/rtl/pkg/*.sv "$ROOT"/rtl/*.sv "$BASE"/wait_ram.sv \
      "$BASE"/wait_rom.sv "$BASE"/wait_top.sv "$BASE"/tb_apb_wait_uvm.sv > "$BUILD/files.f"
    sha256sum ./rtl/pkg/*.sv ./rtl/*.sv ./apb_wait/*.sv ./apb_wait/gen_wait.c \
      ./apb_wait/audit_wait.py ./apb_wait/run_wait.sh ./apb_wait/batches/* > "$BUILD/build_inputs.sha256"
    (cd "$BUILD"; vcs -full64 -sverilog -timescale=1ns/1ps -debug_access+all -kdb -lca \
      -ntb_opts uvm-1.2 -f "$BUILD/files.f" -top tb_apb_wait_uvm \
      -l "$BUILD/comp.log" -Mdir="$BUILD/csrc" -o "$BUILD/wait_simv")
    ;;
  all)
    test -x "$BUILD/wait_simv"
    sha256sum -c "$BUILD/build_inputs.sha256" >/dev/null
    mkdir "$BASE/.run_lock" || { echo "Already running or stale lock."; exit 1; }
    trap 'rmdir "$BASE/.run_lock"' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    sha256sum "$BUILD/wait_simv" > "$BUILD/simv.sha256"
    for delay in 0 1 3 8; do
      rd="$RESULT/$(printf 'wait_%02d' "$delay")"; mkdir -p "$rd"
      if [ -e "$rd/sim.log" ]; then echo "Existing $rd preserved"; continue; fi
      echo "WAIT=$delay"
      if (cd "$rd"; "$BUILD/wait_simv" "+PLAN=$BASE/batches/cases.txt" "+WAIT_ROM=$BASE/batches/rom.hex" \
          "+WAIT=$delay" "+FSDB=$rd/wave.fsdb" -l "$rd/sim.log") > "$rd/console.log" 2>&1; then rc=0; else rc=$?; fi
      printf '%s\n' "$rc" > "$rd/run_status"
      grep -E '^(CASE_RESULT|CASE_TIMEOUT|BATCH_SUMMARY|BATCH_APB)' "$rd/sim.log" || true
    done
    python3 "$BASE/audit_wait.py" report
    ;;
  report)
    python3 "$BASE/audit_wait.py" report
    ;;
  pack)
    out="$ROOT/apb_wait_result_$(date +%Y%m%d_%H%M%S).zip"
    python3 - "$out" "$BASE" <<'PY'
from pathlib import Path
import sys,zipfile
out,base=map(Path,sys.argv[1:])
with zipfile.ZipFile(out,"w",zipfile.ZIP_DEFLATED) as z:
    for sub in ("batches","reports","results","build"):
        for p in (base/sub).rglob("*"):
            if p.is_file() and (p.suffix in (".hex",".txt",".csv",".json",".log",".sha256",".f") or p.name=="run_status"):
                if sub=="build" and p.parent != base/"build": continue
                z.write(p,p.relative_to(base.parent))
    p=base/"baseline_rtl.sha256";z.write(p,p.relative_to(base.parent))
print(out)
PY
    ;;
  *) echo "bash apb_wait/run_wait.sh {prepare|compile|all|report|pack}";;
esac

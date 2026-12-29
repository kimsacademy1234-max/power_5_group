#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"; BASE="$ROOT/apb_reset"; BUILD="$BASE/build"; RESULT="$BASE/results"
mkdir -p "$BASE/batches" "$BUILD" "$RESULT" "$BASE/reports"
case "${1:-help}" in
  prepare)
    if [ -e "$BASE/batches/SW.hex" ] || [ -e "$BASE/batches/LW.hex" ]; then
      python3 "$BASE/audit_reset.py" plan; exit
    fi
    gcc -std=c11 -Wall -Wextra -Werror -O2 "$BASE/gen_reset.c" -o "$BUILD/gen_reset"
    for mode in SW LW; do "$BUILD/gen_reset" "$mode" "$BASE/batches/$mode.hex"; done
    python3 "$BASE/audit_reset.py" plan
    ;;
  compile)
    sha256sum -c "$BASE/baseline_rtl.sha256"
    sha256sum -c "$BASE/verified_wait_adapter.sha256"
    diff -u <(awk '{print $2}' "$BASE/baseline_rtl.sha256"|sort) <(printf '%s\n' ./rtl/pkg/*.sv ./rtl/*.sv|sort)
    if [ -n "$(find "$RESULT" -name sim.log -print -quit)" ]; then echo "Existing results preserved."; exit 1; fi
    python3 "$BASE/audit_reset.py" plan
    printf '%s\n' "$ROOT"/rtl/pkg/*.sv "$ROOT"/rtl/*.sv "$ROOT"/apb_wait/wait_ram.sv \
      "$ROOT"/apb_wait/wait_rom.sv "$ROOT"/apb_wait/wait_top.sv "$BASE"/tb_apb_reset_uvm.sv > "$BUILD/files.f"
    sha256sum ./rtl/pkg/*.sv ./rtl/*.sv ./apb_wait/wait_ram.sv ./apb_wait/wait_rom.sv ./apb_wait/wait_top.sv \
      ./apb_reset/*.sv ./apb_reset/gen_reset.c ./apb_reset/audit_reset.py ./apb_reset/run_reset.sh ./apb_reset/batches/* > "$BUILD/build_inputs.sha256"
    (cd "$BUILD"; vcs -full64 -sverilog -timescale=1ns/1ps -debug_access+all -kdb -lca \
      -ntb_opts uvm-1.2 -f "$BUILD/files.f" -top tb_apb_reset_uvm -l "$BUILD/comp.log" -Mdir="$BUILD/csrc" -o "$BUILD/reset_simv")
    ;;
  all)
    test -x "$BUILD/reset_simv"; sha256sum -c "$BUILD/build_inputs.sha256" >/dev/null
    mkdir "$BASE/.run_lock" || { echo "Already running or stale lock"; exit 1; }
    trap 'rmdir "$BASE/.run_lock"' EXIT
    sha256sum "$BUILD/reset_simv" > "$BUILD/simv.sha256"
    for mode in 0 1; do
      name=SW; if [ "$mode" = 1 ]; then name=LW; fi
      for phase in 0 1; do
        ph=SETUP; if [ "$phase" = 1 ]; then ph=ACCESS_WAIT; fi
        rd="$RESULT/${name}_${ph}"; mkdir -p "$rd"
        if [ -e "$rd/sim.log" ]; then echo "Preserved $rd"; continue; fi
        if (cd "$rd"; "$BUILD/reset_simv" "+WAIT_ROM=$BASE/batches/$name.hex" "+WAIT=3" "+MODE=$mode" "+PHASE=$phase" \
              "+FSDB=$rd/wave.fsdb" -l "$rd/sim.log") > "$rd/console.log" 2>&1; then rc=0; else rc=$?; fi
        printf '%s\n' "$rc" > "$rd/run_status"
        grep -E '^RESET_(CHECK|SUMMARY)' "$rd/sim.log" || true
      done
    done
    python3 "$BASE/audit_reset.py" report
    ;;
  report) python3 "$BASE/audit_reset.py" report;;
  pack)
    out="$ROOT/apb_reset_result_$(date +%Y%m%d_%H%M%S).zip"
    python3 - "$out" "$BASE" <<'PY'
import sys,zipfile
from pathlib import Path
out,base=map(Path,sys.argv[1:])
with zipfile.ZipFile(out,"w",zipfile.ZIP_DEFLATED) as z:
    for sub in ("batches","reports","results","build"):
        for p in (base/sub).rglob("*"):
            if p.is_file() and (p.suffix in (".hex",".txt",".csv",".json",".log",".sha256",".f") or p.name=="run_status"):
                if sub=="build" and p.parent!=base/"build":continue
                z.write(p,p.relative_to(base.parent))
    for name in ("baseline_rtl.sha256","verified_wait_adapter.sha256"):
        p=base/name;z.write(p,p.relative_to(base.parent))
print(out)
PY
    ;;
  *) echo "bash apb_reset/run_reset.sh {prepare|compile|all|report|pack}";;
esac

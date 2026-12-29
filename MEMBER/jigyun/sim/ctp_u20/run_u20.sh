#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"; BASE="$ROOT/ctp_u20"; FULL="$ROOT/ctp_full"
ROM="$ROOT/rtl/rv32i_instr.rom"
mkdir -p "$BASE/build" "$BASE/results" "$BASE/reports"
case "${1:-help}" in
  prepare)
    if [ -e "$BASE/batches" ]; then echo "Existing batches preserved."; exit 0; fi
    gcc -std=c11 -Wall -Wextra -Werror -O2 "$BASE/gen_u20.c" -o "$BASE/build/gen_u20"
    mkdir "$BASE/batches"
    "$BASE/build/gen_u20" "$BASE/batches/rom.hex" "$BASE/batches/cases.txt"
    python3 "$BASE/audit_u20.py" plan
    ;;
  run)
    test -x "$FULL/build/ctp_simv"
    test -f "$ROM"
    python3 "$BASE/audit_u20.py" plan
    if [ -e "$BASE/results/sim.log" ]; then echo "Existing results preserved."; exit 1; fi
    # Same tested input hash list + same baseline build, with no new compile.
    cmp "$BASE/baseline_build_inputs.sha256" "$FULL/build/build_inputs.sha256"
    sha256sum -c "$FULL/build/build_inputs.sha256" >/dev/null
    mkdir "$FULL/.run_lock" || { echo "Baseline ROM in use or stale lock; do not run concurrently."; exit 1; }
    tmp=$(mktemp -d "$BASE/rom_backup.XXXXXX")
    cp -p "$ROM" "$tmp/rv32i_instr.rom"
    cleanup() {
      if cp -p "$tmp/rv32i_instr.rom" "$ROM" && cmp -s "$tmp/rv32i_instr.rom" "$ROM"; then
        rm -rf "$tmp"; rmdir "$FULL/.run_lock"; echo "Original ROM restored."
      else echo "ROM restoration failed; backup at $tmp. Do not delete it." >&2; return 1; fi
    }
    trap cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    cp "$BASE/batches/rom.hex" "$ROM"
    cmp "$BASE/batches/rom.hex" "$ROM"
    sha256sum "$FULL/build/ctp_simv" "$BASE/batches/rom.hex" "$BASE/batches/cases.txt" > "$BASE/build/run_inputs.sha256"
    if "$FULL/build/ctp_simv" "+PLAN=$BASE/batches/cases.txt" "+FSDB=$BASE/results/wave.fsdb" -l "$BASE/results/sim.log" > "$BASE/results/console.log" 2>&1; then rc=0; else rc=$?; fi
    printf '%s\n' "$rc" > "$BASE/results/run_status"
    grep -E '^(CASE_RESULT|CASE_TIMEOUT|BATCH_SUMMARY|BATCH_APB)' "$BASE/results/sim.log" || true
    python3 "$BASE/audit_u20.py" report
    ;;
  pack)
    out="$ROOT/ctp_u20_result_$(date +%Y%m%d_%H%M%S).zip"
    python3 - "$out" "$BASE" <<'PY'
from pathlib import Path
import sys,zipfile
out,base=map(Path,sys.argv[1:])
with zipfile.ZipFile(out,"w",zipfile.ZIP_DEFLATED) as z:
    for sub in ("batches","build","reports","results"):
        for p in (base/sub).rglob("*"):
            if p.is_file() and (p.suffix in (".hex",".txt",".json",".csv",".log",".sha256",".vcd") or p.name=="run_status"):
                z.write(p,p.relative_to(base.parent))
    p=base/"baseline_build_inputs.sha256";z.write(p,p.relative_to(base.parent))
print(out)
PY
    ;;
  *) echo "bash ctp_u20/run_u20.sh {prepare|run|pack}";;
esac

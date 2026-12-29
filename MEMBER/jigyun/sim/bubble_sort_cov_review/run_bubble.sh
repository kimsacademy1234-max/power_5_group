#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"; BASE="$ROOT/bubble_sort_cov_review"; BUILD="$BASE/build"; RESULT="$BASE/results"
mkdir -p "$RESULT" "$BASE/reports"

check_prepared() {
    sha256sum -c --quiet "$BUILD/prepared.sha256"
}
check_rtl() {
    sha256sum -c "$BASE/baseline_rtl.sha256"
    diff -u <(awk '{print $2}' "$BASE/baseline_rtl.sha256"|sort) \
            <(printf '%s\n' ./rtl/pkg/*.sv ./rtl/*.sv|sort)
}
prepare() {
    check_prepared
    # No GCC, RISC-V compiler or external site. Verify prebuilt ROMs only.
    python3 "$BASE/tools/verify_rom.py" | tee "$BUILD/prepare_check.log"
    echo 'PREPARED: 7 ROMs ready for VCS (not DUT PASS).'
}
compile() {
    check_prepared
    check_rtl
    if find "$RESULT" -name sim.log -print -quit | grep -q .; then
        echo "Existing simulation results preserved. Use a fresh stage copy to rebuild."; exit 1
    fi
    printf '%s\n' "$ROOT"/rtl/pkg/*.sv "$ROOT"/rtl/*.sv "$BASE/tb_bubble_uvm.sv" > "$BUILD/files.f"
    sha256sum ./rtl/pkg/*.sv ./rtl/*.sv bubble_sort_cov_review/tb_bubble_uvm.sv \
        bubble_sort_cov_review/baseline_rtl.sha256 bubble_sort_cov_review/build/prepared.sha256 > "$BUILD/build_inputs.sha256"
    (cd "$BUILD"; vcs -full64 -sverilog -timescale=1ns/1ps -debug_access+all -kdb -lca \
        -ntb_opts uvm-1.2 -f "$BUILD/files.f" -top tb_bubble_uvm -l "$BUILD/comp.log" \
        -Mdir="$BUILD/csrc" -o "$BUILD/bubble_simv")
    sha256sum "$BUILD/bubble_simv" > "$BUILD/simv.sha256"
}
run_all() {
    if [[ ! -x "$BUILD/bubble_simv" ]]; then
        echo 'No VCS executable. Run compile first.' >&2; exit 1
    fi
    check_prepared
    sha256sum -c --quiet "$BUILD/build_inputs.sha256"
    sha256sum -c --quiet "$BUILD/simv.sha256"
    mkdir "$BASE/.run_lock" || { echo "Already running or stale lock"; exit 1; }
    trap 'rmdir "$BASE/.run_lock"' EXIT
    for id in {1..7}; do
        rd="$RESULT/case$id"; mkdir -p "$rd/rtl"
        if [[ -e "$rd/sim.log" ]]; then echo "Preserved $rd"; continue; fi
        # Use the original RTL readmemh path, isolated under each case directory.
        # No file in the real rtl/ tree or original Makefile is touched.
        cp "$BUILD/case$id/rv32i_instr.rom" "$rd/rtl/rv32i_instr.rom"
        fsdb=()
        if [[ "$id" == 1 || "$id" == 7 || "${DUMP_ALL:-0}" == 1 ]]; then fsdb=("+FSDB=$rd/wave.fsdb"); fi
        if (cd "$rd"; "$BUILD/bubble_simv" "+CASE_ID=$id" "+PLAN=$BASE/plans/case$id.txt" \
            "${fsdb[@]}" -l "$rd/sim.log") > "$rd/console.log" 2>&1; then rc=0; else rc=$?; fi
        printf '%s\n' "$rc" > "$rd/run_status"
        grep '^BUBBLE_SUMMARY' "$rd/sim.log" || true
    done
    functional_rc=0; native_rc=0
    python3 "$BASE/tools/report.py" "$BASE" || functional_rc=$?
    python3 "$BASE/tools/native_review.py" "$BASE" || native_rc=$?
    if [[ "$functional_rc" != 0 || "$native_rc" != 0 ]]; then return 1; fi
}
pack() {
    out="$ROOT/bubble_sort_cov_review_result_$(date +%Y%m%d_%H%M%S).zip"
    python3 - "$out" "$BASE" <<'PY'
import sys,zipfile
from pathlib import Path
out,base=map(Path,sys.argv[1:])
with zipfile.ZipFile(out,"x",zipfile.ZIP_DEFLATED) as z:
    for sub in ("plans","reports","results","build","tools"):
        for p in (base/sub).rglob("*"):
            if not p.is_file(): continue
            if sub=="build" and not (p.parent==base/"build" or p.parent.name in {f"case{i}" for i in range(1,8)}): continue
            if p.suffix not in (".rom",".S",".lst",".txt",".tsv",".csv",".json",".log",".sha256",".f",".py",".c") and p.name!="run_status": continue
            z.write(p,p.relative_to(base.parent))
    for name in ("main.c","ram_hal.c","ram_hal.h","bubble_rv32i.S","run_bubble.sh","tb_bubble_uvm.sv","baseline_rtl.sha256","HOST_CHECK.log","MODEL_CHECK.log","README.md","baseline_functional.json"):
        p=base/name; z.write(p,p.relative_to(base.parent))
print(out)
PY
}
case "${1:-help}" in
    prepare) prepare;;
    compile) compile;;
    all) run_all;;
    report) python3 "$BASE/tools/report.py" "$BASE"; python3 "$BASE/tools/native_review.py" "$BASE";;
    pack) pack;;
    run)
        bash "$BASE/run_bubble.sh" prepare
        bash "$BASE/run_bubble.sh" compile
        rc=0; bash "$BASE/run_bubble.sh" all || rc=$?
        bash "$BASE/run_bubble.sh" pack
        exit "$rc"
        ;;
    *) echo "bash bubble_sort_cov_review/run_bubble.sh {run|prepare|compile|all|report|pack}";;
esac

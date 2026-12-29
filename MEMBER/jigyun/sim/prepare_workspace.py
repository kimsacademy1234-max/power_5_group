#!/usr/bin/env python3
"""Create an isolated working copy for the original 2026-12-26 VCS scripts.

No simulator is launched; no file in the repository is written. The destination
must not exist and must be outside the checkout (or the standalone jigyun folder).
"""
from pathlib import Path, PurePosixPath
import argparse, hashlib, shutil, sys, tempfile, zipfile

SIM = Path(__file__).resolve().parent
JIGYUN = SIM.parent
SUITES = ("ctp_full", "ctp_long", "ctp_u20", "apb_wait", "apb_reset", "bubble_sort_cov_review")
def digest(p):
    with p.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest() if hasattr(hashlib, "file_digest") else hashlib.sha256(f.read()).hexdigest()
def within(p, root):
    return p == root or root in p.parents
def clean_rel(name):
    p = PurePosixPath(name)
    if p.is_absolute() or ".." in p.parts or "\\" in name:
        raise ValueError(f"Unsafe path: {name}")
    return Path(*p.parts)
def check_manifest(base):
    manifest = base / "SHA256SUMS.txt"
    tracked = set()
    for line in manifest.read_text(encoding="utf-8").splitlines():
        if not line.strip(): continue
        h, n = line.split(maxsplit=1)
        rel = clean_rel(n)
        p = base / rel
        if p.is_symlink() or not p.is_file() or not within(p.resolve(), base.resolve()) or digest(p) != h:
            raise RuntimeError(f"Integrity failure: {base.name}/{n}")
        tracked.add(rel.as_posix())
    actual = {p.relative_to(base).as_posix() for p in base.rglob("*") if p.is_file() and p != manifest}
    if tracked != actual:
        raise RuntimeError(f"Unexpected/missing package files under {base.name}: {sorted(tracked ^ actual)}")
    return len(tracked)

# Only in the newly created workspace, match the U20 previous-build manifest by
# stage-relative paths, not the original center-PC absolute path strings.
COMPARE = """#!/usr/bin/env python3
from pathlib import Path
import sys
root=Path(sys.argv[3]).resolve()
def read_manifest(path):
    out={}
    for l in Path(path).read_text().splitlines():
        if not l.strip(): continue
        digest, n=l.split(maxsplit=1)
        p=Path(n)
        p=(p if p.is_absolute() else root/p).resolve()
        if root not in p.parents: raise SystemExit('Build manifest path escapes stage: '+str(p))
        k=p.relative_to(root).as_posix()
        if k in out: raise SystemExit('Duplicate build manifest path: '+k)
        out[k]=digest
    return out
if read_manifest(sys.argv[1])!=read_manifest(sys.argv[2]):
    raise SystemExit('U20 baseline input digests differ; do not run.')
print('U20 baseline manifest digests and relative paths matched.')
"""
def stage(dst):
    if dst.exists() or dst.is_symlink(): raise FileExistsError(dst)
    bound = next((p for p in JIGYUN.parents if (p / ".git").exists()), JIGYUN)
    # Downloads of a repository ZIP have MEMBER/jigyun but no .git.
    if bound == JIGYUN and JIGYUN.parent.name == "MEMBER":
        bound = JIGYUN.parent.parent
    if within(dst, bound): raise RuntimeError(f"Destination must be outside {bound}")
    dst.mkdir(parents=True, exist_ok=False)
    shutil.copytree(JIGYUN / "rtl" / "rtl", dst / "rtl")
    for suite in SUITES:
        shutil.copytree(SIM / suite, dst / suite)
    with zipfile.ZipFile(SIM / "stage_support.zip") as z:
        for info in z.infolist():
            if info.is_dir(): continue
            rel = clean_rel(info.filename)
            if rel.parts[0] not in SUITES: raise RuntimeError(f"Unexpected support path {rel}")
            p = dst / rel; b = z.read(info)
            if p.exists():
                if p.read_bytes()!=b: raise RuntimeError(f"Conflicting support file {rel}")
            else:
                p.parent.mkdir(parents=True,exist_ok=True)
                p.write_bytes(b)
    # The checked-in original run_u20.sh is never edited.
    runner = dst / "ctp_u20" / "run_u20.sh"
    old = '    cmp "$BASE/baseline_build_inputs.sha256" "$FULL/build/build_inputs.sha256"'
    new = '    python3 "$ROOT/compare_baseline.py" "$BASE/baseline_build_inputs.sha256" "$FULL/build/build_inputs.sha256" "$ROOT"'
    src = runner.read_text(encoding="utf-8")
    if src.count(old)!=1: raise RuntimeError("U20 expected original manifest comparison not found")
    runner.write_text(src.replace(old,new), encoding="utf-8")
    (dst / "compare_baseline.py").write_text(COMPARE, encoding="utf-8")
    (dst / "STAGE_NOTE.txt").write_text(
        "Isolated copy. No VCS run performed by prepare_workspace.py.\n"
        "Only the stage's U20 path comparison was adapted; RTL, C generators and all SV testbenches are unchanged.\n",
        encoding="utf-8")
    print(f"Isolated stage created: {dst}")
def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--dest", type=Path, help="new absolute or relative workspace path outside checkout")
    ap.add_argument("--check-only", action="store_true", help="verify both folder manifests, no writes")
    args=ap.parse_args()
    n1=check_manifest(JIGYUN / "rtl");n2=check_manifest(SIM)
    print(f"SHA256 package integrity: rtl {n1}/{n1}, sim {n2}/{n2}")
    if args.check_only: return
    if args.dest is None: ap.error("--dest required unless --check-only")
    stage(args.dest.expanduser().resolve())
if __name__ == "__main__": main()

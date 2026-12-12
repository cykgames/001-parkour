"""Review-fix regression tests for 001-parkour (static source assertions).

R1 code review found: _strip_width returns fractional widths (base+1.5,
base-1.2) but the voxel mesher truncates with int(sz.x / VOXEL), so 0.5-0.8 m
of top face is never drawn while collision stays full-width -> invisible but
solid floor. Fix: snap strip widths to whole VOXELs.

R2 review found the original assertions were hollow: `"snappedf" in r and
"VOXEL" in r` would still pass a fractional floor like maxf(2.5, ...) (the
FROST truncation bug recurring) or a wrong snap step like snappedf(x, 0.5).
These tests now pin the two real invariants:
  1. every snappedf() step argument is VOXEL (whole-voxel snapping), and
  2. every maxf() floor literal is a whole number (a multiple of VOXEL=1.0),
     so no fractional width can survive into the mesher.

Run: python tools/test_reviewfix.py   (exit 0 = all pass)
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SRC = (ROOT / "LevelGen.gd").read_text(encoding="utf-8")

fails = []


def check(name, ok, detail=""):
    print(("PASS " if ok else "FAIL ") + name + ((" -- " + detail) if detail else ""))
    if not ok:
        fails.append(name)


# Extract the _strip_width function body.
m = re.search(r"func _strip_width\(.*?\n(.*?)(?=\nfunc |\Z)", SRC, re.S)
check("_strip_width exists", m is not None)
body = m.group(1) if m else ""

returns = re.findall(r"return (.+)", body)
check("_strip_width has returns", len(returns) >= 2, str(returns))

# Invariant 1: every snappedf() step argument must be VOXEL.
steps = re.findall(r"snappedf\([^,]+,\s*([A-Za-z0-9_.]+)\s*\)", body)
check("snappedf calls present", len(steps) >= 2, str(steps))
for s in steps:
    check("snap step is VOXEL (got %s)" % s, s == "VOXEL")

# Invariant 2: every maxf() floor literal must be a whole number (multiple of
# VOXEL=1.0). A fractional floor (e.g. 2.5) would reintroduce the truncation
# bug for the narrowest strip.
floors = re.findall(r"maxf\(\s*([0-9]+(?:\.[0-9]+)?)\s*,", body)
check("maxf floor present", len(floors) >= 1, str(floors))
for f in floors:
    val = float(f)
    check("floor %s is a whole VOXEL multiple" % f, abs(val - round(val)) < 1e-9)

# The mesher still truncates; widths must therefore be whole numbers.
check("mesher truncation unchanged (int(sz.x / VOXEL))",
      "int(sz.x / VOXEL)" in SRC)

n_checks = len(returns) + len(steps) + len(floors) + 2
print("RESULT=%s fails=%d/%d" % ("PASS" if not fails else "FAIL", len(fails), n_checks))
sys.exit(0 if not fails else 1)
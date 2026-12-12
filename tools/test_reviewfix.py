"""Review-fix regression tests for 001-parkour (static source assertions).

R1 code review found: _strip_width returns fractional widths (base+1.5,
base-1.2) but the voxel mesher truncates with int(sz.x / VOXEL), so 0.5-0.8 m
of top face is never drawn while collision stays full-width -> invisible but
solid floor. Fix: snap strip widths to whole VOXELs.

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

# Every return inside _strip_width must be snapped to VOXEL (or be `base`,
# which is cfg["width"], a whole number by construction).
returns = re.findall(r"return (.+)", body)
check("_strip_width has returns", len(returns) >= 2, str(returns))
for r in returns:
    r = r.strip()
    if r == "base":
        continue
    ok = "snappedf" in r and "VOXEL" in r
    check("return snapped to VOXEL: %s" % r, ok)

# The mesher still truncates; widths must therefore be whole numbers.
check("mesher truncation unchanged (int(sz.x / VOXEL))",
      "int(sz.x / VOXEL)" in SRC)

print("RESULT=%s fails=%d/%d" % ("PASS" if not fails else "FAIL", len(fails), len(returns) + 2))
sys.exit(0 if not fails else 1)
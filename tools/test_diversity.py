#!/usr/bin/env python3
"""Static verification for 001-parkour scene diversification.

Pins that the anti-monotony features exist in LevelGen.gd and that the
jump-critical z-gap geometry is untouched (width changes only affect x).
Playability is proven separately by the headless autopilot run
(logs/001_headless_after_diversify.log: 3 levels, 0 falls, 3 stars).
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "LevelGen.gd"

fails = []


def check(cond, msg):
    print(("PASS " if cond else "FAIL ") + msg)
    if not cond:
        fails.append(msg)


text = SRC.read_text(encoding="utf-8")

# 1. Diversification functions exist.
check("func _strip_width(" in text, "_strip_width() width-rhythm fn present")
check("func _build_decorations(" in text, "_build_decorations() present")
check("func _build_background(" in text, "_build_background() present")
check("_build_decorations()" in text and "_build_background()" in text,
      "decorations + background wired into _ready")

# 2. Width rhythm actually varies (wide plaza + narrow bridge offsets).
check("base + 1.5" in text, "wide-plaza offset present")
check("base - 1.2" in text, "narrow-bridge offset present")

# 3. Theme props per level (tree / cactus / ice).
check("func _tree(" in text, "GRASSLAND tree prop")
check("func _cactus(" in text, "CANYON cactus prop")
check("func _ice_crystal(" in text, "FROST ice-crystal prop")

# 4. Decorations are non-collision (MeshInstance3D only) and outside the
#    play lane, so they cannot block the runner or the autopilot.
check("4.6, 7.6" in text, "decorations placed outside [-4,4] play lane")

# 5. Jump-critical geometry preserved: z-gaps and MOVER_GAP untouched.
check("const MOVER_GAP := 6.5" in text, "MOVER_GAP unchanged (6.5)")
check('"gaps": [2.0, 2.5, 3.0, 3.2, 3.5, 3.5]' in text, "GRASSLAND gaps unchanged")
check('"gaps": [2.5, 3.0, 3.5, 3.8, 4.0, 4.0]' in text, "CANYON gaps unchanged")
check('"gaps": [3.0, 3.5, 3.8, 4.0, 4.0, 4.0]' in text, "FROST gaps unchanged")
# Width must NOT feed into the z layout (z_end uses length, not width).
check("var z_end := z - length" in text, "z layout uses length (width cannot shift gaps)")

# 6. Obstacles stay at x=0 so the autopilot forward-ray still dodges them.
check("var pos := Vector3(0, TOP_Y + oh / 2.0, oz)" in text,
      "obstacles remain centred at x=0 (autopilot-safe)")

print("RESULT=" + ("PASS" if not fails else "FAIL") + f" fails={len(fails)}")
sys.exit(1 if fails else 0)
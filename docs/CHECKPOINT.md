# 001-parkour DEV CHECKPOINT

## Camera orbit drag (2026-12-12)

- Feature (user request): drag on the right half of the screen orbits the
  camera around the player — horizontal = yaw (drag distance = turn amount),
  vertical = pitch (final pitch clamped 10°–80°, never under the ground,
  never over the top). Angles persist after release (no auto-recenter).
  The top-right view button still cycles presets (TOP→6H→5H→7H); pressing it
  resets manual angles (preset overrides manual — expected).
- Touch routing: HUD._unhandled_input grabs the joystick first; only presses
  that miss the joystick zone AND land on the right half start an orbit; the
  first finger on the right half owns it (multi-touch safe). Joystick-zone
  touches never enter camera logic.
- Files: CameraRig.gd (orbit state + orbit_press/drag/release/can_start/
  touch_index + _apply_orbit spherical re-expression; cycle_view resets
  orbit), HUD.gd (_cam_rig() helper + orbit routing in _unhandled_input),
  tools/test_camera_orbit.py (static test, 23 assertions).
- Tests: RED 19/23 FAIL on unmodified source → GREEN 23/23.
  Logs: D:\cykagent-artifacts\games_camdrag_20261212\logs\RED_all.log /
  GREEN_all.log.
- BUILD_UNVERIFIED: no Godot toolchain on this machine — GDScript changes
  statically verified only; no compile/export/on-device test performed.
- Note: auto-run movement is world-axis fixed, so orbiting is visual only.
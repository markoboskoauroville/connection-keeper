#!/usr/bin/env python3
"""The resting menu-bar speed numbers are drawn in the kit orange #e9853b (Marko, 26.12.2026, v104).
Asks a built app (default: build; or give the .app path) for a pixel of the numbers as it really draws them.
Starts nothing else: no window, no status item, no network. Never runs a build without the flag (that would start the app)."""
import pathlib, subprocess, sys
NAME = "Network Aggregate Connection Keeper (Mantra)"
app = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parent.parent / "build" / (NAME + ".app")
exe = app / "Contents/MacOS/Connection Keeper"
if not exe.exists() or b"--print-bar-colour" not in exe.read_bytes():
    sys.exit(f"FAIL: {app} is missing or has no --print-bar-colour (built before v104); not started")
r = subprocess.run([str(exe), "--print-bar-colour"], capture_output=True, text=True, timeout=15)
got = r.stdout.strip()
if r.returncode != 0 or got != "#e9853b":
    sys.exit(f"FAIL: resting menu-bar colour is {got or r.stderr.strip()!r} (exit {r.returncode}), wanted #e9853b")
print("PASS: resting menu-bar colour #e9853b")

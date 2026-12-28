#!/usr/bin/env python3
"""The app's version, one step up: 1.97 (434) -> 1.98 (435). Run once before each release's commit.

The first number goes up one step each release (1.98, 1.99, 2.0, 2.1 …); the one in brackets is the number of the commit it's released with
(git), and always goes up. Every target gets the same one (iOS wants the app and what's inside it to match).
"""
import pathlib, re, subprocess
here = pathlib.Path(__file__).resolve().parent.parent
p = here / "FangfangCards.xcodeproj/project.pbxproj"
s = p.read_text(encoding="utf8")
old = re.search(r"MARKETING_VERSION = ([\d.]+);", s).group(1)
build = int(re.search(r"CURRENT_PROJECT_VERSION = (\d+);", s).group(1))
major, minor = old.split(".")[:2]
new = f"{int(major) + 1}.0" if int(minor) >= 99 else f"{major}.{int(minor) + 1}"
count = int(subprocess.run(["git", "-C", str(here), "rev-list", "--count", "HEAD"], capture_output=True, text=True, check=True).stdout)
build = max(build, count) + 1
s, a = re.subn(r"MARKETING_VERSION = [\d.]+;", f"MARKETING_VERSION = {new};", s)
s, b = re.subn(r"CURRENT_PROJECT_VERSION = \d+;", f"CURRENT_PROJECT_VERSION = {build};", s)
assert a == b == 6, (a, b)
p.write_text(s, encoding="utf8")
print(f"{new} ({build})")

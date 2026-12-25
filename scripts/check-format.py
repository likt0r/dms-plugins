#!/usr/bin/env python3
"""Whitespace hygiene for every tracked text file.

The repo has no code formatter on purpose: QML, Python and JSON are laid out
by hand, and a formatter run would rewrite most files at once. What is checked
instead holds for every file today and keeps diffs clean: LF line endings, no
trailing whitespace, exactly one final newline, no tabs in YAML.

Captured fixtures (tests/fixtures/) are copies of real pages and stay as
they were fetched.

Run: python3 scripts/check-format.py [--fix]
"""

import subprocess
import sys

SKIP_PARTS = ("/fixtures/",)
BINARY_SUFFIXES = (".jpg", ".jpeg", ".png", ".gif", ".ico", ".woff", ".woff2", ".ttf")


def tracked_files():
    out = subprocess.run(
        ["git", "ls-files", "-z"], check=True, capture_output=True
    ).stdout.decode()
    return [p for p in out.split("\0") if p]


def problems_in(path, data):
    if b"\0" in data:
        return []  # binary
    found = []
    if b"\r\n" in data:
        found.append("CRLF line endings")
    text = data.decode("utf-8", errors="replace")
    for number, line in enumerate(text.split("\n"), 1):
        if line != line.rstrip(" \t\r"):
            found.append(f"line {number}: trailing whitespace")
        if path.endswith((".yml", ".yaml")) and "\t" in line:
            found.append(f"line {number}: tab in YAML")
    if data and not data.endswith(b"\n"):
        found.append("no newline at end of file")
    elif data.endswith(b"\n\n"):
        found.append("blank lines at end of file")
    return found


def fixed(data):
    text = data.decode("utf-8").replace("\r\n", "\n")
    lines = [line.rstrip(" \t") for line in text.split("\n")]
    return ("\n".join(lines).rstrip("\n") + "\n").encode()


def main():
    fix = "--fix" in sys.argv[1:]
    failed = 0
    for path in tracked_files():
        if path.lower().endswith(BINARY_SUFFIXES) or any(s in "/" + path for s in SKIP_PARTS):
            continue
        with open(path, "rb") as fh:
            data = fh.read()
        found = problems_in(path, data)
        if not found:
            continue
        if fix:
            with open(path, "wb") as fh:
                fh.write(fixed(data))
            print(f"fixed {path}")
            continue
        failed += 1
        for problem in found[:5]:
            print(f"{path}: {problem}")
    if failed:
        print(f"\n{failed} file(s) need fixing: python3 scripts/check-format.py --fix")
        return 1
    print("format ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())

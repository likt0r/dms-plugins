#!/usr/bin/env python3
"""Parse every JavaScript file the widgets import with Qt's own engine (V4).

Node and ESLint accept syntax that QML does not -- an optional catch binding
(`catch {}`) is a syntax error in V4 -- and such a file only fails when DMS
loads the widget. QJSEngine from PySide6 is the same engine Quickshell runs.
The source is wrapped in a function expression that is never called, so it
is parsed, not executed.

Run: python3 scripts/check-qml-js.py   (needs requirements-dev.txt)
"""

import re
import subprocess
import sys

from PySide6.QtCore import QCoreApplication
from PySide6.QtQml import QJSEngine


def qml_imported_js():
    """JS files named in an `import "x.js"` of a tracked QML file."""
    qml = subprocess.run(["git", "ls-files", "*.qml"], check=True, capture_output=True,
                         text=True).stdout.split()
    found = set()
    for path in qml:
        directory = path.rsplit("/", 1)[0] if "/" in path else "."
        with open(path, encoding="utf-8") as fh:
            for name in re.findall(r'^\s*import\s+"([^"]+\.js)"', fh.read(), re.M):
                found.add(f"{directory}/{name}")
    return sorted(found)


def main():
    app = QCoreApplication(sys.argv[:1])  # noqa: F841 -- QJSEngine wants an application
    engine = QJSEngine()
    files = qml_imported_js()
    failed = 0
    for path in files:
        with open(path, encoding="utf-8") as fh:
            source = re.sub(r"^\.pragma library[ \t]*$", "", fh.read(), flags=re.M)
        result = engine.evaluate("(function () {\n" + source + "\n})", path, 0)
        if result.isError():
            failed += 1
            line = result.property("lineNumber").toInt() - 1  # wrapper line
            print(f"{path}:{line}: {result.toString()}")
    if failed:
        return 1
    print(f"qml javascript ok ({len(files)} files parsed by QJSEngine)")
    return 0


if __name__ == "__main__":
    sys.exit(main())

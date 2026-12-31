#!/bin/bash
cd "$(dirname "$0")" || exit 1
PYTHON="/opt/homebrew/Cellar/python@3.14/3.14.7/Frameworks/Python.framework/Versions/3.14/Resources/Python.app/Contents/MacOS/Python"
if [ ! -x "$PYTHON" ]; then
  PYTHON="/usr/bin/env python3"
fi
exec "$PYTHON" server.py

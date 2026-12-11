#!/usr/bin/env bash
# Run the bundled Python 3.11 with python-chess available. Usage: pyc.sh args...
export PATH=~/tools/oss-cad-suite/bin:$PATH
export PYTHONPATH=~/tools/pylib
exec ~/tools/oss-cad-suite/py3bin/python3 "$@"

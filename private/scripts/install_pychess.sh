#!/usr/bin/env bash
# Install python-chess (pure Python) into ~/tools/pylib without pip.
set -euo pipefail
mkdir -p ~/tools/pylib && cd ~/tools
url=$(curl -s https://pypi.org/pypi/chess/json | python3 -c "import json,sys; d=json.load(sys.stdin); print([u['url'] for u in d['urls'] if u['url'].endswith('.whl')][0])")
echo "URL: $url"
curl -sL -o chess.whl "$url"
python3 -c "import zipfile; zipfile.ZipFile('chess.whl').extractall('pylib')"
rm chess.whl
PYTHONPATH=~/tools/pylib python3 -c "import chess; print('python-chess', chess.__version__)"

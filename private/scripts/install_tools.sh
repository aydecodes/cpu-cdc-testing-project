#!/usr/bin/env bash
# Install OSS CAD Suite (iverilog, yosys, verilator, python3) into ~/tools in WSL, no root needed.
set -euo pipefail
mkdir -p ~/tools && cd ~/tools
if [ ! -x ~/tools/oss-cad-suite/bin/yosys ]; then
  url=$(curl -s https://api.github.com/repos/YosysHQ/oss-cad-suite-build/releases/latest \
        | grep -o 'https://[^"]*oss-cad-suite-linux-x64-[0-9]*\.tgz' | head -1)
  echo "URL: $url"
  curl -sL -o oss.tgz "$url"
  tar xzf oss.tgz
  rm oss.tgz
fi
export PATH=~/tools/oss-cad-suite/bin:$PATH
iverilog -V 2>/dev/null | head -1 || true
yosys -V
which python3
python3 -m pip install --quiet chess || python3 -m pip install --quiet --user chess
python3 -c "import chess; print('python-chess', chess.__version__)"

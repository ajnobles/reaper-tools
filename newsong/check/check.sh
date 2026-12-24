#!/bin/sh
# check.sh - is this macOS or Linux computer ready to run newsong? Reports only; installs nothing.
#
#     sh newsong/check/check.sh
#
# newsong comes in two versions that do the same job; either one is enough:
#   Python (newsong/python/newsong.py) needs Python 3.7 or newer.
#   TypeScript (newsong/ts/cli.ts) needs Node.js 22.18+ on Node 22, 23.6+ on Node 23, or 24+.
# Then each version found runs "--check" to check config.json and its paths.
# check.ps1 does the same on Windows; keep the two in step.

newsong=$(cd "$(dirname "$0")/.." && pwd)   # the newsong folder, one up
failed=0

# version_of PROGRAM ARGS... -> prints "3.13.1", or nothing if missing or broken
version_of() {
    command -v "$1" >/dev/null 2>&1 || return 0
    "$@" 2>/dev/null | grep -o '[0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*' | head -n 1
}
major() { echo "${1%%.*}"; }
minor() { rest=${1#*.}; echo "${rest%%.*}"; }

echo "Programs"

python=""
py_version=$(version_of python3 --version)
if [ -z "$py_version" ]; then
    echo "  missing  Python 3 (only needed for the Python version)"
elif [ "$(major "$py_version")" -lt 3 ] ||
     { [ "$(major "$py_version")" -eq 3 ] && [ "$(minor "$py_version")" -lt 7 ]; }; then
    echo "  too old  Python $py_version (the Python version needs 3.7 or newer)"
else
    echo "  ok       Python $py_version"
    python=python3
fi

# Node.js runs .ts files directly from 22.18 on the 22 line, and from 23.6 on
node=""
node_version=$(version_of node --version)
if [ -z "$node_version" ]; then
    echo "  missing  Node.js (only needed for the TypeScript version)"
else
    maj=$(major "$node_version"); min=$(minor "$node_version")
    if [ "$maj" -ge 24 ] || { [ "$maj" -eq 23 ] && [ "$min" -ge 6 ]; } ||
       { [ "$maj" -eq 22 ] && [ "$min" -ge 18 ]; }; then
        echo "  ok       Node.js $node_version"
        node=node
    else
        echo "  too old  Node.js $node_version (the TypeScript version needs 22.18+ on Node 22, 23.6+ on Node 23, or 24+)"
    fi
fi

if [ -z "$python" ] && [ -z "$node" ]; then
    echo
    echo "Neither version of newsong can run. Install either one:"
    echo "  Python 3.7 or newer   https://www.python.org/downloads/"
    echo "  Node.js 22.18+ on Node 22, 23.6+ on Node 23, or 24+ (the LTS is fine)   https://nodejs.org/"
    exit 1
fi

if [ -n "$python" ]; then
    echo
    echo "Python version (python3 newsong/python/newsong.py)"
    "$python" -B "$newsong/python/newsong.py" --check || failed=1
fi
if [ -n "$node" ]; then
    echo
    echo "TypeScript version (node newsong/ts/cli.ts)"
    "$node" "$newsong/ts/cli.ts" --check || failed=1
fi

echo
if [ "$failed" -ne 0 ]; then
    echo "Fix the problem above, then run this again."
    exit 1
fi
echo "All set."

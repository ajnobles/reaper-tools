#!/bin/sh
# check.sh - is this macOS or Linux computer ready to run newsong? Reports only; installs nothing.
#
#     sh newsong/check/check.sh
#
# newsong comes in two versions that do the same job; either one is enough:
#   Python (newsong/python/newsong.py) needs Python.
#   TypeScript (newsong/ts/cli.ts) needs Node.js.
# The minimum versions are in shared/versions.json.
# Then each version found runs "--check" to check config.json and its paths.
# check.ps1 does the same on Windows; keep the two in step.

newsong=$(cd "$(dirname "$0")/.." && pwd)   # the newsong folder, one up
versions="$(dirname "$newsong")/shared/versions.sh"
failed=0

# version_of PROGRAM ARGS... -> prints "3.13.1", or nothing if missing or broken
version_of() {
    command -v "$1" >/dev/null 2>&1 || return 0
    "$@" 2>/dev/null | grep -o '[0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*' | head -n 1
}
# allowed NAME VERSION: is it new enough?  needs NAME: the minimum, in words
allowed() { sh "$versions" ok newsong "$1" "$2"; }
needs() { sh "$versions" text newsong "$1"; }

echo "Programs"

python=""
py_version=$(version_of python3 --version)
if [ -z "$py_version" ]; then
    echo "  missing  Python 3 (only needed for the Python version)"
elif ! allowed python "$py_version"; then
    echo "  too old  Python $py_version (the Python version needs $(needs python))"
else
    echo "  ok       Python $py_version"
    python=python3
fi

node=""
node_version=$(version_of node --version)
if [ -z "$node_version" ]; then
    echo "  missing  Node.js (only needed for the TypeScript version)"
else
    if allowed node "$node_version"; then
        echo "  ok       Node.js $node_version"
        node=node
    else
        echo "  too old  Node.js $node_version (the TypeScript version needs $(needs node))"
    fi
fi

if [ -z "$python" ] && [ -z "$node" ]; then
    echo
    echo "Neither version of newsong can run. Install either one:"
    echo "  Python $(needs python)   https://www.python.org/downloads/"
    echo "  Node.js $(needs node) (the LTS is fine)   https://nodejs.org/"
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

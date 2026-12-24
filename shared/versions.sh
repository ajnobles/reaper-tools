#!/bin/sh
# versions.sh - the minimum versions in versions.json, for the macOS and Linux check scripts.
#
#     sh shared/versions.sh ok newsong node 22.17.0   exits 0 if the version is allowed, 1 if not
#     sh shared/versions.sh text newsong node         prints "22.18+ on 22.x, 23.6+ on 23.x, or 24+"
#
# There's no JSON parser to count on here, so this reads versions.json line by line: a line
# like  "newsong": {  starts a tool, and a line like  "node": ["22.18", "23.6", "24"],  is one
# program's list. That's why versions.json keeps each list on one line.
# versions.ps1 does the same on Windows; keep the two in step.

file="$(cd "$(dirname "$0")" && pwd)/versions.json"
command=$1 tool=$2 program=$3 version=$4

mins=$(awk -v tool="$tool" -v program="$program" '
    /^[ \t]*"[^"]*"[ \t]*:[ \t]*\{/ { split($0, q, "\""); current = q[2] }
    current == tool && /^[ \t]*"[^"]*"[ \t]*:[ \t]*\[.*\]/ {
        split($0, q, "\"")
        if (q[2] == program) {
            list = $0
            sub(/^[^[]*\[/, "", list); sub(/\].*$/, "", list); gsub(/[",]/, " ", list)
            print list
        }
    }' "$file")
if [ -z "$mins" ]; then
    echo "versions.json has no list for $tool $program" >&2
    exit 2
fi
major() { echo "${1%%.*}"; }
minor() { case $1 in *.*) rest=${1#*.}; echo "${rest%%.*}" ;; *) echo 0 ;; esac; }

case $command in
    ok)
        maj=$(major "$version"); min=$(minor "$version")
        for m in $mins; do
            last=$m
            if [ "$maj" -eq "$(major "$m")" ]; then
                [ "$min" -ge "$(minor "$m")" ]
                exit $?
            fi
        done
        [ "$maj" -gt "$(major "$last")" ]
        ;;
    text)
        set -- $mins
        if [ $# -eq 1 ]; then
            echo "$1 or newer"
            exit 0
        fi
        text=""
        while [ $# -gt 1 ]; do
            text="$text$1+ on $(major "$1").x, "
            shift
        done
        echo "${text}or $1+"
        ;;
    *)
        echo "usage: sh versions.sh ok TOOL PROGRAM VERSION | text TOOL PROGRAM" >&2
        exit 2
        ;;
esac

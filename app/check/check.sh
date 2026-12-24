#!/bin/sh
# check.sh - is this macOS or Linux computer ready to build the Reaper Tools app? Reports only;
# installs nothing.
#
#     sh app/check/check.sh
#
# The app (Tauri) needs, on top of what newsong needs:
#   Rust 1.92 or newer (tauri 2.13's minimum)
#   macOS: Xcode Command Line Tools.  Linux: a C compiler and WebKitGTK 4.1 (plus the other
#   packages listed at https://tauri.app/start/prerequisites/)
#   Node.js 22.18+ on Node 22, 23.6+ on Node 23, or 24+, with npm (the project's one Node
#   minimum, set by newsong's CLI)
# Then it runs newsong's own check (newsong/check/check.sh), since the app makes songs with it.
# check.ps1 does the same on Windows; keep the two in step, and the versions in step with
# "Minimum versions" in CLAUDE.md.

app=$(cd "$(dirname "$0")/.." && pwd)   # the app folder, one up
repo=$(dirname "$app")
failed=0

# version_of PROGRAM ARGS... -> prints "1.92.0", or nothing if missing or broken
version_of() {
    command -v "$1" >/dev/null 2>&1 || return 0
    "$@" 2>/dev/null | grep -o '[0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*' | head -n 1
}
major() { echo "${1%%.*}"; }
minor() { rest=${1#*.}; echo "${rest%%.*}"; }
problem() { echo "$1"; failed=1; }

echo "Programs for the app"

# Rust. rustup puts it in ~/.cargo/bin, which a terminal opened before the install may not
# have on its PATH yet.
rust_version=$(version_of rustc --version)
if [ -z "$rust_version" ]; then
    if [ -x "$HOME/.cargo/bin/rustc" ]; then
        problem "  missing  Rust is installed but not on PATH yet; open a new terminal and run this again"
    else
        problem "  missing  Rust 1.92 or newer   https://rustup.rs/"
    fi
else
    maj=$(major "$rust_version"); min=$(minor "$rust_version")
    if [ "$maj" -lt 1 ] || { [ "$maj" -eq 1 ] && [ "$min" -lt 92 ]; }; then
        problem "  too old  Rust $rust_version (needs 1.92 or newer; run: rustup update)"
    elif ! command -v cargo >/dev/null 2>&1; then
        problem "  missing  cargo (comes with Rust; try: rustup update)"
    else
        echo "  ok       Rust $rust_version"
    fi
fi

# The OS's own build tools and web view
case "$(uname -s)" in
    Darwin)
        # One package (no picking parts): clang as Rust's linker, plus the macOS SDK headers.
        # The full Xcode app is only needed for iOS.
        if xcode-select -p >/dev/null 2>&1; then
            echo "  ok       Xcode Command Line Tools"
        else
            problem "  missing  Xcode Command Line Tools (run: xcode-select --install)"
        fi
        ;;
    *)
        # Rust uses the system C compiler as its linker (and some crates compile C). Any will do:
        # cc is the standard name for whichever is installed (gcc or clang).
        if command -v cc >/dev/null 2>&1; then
            echo "  ok       C compiler (cc)"
        else
            problem "  missing  C compiler (e.g. build-essential on Debian/Ubuntu)"
        fi
        if ! command -v pkg-config >/dev/null 2>&1; then
            problem "  missing  pkg-config, needed to find WebKitGTK"
        elif pkg-config --exists webkit2gtk-4.1; then
            echo "  ok       WebKitGTK $(pkg-config --modversion webkit2gtk-4.1)"
        else
            problem "  missing  WebKitGTK 4.1 development files (e.g. libwebkit2gtk-4.1-dev on Debian/Ubuntu)"
        fi
        echo "           (Tauri needs a few more Linux packages: https://tauri.app/start/prerequisites/)"
        ;;
esac

# Node.js and npm. One minimum for the whole project: 22.18+ on Node 22, 23.6+ on Node 23,
# or 24+, which newsong's CLI needs to run .ts files; the app's Vite alone would run on 22.12.
node_version=$(version_of node --version)
if [ -z "$node_version" ]; then
    problem "  missing  Node.js (the LTS is fine)   https://nodejs.org/"
else
    maj=$(major "$node_version"); min=$(minor "$node_version")
    if [ "$maj" -ge 24 ] || { [ "$maj" -eq 23 ] && [ "$min" -ge 6 ]; } ||
       { [ "$maj" -eq 22 ] && [ "$min" -ge 18 ]; }; then
        if command -v npm >/dev/null 2>&1; then
            echo "  ok       Node.js $node_version"
        else
            problem "  missing  npm (comes with Node.js; on Linux it may be a separate package)"
        fi
    else
        problem "  too old  Node.js $node_version (needs 22.18+ on Node 22, 23.6+ on Node 23, or 24+)"
    fi
fi

if [ ! -d "$app/node_modules" ]; then
    echo
    echo "Next, once the programs above are ok: cd app, then npm install"
fi

# newsong: the app uses its config.json and templates
echo
echo "newsong (newsong/check/check.sh)"
echo
sh "$repo/newsong/check/check.sh" || failed=1

echo
if [ "$failed" -ne 0 ]; then
    echo "The app isn't ready yet: fix the problems above, then run this again."
    exit 1
fi
echo "Ready to build the app: cd app, then npm run tauri dev"

#!/bin/sh
# check.sh - is this macOS or Linux computer ready to build the Reaper Tools app? Reports only;
# installs nothing.
#
#     sh app/check/check.sh
#
# The app (Tauri) needs, on top of what newsong needs:
#   Rust
#   macOS: Xcode Command Line Tools.  Linux: a C compiler and WebKitGTK 4.1 (plus the other
#   packages listed at https://tauri.app/start/prerequisites/)
#   Node.js, with npm
# The minimum versions are in shared/versions.json.
# Then it runs the TypeScript newsong's --check (config.json, its paths, the template), since the
# app makes songs with it. Not newsong's own check script, which would also check Python.
# check.ps1 does the same on Windows; keep the two in step.

app=$(cd "$(dirname "$0")/.." && pwd)   # the app folder, one up
repo=$(dirname "$app")
versions="$repo/shared/versions.sh"
failed=0

# version_of PROGRAM ARGS... -> prints "1.92.0", or nothing if missing or broken
version_of() {
    command -v "$1" >/dev/null 2>&1 || return 0
    "$@" 2>/dev/null | grep -o '[0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*' | head -n 1
}
# allowed NAME VERSION: is it new enough?  needs NAME: the minimum, in words
allowed() { sh "$versions" ok app "$1" "$2"; }
needs() { sh "$versions" text app "$1"; }
problem() { echo "$1"; failed=1; }

echo "Programs for the app"

# Rust. rustup puts it in ~/.cargo/bin, which a terminal opened before the install may not
# have on its PATH yet.
rust_version=$(version_of rustc --version)
if [ -z "$rust_version" ]; then
    if [ -x "$HOME/.cargo/bin/rustc" ]; then
        problem "  missing  Rust is installed but not on PATH yet; open a new terminal and run this again"
    else
        problem "  missing  Rust $(needs rust)   https://rustup.rs/"
    fi
else
    if ! allowed rust "$rust_version"; then
        problem "  too old  Rust $rust_version (needs $(needs rust); run: rustup update)"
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

# Node.js and npm, to build the app and run newsong
node_ok=0
node_version=$(version_of node --version)
if [ -z "$node_version" ]; then
    problem "  missing  Node.js (the LTS is fine)   https://nodejs.org/"
else
    if allowed node "$node_version"; then
        if command -v npm >/dev/null 2>&1; then
            echo "  ok       Node.js $node_version"
            node_ok=1
        else
            problem "  missing  npm (comes with Node.js; on Linux it may be a separate package)"
        fi
    else
        problem "  too old  Node.js $node_version (needs $(needs node))"
    fi
fi

if [ ! -d "$app/node_modules" ]; then
    echo
    echo "Next, once the programs above are ok: cd app, then npm install"
fi

# newsong: the app uses its config.json and templates
echo
echo "newsong (node newsong/ts/cli.ts --check)"
if [ "$node_ok" -eq 1 ]; then
    node "$repo/newsong/ts/cli.ts" --check || failed=1
else
    echo "  skipped  needs Node.js, above"
fi

echo
if [ "$failed" -ne 0 ]; then
    echo "The app isn't ready yet: fix the problems above, then run this again."
    exit 1
fi
echo "Ready to build the app: cd app, then npm run tauri dev"

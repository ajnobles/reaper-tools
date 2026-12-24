# Reaper Tools app

A small desktop app (Tauri + React + TypeScript) to run beside Reaper. Empty for now.

Needs Node.js, Rust and Tauri's OS prerequisites: https://tauri.app/start/prerequisites/
To see what this computer is missing (it only reports, and also runs newsong's check):

    app\check\check            # Windows
    sh app/check/check.sh      # macOS and Linux

Then:

    cd app
    npm install
    npm run tauri dev                       # run with live reload
    npm run tauri build                     # release build and installer
    npm run tauri build -- --debug --no-bundle   # quick check that it compiles

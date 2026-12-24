import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";

// https://vite.dev/config/
export default defineConfig({
  plugins: [react()],
  // Keep Rust errors visible in the terminal during `tauri dev`
  clearScreen: false,
  server: {
    // Tauri loads the app from this port (devUrl in tauri.conf.json); fail if it's taken
    port: 1420,
    strictPort: true,
    watch: { ignored: ["**/src-tauri/**"] },
  },
});
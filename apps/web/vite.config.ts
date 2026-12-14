import { defineConfig } from "vite";
import tailwind from "@tailwindcss/vite";

export default defineConfig(({ mode }) => ({
  // Keep the public site in demo/dist, separate from the LAN client bundled into Synq.
  root: mode === "demo" ? "demo" : ".",
  publicDir: mode === "demo" ? "../public" : "public",
  plugins: [tailwind()],
  server: {
    host: "127.0.0.1",
    port: mode === "demo" ? 5175 : 5173,
    strictPort: true,
    proxy: mode === "development" ? { "/api": "http://127.0.0.1:5174" } : undefined,
  },
}));

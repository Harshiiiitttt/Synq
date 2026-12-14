import { defineConfig } from "@playwright/test";

export default defineConfig({
  testDir: "./tests",
  use: { channel: process.env.PW_CHANNEL },
  webServer: [
    { command: "vite preview --port 4173 --strictPort", url: "http://127.0.0.1:4173" },
    { command: "vite preview --mode demo --port 4175 --strictPort", url: "http://127.0.0.1:4175" },
  ],
});

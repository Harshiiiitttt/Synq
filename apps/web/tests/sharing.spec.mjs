import { expect, test } from "@playwright/test";
import { createHash } from "node:crypto";
import { readFile } from "node:fs/promises";

test("the public demo stays local and saves the same sample after a pause", async ({ page }) => {
  const apiCalls = [];
  page.on("request", request => {
    if (new URL(request.url()).pathname.startsWith("/api/")) apiCalls.push(request.url());
  });
  await page.setViewportSize({ width: 320, height: 700 });
  await page.emulateMedia({ reducedMotion: "reduce" });
  await page.goto("http://127.0.0.1:4175");
  const button = name => page.getByRole("button", { name, exact: true });
  await button("Swap devices").click();
  await expect(page.locator(".sample-labels span").first()).toHaveText("Phone");
  await button("Send sample").click();
  await button("Pause").click();
  await expect(page.getByRole("status")).toHaveText("Paused");
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(320);
  await button("Resume").click();
  const file = page.getByRole("link", { name: "Save", exact: true });
  await expect(file).toBeVisible({ timeout: 10000 });
  const downloaded = page.waitForEvent("download");
  await file.click();
  const saved = await downloaded;
  expect(await readFile(await saved.path())).toEqual(await readFile("public/plane.svg"));
  await button("Replay demo").click();
  await button("Reset").click();
  await expect(button("Send sample")).toBeVisible();
  expect(apiCalls).toEqual([]);
});

test("pairing, verified checkpoints and completion follow host responses", async ({ page }) => {
  const bytes = Buffer.alloc(2 * 1024 ** 2, 45);
  const digest = data => createHash("sha256").update(data).digest("hex");
  let connected = false, offset = 0, interrupt = true;
  const writes = [];
  const finalize = Promise.withResolvers();
  await page.route("**/api/**", async route => {
    const request = route.request();
    const { pathname, searchParams } = new URL(request.url());
    const json = data => route.fulfill({ json: data });
    if (pathname === "/api/session") {
      const devices = connected ? [{ id: "one", role: "guest", name: "Test phone" }] : [];
      return json({ role: "host", connectedDevices: devices.length, devices, resumableUploads: true });
    }
    if (pathname === "/api/invite") return json({ url: "http://127.0.0.1:4173/?pair=test" });
    if (pathname === "/api/pin") return json({ pin: "123456", expiresIn: 300 });
    if (!pathname.startsWith("/api/transfers/")) return json([]);
    if (pathname.endsWith("/complete")) {
      await finalize.promise;
      return json({});
    }
    if (!pathname.endsWith("/chunk")) {
      expect(request.postDataJSON().sha256).toBe(digest(bytes));
      return json({ offset, complete: false });
    }
    const data = request.postDataBuffer();
    writes.push(Number(searchParams.get("offset")));
    expect(request.headers()["x-chunk-sha256"]).toBe(digest(data));
    if (offset && interrupt) {
      interrupt = false;
      return route.fulfill({ status: 503, json: { detail: "Test interruption" } });
    }
    offset += data.length;
    return json({ offset, complete: false });
  });
  await page.goto("http://127.0.0.1:4173");
  await expect(page.getByRole("heading", { name: "Pair a device" })).toBeVisible();
  connected = true;
  await expect(page.locator(".connections .row")).toHaveText(/Test phone/);
  await expect(page.locator(".pairing")).toHaveCount(0);
  await page.locator("input[type=file]").setInputFiles({
    name: "test.bin", mimeType: "application/octet-stream", buffer: bytes,
  });
  const status = page.getByRole("heading", { level: 1 });
  await expect(status).toHaveText("Transfer paused");
  await expect(page.locator(".drop svg.transfer-route, .drop .flight")).toHaveCount(0);
  await expect(page.locator(".queue progress")).toHaveJSProperty("value", bytes.length / 2);
  await page.getByRole("button", { name: "Resume" }).click();
  await expect(status).toHaveText("Verifying file");
  await expect(page.locator(".sent")).toHaveCount(0);
  finalize.resolve();
  await expect(status).toHaveText("File shared");
  expect(writes).toEqual([0, bytes.length / 2, bytes.length / 2]);
});

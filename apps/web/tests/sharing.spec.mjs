import { expect, test } from "@playwright/test";
import { createHash } from "node:crypto";
import { readFile } from "node:fs/promises";
import { zipSync, strToU8 } from "fflate";

test("local checksum progress switches to host-confirmed bytes in the same dialog", async ({ page }) => {
  const mib = 1024 ** 2;
  const send = Promise.withResolvers();
  await page.addInitScript(() => {
    const read = Blob.prototype.arrayBuffer;
    let reads = 0;
    Blob.prototype.arrayBuffer = async function () {
      if (this.size === 1048576 && ++reads === 2) await new Promise(resolve => { window.finishCheck = resolve; });
      return read.call(this);
    };
  });
  await page.route("**/api/**", async route => {
    const path = new URL(route.request().url()).pathname;
    if (path === "/api/session") return route.fulfill({ json: {
      role: "host", resumableUploads:true, connectedDevices: 1, devices: [{id:"a", name:"Otter", role:"guest"}],
    } });
    if (path.endsWith("/chunk")) await send.promise;
    return route.fulfill({ json: path.startsWith("/api/transfers/") ? {offset:0, complete:false} : [] });
  });
  await page.goto("http://127.0.0.1:4173");
  await expect(page.locator(".connections li")).toHaveCount(1);
  await page.locator("input[type=file]").setInputFiles({
    name: "clip.mkv", mimeType: "video/x-matroska", buffer: Buffer.alloc(5 * mib),
  });
  await expect(page.locator(".handoff h1")).toContainText("20%");
  await expect(page.locator(".queue progress")).toHaveJSProperty("value", mib);
  await page.locator(".queue .file-trigger").click();
  await expect(page.getByLabel("Bytes checked locally")).toHaveJSProperty("value", mib);
  await page.evaluate(() => window.finishCheck());
  await expect(page.getByLabel("Verified bytes")).toHaveJSProperty("value", 0);
  await expect(page.locator(".handoff h1")).toHaveText("Sending 0%");
  await page.keyboard.press("Escape");
  await page.getByLabel("Cancel clip.mkv").click();
  send.resolve();
  await expect(page.locator(".queue")).toHaveCount(0);
});

test("DOCX previews show plain text and sent files never request a self-download", async ({ page }) => {
  const body = Buffer.from(zipSync({"word/document.xml": strToU8(
    '<w:document xmlns:w="urn:test"><w:p><w:r><w:t>Local &amp; offline</w:t></w:r></w:p></w:document>')}));
  const downloads = [];
  await page.route("**/api/**", route => {
    const path = new URL(route.request().url()).pathname;
    if (path === "/api/session") return route.fulfill({json:{role:"guest", devices:[], connectedDevices:0}});
    if (path === "/api/files") return route.fulfill({json:[
      {id:"a",name:"Read.docx",size:body.length}, {id:"b",name:"Mine.jpg",isOwn:true,size:30},
    ]});
    if (path.endsWith("/stats")) return route.fulfill({status:404});
    if (path.startsWith("/api/files/")) {
      downloads.push(path);
      return route.fulfill({body});
    }
    return route.fulfill({json:[]});
  });
  await page.goto("http://127.0.0.1:4173");
  await page.getByText("Read.docx").click();
  await expect(page.locator(".file-preview p")).toHaveText("Local & offline");
  await page.keyboard.press("Escape");
  await page.getByText("Mine.jpg").click();
  await expect(page.getByText(/original file is no longer open/)).toBeVisible();
  expect(downloads).toEqual(["/api/files/a"]);
});

test("three devices have separate file sections, including after a rename", async ({ page }) => {
  const two = { id: "b", name: "Disco Capybara", role: "guest" };
  const devices = [{ id: "a", name: "Waffle Wizard", role: "guest" }, two];
  const files = [
    { id: "1", name: "Beach.jpg", size: 1024000, senderId: "a", sender: devices[0].name },
    { id: "2", name: "Mix.mp3", size: 6000000, senderId: "b", sender: two.name },
    { id: "3", name: "Notes.pdf", size: 256000, isOwn: true, sender: "Sleepy Otter" },
  ];
  await page.route("**/api/**", route => {
    const path = new URL(route.request().url()).pathname;
    const session = { role: "host", name: "Sleepy Otter", connectedDevices: 2, devices };
    return route.fulfill({json: path === "/api/session" ? session : path === "/api/files" ? files : []});
  });
  await page.goto("http://127.0.0.1:4173");
  const groups = page.locator(".sender-group");
  await expect(groups).toHaveCount(3);
  await expect(groups.first()).toContainText("Sent by you");
  await expect(groups.first().getByRole("link")).toHaveCount(0);
  await expect(groups.nth(1)).toContainText("Beach.jpg");
  await expect(groups.nth(2)).toContainText("Mix.mp3");
  two.name = "Turbo Badger";
  await expect(groups.nth(2)).toContainText("From Turbo Badger");
  await expect(groups.nth(2)).toContainText("Mix.mp3");
  await page.setViewportSize({width: 320, height: 740});
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
  await page.getByRole("button", { name: "Received", exact: true }).click();
  await expect(groups).toHaveCount(2);
  await page.getByRole("searchbox").fill("Beach");
  await expect(groups).toHaveCount(1);
  await groups.locator("summary").click();
  await expect(page.getByText("Beach.jpg")).toBeHidden();
});

test("mobile join accepts a leading zero, handles errors and switches to invite links", async ({ page }) => {
  const codes = [];
  await page.setViewportSize({ width: 320, height: 680 });
  await page.route("**/api/**", route => {
    const path = new URL(route.request().url()).pathname;
    if (path === "/api/pair") {
      codes.push(route.request().postDataJSON().code);
      return route.fulfill({ status: 401, json: { detail: "Expired invitation" } });
    }
    return route.fulfill({ status: path === "/api/session" ? 401 : 200, json: [] });
  });
  await page.goto("http://127.0.0.1:4173");
  const input = page.getByLabel("6-digit code from the host device");
  const submit = page.getByRole("button", { name: "Join session" });
  await expect(input).toBeEditable();
  await input.fill("012");
  await expect(submit).toBeDisabled();
  await input.fill("012 345");
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
  await submit.click();
  await expect(page.getByRole("alert")).toHaveText("Expired invitation");
  await page.getByRole("button", { name: "Invite link" }).click();
  await expect(page.getByRole("alert")).toHaveCount(0);
  await page.getByLabel("Paste the link").fill("http://127.0.0.1:4173/?pair=sample");
  await submit.click();
  await expect(page.getByRole("alert")).toBeVisible();
  expect(codes).toEqual(["012345", "sample"]);
});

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

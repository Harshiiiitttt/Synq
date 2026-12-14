import { createHash, randomBytes } from "node:crypto";
import { readFileSync } from "node:fs";
import { setTimeout as sleep } from "node:timers/promises";
import { adaptChunkSize, FIXED_CHUNK_BYTES } from "../apps/web/src/transfer-policy.ts";

const { origin, hostCode, guestCode } = JSON.parse(readFileSync(0, "utf8"));
const hash = (data) => createHash("sha256").update(data).digest("hex");
const mib = 1024 ** 2;
const payload = randomBytes(16 * mib);
const checksum = hash(payload);

function client() {
  let cookie;
  return async function call(path, { method = "GET", json, content, digest } = {}) {
    const headers = { Origin: origin, "X-Synq-Request": "1" };
    if (cookie) headers.Cookie = cookie;
    if (json) headers["Content-Type"] = "application/json";
    if (digest) {
      headers["Content-Type"] = "application/octet-stream";
      headers["X-Chunk-SHA256"] = digest;
    }
    const response = await fetch(origin + path, {
      method, headers, body: json ? JSON.stringify(json) : content,
      signal: AbortSignal.timeout(15_000),
    });
    const sessionCookie = response.headers.get("set-cookie");
    if (sessionCookie) cookie = sessionCookie.split(";")[0];
    return response;
  };
}

async function check(response) {
  if (!response.ok) throw new Error(`HTTP ${response.status}: ${await response.text()}`);
  return response;
}

const sender = client();
const receiver = client();
await check(await sender("/api/pair", { method: "POST", json: { code: hostCode } }));
await check(await receiver("/api/pair", { method: "POST", json: { code: guestCode } }));

async function trial(profile, policy) {
  const id = randomBytes(16).toString("hex");
  const path = `/api/transfers/${id}`;
  const manifest = { name: "benchmark.bin", size: payload.length, sha256: checksum };
  const open = async () => (await check(await sender(path, { method: "PUT", json: manifest }))).json();
  await check(await receiver("/api/session"));
  await open();
  let offset = 0;
  let requests = 0;
  let chunkSize = FIXED_CHUNK_BYTES;
  let recoveredAt;
  let recoveryMs;
  let interrupted = false;
  const begin = performance.now();
  const initialRss = process.memoryUsage().rss;
  let peakRss = initialRss;
  const sampler = setInterval(() => { peakRss = Math.max(peakRss, process.memoryUsage().rss); }, 20);
  const send = (position, data) => sender(`${path}/chunk?offset=${position}`, {
    method: "PUT", content: data, digest: hash(data),
  });
  try {
    while (offset < payload.length) {
      await check(await receiver("/api/session"));
      const data = payload.subarray(offset, offset + chunkSize);
      const started = performance.now();
      await sleep(profile.delay + data.length / (profile.rate * mib) * 1000);
      const saved = await (await check(await send(offset, data))).json();
      requests += 1;
      const elapsed = performance.now() - started;
      if (policy === "adaptive") chunkSize = adaptChunkSize(chunkSize, elapsed);
      if (!interrupted && saved.offset >= payload.length / 2) {
        interrupted = true;
        await check(await receiver("/api/session/leave", { method: "POST" }));
        const failure = await send(saved.offset, payload.subarray(saved.offset, saved.offset + 1));
        if (failure.status !== 412) throw new Error("Expected the host to reject the missing recipient.");
        await failure.arrayBuffer();
        recoveredAt = performance.now();
        await check(await receiver("/api/session"));
        const resume = await open();
        if (resume.offset !== saved.offset) throw new Error("Resume would retransmit verified data.");
        offset = resume.offset;
      } else {
        offset = saved.offset;
        if (recoveredAt && recoveryMs === undefined) recoveryMs = performance.now() - recoveredAt;
      }
    }
    await check(await sender(path + "/complete", { method: "POST" }));
    const seconds = (performance.now() - begin) / 1000;
    const downloaded = await check(await receiver(`/api/files/${id}`));
    const digest = createHash("sha256");
    for await (const block of downloaded.body) digest.update(block);
    if (digest.digest("hex") !== checksum) throw new Error("Recovered file checksum mismatch.");
    return {
      profile: profile.name, policy, mibPerSecond: +(payload.length / mib / seconds).toFixed(2),
      recoveryMs: Math.round(recoveryMs), requests,
      clientRssGrowthMiB: +((peakRss - initialRss) / mib).toFixed(1),
      verified: true, verifiedBytesResent: 0,
    };
  } finally {
    clearInterval(sampler);
  }
}

const results = [];
for (const profile of [
  { name: "fast", delay: 12, rate: 80 },
  { name: "slow", delay: 55, rate: 1.75 },
]) {
  for (const order of [["fixed", "adaptive"], ["adaptive", "fixed"], ["fixed", "adaptive"]]) {
    for (const policy of order) results.push(await trial(profile, policy));
  }
}
console.log(JSON.stringify(results, null, 2));

const INSTALL_ID_KEY = "synq.telemetry.installId";
const MAX_QUEUE = 40;
const APP_VERSION = "0.3.19";

const URL_RE = /https?:\/\/[^\s'"<>]+/gi;
const EMAIL_RE = /[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/g;
const WIN_PATH_RE = /[A-Za-z]:\\(?:[^\\\s'"]+[\\/])*[^\\\s'"]*/g;
const POSIX_PATH_RE = /\/(?:Users|home|storage|data|sdcard|var|tmp|opt|mnt|Volumes)\/[^\s'"]+/g;
const IPV4_RE = /\b(?:\d{1,3}\.){3}\d{1,3}(?::\d{1,5})?\b/g;
const IPV6_RE = /\b(?:[0-9a-fA-F]{0,4}:){2,7}[0-9a-fA-F]{0,4}\b/g;
const HEX_TOKEN_RE = /\b[0-9a-fA-F]{32,64}\b/g;

export type TelemetryEventType =
  | "app_started"
  | "pair_attempt"
  | "pair_result"
  | "transfer_completed"
  | "transfer_failed"
  | "app_error";

type QueuedEvent = {
  install_id: string;
  event: TelemetryEventType;
  ts: number;
  app_version: string;
  platform: "web";
  payload: Record<string, unknown>;
};

let queue: QueuedEvent[] = [];
let flushScheduled = false;

function telemetryEndpoint(): string {
  const raw = import.meta.env.VITE_TELEMETRY_URL ?? "";
  return raw.trim().replace(/\/+$/, "");
}

function randomUuidV4(): string {
  if (typeof crypto !== "undefined" && typeof crypto.randomUUID === "function") {
    return crypto.randomUUID();
  }
  const bytes = new Uint8Array(16);
  if (typeof crypto !== "undefined" && typeof crypto.getRandomValues === "function") {
    crypto.getRandomValues(bytes);
  } else {
    for (let i = 0; i < 16; i++) bytes[i] = Math.floor(Math.random() * 256);
  }
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  const hex = Array.from(bytes, b => b.toString(16).padStart(2, "0")).join("");
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`;
}

export function getTelemetryInstallId(): string {
  try {
    const existing = localStorage.getItem(INSTALL_ID_KEY);
    if (existing && /^[a-fA-F0-9-]{16,64}$/.test(existing)) return existing;
    const fresh = randomUuidV4();
    localStorage.setItem(INSTALL_ID_KEY, fresh);
    return fresh;
  } catch {
    return randomUuidV4();
  }
}

export function resetTelemetryInstallId(): string {
  const fresh = randomUuidV4();
  try {
    localStorage.setItem(INSTALL_ID_KEY, fresh);
  } catch {
    // Storage unavailable in private contexts.
  }
  return fresh;
}

export function sizeBucket(bytes: number): "<1MB" | "1-10MB" | "10-100MB" | "100MB-1GB" | "1GB+" {
  if (bytes < 1024 * 1024) return "<1MB";
  if (bytes < 10 * 1024 * 1024) return "1-10MB";
  if (bytes < 100 * 1024 * 1024) return "10-100MB";
  if (bytes < 1024 * 1024 * 1024) return "100MB-1GB";
  return "1GB+";
}

export function sanitizeErrorText(text: string, maxLen = 300): string {
  return text
    .replace(URL_RE, "<url>")
    .replace(EMAIL_RE, "<email>")
    .replace(WIN_PATH_RE, "<path>")
    .replace(POSIX_PATH_RE, "<path>")
    .replace(IPV4_RE, "<ip>")
    .replace(IPV6_RE, "<ip>")
    .replace(HEX_TOKEN_RE, "<hex>")
    .replace(/\s+/g, " ")
    .trim()
    .slice(0, maxLen);
}

function sendBatch(events: QueuedEvent[], useBeacon = false): void {
  const endpoint = telemetryEndpoint();
  if (!endpoint || !events.length) return;
  const body = JSON.stringify({ events });

  if (useBeacon && typeof navigator !== "undefined" && typeof navigator.sendBeacon === "function") {
    try {
      const blob = new Blob([body], { type: "application/json" });
      if (navigator.sendBeacon(`${endpoint}/v1/events`, blob)) return;
    } catch {
      // Fall back to fetch below.
    }
  }

  try {
    const controller = new AbortController();
    const timer = window.setTimeout(() => controller.abort(), 3000);
    fetch(`${endpoint}/v1/events`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body,
      keepalive: true,
      signal: controller.signal,
    })
      .catch(() => {})
      .finally(() => window.clearTimeout(timer));
  } catch {
    // Offline-safe: drop silently.
  }
}

export function flushTelemetry(useBeacon = false): void {
  flushScheduled = false;
  if (!queue.length) return;
  const batch = queue.splice(0, 20);
  sendBatch(batch, useBeacon);
  if (queue.length && !useBeacon) {
    flushScheduled = true;
    window.setTimeout(() => flushTelemetry(false), 250);
  }
}

export function trackEvent(event: TelemetryEventType, payload: Record<string, unknown> = {}): void {
  if (!telemetryEndpoint()) return;
  if (queue.length >= MAX_QUEUE) queue.shift();
  queue.push({
    install_id: getTelemetryInstallId(),
    event,
    ts: Math.floor(Date.now() / 1000),
    app_version: APP_VERSION,
    platform: "web",
    payload,
  });
  if (!flushScheduled) {
    flushScheduled = true;
    window.setTimeout(() => flushTelemetry(false), 300);
  }
}

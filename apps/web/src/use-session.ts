import { useCallback, useEffect, useRef, useState } from "react";
import {
  ApiError,
  request,
  type ConnectedDevice,
  type DiscoveredDevice,
  type HostInfo,
  type Invitation,
  type PinInfo,
  type Role,
  type SharedFile,
  type TrustedDevice,
  type TrustGrant,
} from "./api";
import { trackEvent } from "./telemetry";

type Status = {
  role: Role;
  name?: string;
  hostId?: string;
  hostName?: string;
  connectedDevices: number;
  resumableUploads?: boolean;
  devices?: ConnectedDevice[];
  trust?: TrustGrant;
};
export type Invite = Invitation & { deadline?: number; pinDeadline?: number };

export const loopback = ["127.0.0.1", "localhost", "[::1]"].includes(location.hostname);
export const isMobileBrowser = /Android|iPhone|iPad/i.test(navigator.userAgent) ||
  (/Macintosh/.test(navigator.userAgent) && navigator.maxTouchPoints > 1);
const ua = navigator.userAgent;
const device = /iPad/.test(ua) || (/Macintosh/.test(ua) && navigator.maxTouchPoints > 1) ? "iPad"
  : /iPhone/.test(ua) ? "iPhone" : /Android/.test(ua) ? (/Mobile/.test(ua) ? "Android phone" : "Android tablet")
  : /Windows/.test(ua) ? "Windows PC" : /Macintosh/.test(ua) ? "Mac"
  : /CrOS/.test(ua) ? "Chromebook" : /Linux/.test(ua) ? "Linux PC" : "Browser";

// A display label only. Authentication still requires a code, invitation, or trust token.
async function deviceName() {
  try {
    const alias = localStorage.getItem("synq.deviceName");
    if (alias && alias.length <= 40) return alias;
  } catch { /* Storage may be disabled. */ }
  if (!/Android/.test(ua)) return device;
  const hints = (navigator as Navigator & {
    userAgentData?: { getHighEntropyValues(keys: string[]): Promise<{ model?: string }> };
  }).userAgentData;
  const info = await hints?.getHighEntropyValues(["model"]).catch(() => undefined);
  const model = (info?.model || ua.match(/Android [^;)]+;\s*(?:[a-z]{2}-[A-Z]{2};\s*)?([^;)]+?) Build\//)?.[1] || "").trim();
  return model.length > 1 && model.length <= 40 && !/^(unknown|generic)$/i.test(model) ? model : device;
}

const TRUST_STORAGE_KEY = "synq.trustedHosts.v1";

type StoredTrust = TrustGrant & { origin: string };

function readTrustStore(): Record<string, StoredTrust> {
  try {
    const raw = localStorage.getItem(TRUST_STORAGE_KEY);
    if (!raw) return {};
    const parsed = JSON.parse(raw);
    return parsed && typeof parsed === "object" ? parsed : {};
  } catch {
    return {};
  }
}

function saveTrustGrant(grant: TrustGrant): void {
  try {
    const store = readTrustStore();
    store[grant.hostId] = { ...grant, origin: location.origin };
    localStorage.setItem(TRUST_STORAGE_KEY, JSON.stringify(store));
  } catch {
    // Storage unavailable in private browsing or restricted contexts.
  }
}

function removeTrustGrant(hostId: string): void {
  try {
    const store = readTrustStore();
    if (hostId in store) {
      delete store[hostId];
      localStorage.setItem(TRUST_STORAGE_KEY, JSON.stringify(store));
    }
  } catch {
    // Ignore storage errors.
  }
}

function codeOf(url: URL) {
  return url.searchParams.get("pair") ?? new URLSearchParams(url.hash.slice(1)).get("pair");
}

const page = new URL(location.href);
const initialCode = codeOf(page);
const initialFingerprint = page.searchParams.get("fp");
if (initialCode !== null || initialFingerprint !== null) {
  page.searchParams.delete("pair");
  page.searchParams.delete("fp");
  page.hash = "";
  history.replaceState(null, "", page);
}

function timed(invitation: Invitation): Invite {
  const now = Date.now();
  return {
    ...invitation,
    deadline: invitation.expiresIn === undefined ? undefined : now + invitation.expiresIn * 1000,
    pinDeadline: invitation.pinExpiresIn === undefined ? undefined : now + invitation.pinExpiresIn * 1000,
  };
}

export function useSession() {
  const [session, setSession] = useState<Status>();
  const [connecting, setConnecting] = useState(true);
  const [files, setFiles] = useState<SharedFile[]>([]);
  const [invitation, setInvitation] = useState<Invite | null>(null);
  const [pinState, setPinState] = useState<{ pin: string; deadline: number } | null>(null);
  const [discovered, setDiscovered] = useState<DiscoveredDevice[]>([]);
  const [trustedDevices, setTrustedDevices] = useState<TrustedDevice[]>([]);
  const [error, setError] = useState("");
  const [inviteError, setInviteError] = useState("");
  const [creating, setCreating] = useState(false);
  const [renewingPin, setRenewingPin] = useState(false);
  const [notice, setNotice] = useState("");
  const inviteVersion = useRef(0);
  const peers = useRef<ConnectedDevice[]>([]);
  const role = session?.role;

  const connect = useCallback(async (code: string | null, explicitMethod?: "pin" | "qr" | "manual") => {
    setConnecting(true);
    setError("");
    const started = performance.now();
    const pairMethod = explicitMethod ?? (code ? (/^\d{6}$/.test(code) ? "pin" : "qr") : "trusted");
    if (code) trackEvent("pair_attempt", { method: pairMethod });
    try {
      let status: Status;
      if (code) {
        status = await request<Status>("/api/pair", "POST", { code, trust: true, name: await deviceName() });
        if (status.trust) saveTrustGrant(status.trust);
        if (status.role === "guest") {
          trackEvent("pair_result", {
            method: pairMethod,
            success: true,
            duration_ms: Math.round(performance.now() - started),
          });
        }
      } else {
        try {
          status = await request<Status>("/api/session");
        } catch (err) {
          if (!(err instanceof ApiError && err.status === 401)) throw err;
          // Attempt seamless reconnection for previously trusted devices.
          const info = await request<HostInfo>("/api/info").catch(() => null);
          const stored = info?.hostId ? readTrustStore()[info.hostId] : undefined;
          if (!stored) throw err;
          trackEvent("pair_attempt", { method: "trusted" });
          try {
            status = await request<Status>("/api/pair/trusted", "POST", {
              name: await deviceName(),
              deviceId: stored.deviceId,
              trustToken: stored.trustToken,
            });
            setNotice("Reconnected as trusted device");
            trackEvent("pair_result", {
              method: "trusted",
              success: true,
              duration_ms: Math.round(performance.now() - started),
            });
          } catch (trustErr) {
            trackEvent("pair_result", {
              method: "trusted",
              success: false,
              failure_reason: trustErr instanceof ApiError && trustErr.status === 401 ? "invalid_token" : "timeout",
              duration_ms: Math.round(performance.now() - started),
            });
            if (trustErr instanceof ApiError && trustErr.status === 401) {
              removeTrustGrant(stored.hostId);
            }
            throw err;
          }
        }
      }
      peers.current = status.devices ?? [];
      setSession(status);
      if (code && status.role === "guest") setNotice("Connected to Synq");
    } catch (err) {
      if (code) {
        const failureReason = err instanceof ApiError
          ? (err.status === 401 ? "expired_pin" : err.status === 429 ? "rate_limited" : "other")
          : "timeout";
        trackEvent("pair_result", {
          method: pairMethod,
          success: false,
          failure_reason: failureReason,
          duration_ms: Math.round(performance.now() - started),
        });
      }
      if (code || !(err instanceof ApiError && err.status === 401)) {
        setError(err instanceof ApiError ? err.message : "Could not reach the host. Check your network.");
      }
    } finally {
      setConnecting(false);
    }
  }, []);

  useEffect(() => { void connect(initialCode); }, [connect]);

  const discoveryRequest = useRef(0);
  const refreshDiscovery = useCallback(async () => {
    const id = ++discoveryRequest.current;
    try {
      const list = await request<DiscoveredDevice[]>("/api/discovery");
      if (id === discoveryRequest.current && Array.isArray(list)) {
        setDiscovered(list.filter(host => /^https?:\/\//i.test(host.origin)));
      }
    } catch {
      // Discovery is optional on older hosts.
    }
  }, []);

  // Poll LAN discovery both before and after signing in.
  useEffect(() => {
    void refreshDiscovery();
    const timer = window.setInterval(refreshDiscovery, 4000);
    return () => {
      discoveryRequest.current++;
      window.clearInterval(timer);
    };
  }, [refreshDiscovery]);

  function join(value: string) {
    const pin = value.replace(/\s/g, "");
    if (/^\d{6}$/.test(pin)) {
      void connect(pin, "pin");
      return;
    }
    try {
      const url = new URL(value.trim());
      const code = codeOf(url);
      if (url.origin !== location.origin || !code) throw new Error();
      void connect(code, "manual");
    } catch {
      setError("Enter your phone’s six-digit code or an invitation link for this session.");
    }
  }

  useEffect(() => {
    if (!notice) return;
    const timer = window.setTimeout(() => setNotice(""), 4500);
    return () => window.clearTimeout(timer);
  }, [notice]);

  const createInvite = useCallback(async () => {
    const version = ++inviteVersion.current;
    setCreating(true);
    setInviteError("");
    try {
      const result = await request<Invitation>("/api/invite", "POST");
      if (version === inviteVersion.current) {
        const next = timed(result);
        setInvitation(next);
        if (next.pin && next.pinDeadline) {
          setPinState({ pin: next.pin, deadline: next.pinDeadline });
        }
      }
    } catch (err) {
      setInviteError(err instanceof ApiError ? err.message : "Could not create a link. Try again.");
    } finally {
      setCreating(false);
    }
  }, []);

  const renewPin = useCallback(async () => {
    setRenewingPin(true);
    setInviteError("");
    try {
      const result = await request<PinInfo>("/api/pin", "POST");
      setPinState({ pin: result.pin, deadline: Date.now() + result.expiresIn * 1000 });
    } catch (err) {
      setInviteError(err instanceof ApiError ? err.message : "Could not renew pairing code.");
    } finally {
      setRenewingPin(false);
    }
  }, []);

  const revokeTrusted = useCallback(async (deviceId: string) => {
    await request<void>(`/api/trusted/${encodeURIComponent(deviceId)}`, "DELETE");
    setTrustedDevices(prev => prev.filter(item => item.id !== deviceId));
    setNotice("Trusted device removed");
  }, []);

  useEffect(() => {
    if (!role) return;
    let active = true;
    let refreshing = false;
    let failures = 0;
    let refreshRequest: AbortController | undefined;
    const announced = new Set(peers.current.map(device => device.id));
    let knownFiles = new Set<string>();
    let initial = true;
    async function refresh() {
      if (refreshing) return;
      refreshing = true;
      const controller = new AbortController();
      refreshRequest = controller;
      const deadline = window.setTimeout(() => controller.abort(), 5000);
      const get = <T,>(path: string) => request<T>(path, "GET", undefined, controller.signal);
      const version = inviteVersion.current;
      try {
        const [status, shared, invite, pinInfo, trusted] = await Promise.all([
          get<Status>("/api/session"),
          get<SharedFile[]>("/api/files"),
          get<Invitation>("/api/invite").catch((err) => {
            if (err instanceof ApiError && [403, 404].includes(err.status)) return null;
            throw err;
          }),
          role === "host"
            ? get<PinInfo>("/api/pin").catch((err) => {
                if (err instanceof ApiError && [403, 404].includes(err.status)) return null;
                throw err;
              })
            : Promise.resolve(null),
          role === "host"
            ? get<TrustedDevice[]>("/api/trusted").catch(() => null)
            : Promise.resolve(null),
        ]);
        if (!active) return;
        failures = 0;
        const devices = status.devices ?? [];
        const added = devices.find(d => !announced.has(d.id));
        devices.forEach(d => announced.add(d.id));
        if (added) setNotice(added.name + " connected");
        peers.current = devices;
        const received = shared.filter(file => !file.isOwn && !knownFiles.has(file.id));
        if (!initial && received.length) {
          setNotice(received.length === 1 ? "New file from " + (received[0].sender || "another device")
            : received.length + " new files");
        }
        knownFiles = new Set(shared.map(file => file.id));
        setSession(status);
        setFiles(shared);
        if (trusted) setTrustedDevices(trusted);
        setError("");
        if (version === inviteVersion.current) {
          const nextInvite = invite && timed(invite);
          setInvitation(nextInvite);
          if (pinInfo) {
            setPinState({ pin: pinInfo.pin, deadline: Date.now() + pinInfo.expiresIn * 1000 });
          } else if (nextInvite?.pin && nextInvite.pinDeadline) {
            setPinState({ pin: nextInvite.pin, deadline: nextInvite.pinDeadline });
          } else if (role === "host") {
            setPinState(null);
          }
          if (initial && !invite && status.connectedDevices === 0 && role === "host") void createInvite();
        }
        initial = false;
      } catch (err) {
        if (!active) return;
        if (err instanceof ApiError && err.status === 401) {
          setSession(undefined);
          setInvitation(null);
          setPinState(null);
          setFiles([]);
          setError("Your session expired. Open a fresh invitation.");
        } else if (++failures >= 3) {
          setError("Connection lost. Reconnecting to the host…");
        }
      } finally {
        window.clearTimeout(deadline);
        controller.abort();
        refreshing = false;
      }
    }
    function leave() {
      void fetch("/api/session/leave", {
        method: "POST", headers: { "X-Synq-Request": "1" }, keepalive: true,
      }).catch(() => {});
    }
    void refresh();
    const timer = window.setInterval(refresh, 2000);
    window.addEventListener("pagehide", leave);
    window.addEventListener("pageshow", refresh);
    return () => {
      active = false;
      refreshRequest?.abort();
      window.clearInterval(timer);
      window.removeEventListener("pagehide", leave);
      window.removeEventListener("pageshow", refresh);
    };
  }, [role, createInvite]);

  async function rename(name: string) {
    const result = await request<{ name: string }>("/api/session/name", "POST", { name });
    try { localStorage.setItem("synq.deviceName", result.name); } catch { /* Session-only name. */ }
    setSession((previous) => previous && { ...previous, name: result.name });
  }

  return {
    session,
    name: session?.name || device,
    rename,
    join,
    connecting,
    error,
    files,
    notice,
    setNotice,
    discovered,
    refreshDiscovery,
    trustedDevices,
    revokeTrusted,
    pairing: {
      invitation,
      createInvite,
      creating,
      inviteError,
      pin: pinState?.pin ?? null,
      pinDeadline: pinState?.deadline,
      renewPin,
      renewingPin,
      isHost: role === "host",
    },
  };
}

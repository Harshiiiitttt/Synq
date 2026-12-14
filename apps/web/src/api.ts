export type Role = "host" | "guest";
export type SharedFile = { id: string; name: string; size: number; sha256: string; isOwn?: boolean; sender?: string; senderId?: string };
export type UploadStats = {
  mode: "fixed" | "adaptive" | null;
  chunks: number;
  lastChunkBytes: number;
  activeMs: number;
  samples: number[];
  resumes: number;
};
export type Invitation = {
  url: string;
  revision: number;
  expiresIn?: number;
  pin?: string;
  pinExpiresIn?: number;
};
export type PinInfo = { pin: string; expiresIn: number };
export type ConnectedDevice = { id: string; name: string; role: Role };
export type HostInfo = { hostId: string; hostName: string; platform?: string; hasPin?: boolean; version?: number };
export type DiscoveredDevice = { id: string; name: string; platform: string; origin: string; hasPin?: boolean; fingerprint?: string };
export type TrustedDevice = { id: string; name: string; addedAt: number; lastSeen: number };
export type TrustGrant = { hostId: string; hostName: string; deviceId: string; trustToken: string };

export class ApiError extends Error {
  constructor(message: string, readonly status: number) {
    super(message);
  }
}

export async function request<T>(path: string, method = "GET", body?: unknown, signal?: AbortSignal): Promise<T> {
  const response = await fetch(path, {
    method,
    signal,
    headers: method === "GET" ? undefined : {
      "Content-Type": "application/json",
      "X-Synq-Request": "1",
    },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  if (!response.ok) {
    const result = await response.json().catch(() => null);
    throw new ApiError(result?.detail ?? "The host could not complete the request.", response.status);
  }
  return response.status === 204 ? undefined as T : response.json();
}

export type TransferCheckpoint = { offset: number; complete: boolean };

export async function putChunk(path: string, data: ArrayBuffer, digest: string, signal: AbortSignal): Promise<TransferCheckpoint> {
  const response = await fetch(path, {
    method: "PUT",
    headers: {
      "Content-Type": "application/octet-stream",
      "X-Synq-Request": "1",
      "X-Chunk-SHA256": digest,
    },
    body: data,
    signal,
  });
  if (!response.ok) {
    const result = await response.json().catch(() => null);
    throw new ApiError(result?.detail ?? "The host could not save the chunk.", response.status);
  }
  return response.json();
}

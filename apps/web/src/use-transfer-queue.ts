import { useEffect, useRef, useState } from "react";
import { sha256 } from "@noble/hashes/sha2.js";
import { bytesToHex } from "@noble/hashes/utils.js";
import { ApiError, putChunk, request, type TransferCheckpoint, type UploadStats } from "./api";
import { adaptChunkSize, FIXED_CHUNK_BYTES, MAX_CHUNK_BYTES } from "./transfer-policy";
import { sizeBucket, trackEvent } from "./telemetry";

type Stage = "queued" | "preparing" | "sending" | "paused" | "cancelling" | "cancel pending" | "cancelled" | "sent";
export type QueueItem = {
  id: string; name: string; size: number; loaded: number; speed: number; stage: Stage; detail?: string;
  stats: UploadStats;
  checked: number;
  sha256?: string;
};
type Source = { file: File; adaptive: boolean; digest?: string; beginning?: Promise<TransferCheckpoint> };
const transferPath = (id: string) => `/api/transfers/${id}`;

async function digestBytes(data: ArrayBuffer) {
  // Plain HTTP LAN origins do not always expose Web Crypto.
  return bytesToHex(crypto.subtle
    ? new Uint8Array(await crypto.subtle.digest("SHA-256", data))
    : sha256(new Uint8Array(data)));
}

export function progressBytes(item: QueueItem) {
  return item.stage === "preparing" ? item.checked : item.loaded;
}

async function hashFile(file: File, signal: AbortSignal, report: (bytes: number) => void) {
  if (file.size <= MAX_CHUNK_BYTES) {
    const digest = await digestBytes(await file.arrayBuffer());
    signal.throwIfAborted();
    report(file.size);
    return digest;
  }
  const hash = sha256.create();
  let lastReport = 0;
  for (let offset = 0; offset < file.size; offset += FIXED_CHUNK_BYTES) {
    signal.throwIfAborted();
    const chunk = await file.slice(offset, offset + FIXED_CHUNK_BYTES).arrayBuffer();
    signal.throwIfAborted();
    hash.update(new Uint8Array(chunk));
    const now = performance.now();
    if (now - lastReport >= 80 || offset + chunk.byteLength === file.size) {
      report(offset + chunk.byteLength);
      lastReport = now;
    }
  }
  return bytesToHex(hash.digest());
}

async function prepareChunk(file: File, offset: number, length: number, fullHash: string, signal: AbortSignal) {
  const data = await file.slice(offset, offset + length).arrayBuffer();
  signal.throwIfAborted();
  const digest = data.byteLength === file.size ? fullHash : await digestBytes(data);
  return { data, digest };
}

export function useTransferQueue(onNoRecipient: () => void) {
  const [items, setItems] = useState<QueueItem[]>([]);
  const sources = useRef(new Map<string, Source>());
  // Keep browser file handles, never a second copy of the uploaded bytes.
  const sent = useRef(new Map<string, File>());
  const active = useRef<{ id: string; controller: AbortController } | null>(null);

  function update(id: string, changes: Partial<QueueItem>) {
    setItems((previous) => previous.map((item) => item.id === id ? { ...item, ...changes } : item));
  }

  useEffect(() => {
    const next = items.find((item) => item.stage === "queued");
    if (!next || active.current) return;
    const source = sources.current.get(next.id);
    if (!source) return;
    const controller = new AbortController();
    const { signal } = controller;
    const { id, name, size } = next;
    let stats = next.stats;
    active.current = { id, controller };

    async function transfer(input: Source) {
      update(id, { stage: input.digest ? "sending" : "preparing", checked: 0, detail: undefined, speed: 0 });
      let finalStage: Stage = "sent";
      let detail: string | undefined;
      try {
        input.digest ??= await hashFile(input.file, signal, checked => update(id, { checked }));
        signal.throwIfAborted();
        const path = transferPath(id);
        input.beginning = request<TransferCheckpoint>(path, "PUT", { name, size, sha256: input.digest, mode: stats.mode });
        const checkpoint = await input.beginning;
        signal.throwIfAborted();
        if (!checkpoint.complete) {
          let offset = checkpoint.offset;
          let chunkSize = FIXED_CHUNK_BYTES;
          if (offset > 0) stats = { ...stats, resumes: stats.resumes + 1 };
          update(id, { stage: "sending", loaded: offset, stats, sha256: input.digest });
          let prepared = offset < size ? await prepareChunk(input.file, offset, chunkSize, input.digest, signal) : null;
          while (prepared) {
            signal.throwIfAborted();
            const { data, digest } = prepared;
            const end = offset + data.byteLength;
            const started = performance.now();
            // One bounded read ahead. Only the acknowledged offset can start another PUT.
            const [write, read] = await Promise.allSettled([
              putChunk(`${path}/chunk?offset=${offset}`, data, digest, signal),
              end < size ? prepareChunk(input.file, end, chunkSize, input.digest, signal) : null,
            ]);
            if (write.status === "rejected") throw write.reason;
            signal.throwIfAborted();
            const chunk = write.value;
            if (chunk.offset !== end) throw new Error("Unexpected checkpoint");
            const elapsed = Math.max(performance.now() - started, 1);
            const speed = (chunk.offset - offset) * 1000 / elapsed;
            stats = {
              ...stats, chunks: stats.chunks + 1, lastChunkBytes: chunk.offset - offset,
              activeMs: stats.activeMs + elapsed, samples: [...stats.samples.slice(-29), speed],
            };
            update(id, { loaded: chunk.offset, speed, stats });
            offset = chunk.offset;
            if (read.status === "rejected") throw read.reason;
            prepared = read.value;
            if (input.adaptive) chunkSize = adaptChunkSize(chunkSize, elapsed);
          }
          await request(path + "/complete", "POST", undefined, signal);
        }
        sent.current.set(id, input.file);
        sources.current.delete(id);
        const activeSeconds = Math.max(stats.activeMs / 1000, 0.001);
        const avgMbps = Number(((size * 8) / (activeSeconds * 1_000_000)).toFixed(2));
        const peakBps = stats.samples.length ? Math.max(...stats.samples) : 0;
        const peakMbps = Number(((peakBps * 8) / 1_000_000).toFixed(2));
        trackEvent("transfer_completed", {
          direction: "send",
          size_bucket: sizeBucket(size),
          mode: stats.mode ?? (input.adaptive ? "adaptive" : "fixed"),
          avg_mbps: avgMbps,
          peak_mbps: peakMbps,
          chunks: stats.chunks,
          last_chunk_kb: Math.round(stats.lastChunkBytes / 1024),
          resumes: stats.resumes,
          duration_ms: Math.round(stats.activeMs),
        });
      } catch (error) {
        if (signal.aborted) return;
        finalStage = "paused";
        if (error instanceof ApiError && error.status === 412) onNoRecipient();
        const errorCode = error instanceof ApiError
          ? (error.status === 422 ? "checksum_mismatch" : error.status === 507 ? "storage_error" : error.status === 408 ? "network_drop" : "other")
          : "network_drop";
        trackEvent("transfer_failed", {
          direction: "send",
          size_bucket: sizeBucket(size),
          mode: stats.mode ?? (input.adaptive ? "adaptive" : "fixed"),
          chunks: stats.chunks,
          resumes: stats.resumes,
          duration_ms: Math.round(stats.activeMs),
          error_code: errorCode,
        });
        detail = error instanceof ApiError ? error.message : "Connection interrupted. Resume when the host is reachable.";
      } finally {
        active.current = null;
        if (signal.aborted) {
          // Wake the scheduler after the cancellation request and upload settle independently.
          setItems((previous) => [...previous]);
        } else {
          update(id, finalStage === "sent" ? { stage: "sent", loaded: size, sha256: input.digest } : { stage: finalStage, detail });
        }
      }
    }
    void transfer(source);
  }, [items, onNoRecipient]);

  function enqueue(files: File[], adaptive: boolean) {
    const added = files.map((file): QueueItem => {
      const id = bytesToHex(crypto.getRandomValues(new Uint8Array(16)));
      sources.current.set(id, { file, adaptive });
      return {
        id, name: file.name, size: file.size, loaded: 0, checked: 0, speed: 0, stage: "queued",
        stats: { mode: adaptive ? "adaptive" : "fixed", chunks: 0, activeMs: 0, lastChunkBytes: 0, samples: [], resumes: 0 },
      };
    });
    setItems((previous) => [...previous.filter((item) => item.stage !== "sent" && item.stage !== "cancelled"), ...added]);
  }

  function pause(id: string) {
    if (active.current?.id !== id) return;
    active.current.controller.abort();
    update(id, { stage: "paused", speed: 0 });
  }

  function resume(id: string) {
    update(id, { stage: "queued", detail: undefined });
  }

  async function cancel(id: string) {
    update(id, { stage: "cancelling", detail: undefined });
    if (active.current?.id === id) active.current.controller.abort();
    try {
      const beginning = sources.current.get(id)?.beginning;
      if (beginning) {
        await beginning.catch(() => {});
        await request(transferPath(id), "DELETE");
      }
      sources.current.delete(id);
      update(id, { stage: "cancelled" });
      const current = items.find(item => item.id === id);
      if (current) {
        trackEvent("transfer_failed", {
          direction: "send",
          size_bucket: sizeBucket(current.size),
          mode: current.stats.mode ?? "adaptive",
          chunks: current.stats.chunks,
          resumes: current.stats.resumes,
          duration_ms: Math.round(current.stats.activeMs),
          error_code: "cancelled",
        });
      }
    } catch (error) {
      if (error instanceof ApiError && error.status === 409) {
        const source = sources.current.get(id);
        if (source) sent.current.set(id, source.file);
        sources.current.delete(id);
        update(id, { stage: "sent" });
      } else {
        update(id, { stage: "cancel pending", detail: "Reconnect, then retry cancellation to clear the partial upload." });
      }
    }
  }

  return { items, enqueue, pause, resume, cancel, localFile: (id: string) => sent.current.get(id) };
}

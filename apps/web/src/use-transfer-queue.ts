import { useEffect, useRef, useState } from "react";
import { sha256 } from "@noble/hashes/sha2.js";
import { bytesToHex } from "@noble/hashes/utils.js";
import { ApiError, putChunk, request, type TransferCheckpoint, type UploadStats } from "./api";
import { adaptChunkSize, FIXED_CHUNK_BYTES } from "./transfer-policy";

type Stage = "queued" | "preparing" | "sending" | "paused" | "cancelling" | "cancel pending" | "cancelled" | "sent";
export type QueueItem = {
  id: string; name: string; size: number; loaded: number; speed: number; stage: Stage; detail?: string;
  stats: UploadStats;
  sha256?: string;
};
type Source = { file: File; adaptive: boolean; digest?: string; beginning?: Promise<TransferCheckpoint> };
const transferPath = (id: string) => `/api/transfers/${id}`;

async function hashFile(file: File, signal: AbortSignal) {
  const hash = sha256.create();
  for (let offset = 0; offset < file.size; offset += FIXED_CHUNK_BYTES) {
    signal.throwIfAborted();
    hash.update(new Uint8Array(await file.slice(offset, offset + FIXED_CHUNK_BYTES).arrayBuffer()));
  }
  return bytesToHex(hash.digest());
}

export function useTransferQueue(onNoRecipient: () => void) {
  const [items, setItems] = useState<QueueItem[]>([]);
  const sources = useRef(new Map<string, Source>());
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
      update(id, { stage: input.digest ? "sending" : "preparing", detail: undefined, speed: 0 });
      let finalStage: Stage = "sent";
      let detail: string | undefined;
      try {
        input.digest ??= await hashFile(input.file, signal);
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
          while (offset < size) {
            const data = await input.file.slice(offset, offset + chunkSize).arrayBuffer();
            const digest = bytesToHex(sha256(new Uint8Array(data)));
            const started = performance.now();
            const chunk = await putChunk(`${path}/chunk?offset=${offset}`, data, digest, signal);
            const elapsed = Math.max(performance.now() - started, 1);
            const speed = (chunk.offset - offset) * 1000 / elapsed;
            stats = {
              ...stats, chunks: stats.chunks + 1, lastChunkBytes: chunk.offset - offset,
              activeMs: stats.activeMs + elapsed, samples: [...stats.samples.slice(-29), speed],
            };
            update(id, { loaded: chunk.offset, speed, stats });
            offset = chunk.offset;
            if (input.adaptive) chunkSize = adaptChunkSize(chunkSize, elapsed);
          }
          await request(path + "/complete", "POST", undefined, signal);
        }
        sources.current.delete(id);
      } catch (error) {
        if (signal.aborted) return;
        finalStage = "paused";
        if (error instanceof ApiError && error.status === 412) onNoRecipient();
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
        id, name: file.name, size: file.size, loaded: 0, speed: 0, stage: "queued",
        stats: { mode: adaptive ? "adaptive" : "fixed", chunks: 0, activeMs: 0, lastChunkBytes: 0, samples: [], resumes: 0 },
      };
    });
    setItems((previous) => [...previous.filter((item) => item.stage !== "sent" && item.stage !== "cancelled"), ...added]);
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
    } catch (error) {
      if (error instanceof ApiError && error.status === 409) {
        sources.current.delete(id);
        update(id, { stage: "sent" });
      } else {
        update(id, { stage: "cancel pending", detail: "Reconnect, then retry cancellation to clear the partial upload." });
      }
    }
  }

  return { items, enqueue, resume, cancel };
}

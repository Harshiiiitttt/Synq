import { useEffect, useState } from "react";
import { Activity, CheckCircle2, Download, LoaderCircle } from "lucide-react";
import { ApiError, request, type SharedFile, type UploadStats } from "../api";
import { progressBytes, type QueueItem } from "../use-transfer-queue";
import { Modal } from "./session-tools";
import { Button, buttonVariants } from "./ui/button";
import "./smart-transfer.css";
import { FilePreview } from "./file-preview";

export function timeLeft(seconds: number) {
  const n = Math.max(1, Math.ceil(seconds));
  return n < 60 ? n + "s left" : Math.floor(n / 60) + "m " + n % 60 + "s left";
}

export function formatBytes(bytes: number) {
  if (bytes < 1024) return Math.round(bytes) + " B";
  const power = Math.min(Math.floor(Math.log(bytes) / Math.log(1024)), 3);
  return (bytes / 1024 ** power).toFixed(1) + " " + ["B", "KiB", "MiB", "GiB"][power];
}

function SpeedGraph({ samples }: { samples: number[] }) {
  if (samples.length < 2) return null;
  const max = Math.max(...samples, 1);
  const path = samples.map((speed, i) => (i ? "L" : "M") + i * 360 / (samples.length - 1) + " " + (78 - speed * 74 / max)).join(" ");
  return <figure className="speed-graph">
    <svg viewBox="0 0 360 80" preserveAspectRatio="none" aria-hidden="true">
      <defs>
        <linearGradient id="speed-fade" x2="0" y2="1">
          <stop stopColor="#80c5ff" stopOpacity=".26" />
          <stop offset="1" stopColor="#2464ef" stopOpacity="0" />
        </linearGradient>
      </defs>
      <path d={path + "V80H0Z"} fill="url(#speed-fade)" />
      <path d={path} fill="none" stroke="#8ddcff" strokeWidth="2" strokeLinejoin="round" vectorEffect="non-scaling-stroke" />
    </svg>
    <figcaption>Last {samples.length} chunks · Peak {formatBytes(max)}/s</figcaption>
  </figure>;
}

function Measurements({ data, bytes, live }: { data: UploadStats; bytes: number; live: boolean }) {
  const last = data.samples.at(-1);
  const rate = live ? last : data.activeMs > 0 ? bytes * 1000 / data.activeMs : null;
  return <>
    <div className="rate">
      <p>{live ? "Upload speed" : "Average upload speed"}</p>
      <strong>{rate ? formatBytes(rate) + "/s" : "—"}</strong>
      <SpeedGraph samples={data.samples} />
    </div>
    <dl className="metrics">
      {live && data.activeMs > 0 && <div><dt>Average speed</dt><dd>{formatBytes(bytes * 1000 / data.activeMs)}/s</dd></div>}
      <div><dt>Transfer mode</dt><dd>{data.mode ?? "Unspecified"}</dd></div>
      <div><dt>Active time</dt><dd>{data.activeMs < 1000 ? Math.ceil(data.activeMs) + " ms" : (data.activeMs / 1000).toFixed(1) + " s"}</dd></div>
      <div><dt>Verified chunks</dt><dd>{data.chunks}</dd></div>
      <div><dt>Last chunk</dt><dd>{data.lastChunkBytes ? formatBytes(data.lastChunkBytes) : "—"}</dd></div>
      <div><dt>Resumes</dt><dd>{data.resumes}</dd></div>
    </dl>
    {data.mode && <p>{data.mode === "adaptive"
      ? "Adaptive uses the host’s response time to adjust chunks between 256 KiB and 4 MiB."
      : "Fixed uses 1 MiB chunks. The final chunk can be smaller."}</p>}
  </>;
}

type Props = { file?: SharedFile; item?: QueueItem; local?: File; close: () => void };
export function SmartTransfer({ file, item, local, close }: Props) {
  const [remote, setRemote] = useState<UploadStats | "unavailable" | "error">();
  const [retry, setRetry] = useState(0);
  const done = !!file || item?.stage === "sent";
  const id = file?.id ?? item?.id;
  useEffect(() => {
    if (!done || !id) return;
    const controller = new AbortController();
    request<UploadStats>("/api/files/" + id + "/stats", "GET", undefined, controller.signal)
      .then(setRemote).catch(error => {
        if (!controller.signal.aborted) setRemote(error instanceof ApiError && error.status === 404 ? "unavailable" : "error");
      });
    return () => controller.abort();
  }, [done, id, retry]);

  const selected = file ?? item;
  if (!selected) return null;
  const { size, name, sha256 } = selected;
  const stats = typeof remote === "object" ? remote : item?.stats;
  const received = file && !file.isOwn;
  const bytes = done ? size : item ? progressBytes(item) : 0;
  const preparing = !done && item?.stage === "preparing";
  const live = !done && item?.stage === "sending" && bytes < size;
  return <Modal title="Smart Transfer" close={close}>
    <div className="smart-transfer">
      <h2><Activity size={21} /> Smart Transfer</h2>
      <div className="detail-file">
        <strong dir="auto">{name}</strong>
        <p>{formatBytes(size)} · {done ? received ? "From " + (file.sender || "another device") : "Sent by you" : item?.stage === "sending" && !live ? "Verifying file" : item?.stage}</p>
      </div>
      {done && <FilePreview name={name} size={size} local={local} url={received ? "/api/files/" + id : undefined} />}
      {!done && item && <>
        <div className="phase-progress">
          <p><span>{formatBytes(bytes)} {preparing ? "checked locally" : "verified"}{live && item.speed > 0 && bytes < size && " · " + timeLeft((size - bytes) / item.speed)}</span>
            <strong>{Math.floor(bytes * 100 / (size || 1))}%</strong></p>
          <progress key={item.stage} aria-label={preparing ? "Bytes checked locally" : "Verified bytes"} max={size || 1} value={bytes} />
        </div>
        {item.detail && <p className="error">{item.detail}</p>}
      </>}
      {preparing ? <p>Synq is calculating the SHA-256 checksum. Sending starts automatically after this check.</p>
        : stats ? <Measurements data={stats} bytes={bytes} live={live} />
        : remote === "error" ? <Button onClick={() => { setRemote(undefined); setRetry(n => n + 1); }}>Retry loading statistics</Button>
        : remote === "unavailable" ? <p>Upload measurements aren’t available for this file.</p>
        : <LoaderCircle className="spinner" aria-label="Loading statistics" />}
      {done && sha256 && <details>
        <summary><CheckCircle2 size={17} /> SHA-256 checksum</summary>
        <code>{sha256}</code>
      </details>}
      {received && <a className={buttonVariants({ variant: "primary" })} href={"/api/files/" + id} download><Download /> Download file</a>}
    </div>
  </Modal>;
}

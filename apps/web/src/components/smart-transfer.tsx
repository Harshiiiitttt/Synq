import { useEffect, useState } from "react";
import { Check, CheckCircle2, Copy, Download, LoaderCircle, X } from "lucide-react";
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

function shortHash(hash: string) {
  if (hash.length <= 14) return hash;
  return `${hash.slice(0, 6)}…${hash.slice(-6)}`;
}

function SpeedGraph({ samples }: { samples: number[] }) {
  if (samples.length < 2) return null;
  const max = Math.max(...samples, 1);
  const points = samples.map((speed, i) => ({
    x: 4 + i * 102 / (samples.length - 1),
    y: 36 - speed * 30 / max,
  }));
  const peak = points[samples.indexOf(Math.max(...samples))];
  let path = `M4 ${points[0].y}`;
  for (let i = 1; i < points.length; i++) {
    const a = points[i - 1], b = points[i];
    const mid = (a.x + b.x) / 2;
    path += ` C${mid} ${a.y} ${mid} ${b.y} ${b.x} ${b.y}`;
  }
  return (
    <figure className="speed-graph">
      <svg viewBox="0 0 110 40" preserveAspectRatio="none" aria-hidden="true">
        <defs>
          <linearGradient id="speed-fade-light" x2="0" y2="1">
            <stop stopColor="#205bea" stopOpacity="0.18" />
            <stop offset="1" stopColor="#205bea" stopOpacity="0" />
          </linearGradient>
        </defs>
        <path d={path + "V40H4Z"} fill="url(#speed-fade-light)" />
        <path d={path} fill="none" stroke="var(--accent)" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" vectorEffect="non-scaling-stroke" />
        <circle cx={peak.x} cy={peak.y} r="3" fill="var(--accent)" />
      </svg>
    </figure>
  );
}

function Measurements({ data, bytes, live }: { data: UploadStats; bytes: number; live: boolean }) {
  const last = data.samples.at(-1);
  const rate = live ? last : data.activeMs > 0 ? (bytes * 1000) / data.activeMs : null;
  return (
    <>
      <div className="rate">
        <div><p>{live ? "Upload speed" : "Average speed"}</p>
        <strong>{rate ? formatBytes(rate) + "/s" : "—"}</strong></div>
        <SpeedGraph samples={data.samples} />
      </div>
      <dl className="metrics">
        {data.samples.length > 0 && <div><dt>Recent peak</dt><dd>{formatBytes(Math.max(...data.samples))}/s</dd></div>}
        {data.activeMs > 0 && <div className={live ? "average-rate" : undefined}><dt>{live ? "Average" : "Resumes"}</dt><dd>{live ? formatBytes(bytes * 1000 / data.activeMs) + "/s" : data.resumes}</dd></div>}
        <div><dt>Mode</dt><dd>{data.mode ?? "Adaptive"}</dd></div>
        <div><dt>Chunks</dt><dd>{data.chunks} verified</dd></div>
        <div><dt>Chunk size</dt><dd>{data.lastChunkBytes ? formatBytes(data.lastChunkBytes) : "—"}</dd></div>
        <div><dt>Active time</dt><dd>{data.activeMs < 1000 ? Math.ceil(data.activeMs) + " ms" : (data.activeMs / 1000).toFixed(1) + "s"}</dd></div>
      </dl>
    </>
  );
}

type Props = {
  file?: SharedFile;
  item?: QueueItem;
  local?: File;
  docked?: boolean;
  close: () => void;
};

export function SmartTransfer({ file, item, local, docked, close }: Props) {
  const [remote, setRemote] = useState<UploadStats | "unavailable" | "error">();
  const [retry, setRetry] = useState(0);
  const [copied, setCopied] = useState(false);
  const [manualCopy, setManualCopy] = useState(false);
  const done = !!file || item?.stage === "sent";
  const id = file?.id ?? item?.id;

  useEffect(() => {
    if (!done || !id) return;
    const controller = new AbortController();
    request<UploadStats>("/api/files/" + id + "/stats", "GET", undefined, controller.signal)
      .then(setRemote)
      .catch(error => {
        if (!controller.signal.aborted) {
          setRemote(error instanceof ApiError && error.status === 404 ? "unavailable" : "error");
        }
      });
    return () => controller.abort();
  }, [done, id, retry]);

  useEffect(() => {
    if (!docked) return;
    const onKey = (e: KeyboardEvent) => {
      if (e.key === "Escape" && !document.querySelector("dialog[open]")) close();
    };
    document.addEventListener("keydown", onKey);
    return () => document.removeEventListener("keydown", onKey);
  }, [docked, close]);

  useEffect(() => {
    if (!copied) return;
    const timer = window.setTimeout(() => setCopied(false), 1600);
    return () => window.clearTimeout(timer);
  }, [copied]);

  const selected = file ?? item;
  if (!selected) return null;

  const { size, name, sha256 } = selected;
  const stats = typeof remote === "object" ? remote : item?.stats;
  const received = file && !file.isOwn;
  const bytes = done ? size : item ? progressBytes(item) : 0;
  const preparing = !done && item?.stage === "preparing";
  const live = !done && item?.stage === "sending" && bytes < size;

  async function copyHash() {
    if (!sha256) return;
    try {
      await navigator.clipboard.writeText(sha256);
      setManualCopy(false);
      setCopied(true);
    } catch {
      setManualCopy(true);
    }
  }

  const body = (
    <div className="smart-transfer">
      <div className="inspector-head">
        <div className="detail-file">
          <strong dir="auto" title={name}>{name}</strong>
          <p>
            {formatBytes(size)} · {done ? (received ? "From " + (file.sender || "another device") : "Sent by you") : item?.stage === "sending" && !live ? "Verifying file" : item?.stage}
          </p>
        </div>
        {docked && (
          <button type="button" className="inspector-close" aria-label="Close details" title="Close" onClick={close}>
            <X size={16} />
          </button>
        )}
      </div>
      {done && <FilePreview name={name} size={size} local={local} url={received ? "/api/files/" + id : undefined} />}
      {!done && item && (
        <div className="phase-progress">
          <p>
            <span>
              {formatBytes(bytes)} {preparing ? "checked locally" : "verified"}
              {live && item.speed > 0 && bytes < size && " · " + timeLeft((size - bytes) / item.speed)}
            </span>
            <strong>{Math.floor((bytes * 100) / (size || 1))}%</strong>
          </p>
          <progress
            key={item.stage}
            aria-label={preparing ? "Bytes checked locally" : "Verified bytes"}
            max={size || 1}
            value={bytes}
          />
          {item.detail && <p className="error">{item.detail}</p>}
        </div>
      )}
      {preparing ? (
        <p className="stats-note">Calculating SHA-256 checksum locally. Sending starts automatically after this check.</p>
      ) : stats ? (
        <Measurements data={stats} bytes={bytes} live={live} />
      ) : remote === "error" ? (
        <Button variant="outline" style={{ marginTop: 14 }} onClick={() => { setRemote(undefined); setRetry(n => n + 1); }}>
          Retry loading statistics
        </Button>
      ) : remote === "unavailable" ? (
        <p className="stats-note">Upload measurements aren’t available for this file.</p>
      ) : (
        <LoaderCircle className="spinner" style={{ marginTop: 16 }} aria-label="Loading statistics" />
      )}
      {done && sha256 && (
        <div className="checksum-row" title={sha256}>
          <CheckCircle2 size={15} aria-hidden="true" />
          <span className="checksum-text">SHA-256 verified · {shortHash(sha256)}</span>
          <button
            type="button"
            className="copy-btn"
            data-copied={copied || undefined}
            aria-label={copied ? "Copied SHA-256" : "Copy SHA-256"}
            title={copied ? "Copied" : "Copy full SHA-256"}
            onClick={() => void copyHash()}
          >
            {copied ? <Check key="done" size={14} /> : <Copy key="copy" size={14} />}
          </button>
        </div>
      )}
      {manualCopy && sha256 && (
        <input readOnly autoFocus aria-label="Full SHA-256" value={sha256}
          onFocus={event => event.currentTarget.select()} className="text-field" />
      )}
      {received && (
        <div className="preview-actions">
          <a className={buttonVariants({ variant: "primary", className: "inspector-download" })}
            href={"/api/files/" + id} download aria-label={"Download file · " + formatBytes(size)}>
            <Download size={16} /> Download · {formatBytes(size)}
          </a>
        </div>
      )}
    </div>
  );

  if (docked) {
    return (
      <div className="inspector-inner" key={id}>
        {body}
      </div>
    );
  }

  return (
    <Modal title="Smart Transfer" close={close}>
      {body}
    </Modal>
  );
}

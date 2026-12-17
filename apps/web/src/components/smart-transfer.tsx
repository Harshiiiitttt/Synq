import { useEffect, useState } from "react";
import { Activity, Check, Copy, Download, LoaderCircle, Pause, Play, ShieldCheck, X } from "lucide-react";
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

export function shortHash(hash: string) {
  if (hash.length <= 14) return hash;
  return `${hash.slice(0, 6)}…${hash.slice(-6)}`;
}

function shortRate(bytesPerSec: number) {
  if (bytesPerSec <= 0) return "0";
  if (bytesPerSec < 1024) return `${Math.round(bytesPerSec)} B/s`;
  const power = Math.min(Math.floor(Math.log(bytesPerSec) / Math.log(1024)), 3);
  const val = bytesPerSec / 1024 ** power;
  return `${val >= 100 ? Math.round(val) : val.toFixed(1)} ${["B", "KiB", "MiB", "GiB"][power]}/s`;
}

function SpeedGraph({ samples, live }: { samples: number[]; live: boolean }) {
  if (samples.length < 2) return null;
  const peakVal = Math.max(...samples, 1);
  const padLeft = 56;
  const padRight = 8;
  const padTop = 10;
  const padBottom = 18;
  const width = 320;
  const height = 112;
  const plotW = width - padLeft - padRight;
  const plotH = height - padTop - padBottom;

  const points = samples.map((speed, i) => ({
    x: padLeft + (i * plotW) / (samples.length - 1),
    y: padTop + plotH - (speed * plotH) / peakVal,
  }));

  const peakIdx = samples.indexOf(Math.max(...samples));
  const peakPt = points[peakIdx];
  const lastPt = points[points.length - 1];

  let path = `M${points[0].x.toFixed(1)} ${points[0].y.toFixed(1)}`;
  for (let i = 1; i < points.length; i++) {
    const a = points[i - 1], b = points[i];
    const mid = ((a.x + b.x) / 2).toFixed(1);
    path += ` C${mid} ${a.y.toFixed(1)} ${mid} ${b.y.toFixed(1)} ${b.x.toFixed(1)} ${b.y.toFixed(1)}`;
  }

  const baseY = padTop + plotH;
  const midY = padTop + plotH / 2;

  return (
    <figure className="speed-graph" aria-label="Transfer speed over time">
      <svg viewBox={`0 0 ${width} ${height}`} preserveAspectRatio="xMidYMid meet" aria-hidden="true">
        <defs>
          <linearGradient id="speed-fade-light" x2="0" y2="1">
            <stop stopColor="var(--accent)" stopOpacity="0.22" />
            <stop offset="1" stopColor="var(--accent)" stopOpacity="0" />
          </linearGradient>
        </defs>

        {/* Horizontal gridlines & Y-axis labels */}
        <line x1={padLeft} y1={padTop} x2={width - padRight} y2={padTop} className="graph-grid" />
        <line x1={padLeft} y1={midY} x2={width - padRight} y2={midY} className="graph-grid" />
        <line x1={padLeft} y1={baseY} x2={width - padRight} y2={baseY} className="graph-axis" />

        <text x={padLeft - 6} y={padTop + 3} textAnchor="end" className="graph-label">{shortRate(peakVal)}</text>
        <text x={padLeft - 6} y={midY + 3} textAnchor="end" className="graph-label">{shortRate(peakVal / 2)}</text>
        <text x={padLeft - 6} y={baseY + 3} textAnchor="end" className="graph-label">0</text>

        {/* Area & line */}
        <path className="graph-area" d={`${path} V${baseY} H${padLeft} Z`} fill="url(#speed-fade-light)" />
        <path className="graph-line" d={path} fill="none" stroke="var(--accent)" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" />

        {/* Peak & current markers */}
        <circle className="graph-peak" cx={peakPt.x} cy={peakPt.y} r="3.2" fill="var(--surface)" stroke="var(--accent)" strokeWidth="2" />
        {live && <circle className="graph-live-dot" cx={lastPt.x} cy={lastPt.y} r="3.5" fill="var(--accent)" />}

        {/* X-axis labels */}
        <text x={padLeft} y={height - 2} textAnchor="start" className="graph-label">Start</text>
        <text x={width - padRight} y={height - 2} textAnchor="end" className="graph-label">{live ? "Live" : "Complete"}</text>
      </svg>
    </figure>
  );
}

function Measurements({ data, bytes, live }: { data: UploadStats; bytes: number; live: boolean }) {
  const current = data.samples.at(-1) ?? null;
  const average = data.activeMs > 0 ? (bytes * 1000) / data.activeMs : null;
  const peak = data.samples.length > 0 ? Math.max(...data.samples) : null;
  const isAdaptive = (data.mode ?? "adaptive") === "adaptive";

  return (
    <>
      <div className="speed-card">
        <div className="speed-stats">
          <div className="speed-stat">
            <span>{live ? "Current" : "Final"}</span>
            <strong>{current ? formatBytes(current) + "/s" : "—"}</strong>
          </div>
          <div className="speed-stat">
            <span>Average</span>
            <strong>{average ? formatBytes(average) + "/s" : "—"}</strong>
          </div>
          <div className="speed-stat">
            <span>Peak</span>
            <strong>{peak ? formatBytes(peak) + "/s" : "—"}</strong>
          </div>
        </div>
        <SpeedGraph samples={data.samples} live={live} />
      </div>

      <div className="engine-card">
        <div className="engine-head">
          <span className="engine-title">
            <Activity size={14} aria-hidden="true" />
            Adaptive engine
          </span>
          <span className="engine-badge" data-adaptive={isAdaptive || undefined}>
            {isAdaptive ? (live ? "Auto-tuning" : "Adaptive") : "Fixed"}
          </span>
        </div>
        <dl className="metrics">
          <div><dt>Mode</dt><dd>{data.mode ?? "Adaptive"}</dd></div>
          <div><dt>Chunks</dt><dd>{data.chunks} verified</dd></div>
          <div><dt>Chunk size</dt><dd>{data.lastChunkBytes ? formatBytes(data.lastChunkBytes) : "—"}</dd></div>
          <div>
            <dt>Active time</dt>
            <dd>{data.activeMs < 1000 ? Math.ceil(data.activeMs) + " ms" : (data.activeMs / 1000).toFixed(1) + "s"}</dd>
          </div>
          {data.resumes > 0 && (
            <div><dt>Resumes</dt><dd>{data.resumes}</dd></div>
          )}
        </dl>
      </div>
    </>
  );
}

type Props = {
  file?: SharedFile;
  item?: QueueItem;
  local?: File;
  docked?: boolean;
  onPause?: (id: string) => void;
  onResume?: (id: string) => void;
  onCancel?: (id: string) => void;
  close: () => void;
};

export function SmartTransfer({ file, item, local, docked, onPause, onResume, onCancel, close }: Props) {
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
  const isPaused = !done && item?.stage === "paused";
  const canPause = live && !!onPause && !!item;
  const canResume = isPaused && !!onResume && !!item;
  const canCancel = !done && !!item && !!onCancel && ["queued", "preparing", "sending", "paused", "cancel pending"].includes(item.stage);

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
            {done && (
              <span className="detail-done-dot" aria-hidden="true">
                <Check size={11} strokeWidth={2.8} />
              </span>
            )}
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
          <ShieldCheck size={15} aria-hidden="true" />
          <span className="checksum-text">
            {stats?.chunks ? `${stats.chunks} chunks · ` : ""}SHA-256 · {shortHash(sha256)}
          </span>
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

      {(canPause || canResume || canCancel) && item && (
        <div className="preview-actions transfer-control-actions">
          {canPause && (
            <Button variant="outline" onClick={() => onPause(item.id)}>
              <Pause size={15} /> Pause
            </Button>
          )}
          {canResume && (
            <Button variant="primary" className="inspector-resume" onClick={() => onResume(item.id)}>
              <Play size={15} /> Resume
            </Button>
          )}
          {canCancel && (
            <Button variant="outline" onClick={() => onCancel(item.id)}>
              <X size={15} /> {item.stage === "cancel pending" ? "Retry cancel" : "Cancel"}
            </Button>
          )}
        </div>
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

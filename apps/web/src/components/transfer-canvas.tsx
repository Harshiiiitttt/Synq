import { Check, Laptop, Monitor, Pause, Play, Smartphone, Tablet, ArrowUpRight, X } from "lucide-react";
import type { ConnectedDevice } from "../api";
import { progressBytes, type QueueItem } from "../use-transfer-queue";
import { Button } from "./ui/button";
import { formatBytes, timeLeft } from "./smart-transfer";
import "./transfer-canvas.css";

function DeviceOutlineIcon({ name, size = 22 }: { name: string; size?: number }) {
  const lower = name.toLowerCase();
  if (/iphone|android|pixel|galaxy|phone|nothing|oneplus|xiaomi|redmi|poco|moto|mobile/.test(lower)) {
    return <Smartphone size={size} strokeWidth={1.6} aria-hidden="true" />;
  }
  if (/ipad|tablet|tab\b/.test(lower)) {
    return <Tablet size={size} strokeWidth={1.6} aria-hidden="true" />;
  }
  if (/windows|desktop|pc|linux|imac|workstation/.test(lower)) {
    return <Monitor size={size} strokeWidth={1.6} aria-hidden="true" />;
  }
  return <Laptop size={size} strokeWidth={1.6} aria-hidden="true" />;
}

function CanvasSpeedBackground({ samples, completed }: { samples: number[]; completed: boolean }) {
  if (samples.length < 2) return null;
  const max = Math.max(...samples, 1);
  const width = 480;
  const height = 88;
  const points = samples.map((speed, i) => ({
    x: (i * width) / (samples.length - 1),
    y: height - 8 - (speed * (height - 22)) / max,
  }));
  let path = `M0 ${points[0].y.toFixed(1)}`;
  for (let i = 1; i < points.length; i++) {
    const a = points[i - 1];
    const b = points[i];
    const mid = ((a.x + b.x) / 2).toFixed(1);
    path += ` C${mid} ${a.y.toFixed(1)} ${mid} ${b.y.toFixed(1)} ${b.x.toFixed(1)} ${b.y.toFixed(1)}`;
  }
  const stroke = completed ? "var(--green)" : "var(--accent)";
  return (
    <svg className="canvas-speed-bg" viewBox={`0 0 ${width} ${height}`} preserveAspectRatio="none" aria-hidden="true">
      <defs>
        <linearGradient id="canvas-speed-fill" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0%" stopColor={stroke} stopOpacity="0.16" />
          <stop offset="100%" stopColor={stroke} stopOpacity="0" />
        </linearGradient>
      </defs>
      <path className="canvas-speed-area" d={`${path} V${height} H0 Z`} fill="url(#canvas-speed-fill)" />
      <path className="canvas-speed-line" d={path} fill="none" stroke={stroke} strokeOpacity="0.32" strokeWidth="1.75" strokeLinecap="round" vectorEffect="non-scaling-stroke" />
    </svg>
  );
}

type Props = {
  items: QueueItem[];
  completedItem?: QueueItem;
  selfName: string;
  devices: ConnectedDevice[];
  onPause: (id: string) => void;
  onResume: (id: string) => void;
  onCancel: (id: string) => void;
  onOpenDetails: (id: string) => void;
};

export function TransferCanvas({
  items,
  completedItem,
  selfName,
  devices,
  onPause,
  onResume,
  onCancel,
  onOpenDetails,
}: Props) {
  const primary =
    items.find(i => i.stage === "sending" || i.stage === "preparing") ??
    items.find(i => i.stage === "queued") ??
    items.find(i => i.stage === "paused") ??
    items[0] ??
    completedItem;

  if (!primary) return null;

  const isCompleted = primary.stage === "sent";
  const rest = items.filter(i => i.id !== primary.id);
  const bytes = isCompleted ? primary.size : progressBytes(primary);
  const pct = isCompleted ? 100 : Math.floor((bytes * 100) / (primary.size || 1));
  const isSending = primary.stage === "sending" && primary.loaded < primary.size;
  const isVerifying = primary.stage === "sending" && primary.loaded === primary.size;
  const isPaused = primary.stage === "paused";
  const isPreparing = primary.stage === "preparing";
  const isLiveFlight = isSending || isPreparing || isVerifying;

  const targetLabel =
    devices.length === 1
      ? devices[0].name
      : devices.length > 1
        ? `${devices.length} devices`
        : "Connected device";

  const statusHeading = isCompleted
    ? "File sent"
    : isPreparing
      ? "Preparing your file"
      : isVerifying
        ? "Verifying file"
        : isPaused
          ? "Transfer paused"
          : primary.stage === "cancelling"
            ? "Cancelling transfer"
            : primary.stage === "cancel pending"
              ? "Cancel pending"
              : rest.length > 0
                ? "Sending your files"
                : "Sending your file";

  const eta = isSending && primary.speed > 0 && bytes < primary.size
    ? timeLeft((primary.size - bytes) / primary.speed)
    : undefined;

  return (
    <section
      className="transfer-canvas queue"
      data-stage={primary.stage}
      data-completed={isCompleted || undefined}
      aria-label="Active transfer"
    >
      <div className="canvas-card">
        <div className="canvas-route" aria-label={`From ${selfName} to ${targetLabel}`}>
          <div className="canvas-device">
            <span className="canvas-device-icon">
              <DeviceOutlineIcon name={selfName} />
            </span>
            <strong dir="auto" title={selfName}>{selfName}</strong>
          </div>

          <div className="canvas-link" data-active={isLiveFlight || undefined} data-completed={isCompleted || undefined} aria-hidden="true">
            <svg className="canvas-dots" viewBox="0 0 180 24" preserveAspectRatio="none">
              <line x1="4" y1="12" x2="176" y2="12" />
            </svg>
            {isCompleted ? (
              <span className="canvas-plane canvas-done-badge">
                <Check size={15} strokeWidth={2.6} />
              </span>
            ) : (
              <span className="canvas-plane">
                <img src="/plane.svg" alt="" width="24" height="19" />
              </span>
            )}
          </div>

          <div className="canvas-device">
            <span className="canvas-device-icon">
              <DeviceOutlineIcon name={devices[0]?.name ?? targetLabel} />
            </span>
            <strong dir="auto" title={targetLabel}>{targetLabel}</strong>
          </div>
        </div>

        <div className="canvas-heading">
          <span className="canvas-status-label">
            {isCompleted && (
              <span className="completion-check" aria-hidden="true">
                <svg viewBox="0 0 18 18" width="16" height="16">
                  <circle cx="9" cy="9" r="8" fill="none" stroke="currentColor" strokeWidth="1.6" />
                  <path d="M5.5 9.2L7.8 11.5L12.6 6.7" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" />
                </svg>
              </span>
            )}
            {statusHeading}
          </span>
          <h2 className="canvas-filename" dir="auto" title={primary.name}>{primary.name}</h2>
        </div>

        <div className="canvas-progress-panel">
          <CanvasSpeedBackground samples={primary.stats.samples} completed={isCompleted} />

          <div className="canvas-progress-row">
            <div className="canvas-track" aria-hidden="true">
              <span className="canvas-fill progress-fill" style={{ width: `${pct}%` }} />
            </div>
            <strong className="canvas-pct">{pct}%</strong>
          </div>

          <progress
            key={primary.stage}
            aria-label={(isPreparing ? "Preparation progress for " : "Verified upload progress for ") + primary.name}
            value={bytes}
            max={primary.size || 1}
          />

          <div className="canvas-telemetry">
            <span>{formatBytes(bytes)} / {formatBytes(primary.size)}</span>
            {isSending && primary.speed > 0 && (
              <span>{formatBytes(primary.speed)}/s</span>
            )}
            {eta && <span>{eta}</span>}
            {!isSending && !isCompleted && (
              <span className="stage">{isVerifying ? "Verifying" : primary.stage}</span>
            )}
            {isCompleted && primary.stats.activeMs > 0 && (
              <span>{formatBytes((primary.size * 1000) / primary.stats.activeMs)}/s avg</span>
            )}
          </div>
        </div>

        {primary.detail && <p className="error canvas-error">{primary.detail}</p>}

        {!isCompleted && (
          <div className="canvas-actions">
            {isSending && (
              <Button
                variant="outline"
                className="canvas-btn"
                aria-label={"Pause " + primary.name}
                onClick={() => onPause(primary.id)}
              >
                <Pause size={15} /> Pause
              </Button>
            )}
            {isPaused && (
              <Button
                variant="primary"
                className="canvas-btn"
                onClick={() => onResume(primary.id)}
              >
                <Play size={15} /> Resume
              </Button>
            )}
            {primary.stage === "cancel pending" && (
              <Button
                variant="outline"
                className="canvas-btn"
                onClick={() => onCancel(primary.id)}
              >
                Retry cancel
              </Button>
            )}
            {["queued", "preparing", "sending", "paused"].includes(primary.stage) && (
              <Button
                variant="outline"
                className="canvas-btn canvas-btn-cancel"
                aria-label={"Cancel " + primary.name}
                onClick={() => onCancel(primary.id)}
              >
                <X size={15} /> Cancel
              </Button>
            )}
          </div>
        )}

        <button
          type="button"
          className="file-trigger canvas-details-link"
          aria-haspopup="dialog"
          onClick={() => onOpenDetails(primary.id)}
        >
          <span>View transfer details</span>
          <ArrowUpRight size={15} aria-hidden="true" />
        </button>
      </div>

      {rest.length > 0 && (
        <div className="canvas-queued" aria-label="Queued files">
          <div className="canvas-queued-head">
            <span>Up next</span>
            <small>{rest.length} {rest.length === 1 ? "file" : "files"}</small>
          </div>
          <ul>
            {rest.map(item => {
              const itemBytes = progressBytes(item);
              const itemPct = Math.floor((itemBytes * 100) / (item.size || 1));
              return (
                <li key={item.id} data-stage={item.stage}>
                  <button
                    type="button"
                    className="canvas-queued-trigger"
                    onClick={() => onOpenDetails(item.id)}
                  >
                    <strong dir="auto">{item.name}</strong>
                    <small>
                      {formatBytes(item.size)} · {item.stage === "paused" ? `Paused (${itemPct}%)` : item.stage}
                    </small>
                  </button>
                  <div className="canvas-queued-actions">
                    {item.stage === "paused" && (
                      <Button variant="ghost" size="icon" aria-label={"Resume " + item.name} title="Resume" onClick={() => onResume(item.id)}>
                        <Play size={14} />
                      </Button>
                    )}
                    {["queued", "preparing", "sending", "paused"].includes(item.stage) && (
                      <Button variant="ghost" size="icon" aria-label={"Cancel " + item.name} title="Cancel" onClick={() => onCancel(item.id)}>
                        <X size={14} />
                      </Button>
                    )}
                  </div>
                </li>
              );
            })}
          </ul>
        </div>
      )}
    </section>
  );
}

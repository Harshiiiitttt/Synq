import { useEffect, useRef, useState, type CSSProperties, type ReactNode } from "react";
import {
  Check, ChevronRight, Download, File, FileArchive, FileAudio, FileImage,
  FileText, CirclePlay, LayoutGrid, List, Pause, Play, Search, Upload, X,
} from "lucide-react";
import type { ConnectedDevice, SharedFile } from "../api";
import { progressBytes, type useTransferQueue } from "../use-transfer-queue";
import { Button, buttonVariants } from "./ui/button";
import { Modal } from "./session-tools";
import { formatBytes } from "./smart-transfer";
import { FilePreview } from "./file-preview";

const IMAGE_THUMB_RE = /\.(png|webp|gif|avif|jpe?g|svg|bmp|heic|heif|ico)$/i;
const MAX_THUMB_BYTES = 15 * 1024 * 1024;

function FileIcon({ name, size = 22 }: { name: string; size?: number }) {
  const [Icon, kind] = IMAGE_THUMB_RE.test(name) ? [FileImage, "image"]
    : /\.(mp3|aac|wav|flac|m4a|ogg|opus)$/i.test(name) ? [FileAudio, "audio"]
    : /\.(mkv|mp4|mov|webm|avi|m4v|mpeg)$/i.test(name) ? [CirclePlay, "video"]
    : /\.(zip|tar|gz|7z|rar|bz2|xz|tgz)$/i.test(name) ? [FileArchive, "archive"]
    : /\.pdf$/i.test(name) ? [FileText, "pdf"]
    : /\.(docx?|txt|md|pptx?|xlsx?|csv|rtf|odt)$/i.test(name) ? [FileText, "doc"] : [File, "file"];
  const extension = name.slice(name.lastIndexOf(".") + 1).toUpperCase();
  const paper = kind === "pdf" || kind === "doc";
  return (
    <span className={`file-icon file-icon-${kind}`} aria-hidden="true">
      {size === 30 && paper ? (
        <svg className="paper-sheet" viewBox="0 0 132 138" fill="none">
          <path d="M1 138V10Q1 1 10 1H103L131 29V138" fill="var(--surface)" stroke="var(--key)" />
          <path d="M103 1V24Q103 29 108 29H131" fill="var(--track)" stroke="var(--key)" />
          <path d="M48 63V30Q48 25 53 25H72L84 37V65Q84 70 79 70H53Q48 70 48 65Z" fill="currentColor" />
          <path d="M72 25V37H84" fill="white" opacity=".58" />
          <text x="66" y="58" textAnchor="middle" fill="white" fontSize={extension.length > 3 ? 10 : 13} fontWeight="700">{extension}</text>
          <path d="M19 85H113M19 94H113M19 103H113M19 112H77" stroke="var(--muted)" strokeOpacity=".32" strokeWidth="2" />
        </svg>
      ) : size === 30 && kind === "archive" ? (
        <svg viewBox="0 0 40 48" width="40" height="48" fill="none">
          <path d="M2 7Q2 1 8 1H25L38 14V41Q38 47 32 47H8Q2 47 2 41Z" fill="currentColor" />
          <path d="M25 2V14H37" fill="#fff" opacity=".68" />
          <path d="M12 3V22M16 6V24" stroke="white" strokeWidth="4" strokeDasharray="3 3" />
          <path d="M11 24H17L19 36H9Z" stroke="white" strokeWidth="2.4" strokeLinejoin="round" />
        </svg>
      ) : size === 30 && kind === "video" ? (
        <span className="play-disc"><Play size={20} fill="white" /></span>
      ) : <Icon size={size} />}
    </span>
  );
}

function FileThumb({ file, local, size = 22 }: { file: RowFile; local?: File; size?: number }) {
  const tile = useRef<HTMLSpanElement>(null);
  const [visible, reveal] = useState(false);
  const rich = /\.(pdf|mp4|mov|m4v|webm|mkv|avi|ogv|3gp)$/i.test(file.name)
    && (local || (!file.isOwn && file.size <= MAX_THUMB_BYTES));
  useEffect(() => {
    if (!tile.current || !rich) return;
    const observer = new IntersectionObserver(entries => {
      if (entries.some(entry => entry.isIntersecting)) {
        reveal(true);
        observer.disconnect();
      }
    });
    observer.observe(tile.current);
    return () => observer.disconnect();
  }, [rich]);
  const [failed, setFailed] = useState(false);
  const [localUrl, setLocalUrl] = useState<string>();
  const eligible = !failed && IMAGE_THUMB_RE.test(file.name) && file.size > 0 && file.size <= MAX_THUMB_BYTES;

  useEffect(() => {
    if (!eligible || !local) return;
    const url = URL.createObjectURL(local);
    setLocalUrl(url);
    return () => URL.revokeObjectURL(url);
  }, [eligible, local]);

  const src = !eligible ? undefined : file.isOwn ? localUrl : `/api/files/${file.id}`;
  if (rich) {
    const icon = <FileIcon name={file.name} size={size} />;
    return <span ref={tile} className="rich-thumb" aria-hidden="true">
      {visible ? <FilePreview name={file.name} size={file.size} local={local}
        url={file.isOwn ? undefined : "/api/files/" + file.id} fallback={icon} /> : icon}
    </span>;
  }
  if (!src) return <FileIcon name={file.name} size={size} />;
  return (
    <span className="file-icon file-thumb">
      <img src={src} alt="" loading="lazy" onError={() => setFailed(true)} />
    </span>
  );
}

type Queue = ReturnType<typeof useTransferQueue>;

function QueueList({ queue, open }: { queue: Queue; open: (id: string) => void }) {
  const [expanded, setExpanded] = useState(false);
  const active = queue.items.filter(item => item.stage !== "sent" && item.stage !== "cancelled");
  const pending = active.filter(item => item.stage === "queued");
  const current = active.filter(item => item.stage !== "queued");
  useEffect(() => {
    if (!pending.length) setExpanded(false);
  }, [pending.length]);
  if (!active.length) return null;
  const grouped = pending.length > 0 && current.length > 0;
  const rows = grouped ? [...current, ...pending] : active;
  return (
    <ul className="queue" aria-label="Transfer queue">
      {rows.map((item, index) => {
        const waiting = item.stage === "queued";
        const pct = Math.floor((progressBytes(item) * 100) / (item.size || 1));
        const stageText = item.stage === "sending" && item.loaded === item.size ? "Verifying" : item.stage;
        return (
          <li key={item.id} data-stage={item.stage} hidden={grouped && waiting && !expanded}>
            <div className="row">
              <button className="file-trigger" aria-haspopup="dialog" title="Details" onClick={() => open(item.id)}>

                <span className="queue-body">
                  {waiting && <span className="queue-index">{index - current.length + 1}</span>}
                  <strong dir="auto">{item.name}</strong>
                  {waiting ? <small className="stage">{formatBytes(item.size)}</small> : <>
                  <span aria-hidden="true" className="progress-fill" style={{width: pct + "%"}} />
                  <progress
                    key={item.stage}
                    aria-label={(item.stage === "preparing" ? "Preparation progress for " : "Verified upload progress for ") + item.name}
                    value={progressBytes(item)}
                    max={item.size || 1}
                  />
                  <small className="stage">
                    {pct}%
                    {item.stage === "sending" && item.loaded < item.size && item.speed > 0
                      ? ` · ${formatBytes(item.speed)}/s`
                      : ` · ${stageText}`}
                  </small>
                  </>}
                </span>
              </button>
              <div className="queue-controls">
                {grouped && index === 0 && (
                  <button className="queue-toggle" aria-expanded={expanded}
                    aria-label={`${expanded ? "Hide" : "Show"} ${pending.length} queued files`}
                    onClick={() => setExpanded(value => !value)}>
                    +{pending.length}<ChevronRight size={13} />
                  </button>
                )}
                {item.stage === "sending" && item.loaded < item.size && (
                  <Button variant="ghost" size="icon" aria-label={"Pause " + item.name} title="Pause" onClick={() => queue.pause(item.id)}>
                    <Pause />
                  </Button>
                )}
                {item.stage === "paused" && (
                  <Button variant="outline" className="resume-btn" onClick={() => queue.resume(item.id)}>
                    <Play size={14} /><span className="sr-only">Resume</span>
                  </Button>
                )}
                {item.stage === "cancel pending" && (
                  <Button variant="outline" className="resume-btn" onClick={() => void queue.cancel(item.id)}>
                    Retry cancel
                  </Button>
                )}
                {["queued", "preparing", "sending", "paused"].includes(item.stage) && (
                  <Button variant="ghost" size="icon" aria-label={"Cancel " + item.name} title="Cancel" onClick={() => void queue.cancel(item.id)}>
                    <X />
                  </Button>
                )}
              </div>
            </div>
            {item.detail && <p className="error">{item.detail}</p>}
          </li>
        );
      })}
    </ul>
  );
}

const tabs = ["All", "Sent", "Received"] as const;
type RowFile = Pick<SharedFile, "id" | "name" | "size" | "sender" | "senderId" | "isOwn"> & { sha256?: string };
type Group = { label: string; rows: RowFile[] };

export function Transfers({
  files,
  queue,
  devices,
  name,
  heading,
  inspector,
  sendButton,
  sender,
  clear,
  selectedId,
  onSelect,
  onChoose,
}: {
  heading: ReactNode;
  inspector: ReactNode;
  sendButton: ReactNode;
  sender?: string;
  clear: () => void;
  files: SharedFile[];
  queue: Queue;
  devices: ConnectedDevice[];
  name: string;
  selectedId?: string;
  onSelect: (id: string | undefined) => void;
  onChoose?: () => void;
}) {
  const [tab, setTab] = useState<(typeof tabs)[number]>("All");
  const [viewMode, setViewMode] = useState<"grid" | "list">(() => {
    try { return localStorage.getItem("synq.view") === "list" ? "list" : "grid"; } catch { return "grid"; }
  });
  const [search, setSearch] = useState("");
  const [downloadingAll, setDownloadingAll] = useState<number | null>(null);
  const [menu, context] = useState<RowFile>();
  const [checked, mark] = useState<string[]>([]);
  const [anchor, setAnchor] = useState<string>();

  function changeViewMode(next: "grid" | "list") {
    setViewMode(next);
    try { localStorage.setItem("synq.view", next); } catch { /* Private mode. */ }
  }

  const activeQueue = queue.items.filter(item => item.stage !== "sent" && item.stage !== "cancelled");
  const query = search.trim().toLowerCase();
  const unpublished = queue.items.filter(item => item.stage === "sent" && !files.some(f => f.id === item.id));
  const recent = tab === "Received" ? [] : unpublished.map(item => ({ ...item, isOwn: true, sender: undefined }));
  const groups = new Map<string, Group>();
  const sent: Group = { label: "Sent by you", rows: [] };
  for (const device of devices) {
    groups.set("peer:" + device.id, { label: "From " + device.name, rows: [] });
  }
  for (const file of [...recent, ...files] as RowFile[]) {
    if (!file.name.toLowerCase().includes(query)) continue;
    if (file.isOwn) {
      sent.rows.push(file);
      continue;
    }
    const id = file.senderId ?? devices.find(d => d.name === file.sender)?.id;
    const key = id ? "peer:" + id : "legacy:" + file.sender;
    if (!groups.has(key)) groups.set(key, { label: "From " + (file.sender || "another device"), rows: [] });
    groups.get(key)!.rows.push(file);
  }

  groups.set("self", sent);
  const visible = [...groups].filter(([key, group]) =>
    (sender ? key === "peer:" + sender : tab === "All" || (tab === "Sent") === (key === "self")) &&
    group.rows.length > 0,
  );
  const receivable = visible
    .filter(([key]) => key !== "self")
    .flatMap(([, group]) => group.rows);
  const chosen = receivable.filter(f => checked.includes(f.id));
  const chosenSize = chosen.reduce((total, f) => total + f.size, 0);

  // Prune any checked IDs that no longer exist in the session files.
  useEffect(() => {
    setCheckedIfStale();
    function setCheckedIfStale() {
      const validIds = new Set(files.map(f => f.id));
      mark(prev => {
        const next = prev.filter(id => validIds.has(id));
        return next.length === prev.length ? prev : next;
      });
    }
  }, [files]);

  function toggle(file: RowFile, range = false) {
    const start = receivable.findIndex(f => f.id === anchor);
    const end = receivable.findIndex(f => f.id === file.id);
    if (end < 0) return;
    if (range && start !== -1) {
      mark(receivable.slice(Math.min(start, end), Math.max(start, end) + 1).map(f => f.id));
    } else {
      setAnchor(file.id);
      mark(ids => (ids.includes(file.id) ? ids.filter(id => id !== file.id) : [...ids, file.id]));
    }
  }

  function selectGroup(rows: RowFile[]) {
    const ids = rows.map(r => r.id);
    const allSelected = ids.every(id => checked.includes(id));
    if (allSelected) {
      mark(prev => prev.filter(id => !ids.includes(id)));
    } else {
      mark(prev => Array.from(new Set([...prev, ...ids])));
    }
  }

  async function downloadBatch(target: RowFile[]) {
    if (downloadingAll !== null || !target.length) return;
    setDownloadingAll(0);
    try {
      for (let i = 0; i < target.length; i++) {
        setDownloadingAll(i + 1);
        const link = document.createElement("a");
        link.href = "/api/files/" + target[i].id;
        link.download = target[i].name;
        link.style.display = "none";
        document.body.appendChild(link);
        link.click();
        link.remove();
        if (i < target.length - 1) {
          await new Promise(resolve => window.setTimeout(resolve, 350));
        }
      }
    } finally {
      setDownloadingAll(null);
    }
  }

  const live = activeQueue.length > 0;
  const showEmpty = !visible.length && !live;
  const last = queue.items.at(-1);
  const interactiveDrop = showEmpty && !query && !sender && tab !== "Received" && !!onChoose;

  return (
    <section className="transfers">
      <div className="sr-only">{heading}</div>
      <div className="list-toolbar">
        <div className="filters" role="group" aria-label="Filter transfers">
          {tabs.map(filter => (
            <button
              key={filter}
              aria-label={filter === "All" ? "All files" : filter}
              aria-pressed={filter === (sender ? "Received" : tab)}
              onClick={() => { clear(); mark([]); setTab(filter); }}
            >
              {filter}
            </button>
          ))}
        </div>

        <div className="view-toggle" role="group" aria-label="View layout">
          <button
            type="button"
            aria-label="Grid view"
            title="Grid view"
            aria-pressed={viewMode === "grid"}
            onClick={() => changeViewMode("grid")}
          >
            <LayoutGrid size={15} />
          </button>
          <button
            type="button"
            aria-label="List view"
            title="List view"
            aria-pressed={viewMode === "list"}
            onClick={() => changeViewMode("list")}
          >
            <List size={15} />
          </button>
        </div>
        <label className="search">
          <Search size={15} aria-hidden="true" />
          <input
            type="search"
            value={search}
            onChange={e => setSearch(e.target.value)}
            aria-label="Search transfers by file name"
            placeholder="Search files…"
          />
        </label>
        <QueueList queue={queue} open={onSelect} />
        {sendButton}
      </div>
      <div className="gallery-layout">
        <div className="gallery">
          {sender && !devices.some(device => device.id === sender) && (
            <button className="clear-filter" onClick={clear}>
              From {visible[0]?.[1].label.slice(5) ?? "disconnected device"} <X size={14} />
            </button>
          )}

          {!live && last?.stage === "sent" && !query && !sender && tab !== "Received" &&
            <p className="delivery-summary" role="status"><Check size={16}/> Shared {last.name} · {formatBytes(last.size)}</p>}
          {showEmpty ? (
            <div
              className={`empty-list${interactiveDrop ? " empty-dropzone" : ""}`}
              onClick={interactiveDrop ? () => onChoose?.() : undefined}
              role={interactiveDrop ? "button" : undefined}
              tabIndex={interactiveDrop ? 0 : undefined}
              onKeyDown={interactiveDrop ? e => {
                if (e.key === "Enter" || e.key === " ") {
                  e.preventDefault();
                  onChoose?.();
                }
              } : undefined}
            >
              <div className="idle-plane" aria-hidden="true">
                <svg viewBox="0 0 140 70">
                  <path fill="none" stroke="currentColor" strokeDasharray="4 6" d="M1 62Q55 36 52 52T31 48Q31 21 98 29" />
                </svg>
                <img alt="" src="/plane.svg" width="62" height="48" />
              </div>
              <strong>
                {query || sender ? "No matching files" : tab === "All" ? "No transfers yet" : tab === "Sent" ? "No files sent yet" : "No files received yet"}
              </strong>
              <p>
                {query || sender
                  ? "Try another file name or filter."
                  : tab === "All"
                    ? "Drop files anywhere, paste or choose files to share."
                    : tab === "Sent"
                      ? "Choose files to share with connected devices."
                      : "Files from other devices will appear here."}
              </p>
              {interactiveDrop && (
                <span className="dropzone-cta">
                  <Upload size={14} aria-hidden="true" /> Drop files or click to browse
                </span>
              )}
              {!query && !sender && tab === "All" && <small>Up to 8 GiB per file</small>}
            </div>
          ) : (
            visible.map(([key, group]) => {
              const isOwnGroup = key === "self";
              const allGroupSelected = !isOwnGroup && group.rows.every(r => checked.includes(r.id));
              return (
                <details className="sender-group" key={key} open>
                  <summary>
                    <span className="sender-summary-left">
                      <ChevronRight className="sender-summary-chevron" size={15} aria-hidden="true" />
                      <strong>{group.label}</strong>
                      <small>
                        · {isOwnGroup ? `${name} · ` : ""}
                        {group.rows.length} {group.rows.length === 1 ? "file" : "files"}
                      </small>
                    </span>
                    {!isOwnGroup && (
                      <span className="sender-summary-actions">
                        <button
                          type="button"
                          className="text-action"
                          onClick={e => { e.preventDefault(); e.stopPropagation(); selectGroup(group.rows); }}
                        >
                          {allGroupSelected ? "Deselect all" : "Select all"}
                        </button>
                        <button
                          type="button"
                          className="text-action"
                          disabled={downloadingAll !== null}
                          onClick={e => { e.preventDefault(); e.stopPropagation(); void downloadBatch(group.rows); }}
                        >
                          Save all
                        </button>
                      </span>
                    )}
                  </summary>

                  <ul
                    className={`files ${viewMode === "grid" ? "grid-view" : "list-view"}`}
                    key={viewMode}
                  >
                    {group.rows.map((file, index) => {
                      const isChecked = checked.includes(file.id);
                      const isInspected = selectedId === file.id;
                      const localFile = queue.localFile(file.id);
                      return (
                        <li
                          className="row"
                          key={file.id}
                          style={{ "--i": Math.min(index, 12) } as CSSProperties}
                          data-direction={file.isOwn ? "out" : "in"}
                          data-selected={isChecked}
                          data-inspected={isInspected || undefined}
                          onContextMenu={e => {
                            if (!(e.target as HTMLElement).closest("a")) {
                              e.preventDefault();
                              context(file);
                            }
                          }}
                        >
                          {!file.isOwn && viewMode === "grid" && (
                            <span className="card-pick-wrap">
                              <input
                                className="card-pick"
                                type="checkbox"
                                aria-label={"Select " + file.name}
                                checked={isChecked}
                                onChange={e => toggle(file, (e.nativeEvent as MouseEvent).shiftKey)}
                              />
                            </span>
                          )}
                          {!file.isOwn && viewMode === "list" && (
                            <input
                              className="pick"
                              type="checkbox"
                              aria-label={"Select " + file.name}
                              checked={isChecked}
                              onChange={e => toggle(file, (e.nativeEvent as MouseEvent).shiftKey)}
                            />
                          )}
                          <button
                            className="file-trigger"
                            aria-haspopup="dialog"
                            title="Details"
                            onClick={e => {
                              if (!file.isOwn && (e.shiftKey || e.metaKey || e.ctrlKey)) toggle(file, e.shiftKey);
                              else {
                                setAnchor(file.id);
                                onSelect(file.id);
                              }
                            }}
                            onKeyDown={e => {
                              if (!["ArrowUp","ArrowDown","ArrowLeft","ArrowRight"].includes(e.key)) return;
                              const rows = Array.from(document.querySelectorAll<HTMLButtonElement>(".sender-group[open] .file-trigger"));
                              e.preventDefault();
                              const index = rows.indexOf(e.currentTarget);
                              const origin = e.currentTarget.getBoundingClientRect();
                              const backwards = e.key === "ArrowUp" || e.key === "ArrowLeft";
                              const candidates = backwards ? rows.slice(0, index).reverse() : rows.slice(index + 1);
                              const vertical = e.key === "ArrowUp" || e.key === "ArrowDown";
                              const next = vertical ? candidates.find(row => {
                                const rect = row.getBoundingClientRect();
                                return Math.abs(rect.top - origin.top) > 4 && Math.abs(rect.left - origin.left) < 4;
                              }) ?? candidates[0] : candidates[0];
                              next?.focus();
                            }}
                          >
                            {viewMode === "grid" ? (
                              <>
                                <span className="card-media">
                                  <FileThumb file={file} local={localFile} size={30} />
                                </span>
                                {file.isOwn && (
                                  <span className="sent sent-pill"><Check size={12} /> Sent</span>
                                )}
                                <span className="file-info">
                                  <strong dir="auto">{file.name}</strong>
                                  <small>{formatBytes(file.size)}</small>
                                </span>
                              </>
                            ) : (
                              <>
                                <FileThumb file={file} local={localFile} size={19} />
                                <span className="file-info">
                                  <strong dir="auto">{file.name}</strong>
                                  <small>{formatBytes(file.size)}</small>
                                </span>
                                {file.isOwn && <span className="sent"><Check size={16} /> Sent</span>}
                                <ChevronRight size={15} />
                              </>
                            )}
                          </button>
                          {!file.isOwn && (
                            <a
                              className={buttonVariants({
                                variant: "secondary",
                                className: "download",
                              })}
                              aria-label={"Download " + file.name}
                              title="Download"
                              href={"/api/files/" + file.id}
                              download
                            >
                              <Download size={15} /><span>Save</span>
                            </a>
                          )}
                        </li>
                      );
                    })}
                  </ul>
                </details>
              );
            })
          )}

        </div>
        {inspector && <aside key={selectedId} className="inspector" aria-label="File details">{inspector}</aside>}
      </div>
      {chosen.length > 0 && (
        <footer className="gallery-dock">
          <div className="batch-bar" role="region" aria-label="Selected files">
            <span className="batch-bar-summary">
              {chosen.length} selected · {formatBytes(chosenSize)}
            </span>
            <Button
              type="button"
              variant="primary"
              className="batch-bar-save"
              disabled={downloadingAll !== null}
              onClick={() => void downloadBatch(chosen)}
            >
              {downloadingAll !== null ? `Saving ${downloadingAll}/${chosen.length}…` : <>Save <span className="sr-only">selected </span>({chosen.length}) <Download size={14} /></>}
            </Button>
            <button
              type="button"
              className="batch-bar-clear"
              aria-label="Clear selection"
              title="Clear selection"
              onClick={() => mark([])}
            >
              <X size={16} />
            </button>
          </div>
        </footer>
      )}
      {menu && (
        <Modal title="File actions" close={() => context(undefined)}>
          <div className="commands">
            <h2 dir="auto">{menu.name}</h2>
            <button onClick={() => { context(undefined); onSelect(menu.id); }}>Preview and details</button>
            {!menu.isOwn && (
              <>
                <button onClick={() => { toggle(menu); context(undefined); }}>
                  {checked.includes(menu.id) ? "Deselect" : "Select"}
                </button>
                <a href={"/api/files/" + menu.id} download onClick={() => context(undefined)}>Save file</a>
              </>
            )}
          </div>
        </Modal>
      )}
    </section>
  );
}

import { useEffect, useState, type ReactNode } from "react";
import { ArrowDownLeft, ArrowUpRight, Check, ChevronRight, Download, File, FileArchive, FileAudio, FileImage, FileText, FileVideo, Pause, Play, Search, X } from "lucide-react";
import type { ConnectedDevice, SharedFile } from "../api";
import { progressBytes, type useTransferQueue } from "../use-transfer-queue";
import { Button, buttonVariants } from "./ui/button";

import { Modal } from "./session-tools";
import { formatBytes, SmartTransfer, timeLeft } from "./smart-transfer";

const IMAGE_THUMB_RE = /\.(png|webp|gif|avif|jpe?g|svg)$/i;
const MAX_THUMB_BYTES = 15 * 1024 * 1024;

function FileIcon({ name }: { name: string }) {
  const [Icon, kind] = /\.(png|webp|gif|heic|avif|jpe?g|svg)$/i.test(name) ? [FileImage, "image"]
    : /\.(mp3|aac|wav|flac|m4a)$/i.test(name) ? [FileAudio, "audio"]
    : /\.(mkv|mp4|mov|webm|avi)$/i.test(name) ? [FileVideo, "video"]
    : /\.(zip|tar|gz|7z|rar)$/i.test(name) ? [FileArchive, "archive"]
    : /\.pdf$/i.test(name) ? [FileText, "pdf"]
    : /\.(docx?|txt|md|pptx?|xlsx?)$/i.test(name) ? [FileText, "doc"] : [File, "file"];
  return <span className={`file-icon file-icon-${kind}`}><Icon size={22} aria-hidden="true" /></span>;
}

function FileThumb({ file, local }: { file: RowFile; local?: File }) {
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
  if (!src) return <FileIcon name={file.name} />;
  return <span className="file-icon file-thumb">
    <img src={src} alt="" loading="lazy" onError={() => setFailed(true)} />
  </span>;
}

type Queue = ReturnType<typeof useTransferQueue>;
function QueueList({ queue, open }: { queue: Queue; open: (id: string) => void }) {
  const active = queue.items.filter((item) => item.stage !== "sent" && item.stage !== "cancelled");
  if (!active.length) return null;
  return (
    <ul className="queue" aria-label="Transfer queue">
      {active.map((item) => (
        <li key={item.id} data-stage={item.stage}>
          <div className="row">
            <button className="file-trigger" aria-haspopup="dialog" title="Smart Transfer" onClick={() => open(item.id)}>
              <FileIcon name={item.name} />
              <span className="file-info">
                <strong>{item.name}</strong>
                <small className="stage">{item.stage === "sending" && item.loaded === item.size ? "Verifying" : item.stage} · {formatBytes(progressBytes(item))} of {formatBytes(item.size)}
                  {item.stage === "sending" && item.loaded < item.size && item.speed > 0 &&
                    " · " + formatBytes(item.speed) + "/s · " + timeLeft((item.size - item.loaded) / item.speed)}
                </small>
              </span>
              <span className="queue-percent">{Math.floor(progressBytes(item) * 100 / (item.size || 1))}%</span>
              <ChevronRight size={16} />
            </button>
            {item.stage === "sending" && item.loaded < item.size &&
              <Button variant="ghost" size="icon" aria-label={"Pause " + item.name} title="Pause" onClick={() => queue.pause(item.id)}><Pause /></Button>}
            {item.stage === "paused" && <Button onClick={() => queue.resume(item.id)}><Play /> Resume</Button>}
            {item.stage === "cancel pending" && <Button onClick={() => void queue.cancel(item.id)}>Retry cancel</Button>}
            {["queued", "preparing", "sending", "paused"].includes(item.stage) &&
              <Button variant="ghost" size="icon" aria-label={"Cancel " + item.name} title="Cancel" onClick={() => void queue.cancel(item.id)}><X /></Button>}
          </div>
          <progress key={item.stage} aria-label={(item.stage === "preparing" ? "Preparation progress for " : "Verified upload progress for ") + item.name}
            value={progressBytes(item)} max={item.size || 1} />
          {item.detail && <p className="error">{item.detail}</p>}
        </li>
      ))}
    </ul>
  );
}

const tabs = ["All", "Sent", "Received"] as const;
type RowFile = Pick<SharedFile, "id" | "name" | "size" | "sender" | "senderId" | "isOwn">;
type Group = { label: string; rows: RowFile[] };

export function Transfers({ files, queue, devices, name, heading, sendButton, sender, clear }: {
  heading: ReactNode; sendButton: ReactNode; sender?: string; clear: () => void;
  files: SharedFile[]; queue: Queue; devices: ConnectedDevice[]; name: string;
}) {
  const [tab, setTab] = useState<typeof tabs[number]>("All");
  const [search, setSearch] = useState("");
  const [selected, select] = useState<string>();
  const [downloadingAll, setDownloadingAll] = useState<number | null>(null);
  const [menu, context] = useState<RowFile>();
  const [checked, mark] = useState<string[]>([]);
  const [anchor, setAnchor] = useState<string>();
  const query = search.trim().toLowerCase();
  // A completed upload can precede the next file list poll by up to two seconds.
  const unpublished = queue.items.filter(item => item.stage === "sent" && !files.some(f => f.id === item.id));
  const recent = tab === "Received" ? [] : unpublished.map(item => ({ ...item, isOwn: true, sender: undefined }));
  const groups = new Map<string, Group>();
  groups.set("self", { label: "Sent by you", rows: [] });
  for (const device of devices) {
    groups.set("peer:" + device.id, { label: "From " + device.name, rows: [] });
  }
  for (const file of [...recent, ...files] as RowFile[]) {
    if (!file.name.toLowerCase().includes(query)) continue;
    // Older hosts only supply a sender name. Keep disconnected senders visible.
    const id = file.senderId ?? devices.find(d => d.name === file.sender)?.id;
    const key = file.isOwn ? "self" : id ? "peer:" + id : "legacy:" + file.sender;
    if (!groups.has(key)) groups.set(key, { label: "From " + (file.sender || "another device"), rows: [] });
    groups.get(key)!.rows.push(file);
  }
  const visible = [...groups].filter(([key, group]) =>
    (sender ? key === "peer:" + sender : tab === "All" || (tab === "Sent") === (key === "self")) &&
    group.rows.length > 0);
  const receivable = visible
    .filter(([key]) => key !== "self")
    .flatMap(([, group]) => group.rows);
  const chosen = receivable.filter(f => checked.includes(f.id));
  const batch = chosen.length ? chosen : receivable;
  function toggle(file: RowFile, range = false) {
    const start = receivable.findIndex(f => f.id === anchor);
    const end = receivable.findIndex(f => f.id === file.id);
    if (end < 0) return;
    if (range && start !== -1) {
      mark(receivable.slice(Math.min(start, end), Math.max(start, end) + 1).map(f => f.id));
    } else {
      setAnchor(file.id);
      mark(ids => ids.includes(file.id) ? ids.filter(id => id !== file.id) : [...ids, file.id]);
    }
  }
  const showEmpty = !visible.length && !queue.items.some(item => !["sent", "cancelled"].includes(item.stage));

  async function downloadAll() {
    if (downloadingAll !== null || !batch.length) return;
    setDownloadingAll(0);
    try {
      for (let i = 0; i < batch.length; i++) {
        setDownloadingAll(i + 1);
        const link = document.createElement("a");
        link.href = "/api/files/" + batch[i].id;
        link.download = batch[i].name;
        link.style.display = "none";
        document.body.appendChild(link);
        link.click();
        link.remove();
        if (i < batch.length - 1) {
          await new Promise(resolve => window.setTimeout(resolve, 350));
        }
      }
    } finally {
      setDownloadingAll(null);
    }
  }

  return <section className="transfers">
    <div className="transfer-header">
      {heading || <h2>Transfers</h2>}
      {sendButton}
    </div>
    <div className="list-toolbar">
      <div className="filters" role="group" aria-label="Filter transfers">
        {tabs.map((filter) => (
          <button key={filter} aria-pressed={filter === (sender ? "Received" : tab)} onClick={() => { clear(); mark([]); setTab(filter); }}>
            {filter === "Sent" && <ArrowUpRight size={16} />}
            {filter === "Received" && <ArrowDownLeft size={16} />}
            {filter === "All" ? "All files" : filter}
          </button>
        ))}
      </div>
      <div className="transfer-actions">
        {(chosen.length > 0 || batch.length >= 2) && <Button type="button" variant="secondary" className="download-all"
          disabled={downloadingAll !== null} onClick={() => void downloadAll()}>
          <Download />
          {downloadingAll !== null ? `Saving ${downloadingAll}/${batch.length}…` : `${chosen.length ? "Save selected" : "Save all"} (${batch.length})`}
        </Button>}
        <label className="search">
          <Search size={17} aria-hidden="true" />
          <input type="search" value={search} onChange={e => setSearch(e.target.value)}
            aria-label="Search transfers by file name" placeholder="Search files" />
        </label>
      </div>
    </div>
    {sender && <button className="clear-filter" onClick={clear}>
      From {devices.find(d => d.id === sender)?.name ?? visible[0]?.[1].label.slice(5) ?? "disconnected device"} <X size={15}/></button>}
    {chosen.length > 0 && <button className="clear-filter" onClick={() => mark([])}>Clear selection <X size={15}/></button>}
    <QueueList queue={queue} open={select} />
    {showEmpty ? <div className="empty-list">
      <div className="idle-plane" aria-hidden="true"><svg viewBox="0 0 140 70"><path fill="none" stroke="currentColor" strokeDasharray="4 6" d="M1 62Q55 36 52 52T31 48Q31 21 98 29"/></svg><img alt="" src="/plane.svg" width="62" height="48" /></div>
      <strong>{query || sender ? "No matching files" : tab === "All" ? "No transfers yet" : tab === "Sent" ? "No files sent yet" : "No files received yet"}</strong>
      <p>{query || sender ? "Try another file name or filter." : tab === "All" ? "Drop files anywhere, paste or choose files to share."
        : tab === "Sent" ? "Choose files to share with connected devices." : "Files from other devices will appear here."}</p>
      {!query && !sender && tab === "All" && <small>Up to 8 GiB per file</small>}
    </div> : visible.map(([key, group]) => (
      <details className="sender-group" key={key} open>
        <summary>
          <span className={key === "self" ? "direction outgoing" : "direction"}>
            {key === "self" ? <ArrowUpRight size={17} /> : <ArrowDownLeft size={17} />}
          </span>
          <strong>{group.label}{key === "self" && <small> · {name}</small>}</strong>
          <span className="sender-count">{group.rows.length}</span>
          <small className="group-size">{formatBytes(group.rows.reduce((total, f) => total + f.size, 0))}</small>
          <ChevronRight size={16} />
        </summary>
        {!group.rows.length && <p>{key === "self" ? "No files sent yet" : "No files received yet"}</p>}
        <ul className="files">
      {group.rows.map(file => (
        <li className="row" key={file.id} data-direction={file.isOwn ? "out" : "in"} data-selected={checked.includes(file.id)}
          onContextMenu={e => { if (!(e.target as HTMLElement).closest("a")) { e.preventDefault(); context(file); } }}>
          {!file.isOwn && <input className="pick" type="checkbox" aria-label={"Select " + file.name} checked={checked.includes(file.id)}
            onChange={e => toggle(file, (e.nativeEvent as MouseEvent).shiftKey)} />}
          <button className="file-trigger" aria-haspopup="dialog" title="Smart Transfer" onClick={e => {
              if (!file.isOwn && (e.shiftKey || e.metaKey || e.ctrlKey)) toggle(file, e.shiftKey);
              else { setAnchor(file.id); select(file.id); }
            }}
            onKeyDown={e => {
              if (e.key !== "ArrowUp" && e.key !== "ArrowDown") return;
              const rows = Array.from(document.querySelectorAll<HTMLButtonElement>(".sender-group[open] .file-trigger"));
              e.preventDefault();
              rows[rows.indexOf(e.currentTarget) + (e.key === "ArrowUp" ? -1 : 1)]?.focus();
            }}>
            <FileThumb file={file} local={queue.localFile(file.id)} />
            <span className="file-info">
              <strong dir="auto">{file.name}</strong>
              <small>{formatBytes(file.size)}</small>
            </span>
            {file.isOwn && <span className="sent"><Check size={17} /> Sent</span>}
            <ChevronRight size={16} />
          </button>
          {!file.isOwn && <a className={buttonVariants({ variant: "secondary", className: "download" })}
                aria-label={"Download " + file.name} title="Download" href={"/api/files/" + file.id} download>
                <Download /><span>Save</span>
              </a>}
        </li>
      ))}
        </ul>
      </details>
    ))}
    {menu && <Modal title="File actions" close={() => context(undefined)}>
      <div className="commands">
        <h2 dir="auto">{menu.name}</h2>
        <button onClick={() => { context(undefined); select(menu.id); }}>Preview and details</button>
        {!menu.isOwn && <>
          <button onClick={() => { toggle(menu); context(undefined); }}>{checked.includes(menu.id) ? "Deselect" : "Select"}</button>
          <a href={"/api/files/" + menu.id} download onClick={() => context(undefined)}>Save file</a>
        </>}
      </div>
    </Modal>}
    {selected && <SmartTransfer key={selected} file={files.find(f => f.id === selected)}
      local={queue.localFile(selected)}
      item={queue.items.find(item => item.id === selected)} close={() => select(undefined)} />}
  </section>;
}

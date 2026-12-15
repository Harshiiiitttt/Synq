import { useState } from "react";
import { ArrowDownLeft, ArrowUpRight, Check, ChevronRight, Download, File, FileArchive, FileAudio, FileImage, FileText, FileVideo, Play, Search, X } from "lucide-react";
import type { ConnectedDevice, SharedFile } from "../api";
import { progressBytes, type useTransferQueue } from "../use-transfer-queue";
import { Button, buttonVariants } from "./ui/button";

import { formatBytes, SmartTransfer } from "./smart-transfer";

function FileIcon({ name }: { name: string }) {
  const Icon = /\.(png|webp|gif|heic|avif|jpe?g|svg)$/i.test(name) ? FileImage
    : /\.(mp3|aac|wav|flac|m4a)$/i.test(name) ? FileAudio
    : /\.(mkv|mp4|mov|webm|avi)$/i.test(name) ? FileVideo
    : /\.(zip|tar|gz|7z|rar)$/i.test(name) ? FileArchive
    : /\.(docx?|txt|md|pptx?|xlsx?|pdf)$/i.test(name) ? FileText : File;
  return <span className="file-icon"><Icon size={22} aria-hidden="true" /></span>;
}

type Queue = ReturnType<typeof useTransferQueue>;
function QueueList({ queue, open }: { queue: Queue; open: (id: string) => void }) {
  const active = queue.items.filter((item) => item.stage !== "sent" && item.stage !== "cancelled");
  if (!active.length) return null;
  return (
    <ul className="queue" aria-label="Transfer queue">
      {active.map((item) => (
        <li key={item.id}>
          <div className="row">
            <button className="file-trigger" aria-haspopup="dialog" title="Smart Transfer" onClick={() => open(item.id)}>
              <FileIcon name={item.name} />
              <span className="file-info">
                <strong>{item.name}</strong>
                <small className="stage">{item.stage} · {formatBytes(progressBytes(item))} of {formatBytes(item.size)}
                  {item.stage === "sending" && item.speed > 0 &&
                    " · " + formatBytes(item.speed) + "/s · " + Math.ceil((item.size - item.loaded) / item.speed) + "s left"}
                </small>
              </span>
              <ChevronRight size={16} />
            </button>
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

export function Transfers({ files, queue, devices, name }: {
  files: SharedFile[]; queue: Queue; devices: ConnectedDevice[]; name: string;
}) {
  const [tab, setTab] = useState<typeof tabs[number]>("All");
  const [search, setSearch] = useState("");
  const [selected, select] = useState<string>();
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
    (tab === "All" || (tab === "Sent") === (key === "self")) &&
    (group.rows.length || (!query && tab === "All" && devices.length >= 2)));
  const showEmpty = !visible.length && !queue.items.some(item => !["sent", "cancelled"].includes(item.stage));
  return <section className="transfers">
    <div className="transfer-header">
      <h2>Transfers</h2>
      <label className="search">
        <Search size={17} aria-hidden="true" />
        <input type="search" value={search} onChange={e => setSearch(e.target.value)}
          aria-label="Search transfers by file name" placeholder="Search files" />
      </label>
    </div>
    <div className="filters" role="group" aria-label="Filter transfers">
      {tabs.map((filter) => (
        <button key={filter} aria-pressed={filter === tab} onClick={() => setTab(filter)}>
          {filter === "Sent" && <ArrowUpRight size={16} />}
          {filter === "Received" && <ArrowDownLeft size={16} />}
          {filter === "All" ? "All files" : filter}
        </button>
      ))}
    </div>
    <QueueList queue={queue} open={select} />
    {showEmpty ? <div className="empty-list">
      <img alt="" src="/inbox.svg" width="84" height="61" />
      <strong>{query ? "No matching files" : tab === "All" ? "No transfers yet" : tab === "Sent" ? "No files sent yet" : "No files received yet"}</strong>
      <p>{query ? "Try another file name or filter." : tab === "All" ? "Files you send and receive will appear here."
        : tab === "Sent" ? "Choose files to share with connected devices." : "Files from other devices will appear here."}</p>
    </div> : visible.map(([key, group]) => (
      <details className="sender-group" key={key} open>
        <summary>
          <span className={key === "self" ? "direction outgoing" : "direction"}>
            {key === "self" ? <ArrowUpRight size={17} /> : <ArrowDownLeft size={17} />}
          </span>
          <strong>{group.label}{key === "self" && <small> · {name}</small>}</strong>
          <span className="sender-count">{group.rows.length}</span>
          <ChevronRight size={16} />
        </summary>
        {!group.rows.length && <p>{key === "self" ? "No files sent yet" : "No files received yet"}</p>}
        <ul className="files">
      {group.rows.map(file => (
        <li className="row" key={file.id}>
          <button className="file-trigger" aria-haspopup="dialog" title="Smart Transfer" onClick={() => select(file.id)}>
            <FileIcon name={file.name} />
            <span className="file-info">
              <strong dir="auto">{file.name}</strong>
              <small>{formatBytes(file.size)}</small>
            </span>
            {file.isOwn && <span className="sent"><Check size={17} /> Sent</span>}
            <ChevronRight size={16} />
          </button>
          {!file.isOwn && <a className={buttonVariants({ variant: "secondary", className: "download" })}
                aria-label={"Download " + file.name} title="Download" href={"/api/files/" + file.id} download>
                <Download /><span>Download</span>
              </a>}
        </li>
      ))}
        </ul>
      </details>
    ))}
    {selected && <SmartTransfer key={selected} file={files.find(f => f.id === selected)}
      local={queue.localFile(selected)}
      item={queue.items.find(item => item.id === selected)} close={() => select(undefined)} />}
  </section>;
}

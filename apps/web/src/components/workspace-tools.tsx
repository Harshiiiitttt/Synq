import { useEffect, useState } from "react";
import { Activity, Search } from "lucide-react";
import type { SharedFile } from "../api";
import type { QueueItem } from "../use-transfer-queue";
import { formatBytes } from "./smart-transfer";

export function ActivityMeter({ items, files }: { items: QueueItem[]; files: SharedFile[] }) {
  const sent = new Set(files.filter(f => f.isOwn).map(f => f.id));
  for (const queued of items) if (queued.stage === "sent") sent.add(queued.id);
  const item = items.find(i => i.stage === "sending");
  const samples = (item ?? items.filter(i => i.stage === "sent" || i.stage === "paused").at(-1))?.stats.samples ?? [];
  const peak = Math.max(...samples, 1);
  const points = samples.map((speed, i) => `${(30 - samples.length + i) * 8 + 8},${39 - speed / peak * 36}`);
  return <section className="meter" aria-label="Upload activity">
    <div><Activity size={16}/> Upload <strong>{item ? formatBytes(item.speed) + "/s" : "Idle"}</strong></div>
    <svg viewBox="0 0 240 42" preserveAspectRatio="none" aria-hidden="true">
      <polyline points={"0,39 " + points.join(" ")} vectorEffect="non-scaling-stroke" stroke="currentColor" strokeWidth="1.7" fill="none" />
    </svg>
    <small>{sent.size} sent · {files.filter(f => !f.isOwn).length} received</small>
  </section>;
}

type Action = [string, () => void, string?];
export function Commands({ actions }: { actions: Action[] }) {
  const [query, search] = useState("");
  const [index, focus] = useState(0);
  const results = actions.filter(([label]) => label.toLowerCase().includes(query.toLowerCase()));
  return <div className="commands">
    <h2>Quick actions</h2>
    <label><Search size={17}/><input autoFocus placeholder="Find an action" aria-label="Find an action"
      value={query} onChange={e => { search(e.target.value); focus(0); }}
      onKeyDown={e => {
        if (!results.length) return;
        if (e.key === "Enter") results[index]?.[1]();
        if (e.key === "ArrowUp" || e.key === "ArrowDown") {
          e.preventDefault();
          focus((index + results.length + (e.key === "ArrowUp" ? -1 : 1)) % results.length);
        }
      }} /></label>
    {results.map(([title, action, hint], i) => <button key={title} onClick={action} data-active={index === i}>
      {title}{hint && <kbd>{hint}</kbd>}
    </button>)}
    {!results.length && <p>No matching actions</p>}
  </div>;
}

// Launch once per batch, independently of the actual transfer state.
export function launchPlane() {
  if (matchMedia("(prefers-reduced-motion: reduce)").matches || !Element.prototype.animate) return;
  const from = document.querySelector(".send-files")?.getBoundingClientRect();
  let to = document.querySelector(".connections .device-icon")?.getBoundingClientRect();
  if (!to?.width) to = document.querySelector(".nav-devices")?.getBoundingClientRect();
  if (!from?.width || !to?.width || from.bottom < 0) return;
  const x = from.left + from.width / 2, y = from.top + from.height / 2;
  const endX = to.left + to.width / 2, endY = to.top + to.height / 2;
  const path = `M${x} ${y} Q${(x + endX) / 2} ${Math.max(12, Math.min(y, endY) - 95)} ${endX} ${endY}`;
  const plane = document.createElement("img");
  plane.src = "/plane.svg";
  plane.alt = "";
  plane.className = "send-plane";
  plane.style.offsetPath = 'path("' + path + '")';
  document.body.append(plane);
  plane.animate([{ offsetDistance: "0%", opacity: 0, scale: ".4" }, { offsetDistance: "24%", opacity: 1, scale: "1" },
    { offsetDistance: "100%", opacity: 0, scale: ".5" }], { duration: 660, easing: "ease-in-out" })
    .finished.finally(() => plane.remove());
}

export function useAppearance() {
  const [dark, setDark] = useState(() => {
    try { return localStorage.getItem("synq.theme") === "dark"; } catch { return false; }
  });
  useEffect(() => {
    document.documentElement.classList.toggle("dark", dark);
    try { localStorage.setItem("synq.theme", dark ? "dark" : "light"); } catch { /* Private mode. */ }
  }, [dark]);
  return { dark, toggle: () => setDark(!dark) };
}

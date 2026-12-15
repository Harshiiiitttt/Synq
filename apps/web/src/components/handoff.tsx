import { useEffect, useState } from "react";
import { progressBytes, type QueueItem } from "../use-transfer-queue";
import { formatBytes } from "./smart-transfer";
import "./handoff.css";

export function useHandoff(items: QueueItem[]) {
  const [dismissed, setDismissed] = useState<string>();
  const current = items.find(item => item.stage === "preparing" || item.stage === "sending")
    ?? items.find(item => item.stage === "queued")
    ?? items.find(item => item.stage === "paused")
    ?? items.at(-1);
  const finished = current?.stage === "sent" ? current.id : undefined;
  useEffect(() => {
    if (!finished) return;
    const timer = window.setTimeout(() => setDismissed(finished), 2400);
    return () => window.clearTimeout(timer);
  }, [finished]);

  if (!current || current.id === dismissed || current.stage.startsWith("cancel")) return;
  return current;
}

export function Handoff({ item }: { item: QueueItem }) {
  const phase = item.stage === "sending" ? (item.loaded === item.size ? "verifying" : "sending")
    : item.stage === "sent" || item.stage === "paused" ? item.stage : "preparing";
  const progress = phase === "sent" ? 1 : progressBytes(item) / (item.size || 1);
  const title = {
    preparing: "Preparing file", sending: "Sending", verifying: "Verifying file",
    paused: "Transfer paused", sent: "File shared",
  }[phase];
  const remainingSec = phase === "sending" && item.speed > 0
    ? Math.ceil((item.size - item.loaded) / item.speed) : 0;
  return <div className="handoff" data-phase={phase}>
    <h1><span role="status">{title}</span>{(item.stage === "preparing" || phase === "sending") && <span> {Math.floor(progress * 100)}%</span>}</h1>
    <p dir="auto" title={item.name}>{item.name}</p>
    {phase === "sending" && item.speed > 0 && <small className="handoff-speed">
      {formatBytes(item.speed)}/s{remainingSec > 0 ? ` · ${remainingSec}s left` : ""}
    </small>}
    <div key={phase} aria-hidden="true" className="handoff-progress" style={{ transform: `scaleX(${progress})` }} />
  </div>;
}

import { useEffect, useState, type CSSProperties } from "react";
import { sha256 } from "@noble/hashes/sha2.js";
import { bytesToHex } from "@noble/hashes/utils.js";
import { ArrowLeftRight, CheckCircle2, Download, FileImage, LoaderCircle, Pause, Play, RotateCcw, Send } from "lucide-react";
import { Button, buttonVariants } from "../src/components/ui/button";

type Phase = "idle" | "pairing" | "sending" | "paused" | "verifying" | "sent" | "error";
type Sample = { original: Uint8Array; copy: Uint8Array<ArrayBuffer> };

// The demo copies the included illustration in this tab. Only the device link
// and timing are simulated. The download comes from the verified copy.
export function SampleTransfer() {
  const [reverse, setReverse] = useState(false);
  const [phase, setPhase] = useState<Phase>("idle");
  const [sample, setSample] = useState<Sample>();
  const [offset, setOffset] = useState(0);
  const [download, setDownload] = useState("");
  const progress = sample ? offset / sample.original.length : 0;

  useEffect(() => {
    if (phase !== "pairing") return;
    const controller = new AbortController();
    const { signal } = controller;
    let timer: number | undefined;
    async function pair() {
      try {
        const response = await fetch("/plane.svg", { signal });
        if (!response.ok || !response.headers.get("content-type")?.startsWith("image/svg+xml")) throw Error();
        const original = new Uint8Array(await response.arrayBuffer());
        if (!original.length || signal.aborted) throw Error();
        setSample({ original, copy: new Uint8Array(original.length) });
        timer = window.setTimeout(() => setPhase("sending"), 720);
      } catch {
        if (!signal.aborted) setPhase("error");
      }
    }
    void pair();
    return () => { controller.abort(); window.clearTimeout(timer); };
  }, [phase]);

  useEffect(() => {
    if (!sample) return;
    const { original, copy } = sample;
    if (phase === "sending") {
      const timer = window.setTimeout(() => {
        const end = Math.min(offset + Math.ceil(original.length / 32), original.length);
        copy.set(original.subarray(offset, end), offset);
        setOffset(end);
        if (end === original.length) setPhase("verifying");
      }, 115);
      return () => window.clearTimeout(timer);
    }
    if (phase === "verifying") {
      const timer = window.setTimeout(() => {
        if (bytesToHex(sha256(original)) !== bytesToHex(sha256(copy))) return setPhase("error");
        setDownload(URL.createObjectURL(new Blob([copy], { type: "image/svg+xml" })));
        setPhase("sent");
      }, 550);
      return () => window.clearTimeout(timer);
    }
  }, [phase, offset, sample]);

  useEffect(() => {
    if (download) return () => URL.revokeObjectURL(download);
  }, [download]);

  function reset(next: Phase) {
    setOffset(0);
    setSample(undefined);
    setDownload("");
    setPhase(next);
  }

  const active = phase !== "idle" && phase !== "error" && phase !== "sent";
  const labels = {
    idle: "Sample file", pairing: "Pairing devices…", sending: "Sending", paused: "Paused",
    verifying: "Checking file…", sent: "SHA-256 verified", error: "Couldn’t load sample",
  };

  return <section className="sample" aria-label="Interactive transfer demo">
    <div className="sample-header">
      <h2>Transfer demo</h2>
      {active ? <Button variant="ghost" onClick={() => reset("idle")}><RotateCcw />Reset</Button>
        : <Button variant="ghost" onClick={() => { setReverse(!reverse); reset("idle"); }}>
          <ArrowLeftRight />Swap devices
        </Button>}
    </div>
    <div className="sample-visual">
      <svg viewBox="0 0 520 175" fill="none" aria-hidden="true" className="sample-arc"
        style={{ "--position": active || phase === "sent" ? progress : .5 } as CSSProperties}>
        <path d="M104 153Q260 -11 416 153" stroke="#7da8f7" strokeWidth="2.5" strokeLinecap="round" strokeDasharray="5 9" />
        <circle cx="104" cy="153" r="6" fill="#2864ef" />
        <circle cx="416" cy="153" r="6" fill={phase === "sent" ? "#07875f" : "#2864ef"} />
        <g className="sample-plane"><image href="/plane.svg" x="-83" y="-65" width="166" height="130" /></g>
      </svg>
      <div className="sample-labels">
        <span>{reverse ? "Phone" : "Laptop"}</span>
        <span>{reverse ? "Laptop" : "Phone"}</span>
      </div>
    </div>
    <div className="sample-file">
      <div className="sample-icon"><FileImage size={22} /></div>
      <div className="sample-details">
        <strong>Paper plane.svg</strong>
        <p className={phase === "sent" ? "verified" : ""}>
          {phase === "sent" && <CheckCircle2 size={14} />}
          <span role="status">{labels[phase]}</span>
          {(phase === "sending" || phase === "paused") && <> · {Math.floor(progress * 100)}%</>}
        </p>
      </div>
      {phase === "sent" ? <>
        <Button variant="ghost" size="icon" title="Replay demo" aria-label="Replay demo" onClick={() => reset("pairing")}><RotateCcw /></Button>
        <a className={buttonVariants({ variant: "primary" })} download="Paper plane.svg" href={download}><Download />Save</a>
      </> : active ? (
        <Button variant="secondary" disabled={phase !== "sending" && phase !== "paused"}
          onClick={() => setPhase(phase === "paused" ? "sending" : "paused")}>
          {phase === "paused" ? <><Play />Resume</> : phase === "sending" ? <><Pause />Pause</>
            : <LoaderCircle className="spinner" aria-label={labels[phase]} />}
        </Button>
      ) : <Button variant="primary" onClick={() => reset("pairing")}>
        {phase === "error" ? <><RotateCcw />Retry</> : <><Send />Send sample</>}
      </Button>}
      {active && <progress value={progress} max={1} aria-label="Sample progress" />}
    </div>
    <p className="sample-note">Simulated devices. The sample stays in this tab.</p>
  </section>;
}

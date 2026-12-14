import { useCallback, useEffect, useEffectEvent, useRef, useState } from "react";
import { createRoot } from "react-dom/client";
import { ArrowDown, ArrowUp, CheckCircle2, ChevronDown, ChevronRight, CircleHelp, Gauge, Laptop, Layers, LoaderCircle, LockKeyhole, Plus, QrCode, Settings, Smartphone, Wifi, X } from "lucide-react";
import { Button } from "./components/ui/button";
import { DeviceRow, DiscoveredList, Guide, Modal, Settings as SessionSettings } from "./components/session-tools";
import { Pairing } from "./components/pairing";
import { Transfers } from "./components/transfers";
import { useTransferQueue } from "./use-transfer-queue";
import { useSession } from "./use-session";
import "./styles.css";

const panels = { settings: "Settings", help: "How to share", devices: "Connected devices", pair: "Pair a device", prompt: "Connect a device first", confirm: "Confirm sharing" };
type Panel = keyof typeof panels;
const pasteModifier = /Macintosh/.test(navigator.userAgent) ? "⌘" : "Ctrl";
const CurrentDevice = /Android|iPhone|iPad/.test(navigator.userAgent) ? Smartphone : Laptop;

function Flight({ launch }: { launch: number }) {
  return <div className="flight" aria-hidden="true">
    <svg viewBox="0 0 480 240" preserveAspectRatio="none">
      <path className="wide-trail" d="M6 256C61 80 236 200 249 83C259 -9 127 41 181 109C223 162 338 148 474 8"
        fill="none" stroke="currentColor" strokeWidth="2" strokeDasharray="6 9" strokeLinecap="round" vectorEffect="non-scaling-stroke" />
      <path className="short-trail" d="M18 258C57 151 306 234 334 135C351 67 138 82 207 143C244 175 411 157 468 6"
        fill="none" stroke="currentColor" strokeWidth="2" strokeDasharray="6 9" strokeLinecap="round" vectorEffect="non-scaling-stroke" />
    </svg>
    <img className={launch ? "takeoff" : ""} key={launch} src="/plane.svg" width="166" height="130" alt="" draggable={false} />
  </div>;
}

function App() {
  const { session, name, rename, connecting, join, pairing, notice, setNotice, files, error, discovered, trustedDevices, revokeTrusted } = useSession();
  const [panel, setPanel] = useState<Panel | null>(null);
  const [adaptive, setAdaptive] = useState(true);
  const [dragging, setDragging] = useState(false);
  const [launch, setLaunch] = useState(0);
  const [pending, setPending] = useState<File[]>([]);
  const invitedFrom = useRef<string[]>([]);
  const input = useRef<HTMLInputElement>(null);
  const count = error ? 0 : session?.connectedDevices ?? 0;
  const devices = session?.devices ?? [];
  const status = error ? "Reconnecting" : count === 0 ? "No devices connected"
    : count === 1 ? "1 device connected" : count + " devices connected";

  const prompt = useCallback(() => setPanel("prompt"), []);
  const queue = useTransferQueue(prompt);
  useEffect(() => {
    if (count && panel === "prompt") setPanel(pending.length ? "confirm" : null);
    if (panel === "pair" && devices.some(d => !invitedFrom.current.includes(d.id))) setPanel(null);
    if (panel === "confirm" && !count) setPanel("prompt");
  }, [count, devices, panel, pending]);
  const signedIn = !!session;
  useEffect(() => {
    if (!signedIn) {
      setPanel(current => current === "help" ? current : null);
      setPending([]);
    }
  }, [signedIn]);

  function pairAnother() {
    invitedFrom.current = devices.map(d => d.id);
    if (!pairing.invitation && !pairing.creating) void pairing.createInvite();
    setPanel("pair");
  }

  function ready() {
    if (error || !session) return false;
    if (!count) {
      prompt();
      return false;
    }
    if (!session.resumableUploads) {
      setNotice("Start a new Synq session to enable uploads.");
      return false;
    }
    return true;
  }

  function send(selected: File[], confirm = selected.length > 1) {
    if (!selected.length || !session || error) return;
    if (selected.some(file => file.size > 8 * 1024 ** 3)) {
      setNotice("Choose files no larger than 8 GiB each.");
      return;
    }
    if (!count || confirm) {
      setPending(selected);
      setPanel(count ? "confirm" : "prompt");
      return;
    }
    if (!ready()) return;
    setLaunch(previous => previous + 1);
    queue.enqueue(selected, adaptive);
  }

  function closePanel() {
    setPending([]);
    setPanel(null);
  }

  const paste = useEffectEvent((e: ClipboardEvent) => {
    if (panel || !session || !e.clipboardData?.files.length) return;
    e.preventDefault();
    send(Array.from(e.clipboardData.files), true);
  });
  useEffect(() => {
    document.addEventListener("paste", paste);
    return () => document.removeEventListener("paste", paste);
  }, []);

  const deviceList = <ul className="device-list">{devices.map(d => <DeviceRow key={d.id} device={d} />)}</ul>;
  const inviteButton = <Button className="pair-another" variant="outline" onClick={pairAnother}><QrCode /> Pair another device</Button>;

  return <>
    <header className="topbar">
      <div className="shell header-shell">
        <img className="brand" src="/synq-logo.svg" width="75" height="24" alt="Synq" />
        <div className="tools">
          {session && <>
            <Button variant="ghost" className="device-toggle" aria-label={status} onClick={() => setPanel("devices")}>
              <span className={"dot" + (!count ? " idle" : "")} />
              <span role="status" className="full-status">{status}</span>
              <span className="short-status">{error ? "Offline" : count + (count === 1 ? " device" : " devices")}</span>
              <ChevronDown />
            </Button>
            <span className="divider" />
          </>}
          <Button size="icon" variant="ghost" title="How to share" aria-label="How to share" onClick={() => setPanel("help")}><CircleHelp /></Button>
          {session && <Button size="icon" variant="ghost" title="Settings" aria-label="Settings" onClick={() => setPanel("settings")}><Settings /></Button>}
        </div>
      </div>
    </header>
    <main className={session ? "workspace" : "shell"}>
      {!session ? (
        <div className="join-stack">
          <form className="card join" onSubmit={e => {
            e.preventDefault();
            join(String(new FormData(e.currentTarget).get("invite")));
          }}>
            <img src="/plane.svg" width="106" alt="" />
            <h1>{connecting ? "Connecting…" : "Join a session"}</h1>
            {connecting ? <LoaderCircle className="spinner" /> : <>
              <p>Enter the six-digit code shown on the host device, or paste an invitation link.</p>
              <input className="text-field" name="invite" type="text" aria-label="Pairing code or invitation link" required placeholder="Code or invitation link" autoComplete="off" />
              <Button variant="primary" type="submit">Join session</Button>
              {error && <p className="error" role="alert">{error}</p>}
            </>}
          </form>
          {!connecting && discovered.length > 0 && (
            <div className="card join-nearby">
              <DiscoveredList devices={discovered} />
            </div>
          )}
        </div>
      ) : <>
        <div className="content">
          {error && <p className="error" role="alert">{error}</p>}
          <section className={dragging ? "drop active" : "drop"}
            onDragOver={e => { e.preventDefault(); setDragging(true); }}
            onDragLeave={e => { if (!e.currentTarget.contains(e.relatedTarget as Node | null)) setDragging(false); }}
            onDrop={e => { e.preventDefault(); setDragging(false); send(Array.from(e.dataTransfer.files)); }}>
            <Flight launch={launch} />
            <div className="drop-copy">
              <h1>{dragging ? (count ? "Release to share" : "Release to pair") : <><span className="desktop-copy">Drop files here</span><span className="mobile-copy">Send files</span></>}</h1>
              <p className="paste-tip">or paste from clipboard <kbd>{pasteModifier}</kbd><kbd>V</kbd></p>
              <input type="file" multiple ref={input} hidden onChange={e => {
                send(Array.from(e.target.files ?? []));
                e.target.value = "";
              }} />
              <div className="choose">
                <Button variant="primary" disabled={!!error} onClick={() => { if (ready()) input.current?.click(); }}><Plus /> Choose files</Button>
                <span>Up to 8 GiB per file</span>
              </div>
            </div>
          </section>
          <Transfers files={files} queue={queue} />
        </div>
        <div className="rail">
          {count ? <aside className="connections">
            <h2>Connected devices <span>{count}</span></h2>
            {deviceList}
            <p>Files are shared with everyone in this session.</p>
            {inviteButton}
          </aside> : <aside className="pairing">
            {error ? <p>Waiting for the host…</p> : <Pairing {...pairing} />}
          </aside>}
          <section className="session-info" aria-label="Session settings">
            <button onClick={() => setPanel("settings")} title="Change device name">
              <CurrentDevice size={20} />
              <span>This device<strong>{name}</strong></span>
              <ChevronRight size={16} />
            </button>
            <button onClick={() => setPanel("settings")} title={adaptive ? "Chunk size adapts to your connection" : "Always use 1 MiB chunks"}>
              {adaptive ? <Gauge size={20} /> : <Layers size={20} />}
              <span>Transfer mode<strong>{adaptive ? "Adaptive" : "Fixed"}</strong></span>
              <ChevronRight size={16} />
            </button>
            {location.protocol === "https:" ? <div><LockKeyhole size={17} /> Encrypted connection</div>
              : <div><Wifi size={17} /> Local network only</div>}
          </section>
        </div>
      </>}
    </main>
    {panel && <Modal key={panel} title={panels[panel]} close={closePanel}>
      {panel === "confirm" && <div className="devices">
        <h2>Share {pending.length} {pending.length === 1 ? "file" : "files"}?</h2>
        <ol className="send-order">{pending.map((file, index) => {
          function move(step: number) {
            const next = [...pending];
            next.splice(index, 1);
            next.splice(index + step, 0, file);
            setPending(next);
          }
          return <li key={index}>
            <span>{index + 1}</span><strong dir="auto">{file.name}</strong>
            {pending.length > 1 && <>
              <Button variant="ghost" size="icon" aria-label={"Move " + file.name + " up"} disabled={index === 0} onClick={() => move(-1)}><ArrowUp /></Button>
              <Button variant="ghost" size="icon" aria-label={"Move " + file.name + " down"} disabled={index === pending.length - 1} onClick={() => move(1)}><ArrowDown /></Button>
            </>}
          </li>;
        })}</ol>
        <p>Everyone in this session will have access.</p>
        <Button variant="primary" onClick={() => { closePanel(); send(pending, false); }}>Send now</Button>
      </div>}
      {panel === "help" && <Guide />}
      {panel === "settings" && <SessionSettings
        name={name}
        adaptive={adaptive}
        trustedDevices={session?.role === "host" ? trustedDevices : undefined}
        onRevokeTrusted={session?.role === "host" ? revokeTrusted : undefined}
        save={async (value, mode) => {
          if (value !== name) await rename(value);
          setAdaptive(mode);
          setPanel(null);
          setNotice("Settings updated");
        }}
      />}
      {panel === "devices" && <div className="devices">
        <h2>Connected devices</h2>
        <p>This device · {name}</p>
        {count ? deviceList : <p>No other devices connected.</p>}
        <DiscoveredList devices={discovered} />
        <Button onClick={pairAnother} disabled={!!error}><QrCode /> {count ? "Pair another device" : "Pair a device"}</Button>
      </div>}
      {(panel === "pair" || panel === "prompt") && <Pairing {...pairing} prompt={panel === "prompt"} />}
    </Modal>}
    {notice && <div className="toast" role="status">
      <CheckCircle2 size={19} />{notice}
      <Button size="icon" variant="ghost" aria-label="Dismiss notification" onClick={() => setNotice("")}><X /></Button>
    </div>}
  </>;
}

createRoot(document.getElementById("root")!).render(<App />);

import { useCallback, useEffect, useEffectEvent, useRef, useState } from "react";
import { createRoot } from "react-dom/client";
import { ArrowDown, ArrowUp, CheckCircle2, Keyboard, Moon, Sun, Files, PanelsTopLeft, ChevronRight, CircleHelp, Gauge, Laptop, Layers, LockKeyhole, Plus, QrCode, Settings, Smartphone, Wifi, X } from "lucide-react";
import { JoinSession } from "./components/join-session";
import { Button } from "./components/ui/button";
import { DeviceRow, DiscoveredList, Guide, Modal, Settings as SessionSettings } from "./components/session-tools";
import { Pairing } from "./components/pairing";
import { ConnectionPanel } from "./components/connection-panel";
import { Handoff, useHandoff } from "./components/handoff";
import { Transfers } from "./components/transfers";
import { useTransferQueue } from "./use-transfer-queue";
import { useSession, isMobileBrowser } from "./use-session";
import { ActivityMeter, Commands, launchPlane, useAppearance } from "./components/workspace-tools";
import "./styles.css";
import "./workspace.css";

const panels = { commands: "Quick actions", settings: "Settings", help: "How to share", devices: "Connected devices", pair: "Pair a device", prompt: "Connect a device first", confirm: "Confirm sharing" };
type Panel = keyof typeof panels;
const pasteModifier = /Macintosh/.test(navigator.userAgent) ? "⌘" : "Ctrl";
const CurrentDevice = isMobileBrowser ? Smartphone : Laptop;

function App() {
  const { session, name, rename, connecting, join, pairing, notice, setNotice, files, error, discovered, trustedDevices, revokeTrusted } = useSession();
  const [panel, setPanel] = useState<Panel | null>(null);
  const [adaptive, setAdaptive] = useState(true);
  const [dragging, setDragging] = useState(0);
  const [view, setView] = useState<"transfers" | "devices" | "more">();
  const [sender, setSender] = useState<string>();
  const { dark, toggle } = useAppearance();
  const cursor = useRef<HTMLDivElement>(null);
  const [pending, setPending] = useState<File[]>([]);
  const invitedFrom = useRef<string[]>([]);
  const input = useRef<HTMLInputElement>(null);
  const count = error ? 0 : session?.connectedDevices ?? 0;
  const devices = session?.devices ?? [];
  const status = error ? "Reconnecting" : count === 0 ? "No devices connected"
    : count === 1 ? "1 device connected" : count + " devices connected";

  const prompt = useCallback(() => setPanel("prompt"), []);
  const queue = useTransferQueue(prompt);
  const handoff = useHandoff(queue.items);
  const previousCount = useRef(count);
  const activeView = view ?? (count ? "transfers" : "devices");
  function navigate(next: typeof view) {
    setView(next);
    if (matchMedia("(max-width:840px)").matches) window.scrollTo(0, 0);
  }
  useEffect(() => {
    if (count && !previousCount.current && view === "devices") setView("transfers");
    previousCount.current = count;
    if (count && panel === "prompt") setPanel(pending.length ? "confirm" : null);
    if (panel === "pair" && devices.some(d => !invitedFrom.current.includes(d.id))) setPanel(null);
    if (panel === "confirm" && !count) setPanel("prompt");
  }, [count, devices, panel, pending, view]);
  const signedIn = !!session;
  useEffect(() => {
    if (!signedIn) {
      setPanel(current => current === "help" ? current : null);
      setPending([]);
      setView(undefined);
      setSender(undefined);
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
    queue.enqueue(selected, adaptive);
    setSender(undefined);
    navigate("transfers");
    requestAnimationFrame(launchPlane);
  }

  function closePanel() {
    setPending([]);
    setPanel(null);
  }

  function choose() {
    if (ready()) input.current?.click();
  }
  const shortcut = useEffectEvent((event: KeyboardEvent) => {
    if (!session || panel || document.querySelector("dialog[open]") || !(event.metaKey || event.ctrlKey)) return;
    if (event.key.toLowerCase() === "k") { event.preventDefault(); setPanel("commands"); }
    if (event.key.toLowerCase() === "o") { event.preventDefault(); choose(); }
  });
  const drag = useEffectEvent((e: DragEvent) => {
    if (e.type === "dragleave") {
      if (!e.relatedTarget) setDragging(0);
      return;
    }
    if (!e.dataTransfer?.types.includes("Files")) return;
    e.preventDefault();
    if (!session || panel || document.querySelector("dialog[open]")) { setDragging(0); return; }
    if (e.type === "drop") {
      setDragging(0);
      send(Array.from(e.dataTransfer.files));
      return;
    }
    setDragging(e.dataTransfer.items.length || 1);
    if (cursor.current) cursor.current.style.translate = Math.min(e.clientX + 14, innerWidth - 125) + "px " + Math.min(e.clientY + 14, innerHeight - 60) + "px";
  });
  const paste = useEffectEvent((e: ClipboardEvent) => {
    if (panel || document.querySelector("dialog[open]") || !session || !e.clipboardData?.files.length) return;
    e.preventDefault();
    send(Array.from(e.clipboardData.files), true);
  });
  useEffect(() => {
    document.addEventListener("paste", paste);
    document.addEventListener("keydown", shortcut);
    document.addEventListener("dragover", drag);
    document.addEventListener("drop", drag);
    document.addEventListener("dragleave", drag);
    return () => {
      document.removeEventListener("paste", paste);
      document.removeEventListener("keydown", shortcut);
      document.removeEventListener("dragover", drag);
      document.removeEventListener("drop", drag);
      document.removeEventListener("dragleave", drag);
    };
  }, []);

  const deviceList = <ul className="device-list">{devices.map(d => <DeviceRow key={d.id} device={d} />)}</ul>;

  return <>
    <header className={session ? "topbar" : "join-header"}>
      <div className="shell header-shell">
        <img className="brand" src="/synq-logo.svg" width="75" height="24" alt="Synq" />
        <div className="tools">
          {session && <>
            <Button variant="ghost" className="device-toggle" aria-label={status} onClick={() => setPanel("devices")}>
              <span className={"dot" + (!count ? " idle" : "")} />
              <span role="status" className="full-status">{status}</span>
              <span className="short-status">{error ? "Offline" : count + (count === 1 ? " device" : " devices")}</span>
            </Button>
            <span className="divider" />
            <Button className="quick" variant="ghost" aria-label="Quick actions" title="Quick actions" onClick={() => setPanel("commands")}><Keyboard /> <kbd>{pasteModifier} K</kbd></Button>
            <Button size="icon" variant="ghost" aria-label={dark ? "Light mode" : "Dark mode"} onClick={toggle}>{dark ? <Sun/> : <Moon/>}</Button>
          </>}
          <Button size={session ? "icon" : "default"} variant="ghost" title="How to share" aria-label="How to share" onClick={() => setPanel("help")}><CircleHelp />{!session && "How to share"}</Button>
          {session && <Button size="icon" variant="ghost" title="Settings" aria-label="Settings" onClick={() => setPanel("settings")}><Settings /></Button>}
        </div>
      </div>
    </header>
    {notice && <div className="status-strip" role="status">
      <CheckCircle2 size={17} />{notice}
      <Button size="icon" variant="ghost" aria-label="Dismiss notification" onClick={() => setNotice("")}><X /></Button>
    </div>}
    <main data-view={activeView} className={session ? "workspace" : "join-page"}>
      {!session ? (
        <JoinSession {...{ connecting, join, error, discovered }} />
      ) : <>
        <div className="content">
          {error && <p className="error" role="alert">{error}</p>}
          <input type="file" multiple ref={input} hidden onChange={e => {
            send(Array.from(e.target.files ?? []));
            e.target.value = "";
          }} />
          <Transfers files={files} queue={queue} devices={devices} name={name}
            sender={sender} clear={() => setSender(undefined)}
            heading={handoff && <Handoff key={handoff.id} item={handoff} />}
            sendButton={<Button className="send-files" variant="primary" disabled={!!error} onClick={choose}><Plus /> Send files</Button>} />
        </div>
        <div className="rail">
          <ConnectionPanel selected={sender} filter={id => {
            setSender(id === sender ? undefined : id);
            navigate("transfers");
          }} devices={devices} count={count} error={error} pairing={pairing} onPair={pairAnother} />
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
            <ActivityMeter items={queue.items} files={files} />
          </section>
        </div>
        <nav className="mobile-nav" aria-label="Workspace">
          <button aria-pressed={activeView === "transfers"} onClick={() => navigate("transfers")}><Files/>Transfers</button>
          <button className="nav-devices" aria-pressed={activeView === "devices"} onClick={() => navigate("devices")}><Laptop/>Devices ({count})</button>
          <button aria-pressed={activeView === "more"} onClick={() => navigate("more")}><PanelsTopLeft/>More</button>
        </nav>
        {dragging > 0 && <div className="drag-surface">
          <strong>{count ? "Release to share" : "Release to pair"}</strong>
          <div ref={cursor}><Files size={20}/> {dragging} {dragging === 1 ? "file" : "files"}</div>
        </div>}
      </>}
    </main>
    {panel && <Modal key={panel} title={panels[panel]} close={closePanel}>
      {panel === "commands" && <Commands actions={[
        ["Send files", () => { closePanel(); choose(); }, pasteModifier + " O"],
        ["Pair a device", pairAnother],
        ["Search transfers", () => {
          closePanel(); navigate("transfers");
          requestAnimationFrame(() => document.querySelector<HTMLInputElement>(".search input")?.focus());
        }],
        ["Connected devices", () => setPanel("devices")],
        ["Settings", () => setPanel("settings")],
        [dark ? "Light mode" : "Dark mode", () => { toggle(); closePanel(); }],
        ["How to share", () => setPanel("help")],
      ]}/>}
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

  </>;
}

createRoot(document.getElementById("root")!).render(<App />);

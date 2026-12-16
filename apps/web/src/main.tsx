import { useCallback, useEffect, useEffectEvent, useRef, useState } from "react";
import { createRoot } from "react-dom/client";
import {
  ArrowDown, ArrowUp, CheckCircle2, CircleHelp, Files, Laptop, LockKeyhole,
  Moon, PanelsTopLeft, Plus, QrCode, Settings, Sun, Wifi, X,
} from "lucide-react";
import { JoinSession } from "./components/join-session";
import { Button } from "./components/ui/button";
import { DeviceRow, DiscoveredList, Guide, Modal, Settings as SessionSettings } from "./components/session-tools";
import { Pairing } from "./components/pairing";
import { ConnectionPanel } from "./components/connection-panel";
import { Handoff, useHandoff } from "./components/handoff";
import { Transfers } from "./components/transfers";
import { SmartTransfer } from "./components/smart-transfer";
import { useTransferQueue } from "./use-transfer-queue";
import { useSession } from "./use-session";
import { Commands, launchPlane, useAppearance } from "./components/workspace-tools";
import "./styles.css";
import "./workspace.css";

const panels = {
  commands: "Quick actions",
  settings: "Settings",
  help: "How to share",
  devices: "Connected devices",
  pair: "Pair a device",
  prompt: "Connect a device first",
  confirm: "Confirm sharing",
};
type Panel = keyof typeof panels;

const isMac = /Macintosh|MacIntel|MacPPC|Mac68K/.test(navigator.userAgent);
const pasteModifier = isMac ? "⌘" : "Ctrl";
const commandShortcutLabel = isMac ? "⌘K" : "Ctrl K";

function useWideDesktop() {
  const [wide, setWide] = useState(() => matchMedia("(min-width: 1100px)").matches);
  useEffect(() => {
    const mq = matchMedia("(min-width: 1100px)");
    const onChange = () => setWide(mq.matches);
    mq.addEventListener("change", onChange);
    return () => mq.removeEventListener("change", onChange);
  }, []);
  return wide;
}

function App() {
  const { session, name, rename, connecting, join, pairing, notice, setNotice, files, error, discovered, trustedDevices, revokeTrusted } = useSession();
  const [panel, setPanel] = useState<Panel | null>(null);
  const [adaptive, setAdaptive] = useState(true);
  const [dragging, setDragging] = useState(0);
  const [view, setView] = useState<"transfers" | "devices" | "more">();
  const [sender, setSender] = useState<string>();
  const [selectedId, setSelectedId] = useState<string>();
  const [pulsedPeer, setPulsedPeer] = useState<string>();
  const { dark, toggle } = useAppearance();
  const wideDesktop = useWideDesktop();
  const cursor = useRef<HTMLDivElement>(null);
  const [pending, setPending] = useState<File[]>([]);
  const invitedFrom = useRef<string[]>([]);
  const seenFileIds = useRef<Set<string>>(new Set());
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

  // Pulse peer dot when a new incoming file arrives from that peer.
  useEffect(() => {
    const incoming = files.filter(f => !f.isOwn);
    if (seenFileIds.current.size === 0 && incoming.length > 0) {
      incoming.forEach(f => seenFileIds.current.add(f.id));
      return;
    }
    const newest = incoming.find(f => !seenFileIds.current.has(f.id));
    incoming.forEach(f => seenFileIds.current.add(f.id));
    if (!newest) return;
    const peerId = newest.senderId ?? devices.find(d => d.name === newest.sender)?.id;
    if (!peerId) return;
    setPulsedPeer(peerId);
    const timer = window.setTimeout(() => setPulsedPeer(undefined), 700);
    return () => window.clearTimeout(timer);
  }, [files, devices]);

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
      setPanel(current => (current === "help" ? current : null));
      setPending([]);
      setView(undefined);
      setSender(undefined);
      setSelectedId(undefined);
      seenFileIds.current.clear();
    }
  }, [signedIn]);

  // Clear selectedId if the file/queue item no longer exists.
  const selectedFile = selectedId ? files.find(f => f.id === selectedId) : undefined;
  const selectedItem = selectedId ? queue.items.find(i => i.id === selectedId) : undefined;
  const hasSelection = !!(selectedFile || selectedItem);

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
    if (cursor.current) {
      cursor.current.style.translate =
        Math.min(e.clientX + 14, innerWidth - 125) + "px " + Math.min(e.clientY + 14, innerHeight - 60) + "px";
    }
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
  const encrypted = location.protocol === "https:";

  return (
    <>
      <header className={session ? "topbar" : "join-header"}>
        <div className="shell header-shell">
          <div className="brand-lockup" aria-label="Synq">
            <span className="brand-mark" aria-hidden="true">
              <img src="/plane.svg" width="16" height="16" alt="" />
            </span>
            <span className="brand-wordmark">Synq</span>
          </div>
          <div className="tools">
            {session && (
              <>
                <Button variant="ghost" className="device-toggle desktop-hide" aria-label={status} onClick={() => setPanel("devices")}>
                  <span className={"dot" + (!count ? " idle" : "")} />
                  <span role="status" className="short-status">{error ? "Offline" : count + (count === 1 ? " device" : " devices")}</span>
                </Button>
                <Button className="quick" variant="ghost" aria-label="Quick actions" title="Quick actions" onClick={() => setPanel("commands")}>
                  <kbd>{commandShortcutLabel}</kbd>
                </Button>
                <Button size="icon" variant="ghost" aria-label={dark ? "Light mode" : "Dark mode"} title={dark ? "Light mode" : "Dark mode"} onClick={toggle}>
                  {dark ? <Sun /> : <Moon />}
                </Button>
              </>
            )}
            <Button size={session ? "icon" : "default"} variant="ghost" title="How to share" aria-label="How to share" onClick={() => setPanel("help")}>
              <CircleHelp />{!session && "How to share"}
            </Button>
            {session && (
              <Button size="icon" variant="ghost" title="Settings" aria-label="Settings" onClick={() => setPanel("settings")}>
                <Settings />
              </Button>
            )}
          </div>
        </div>
      </header>

      {notice && (
        <div className="status-strip" role="status">
          <CheckCircle2 size={16} />{notice}
          <Button size="icon" variant="ghost" aria-label="Dismiss notification" onClick={() => setNotice("")}><X /></Button>
        </div>
      )}

      <main
        data-view={activeView}
        data-inspector={hasSelection && wideDesktop ? "open" : "closed"}
        className={session ? "workspace" : "join-page"}
      >
        {!session ? (
          <JoinSession {...{ connecting, join, error, discovered }} />
        ) : (
          <>
            <div className="rail">
              <ConnectionPanel
                selected={sender}
                files={files}
                pulsedPeer={pulsedPeer}
                filter={id => {
                  setSender(id === sender ? undefined : id);
                  navigate("transfers");
                }}
                devices={devices}
                count={count}
                error={error}
                pairing={pairing}
                onPair={pairAnother}
              />
              <footer className="session-footer" aria-label="Session info">
                <button type="button" className="session-footer-btn" onClick={() => setPanel("settings")} title="Session settings">
                  <strong>{name}</strong>
                  <small>{adaptive ? "Adaptive" : "Fixed"} · {encrypted ? "Encrypted LAN" : "Local LAN"}</small>
                </button>
                <span className="session-footer-lock" title={encrypted ? "Encrypted TLS connection" : "Local network only"}>
                  {encrypted ? <LockKeyhole size={16} /> : <Wifi size={16} />}
                </span>
              </footer>
            </div>

            <div className="content">
              {error && <p className="error" role="alert">{error}</p>}
              <input
                type="file"
                multiple
                ref={input}
                hidden
                onChange={e => {
                  send(Array.from(e.target.files ?? []));
                  e.target.value = "";
                }}
              />
              <Transfers
                files={files}
                queue={queue}
                devices={devices}
                name={name}
                sender={sender}
                selectedId={selectedId}
                onSelect={setSelectedId}
                clear={() => setSender(undefined)}
                heading={handoff && <Handoff key={handoff.id} item={handoff} />}
                sendButton={
                  <Button className="send-files" variant="primary" disabled={!!error} onClick={choose}>
                    <Plus /> Send files
                  </Button>
                }
              />
            </div>

            <aside className="inspector" aria-label="File details">
              {hasSelection && wideDesktop && (
                <SmartTransfer
                  key={selectedId}
                  docked
                  file={selectedFile}
                  local={selectedId ? queue.localFile(selectedId) : undefined}
                  item={selectedItem}
                  close={() => setSelectedId(undefined)}
                />
              )}
            </aside>

            {hasSelection && !wideDesktop && (
              <SmartTransfer
                key={selectedId}
                file={selectedFile}
                local={selectedId ? queue.localFile(selectedId) : undefined}
                item={selectedItem}
                close={() => setSelectedId(undefined)}
              />
            )}

            <nav className="mobile-nav" aria-label="Workspace">
              <button aria-pressed={activeView === "transfers"} onClick={() => navigate("transfers")}>
                <Files />Transfers
              </button>
              <button className="nav-devices" aria-pressed={activeView === "devices"} onClick={() => navigate("devices")}>
                <Laptop />Devices ({count})
              </button>
              <button aria-pressed={activeView === "more"} onClick={() => navigate("more")}>
                <PanelsTopLeft />More
              </button>
            </nav>

            {dragging > 0 && (
              <div className="drag-surface">
                <strong>{count ? "Release to share" : "Release to pair"}</strong>
                <div ref={cursor}><Files size={18} /> {dragging} {dragging === 1 ? "file" : "files"}</div>
              </div>
            )}
          </>
        )}
      </main>

      {panel && (
        <Modal key={panel} title={panels[panel]} close={closePanel}>
          {panel === "commands" && (
            <Commands
              actions={[
                ["Send files", () => { closePanel(); choose(); }, pasteModifier + " O"],
                ["Pair a device", pairAnother],
                [
                  "Search transfers",
                  () => {
                    closePanel();
                    navigate("transfers");
                    requestAnimationFrame(() => document.querySelector<HTMLInputElement>(".search input")?.focus());
                  },
                ],
                ["Connected devices", () => setPanel("devices")],
                ["Settings", () => setPanel("settings")],
                [dark ? "Light mode" : "Dark mode", () => { toggle(); closePanel(); }],
                ["How to share", () => setPanel("help")],
              ]}
            />
          )}
          {panel === "confirm" && (
            <div className="devices">
              <h2>Share {pending.length} {pending.length === 1 ? "file" : "files"}?</h2>
              <ol className="send-order">
                {pending.map((file, index) => {
                  function move(step: number) {
                    const next = [...pending];
                    next.splice(index, 1);
                    next.splice(index + step, 0, file);
                    setPending(next);
                  }
                  return (
                    <li key={index}>
                      <span>{index + 1}</span>
                      <strong dir="auto">{file.name}</strong>
                      {pending.length > 1 && (
                        <>
                          <Button variant="ghost" size="icon" aria-label={"Move " + file.name + " up"} disabled={index === 0} onClick={() => move(-1)}>
                            <ArrowUp />
                          </Button>
                          <Button variant="ghost" size="icon" aria-label={"Move " + file.name + " down"} disabled={index === pending.length - 1} onClick={() => move(1)}>
                            <ArrowDown />
                          </Button>
                        </>
                      )}
                    </li>
                  );
                })}
              </ol>
              <p>Everyone in this session will have access.</p>
              <Button variant="primary" onClick={() => { closePanel(); send(pending, false); }}>Send now</Button>
            </div>
          )}
          {panel === "help" && <Guide />}
          {panel === "settings" && (
            <SessionSettings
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
            />
          )}
          {panel === "devices" && (
            <div className="devices">
              <h2>Connected devices</h2>
              <p>This device · {name}</p>
              {count ? deviceList : <p>No other devices connected.</p>}
              <DiscoveredList devices={discovered} />
              <Button onClick={pairAnother} disabled={!!error}>
                <QrCode /> {count ? "Pair another device" : "Pair a device"}
              </Button>
            </div>
          )}
          {(panel === "pair" || panel === "prompt") && <Pairing {...pairing} prompt={panel === "prompt"} />}
        </Modal>
      )}
    </>
  );
}

createRoot(document.getElementById("root")!).render(<App />);

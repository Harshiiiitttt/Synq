import { useEffect, useRef, useState, type ReactNode } from "react";
import { Check, ExternalLink, Gauge, Laptop, Layers, ShieldCheck, Smartphone, Tablet, Trash2, Wifi, X } from "lucide-react";
import type { ConnectedDevice, DiscoveredDevice, TrustedDevice } from "../api";
import { Button } from "./ui/button";

export function Modal({ title, children, close }: { title: string; children: ReactNode; close: () => void }) {
  const ref = useRef<HTMLDialogElement>(null);
  useEffect(() => {
    const dialog = ref.current!;
    const source = document.querySelector(".file-trigger:focus .file-icon");
    dialog.showModal();
    if (dialog.getAttribute("aria-label") === "Smart Transfer" && !matchMedia("(prefers-reduced-motion: reduce)").matches) {
      const preview = dialog.querySelector(".file-preview");
      if (source && preview) {
        const a = source.getBoundingClientRect(), b = preview.getBoundingClientRect();
        preview.animate([{ translate: `${a.x-b.x}px ${a.y-b.y}px`, scale: ".2", opacity: 0 }, { translate: "0 0", scale: "1", opacity: 1 }], { duration: 340, easing: "cubic-bezier(.2,.75,.2,1)" });
      }
    }
    return () => dialog.close();
  }, []);
  function dismiss() {
    const dialog = ref.current;
    if (!dialog || title !== "Smart Transfer" || matchMedia("(prefers-reduced-motion: reduce)").matches) return close();
    if (dialog.dataset.closing) return;
    dialog.dataset.closing = "true";
    const end = matchMedia("(max-width: 640px)").matches ? "0 36px" : "42px 0";
    dialog.animate([{ opacity: 1 }, { translate: end, opacity: 0 }], { duration: 150, fill: "forwards" })
      .finished.then(close, () => {});
  }
  return (
    <dialog ref={ref} aria-label={title} onCancel={e => { e.preventDefault(); dismiss(); }} onClick={e => {
      if (e.target === e.currentTarget) dismiss();
    }}>
      <div className="modal-content">
        <Button size="icon" className="close" variant="ghost" aria-label="Close" onClick={dismiss}><X /></Button>
        {children}
      </div>
    </dialog>
  );
}

type SettingsProps = {
  name: string;
  adaptive: boolean;
  save: (name: string, adaptive: boolean) => Promise<void>;
  trustedDevices?: TrustedDevice[];
  onRevokeTrusted?: (id: string) => Promise<void>;
};

export function Settings({ name, adaptive, save, trustedDevices, onRevokeTrusted }: SettingsProps) {
  const [value, setValue] = useState(name);
  const [mode, setMode] = useState(adaptive);
  const [busy, setBusy] = useState(false);
  const [revoking, setRevoking] = useState<string | null>(null);
  const [error, setError] = useState("");
  return <form className="settings" onSubmit={async e => {
    e.preventDefault();
    setBusy(true);
    try {
      await save(value.trim(), mode);
    } catch {
      setBusy(false);
      setError("Could not save. Check the name and your connection.");
    }
  }}>
    <h2>Settings</h2>
    <label>Device name
      <input className="text-field" maxLength={40} required value={value} onChange={e => setValue(e.target.value)} />
    </label>
    <p>Other devices in this session see this name.</p>
    <fieldset>
      <legend>Transfer mode</legend>
      {[
        { enabled: true, Icon: Gauge, label: "Adaptive", detail: "Adjust chunk size based on how quickly the host responds." },
        { enabled: false, Icon: Layers, label: "Fixed", detail: "Send files in 1 MiB chunks, regardless of speed." },
      ].map(({ enabled, label, Icon, detail }) =>
        <label key={label} title={detail} className="option">
          <input type="radio" className="sr-only" name="mode" checked={mode === enabled} onChange={() => setMode(enabled)} />
          <Icon size={20} />
          <span>{label}<small>{detail}</small></span>
          {mode === enabled && <Check size={18} />}
        </label>)}
    </fieldset>
    {trustedDevices && onRevokeTrusted && (
      <fieldset>
        <legend>Trusted devices</legend>
        {trustedDevices.length === 0 ? (
          <p>Previously paired devices will appear here for seamless reconnection.</p>
        ) : (
          <ul className="trusted-list">
            {trustedDevices.map(item => (
              <li key={item.id} className="row">
                <span className="device-icon"><ShieldCheck size={20} /></span>
                <div className="file-info">
                  <strong>{item.name}</strong>
                  <small>{item.lastSeen ? "Last seen " + new Date(item.lastSeen * 1000).toLocaleString() : "Trusted device"}</small>
                </div>
                <Button
                  type="button"
                  size="icon"
                  variant="ghost"
                  title={`Remove ${item.name}`}
                  aria-label={`Remove ${item.name}`}
                  disabled={revoking === item.id}
                  onClick={async () => {
                    setRevoking(item.id);
                    try {
                      await onRevokeTrusted(item.id);
                    } finally {
                      setRevoking(null);
                    }
                  }}
                >
                  <Trash2 size={17} />
                </Button>
              </li>
            ))}
          </ul>
        )}
      </fieldset>
    )}
    {error && <p role="alert" className="error">{error}</p>}
    <Button variant="primary" type="submit" disabled={busy || !value.trim()}>{busy ? "Saving…" : "Save changes"}</Button>
  </form>;
}

export function DiscoveredList({ devices }: { devices: DiscoveredDevice[] }) {
  if (!devices.length) return null;
  return (
    <div className="nearby-box">
      <div className="nearby-header">
        <Wifi size={16} />
        <strong>Nearby on Wi-Fi</strong>
      </div>
      <ul className="device-list">
        {devices.map(item => {
          const Icon = /android|ios|phone|ipad/i.test(item.platform) || /phone|android|ipad/i.test(item.name) ? Smartphone : Laptop;
          return (
            <li key={item.id} className="row">
              <span className="device-icon"><Icon size={20} /></span>
              <div className="file-info">
                <strong>{item.name}</strong>
                <small>{item.platform} · {item.origin.replace(/^https?:\/\//, "")}</small>
              </div>
              <a className="ui-button ui-button-outline nearby-open" href={item.origin}>
                Connect <ExternalLink size={15} />
              </a>
            </li>
          );
        })}
      </ul>
    </div>
  );
}

export function deviceIcon(name: string) {
  if (/ipad|tablet/i.test(name)) return Tablet;
  return /android|phone|ios|nothing|pixel|galaxy|^sm-/i.test(name) ? Smartphone : Laptop;
}

export function DeviceRow({
  device,
  active,
  filter,
  fileCount,
  pulse,
}: {
  device: Pick<ConnectedDevice, "name" | "role">;
  active?: boolean;
  filter?: () => void;
  fileCount?: number;
  pulse?: boolean;
}) {
  const Icon = deviceIcon(device.name);
  const sub = typeof fileCount === "number"
    ? (fileCount === 1 ? "1 file" : `${fileCount} files`)
    : device.role === "host" ? "Host" : "Connected";
  return (
    <li className="row" data-active={active || undefined} data-pulse={pulse || undefined}>
      {filter && (
        <button
          className="peer-filter"
          aria-label={"Filter files from " + device.name}
          aria-pressed={active}
          onClick={filter}
        />
      )}
      <span className="dot" aria-hidden="true" />
      <span className="device-icon"><Icon size={18} /></span>
      <div className="file-info">
        <strong>{device.name}</strong>
        <small>{sub}</small>
      </div>
    </li>
  );
}

export function Guide() {
  return <div className="guide">
    <h2>How to share</h2>
    <ol>
      <li><strong>Join the same network</strong><p>Ethernet and Wi-Fi work together on the same router. Avoid guest networks that isolate devices.</p></li>
      <li><strong>Pair a device</strong><p>Scan the QR code with your camera and tap Open link. If your camera copies the link, paste it into your browser. Each link works once.</p></li>
      <li><strong>Send and download</strong><p>Choose files, drop them here or paste a copied file. Everyone in the session can access shared files. Download them from Transfers before the host stops Synq.</p></li>
    </ol>
    <p>Keep both tabs open. If a transfer pauses, reconnect and select Resume in the same tab.</p>
    {location.protocol === "http:" && <p>Use a trusted network. This session uses unencrypted HTTP.</p>}
  </div>;
}

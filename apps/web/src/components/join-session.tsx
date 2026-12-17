import { useRef, useState } from "react";
import { ArrowRight, Laptop, LoaderCircle, Lock, RefreshCw, Send, Smartphone, Wifi } from "lucide-react";
import type { useSession } from "../use-session";
import type { DiscoveredDevice } from "../api";
import { Button } from "./ui/button";
import "./join-session.css";

type Props = Pick<ReturnType<typeof useSession>, "connecting" | "join" | "error" | "discovered" | "refreshDiscovery">;

function Host({ device, compact = false }: { device: DiscoveredDevice; compact?: boolean }) {
  const Icon = /android|ios|phone|ipad|pixel/i.test(device.platform + " " + device.name) ? Smartphone : Laptop;
  return <>
    <Icon size={compact ? 16 : 18} />
    <span className="host-info"><strong>{device.name}</strong><small>{device.origin.replace(/^https?:\/\//, "")}</small></span>
  </>;
}

function Radar({ devices }: { devices: DiscoveredDevice[] }) {
  const secure = location.protocol === "https:";
  return <section className="lan-radar" aria-label="Local network">
    <div className="radar-map">
      <svg viewBox="0 0 500 500" fill="none" stroke="currentColor" aria-hidden="true">
        {[56, 112, 168, 224].map(r => <circle key={r} cx="250" cy="250" r={r} vectorEffect="non-scaling-stroke" />)}
        <g className="compass">
          {Array.from({ length: 120 }, (_, i) =>
            <path key={i} transform={"rotate(" + i * 3 + " 250 250)"} d={i % 5 ? "M250 84v5" : "M250 84v12"} />)}
        </g>
        {devices.slice(0, 2).map((d, i) =>
          <path key={d.id} transform={i ? "rotate(180 250 250)" : undefined}
            strokeDasharray="4 4" stroke="var(--muted)" opacity=".48" d="M250 250 Q120 250 100 130" />)}
      </svg>
      <span className="lan-beacon"><Send size={24} /></span>
      {devices.slice(0, 2).map(device =>
        <a key={device.id} className="radar-peer" href={device.origin}>
          <Host device={device} compact /><i />
        </a>)}
    </div>
    <span className="lan-privacy">{secure ? <Lock size={13} /> : <Wifi size={13} />}
      Local Wi-Fi · Zero Cloud{secure && " · TLS Encrypted"}</span>
  </section>;
}

export function JoinSession({ connecting, join, error, discovered, refreshDiscovery }: Props) {
  const [linkMode, setLinkMode] = useState(false);
  const [code, setCode] = useState("");
  const [link, setLink] = useState("");
  const [edited, setEdited] = useState(false);
  const [cursor, setCursor] = useState(0);
  const input = useRef<HTMLInputElement>(null);
  const invalid = !edited && !!error;
  const ready = linkMode ? !!link.trim() : code.length === 6;

  function switchMode(useLink: boolean) {
    setEdited(true);
    setLinkMode(useLink);
    if (!useLink) setCursor(code.length);
    input.current?.focus();
  }

  const [refreshes, setRefreshes] = useState(0);
  const nearby = discovered.length > 0;
  const refresh = <button type="button" className="lan-refresh" aria-label="Refresh nearby devices"
    onClick={() => { setRefreshes(n => n + 1); void refreshDiscovery(); }}>
    <RefreshCw key={refreshes} className={refreshes ? "spin-once" : ""} size={14} />
  </button>;

  return <>
    <Radar devices={discovered} />
    <div className="join-body">
      <form className="join-form" onSubmit={event => {
        event.preventDefault();
        if (!ready || connecting) return;
        setEdited(false);
        join(linkMode ? link : code);
      }}>
        <div className={nearby ? "has-neighbors" : undefined}>
          <h1>Join a session</h1>
          <p>Keep both devices on the same Wi-Fi network.</p>
        </div>
        {nearby && <>
          <section className="lan-list">
            <div><i />Nearby on Wi-Fi <span>Scanning…</span>{refresh}</div>
            {discovered.map(device => <div key={device.id}>
              <Host device={device} />
              <a href={device.origin}>Connect</a>
            </div>)}
          </section>
          <div className="lan-divider">or join manually</div>
        </>}
        <div className="join-method" role="group" aria-label="Join using">
          <button type="button" aria-pressed={!linkMode} disabled={connecting} onClick={() => switchMode(false)}>
            Pairing code
          </button>
          <button type="button" aria-pressed={linkMode} disabled={connecting} onClick={() => switchMode(true)}>
            Invite link
          </button>
        </div>
        <label htmlFor="invite">{linkMode ? "Paste the link from the host device" : "6-digit code from the host device"}</label>
        <div className={linkMode ? "join-url" : "join-code"}>
          {!linkMode && <div aria-hidden="true" className="digit-slots">
            {Array.from({ length: 6 }, (_, i) =>
              <span key={i + ":" + code.charAt(i)} className={(i < code.length ? "filled" : "") + (i === Math.min(cursor, 5) ? " current" : "")}>{code[i]}</span>)}
          </div>}
          <input id="invite" name="invite" ref={input} required readOnly={connecting}
            inputMode={linkMode ? "url" : "numeric"} autoComplete={linkMode ? "off" : "one-time-code"}
            spellCheck={false} autoCapitalize="none" aria-invalid={invalid}
            aria-describedby={invalid ? "join-error" : undefined}
            value={linkMode ? link : code} placeholder={linkMode ? "Paste invitation link" : ""}
            onClick={event => {
              if (linkMode) return;
              const field = event.currentTarget;
              const slots = field.parentElement!.querySelectorAll(".digit-slots span");
              const index = Array.from(slots).findIndex(slot => event.clientX < slot.getBoundingClientRect().right);
              const position = index < 0 ? code.length : Math.min(index, code.length);
              field.setSelectionRange(position, position);
              setCursor(position);
            }}
            onSelect={event => setCursor(event.currentTarget.selectionStart ?? 0)}
            onChange={event => {
              setEdited(true);
              const value = event.target.value;
              if (linkMode) setLink(value);
              else if (/^https?:\/\//i.test(value.trim())) {
                setLink(value.trim());
                setLinkMode(true);
              } else {
                const digits = value.replace(/\s/g, "");
                if (/^\d{0,6}$/.test(digits)) {
                  setCode(digits);
                  setCursor(Math.min(event.target.selectionStart ?? digits.length, digits.length));
                }
              }
            }}
            onPaste={event => {
              const pasted = event.clipboardData.getData("text").trim();
              if (!linkMode && /^https?:\/\//i.test(pasted)) {
                event.preventDefault();
                setLink(pasted);
                switchMode(true);
              } else if (/^\d{6}$/.test(pasted.replace(/\s/g, ""))) {
                event.preventDefault();
                setCode(pasted.replace(/\s/g, ""));
                switchMode(false);
                setCursor(6);
              }
            }} />
        </div>
        {invalid && <p id="join-error" role="alert" className="error">{error}</p>}
        <Button variant="primary" type="submit" disabled={!ready || connecting}>
          {connecting ? <><LoaderCircle className="spinner" />Connecting…</> : <>Join session <ArrowRight /></>}
        </Button>
        {!nearby && <div className="lan-empty"><i />Listening on Wi-Fi · No other Synq hosts found{refresh}</div>}
      </form>
    </div>
  </>;
}

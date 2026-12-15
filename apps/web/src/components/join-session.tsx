import { useRef, useState } from "react";
import { ArrowRight, Hash, Link2, LoaderCircle, Wifi } from "lucide-react";
import type { useSession } from "../use-session";
import { DiscoveredList } from "./session-tools";
import { Button } from "./ui/button";
import "./join-session.css";

type Props = Pick<ReturnType<typeof useSession>, "connecting" | "join" | "error" | "discovered">;

export function JoinSession({ connecting, join, error, discovered }: Props) {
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

  return <>
    <div className="join-sky" aria-hidden="true">
      <svg viewBox="0 0 720 460" fill="none">
        <path d="M-150 337C81 445 311 342 257 248C222 186 129 257 200 312C249 350 343 316 432 236"
          stroke="currentColor" strokeWidth="3" strokeDasharray="8 13" strokeLinecap="round" />
        <image href="/plane.svg" x="331" y="65" width="285" height="223" />
      </svg>
    </div>
    <div className="join-body">
      <form className="join-form" onSubmit={event => {
        event.preventDefault();
        if (!ready || connecting) return;
        setEdited(false);
        join(linkMode ? link : code);
      }}>
        <h1>Join a session</h1>
        <p className="join-network"><Wifi size={19} /> Keep both devices on the same network. Synq shares files locally without cloud storage.</p>
        <div className="join-method" role="group" aria-label="Join using">
          <button type="button" aria-pressed={!linkMode} disabled={connecting} onClick={() => switchMode(false)}>
            <Hash size={18} />Pairing code
          </button>
          <button type="button" aria-pressed={linkMode} disabled={connecting} onClick={() => switchMode(true)}>
            <Link2 size={18} />Invite link
          </button>
        </div>
        <label htmlFor="invite">{linkMode ? "Paste the link from the host device" : "6-digit code from the host device"}</label>
        <div className={linkMode ? "join-url" : "join-code"}>
          {!linkMode && <div aria-hidden="true" className="digit-slots">
            {Array.from({ length: 6 }, (_, i) =>
              <span key={i} className={(i < code.length ? "filled" : "") + (i === Math.min(cursor, 5) ? " current" : "")} />)}
          </div>}
          <input id="invite" name="invite" ref={input} required readOnly={connecting}
            inputMode={linkMode ? "url" : "numeric"} autoComplete={linkMode ? "off" : "one-time-code"}
            spellCheck={false} autoCapitalize="none" aria-invalid={invalid}
            aria-describedby={invalid ? "join-error" : undefined}
            value={linkMode ? link : code} placeholder={linkMode ? "Paste invitation link" : ""}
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
        {!connecting && <DiscoveredList devices={discovered} />}
      </form>
    </div>
  </>;
}

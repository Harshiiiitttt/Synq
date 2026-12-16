import { useEffect, useRef, useState } from "react";
import { Check, Clock3, Link2, LoaderCircle, QrCode, RefreshCw, Share } from "lucide-react";
import { loopback, type useSession } from "../use-session";
import { PairingQr } from "./pairing-qr";
import { Button } from "./ui/button";

type Props = ReturnType<typeof useSession>["pairing"] & { prompt?: boolean };

function useRemaining(deadline?: number) {
  const [now, setNow] = useState(Date.now);
  const active = deadline !== undefined;
  useEffect(() => {
    if (!active) return;
    setNow(Date.now());
    const timer = window.setInterval(() => setNow(Date.now()), 1000);
    return () => window.clearInterval(timer);
  }, [active]);
  return deadline === undefined ? null : Math.max(0, Math.ceil((deadline - now) / 1000));
}

function formatTimer(seconds: number) {
  return `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, "0")}`;
}

export function Pairing({
  invitation,
  createInvite,
  creating,
  inviteError,
  pin,
  pinDeadline,
  renewPin,
  renewingPin,
  isHost,
  prompt,
}: Props) {
  const [feedback, setFeedback] = useState<"copied" | "manual" | null>(null);
  const link = useRef<HTMLInputElement>(null);
  const remaining = useRemaining(invitation?.deadline);
  const pinRemaining = useRemaining(pinDeadline);
  const url = remaining === 0 ? undefined : invitation?.url;
  const activePin = pin && (pinRemaining === null || pinRemaining > 0) ? pin : null;
  useEffect(() => { setFeedback(null); }, [url]);
  useEffect(() => {
    if (feedback !== "copied") return;
    const timer = window.setTimeout(() => setFeedback(null), 2500);
    return () => window.clearTimeout(timer);
  }, [feedback]);

  async function copy() {
    if (!url) return;
    try {
      await navigator.clipboard.writeText(url);
      setFeedback("copied");
    } catch {
      const input = link.current;
      if (!input) return;
      const previous = document.activeElement;
      input.focus();
      input.select();
      try {
        if (document.execCommand("copy")) {
          if (previous instanceof HTMLElement) previous.focus();
          setFeedback("copied");
          return;
        }
      } catch { /* Fall back to the selected text on HTTP. */ }
      setFeedback("manual");
    }
  }

  async function share() {
    try {
      await navigator.share({ title: "Join me on Synq", url });
    } catch (error) {
      if (!(error instanceof DOMException && error.name === "AbortError")) setFeedback("manual");
    }
  }

  return (
    <div className="pair-content">
      <h2>{prompt ? "Connect a device first" : "Pair a device"}</h2>
      <p>{loopback ? "This test session only works in another browser profile on this computer."
        : "Scan with Synq or your camera on the same network."}</p>
      {url ? <>
        {!loopback && <div className="qr-frame">
          <PairingQr key={url} url={url} />
        </div>}
        <div className="expiry">
          <svg className="expiry-ring" width="17" height="17" viewBox="0 0 20 20" aria-hidden="true">
            <circle cx="10" cy="10" r="8" fill="none" stroke="currentColor" opacity=".18" strokeWidth="2" />
            <circle cx="10" cy="10" r="8" fill="none" stroke="currentColor" strokeWidth="2" pathLength="600"
              strokeDasharray="600" strokeDashoffset={600 - Math.min(600, remaining ?? 600)} transform="rotate(-90 10 10)" />
          </svg>
          {remaining === null ? "Single-use QR & link" : <>Expires in <time>{formatTimer(remaining)}</time></>}
          <Button variant="ghost" size="icon" title="Replace invitation link" aria-label="Replace invitation link" disabled={creating} onClick={createInvite}>
            <RefreshCw className={creating ? "spinner" : ""} />
          </Button>
        </div>
        <div className="invite-actions">
          <Button variant="outline" onClick={copy} disabled={creating}>
            {feedback === "copied" ? <><Check /> Link copied</> : <><Link2 /> Copy invite link</>}
          </Button>
          {typeof navigator.share === "function" && <Button size="icon" variant="outline" onClick={share} aria-label="Share invitation"><Share /></Button>}
        </div>
        <input aria-label="Invitation link" className={feedback === "manual" ? "text-field" : "sr-only"}
          tabIndex={feedback === "manual" ? 0 : -1} ref={link} value={url} readOnly onFocus={(e) => e.target.select()} />
        {feedback === "manual" && <small role="status">Select the link and tap Copy.</small>}
      </> : <div className="renew">
        <QrCode size={70} strokeWidth={1.35} />
        <p>Each QR & link works once for 10 minutes.</p>
        <Button disabled={creating} onClick={createInvite}>
          {creating ? <LoaderCircle className="spinner" /> : <RefreshCw />} New invitation
        </Button>
      </div>}
      {isHost && (
        <div className="pin-box">
          <span className="pin-label">Or use this pairing code</span>
          {activePin ? (
            <div className="pin-row">
              <strong className="pin-code" aria-label={`Pairing code ${activePin.split("").join(" ")}`}>
                {activePin.slice(0, 3)} {activePin.slice(3)}
              </strong>
              <span className="pin-timer" aria-label="Code time remaining">
                <Clock3 size={14} />
                <time>{formatTimer(pinRemaining ?? 300)}</time>
              </span>
              <Button variant="ghost" size="icon" title="New 6-digit code" aria-label="New 6-digit code" disabled={renewingPin} onClick={renewPin}>
                <RefreshCw className={renewingPin ? "spinner" : ""} />
              </Button>
            </div>
          ) : (
            <Button variant="outline" size="default" disabled={renewingPin} onClick={renewPin}>
              {renewingPin ? <LoaderCircle className="spinner" /> : <RefreshCw />} New 6-digit code
            </Button>
          )}
        </div>
      )}
      {inviteError && <p className="error" role="alert">{inviteError}</p>}
    </div>
  );
}

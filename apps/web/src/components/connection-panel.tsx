import { useCallback, useRef } from "react";
import { QrCode } from "lucide-react";
import type { ConnectedDevice } from "../api";
import type { useSession } from "../use-session";
import { Pairing } from "./pairing";
import { DeviceRow } from "./session-tools";
import { Button } from "./ui/button";
import "./connection-panel.css";

type Props = {
  devices: ConnectedDevice[];
  count: number;
  error: string;
  pairing: ReturnType<typeof useSession>["pairing"];
  selected?: string;
  filter: (id: string) => void;
  onPair: () => void;
};

export function ConnectionPanel({ devices, count, error, pairing, onPair, selected, filter }: Props) {
  const inviteHeight = useRef(0);
  const connected = count > 0;
  const transition = useCallback((panel: HTMLElement | null) => {
    if (!panel) return;
    // Measure on removal so a refreshed QR or a wrapped PIN is included.
    if (!connected) return () => { inviteHeight.current = panel.offsetHeight; };
    const from = inviteHeight.current;
    if (!from || !panel.animate || window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    const to = panel.offsetHeight;
    if (from > to) {
      panel.animate({ height: [from + "px", to + "px"] }, {
        duration: 400, easing: "cubic-bezier(.22,.8,.25,1)",
      });
    }
  }, [connected]);

  if (!connected) return (
    <aside key="invite" className="pairing" ref={transition}>
      {error ? <p>Waiting for the host…</p> : <Pairing {...pairing} />}
    </aside>
  );

  return (
    <aside key="devices" className="connections" ref={transition}>
      <h2>Connected devices <span>{count}</span></h2>
      <ul className="device-list">
        {devices.map(device => <DeviceRow key={device.id} device={device} active={selected === device.id} filter={() => filter(device.id)} />)}
      </ul>
      <p>Files are shared with everyone in this session.</p>
      <Button className="pair-another" variant="outline" onClick={onPair}>
        <QrCode /> Pair another device
      </Button>
    </aside>
  );
}

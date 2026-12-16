import { useCallback, useRef } from "react";
import { Plus } from "lucide-react";
import type { ConnectedDevice, SharedFile } from "../api";
import type { useSession } from "../use-session";
import { Pairing } from "./pairing";
import { DeviceRow } from "./session-tools";
import { Button } from "./ui/button";
import "./connection-panel.css";

type Props = {
  devices: ConnectedDevice[];
  files: SharedFile[];
  pulsedPeer?: string;
  count: number;
  error: string;
  pairing: ReturnType<typeof useSession>["pairing"];
  selected?: string;
  filter: (id: string) => void;
  onPair: () => void;
};

export function ConnectionPanel({ devices, files, pulsedPeer, count, error, pairing, onPair, selected, filter }: Props) {
  const inviteHeight = useRef(0);
  const connected = count > 0;
  const transition = useCallback((panel: HTMLElement | null) => {
    if (!panel) return;
    if (!connected) return () => { inviteHeight.current = panel.offsetHeight; };
    const from = inviteHeight.current;
    if (!from || !panel.animate || window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    const to = panel.offsetHeight;
    if (from > to) {
      panel.animate({ height: [from + "px", to + "px"] }, {
        duration: 360, easing: "cubic-bezier(.2,.8,.2,1)",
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
        {devices.map(device => {
          const fileCount = files.filter(f => !f.isOwn && (f.senderId ? f.senderId === device.id : f.sender === device.name)).length;
          return (
            <DeviceRow
              key={device.id}
              device={device}
              fileCount={fileCount}
              active={selected === device.id}
              pulse={pulsedPeer === device.id}
              filter={() => filter(device.id)}
            />
          );
        })}
      </ul>
      <Button className="pair-another" variant="outline" onClick={onPair}>
        <Plus size={16} /> Pair device
      </Button>
    </aside>
  );
}

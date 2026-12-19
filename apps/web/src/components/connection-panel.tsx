import { deviceIcon } from "./session-tools";
import { QrCode } from "lucide-react";
import type { ConnectedDevice, SharedFile } from "../api";

type Props = {
  devices: ConnectedDevice[];
  files: SharedFile[];
  pulsedPeer?: string;
  selected?: string;
  filter: (id?: string) => void;
  onPair: () => void;
};

export function ConnectionPanel({ devices, files, pulsedPeer, onPair, selected, filter }: Props) {
  return (
    <nav className="connections" aria-label="Connected devices">
      <button className="nav-devices" aria-pressed={!selected} onClick={() => filter()}>
        All <span>({files.length})</span>
      </button>
      <ul>
        {devices.map(device => {
          const Icon = deviceIcon(device.name);
          const hue = Array.from(device.name).reduce((sum, ch) => sum + ch.charCodeAt(0), 0) % 360;
          const count = files.filter(f => !f.isOwn &&
            (f.senderId ? f.senderId === device.id : f.sender === device.name)).length;
          return (
            <li className="row" key={device.id}>
              <button aria-label={"Filter files from " + device.name} title={device.name}
                aria-pressed={selected === device.id} onClick={() => filter(device.id)}>
                <Icon style={{color: "hsl(" + hue + " 62% 50%)"}} size={15} aria-hidden="true" className={pulsedPeer === device.id ? "pulse" : undefined} />
                <strong>{device.name}</strong><span className="peer-count">{count}</span>
              </button>
            </li>
          );
        })}
      </ul>
      <button className="pair-another" aria-label="Pair QR" onClick={onPair}><QrCode size={15} /> Pair</button>
    </nav>
  );
}

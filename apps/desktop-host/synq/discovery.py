import json
import platform
import socket
import struct
import threading
import time

DISCOVERY_GROUP = "239.255.77.77"
DISCOVERY_PORT = 53539
BEACON_INTERVAL = 2.0
PEER_TTL = 10.0


def current_platform() -> str:
    system = platform.system().lower()
    if system == "darwin":
        return "macos"
    if system in {"windows", "linux"}:
        return system
    return "desktop"


class LanDiscovery:
    """Lightweight UDP multicast + broadcast LAN discovery for Synq peers.

    Broadcasts only non-secret presence metadata (host id, display name,
    platform, local origin, and optional TLS certificate fingerprint).
    Never transmits pairing codes, tokens, or cookies.
    """

    def __init__(
        self,
        host_id: str,
        name: str,
        origin: str,
        *,
        bind_ip: str | None = None,
        fingerprint: str | None = None,
        advertise: bool = True,
        port: int = DISCOVERY_PORT,
    ) -> None:
        self.host_id = host_id
        self.name = name
        self.origin = origin
        self.bind_ip = bind_ip
        self.fingerprint = fingerprint
        self.advertise = advertise
        self.port = port
        self._lock = threading.Lock()
        self._peers: dict[str, dict] = {}
        self._stop = threading.Event()
        self._threads: list[threading.Thread] = []
        self._recv_sock: socket.socket | None = None

    def start(self) -> None:
        if self._threads:
            return
        self._stop.clear()
        listener = threading.Thread(target=self._listen_loop, name="synq-discovery-listen", daemon=True)
        listener.start()
        self._threads.append(listener)
        if self.advertise:
            broadcaster = threading.Thread(target=self._broadcast_loop, name="synq-discovery-beacon", daemon=True)
            broadcaster.start()
            self._threads.append(broadcaster)

    def stop(self) -> None:
        self._stop.set()
        if self._recv_sock is not None:
            try:
                self._recv_sock.close()
            except OSError:
                pass
            self._recv_sock = None
        for thread in self._threads:
            thread.join(timeout=1.0)
        self._threads.clear()

    def payload(self) -> bytes:
        body: dict[str, object] = {
            "service": "synq",
            "version": 1,
            "id": self.host_id,
            "name": self.name,
            "platform": current_platform(),
            "origin": self.origin,
            "hasPin": True,
        }
        if self.fingerprint:
            body["fingerprint"] = self.fingerprint
        return json.dumps(body, separators=(",", ":")).encode("utf-8")

    def ingest(self, raw: bytes) -> None:
        try:
            data = json.loads(raw.decode("utf-8"))
        except (UnicodeDecodeError, json.JSONDecodeError):
            return
        if not isinstance(data, dict) or data.get("service") != "synq":
            return
        peer_id = data.get("id")
        origin = data.get("origin")
        name = data.get("name")
        if (
            not isinstance(peer_id, str)
            or not peer_id
            or peer_id == self.host_id
            or not isinstance(origin, str)
            or not (origin.startswith("http://") or origin.startswith("https://"))
            or not isinstance(name, str)
            or not name.strip()
        ):
            return
        entry = {
            "id": peer_id,
            "name": name.strip()[:40],
            "platform": str(data.get("platform") or "unknown")[:20],
            "origin": origin,
            "hasPin": bool(data.get("hasPin", True)),
            "lastSeen": time.monotonic(),
        }
        fingerprint = data.get("fingerprint")
        if isinstance(fingerprint, str) and len(fingerprint) == 64:
            entry["fingerprint"] = fingerprint.upper()
        with self._lock:
            self._peers[peer_id] = entry

    def devices(self) -> list[dict]:
        now = time.monotonic()
        with self._lock:
            self._peers = {
                peer_id: entry
                for peer_id, entry in self._peers.items()
                if now - entry["lastSeen"] < PEER_TTL
            }
            return [
                {
                    key: value
                    for key, value in entry.items()
                    if key != "lastSeen"
                }
                for entry in sorted(self._peers.values(), key=lambda e: e["name"].lower())
            ]

    def _listen_loop(self) -> None:
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM, socket.IPPROTO_UDP)
        self._recv_sock = sock
        try:
            sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            if hasattr(socket, "SO_REUSEPORT"):
                try:
                    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEPORT, 1)
                except OSError:
                    pass
            sock.bind(("", self.port))
            iface = socket.inet_aton(self.bind_ip) if self.bind_ip and self.bind_ip != "127.0.0.1" else struct.pack("=I", socket.INADDR_ANY)
            mreq = struct.pack("4s4s", socket.inet_aton(DISCOVERY_GROUP), iface)
            try:
                sock.setsockopt(socket.IPPROTO_IP, socket.IP_ADD_MEMBERSHIP, mreq)
            except OSError:
                pass
            sock.settimeout(1.0)
            while not self._stop.is_set():
                try:
                    raw, _ = sock.recvfrom(2048)
                except TimeoutError:
                    continue
                except OSError:
                    break
                self.ingest(raw)
        except OSError:
            return
        finally:
            try:
                sock.close()
            except OSError:
                pass

    def _broadcast_loop(self) -> None:
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM, socket.IPPROTO_UDP)
        try:
            sock.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_TTL, 1)
            sock.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
            if self.bind_ip and self.bind_ip != "127.0.0.1":
                try:
                    sock.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_IF, socket.inet_aton(self.bind_ip))
                except OSError:
                    pass
            while not self._stop.is_set():
                packet = self.payload()
                for target in ((DISCOVERY_GROUP, self.port), ("255.255.255.255", self.port)):
                    try:
                        sock.sendto(packet, target)
                    except OSError:
                        pass
                self._stop.wait(BEACON_INTERVAL)
        except OSError:
            return
        finally:
            try:
                sock.close()
            except OSError:
                pass

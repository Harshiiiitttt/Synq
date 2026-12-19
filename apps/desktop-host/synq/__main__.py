import argparse
import ipaddress
import platform
import socket
import tempfile
import webbrowser
from pathlib import Path

import psutil
import uvicorn

from .app import Session, create_app
from .discovery import LanDiscovery
from .telemetry import TelemetryClient
from .trust import TrustStore

LAN_RANGES = tuple(
    ipaddress.IPv4Network(network) for network in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")
)
WEB_DIST = Path(__file__).resolve().parents[2] / "web" / "dist"


def private_addresses() -> list[tuple[str, str]]:
    stats = psutil.net_if_stats()
    return [
        (name, item.address)
        for name, addresses in psutil.net_if_addrs().items()
        if name in stats and stats[name].isup
        for item in addresses
        if item.family == socket.AF_INET
        and any(ipaddress.IPv4Address(item.address) in network for network in LAN_RANGES)
    ]


def main() -> None:
    parser = argparse.ArgumentParser(description="Start a temporary Synq file-sharing session.")
    parser.add_argument("--dev", action="store_true", help="Serve the API on loopback for Vite")
    parser.add_argument("--bind", help="Active private IPv4 address, or 127.0.0.1 for local testing")
    parser.add_argument("--http", action="store_true", help="Allow unencrypted HTTP on a trusted LAN")
    parser.add_argument("--open", action="store_true", help="Launch the host page in the default browser")
    parser.add_argument("--cert", type=Path, help="Path to a browser-trusted TLS certificate")
    parser.add_argument("--key", type=Path, help="Path to the TLS private key")
    args = parser.parse_args()
    if args.dev and (args.bind or args.http or args.cert or args.key):
        parser.error("--dev uses its own loopback address and HTTP configuration.")
    if bool(args.cert) != bool(args.key) or (args.http and args.cert):
        parser.error("Provide --cert and --key together, or use --http.")

    addresses = private_addresses()
    address = "127.0.0.1" if args.dev else args.bind
    if address is None:
        wifi = [ip for name, ip in addresses if any(
            hint in name.lower() for hint in ("wi-fi", "wifi", "wlan", "wireless")
        )]
        wired = [ip for name, ip in addresses if name.lower().startswith("ethernet")]
        candidates = wifi or wired or [ip for _, ip in addresses]
        if len(candidates) != 1:
            options = ", ".join(f"{name} ({ip})" for name, ip in addresses) or "none found"
            parser.error(f"Choose an address with --bind. Active private addresses: {options}")
        address = candidates[0]
    if address != "127.0.0.1" and address not in {ip for _, ip in addresses}:
        parser.error("--bind must be an active private IPv4 address or 127.0.0.1.")
    if address != "127.0.0.1" and not (args.http or args.cert):
        parser.error("Use --http for a trusted LAN demo, or supply --cert and --key.")
    if not args.dev and not (WEB_DIST / "index.html").is_file():
        parser.error("Build the web client first with npm run build in apps/web.")

    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as listener:
        listener.bind((address, 5174 if args.dev else 0))
        scheme = "https" if args.cert else "http"
        origin = f"{scheme}://{address}:{5173 if args.dev else listener.getsockname()[1]}"
        with tempfile.TemporaryDirectory(prefix="synq-") as directory:
            trust_store = TrustStore()
            telemetry = TelemetryClient(app_version="0.3.19")
            telemetry.record("app_started", {"os_version": platform.release()[:32]})
            session = Session(origin, Path(directory), trust_store=trust_store, telemetry=telemetry)
            discovery = LanDiscovery(
                host_id=session.host_id,
                name=session.host_name,
                origin=origin,
                bind_ip=address,
                advertise=(address != "127.0.0.1"),
            )
            session.discovery = discovery
            config = uvicorn.Config(
                create_app(session, None if args.dev else WEB_DIST),
                host=address, port=listener.getsockname()[1],
                access_log=False, proxy_headers=False, timeout_graceful_shutdown=5,
                ssl_certfile=str(args.cert) if args.cert else None,
                ssl_keyfile=str(args.key) if args.key else None,
            )
            config.load()
            discovery.start()
            host_url = f"{origin}/#pair={session.host_key}"
            print(f"Open on this device: {host_url}", flush=True)
            print(f"6-digit pairing code (5 min): {session.pin[:3]} {session.pin[3:]}", flush=True)
            print("Press Ctrl+C to end the session and remove shared files.", flush=True)
            if args.open:
                # Queue the browser connection until Uvicorn takes over this socket.
                listener.listen()
                webbrowser.open(host_url)
            try:
                uvicorn.Server(config).run(sockets=[listener])
            except KeyboardInterrupt:
                # Uvicorn may propagate Ctrl+C after it finishes shutting down.
                pass
            finally:
                discovery.stop()


if __name__ == "__main__":
    main()

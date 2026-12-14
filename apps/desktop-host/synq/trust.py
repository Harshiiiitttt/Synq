import hashlib
import json
import os
import secrets
import threading
import time
from pathlib import Path


def _token_hash(token: str) -> str:
    return hashlib.sha256(token.encode("utf-8")).hexdigest()


class TrustStore:
    """Persistent store of previously authorized devices for seamless reconnection.

    Only SHA-256 hashes of trust tokens are persisted on disk.
    """

    def __init__(self, path: Path | None = None) -> None:
        self.path = path or (Path.home() / ".synq" / "trusted_devices.json")
        self._lock = threading.Lock()
        self.host_id: str = secrets.token_hex(16)
        self._devices: dict[str, dict] = {}
        self._load()

    def _load(self) -> None:
        if not self.path.is_file():
            return
        try:
            data = json.loads(self.path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            return
        if isinstance(data, dict):
            host_id = data.get("hostId")
            if isinstance(host_id, str) and len(host_id) >= 16:
                self.host_id = host_id
            devices = data.get("devices")
            if isinstance(devices, dict):
                self._devices = {
                    device_id: entry
                    for device_id, entry in devices.items()
                    if isinstance(device_id, str)
                    and isinstance(entry, dict)
                    and isinstance(entry.get("tokenHash"), str)
                }

    def _save(self) -> None:
        try:
            self.path.parent.mkdir(parents=True, exist_ok=True)
            payload = json.dumps(
                {"hostId": self.host_id, "devices": self._devices},
                indent=2,
            )
            tmp = self.path.with_suffix(".tmp")
            tmp.write_text(payload, encoding="utf-8")
            try:
                os.chmod(tmp, 0o600)
            except OSError:
                pass
            tmp.replace(self.path)
        except OSError:
            pass

    def issue(self, device_id: str, name: str) -> str:
        raw_token = secrets.token_urlsafe(32)
        now = time.time()
        with self._lock:
            existing = self._devices.get(device_id)
            self._devices[device_id] = {
                "name": name,
                "tokenHash": _token_hash(raw_token),
                "addedAt": existing.get("addedAt", now) if existing else now,
                "lastSeen": now,
            }
            self._save()
        return raw_token

    def verify(self, device_id: str, raw_token: str, name: str | None = None) -> dict | None:
        if not device_id or not raw_token or not raw_token.isascii():
            return None
        candidate = _token_hash(raw_token)
        with self._lock:
            entry = self._devices.get(device_id)
            if entry is None:
                return None
            if not secrets.compare_digest(candidate, entry["tokenHash"]):
                return None
            entry["lastSeen"] = time.time()
            if name:
                entry["name"] = name
            self._save()
            return {"id": device_id, "name": entry["name"]}

    def rename(self, device_id: str, name: str) -> None:
        with self._lock:
            entry = self._devices.get(device_id)
            if entry is not None:
                entry["name"] = name
                entry["lastSeen"] = time.time()
                self._save()

    def list_devices(self) -> list[dict]:
        with self._lock:
            items = [
                {
                    "id": device_id,
                    "name": entry.get("name", "Trusted device"),
                    "addedAt": entry.get("addedAt", 0),
                    "lastSeen": entry.get("lastSeen", 0),
                }
                for device_id, entry in self._devices.items()
            ]
        items.sort(key=lambda item: item["lastSeen"], reverse=True)
        return items

    def revoke(self, device_id: str) -> bool:
        with self._lock:
            removed = self._devices.pop(device_id, None) is not None
            if removed:
                self._save()
            return removed

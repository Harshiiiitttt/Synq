"""Zero-dependency, offline-safe telemetry client for Synq desktop host."""

from __future__ import annotations

import json
import os
import platform
import re
import sys
import threading
import time
import urllib.error
import urllib.request
import uuid
from collections import deque
from pathlib import Path
from typing import Any

_URL_RE = re.compile(r"https?://[^\s'\"<>]+", re.IGNORECASE)
_EMAIL_RE = re.compile(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}")
_WIN_PATH_RE = re.compile(r"[A-Za-z]:\\(?:[^\\\s'\"]+[\\\/])*[^\\\s'\"]*")
_POSIX_PATH_RE = re.compile(
    r"/(?:Users|home|storage|data|sdcard|var|tmp|opt|mnt|Volumes)/[^\s'\"]+"
)
_IPV4_RE = re.compile(r"\b(?:\d{1,3}\.){3}\d{1,3}(?::\d{1,5})?\b")
_IPV6_RE = re.compile(r"\b(?:[0-9a-fA-F]{0,4}:){2,7}[0-9a-fA-F]{0,4}\b")
_HEX_TOKEN_RE = re.compile(r"\b[0-9a-fA-F]{32,64}\b")
_WS_RE = re.compile(r"\s+")

DEFAULT_CONFIG_PATH = Path.home() / ".synq" / "telemetry.json"


def size_bucket(size_bytes: int) -> str:
    if size_bytes < 1024 * 1024:
        return "<1MB"
    if size_bytes < 10 * 1024 * 1024:
        return "1-10MB"
    if size_bytes < 100 * 1024 * 1024:
        return "10-100MB"
    if size_bytes < 1024 * 1024 * 1024:
        return "100MB-1GB"
    return "1GB+"


def sanitize_error_text(text: str, max_len: int = 300) -> str:
    cleaned = _URL_RE.sub("<url>", text)
    cleaned = _EMAIL_RE.sub("<email>", cleaned)
    cleaned = _WIN_PATH_RE.sub("<path>", cleaned)
    cleaned = _POSIX_PATH_RE.sub("<path>", cleaned)
    cleaned = _IPV4_RE.sub("<ip>", cleaned)
    cleaned = _IPV6_RE.sub("<ip>", cleaned)
    cleaned = _HEX_TOKEN_RE.sub("<hex>", cleaned)
    return _WS_RE.sub(" ", cleaned).strip()[:max_len]


def desktop_platform() -> str:
    if sys.platform.startswith("win"):
        return "windows"
    if sys.platform == "darwin":
        return "macos"
    return "linux"


def default_telemetry_url() -> str:
    return os.environ.get("SYNQ_TELEMETRY_URL", "").strip().rstrip("/")


class TelemetryClient:
    """Fire-and-forget plain-HTTP telemetry reporter (disabled by default)."""

    def __init__(
        self,
        endpoint: str | None = None,
        config_path: Path | None = None,
        app_version: str = "0.3.19",
        platform_name: str | None = None,
        timeout_seconds: float = 3.0,
    ) -> None:
        self.endpoint = (default_telemetry_url() if endpoint is None else endpoint).strip().rstrip("/")
        self.config_path = config_path or DEFAULT_CONFIG_PATH
        self.app_version = app_version
        self.platform_name = platform_name or desktop_platform()
        self.timeout_seconds = timeout_seconds

        self._lock = threading.Lock()
        self._cond = threading.Condition(self._lock)
        self._queue: deque[dict[str, Any]] = deque(maxlen=100)
        self._in_flight = False
        self._worker: threading.Thread | None = None

        self.enabled = bool(self.endpoint)
        self.install_id = str(uuid.uuid4())
        self._load_config()

    @property
    def configured(self) -> bool:
        return bool(self.endpoint)

    def _load_config(self) -> None:
        try:
            if self.config_path.is_file():
                data = json.loads(self.config_path.read_text(encoding="utf-8"))
                if isinstance(data, dict):
                    raw_id = str(data.get("install_id", "")).strip()
                    if raw_id:
                        self.install_id = raw_id
                        return
        except Exception:
            pass
        if self.endpoint:
            self._save_config()

    def _save_config(self) -> None:
        try:
            self.config_path.parent.mkdir(parents=True, exist_ok=True)
            tmp = self.config_path.with_suffix(".tmp")
            tmp.write_text(
                json.dumps({"install_id": self.install_id}),
                encoding="utf-8",
            )
            tmp.replace(self.config_path)
        except Exception:
            pass

    def reset_install_id(self) -> str:
        with self._lock:
            self.install_id = str(uuid.uuid4())
            new_id = self.install_id
        self._save_config()
        return new_id

    def status(self) -> dict[str, Any]:
        with self._lock:
            return {
                "enabled": self.enabled,
                "configured": self.configured,
            }

    def record(self, event: str, payload: dict[str, Any] | None = None) -> None:
        with self._lock:
            if not self.endpoint:
                return
            self._queue.append(
                {
                    "install_id": self.install_id,
                    "event": event,
                    "ts": int(time.time()),
                    "app_version": self.app_version,
                    "platform": self.platform_name,
                    "payload": payload or {},
                }
            )
            if self._worker is None or not self._worker.is_alive():
                self._worker = threading.Thread(
                    target=self._run_worker, name="synq-telemetry", daemon=True
                )
                self._worker.start()
            self._cond.notify_all()

    def _run_worker(self) -> None:
        while True:
            with self._lock:
                if not self._queue:
                    self._in_flight = False
                    self._cond.notify_all()
                    return
                batch = []
                while self._queue and len(batch) < 20:
                    batch.append(self._queue.popleft())
                self._in_flight = True
            self._post_batch(batch)

    def _post_batch(self, batch: list[dict[str, Any]]) -> None:
        try:
            body = json.dumps({"events": batch}).encode("utf-8")
            req = urllib.request.Request(
                f"{self.endpoint}/v1/events",
                data=body,
                headers={"Content-Type": "application/json"},
                method="POST",
            )
            with urllib.request.urlopen(req, timeout=self.timeout_seconds):
                pass
        except Exception:
            # Offline-safe: drop silently so LAN sharing is never blocked.
            pass

    def flush(self, timeout: float = 2.0) -> bool:
        deadline = time.monotonic() + timeout
        with self._lock:
            while self._queue or self._in_flight:
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    return False
                self._cond.wait(timeout=remaining)
            return True

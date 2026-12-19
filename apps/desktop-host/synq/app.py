import asyncio
import hashlib
import io
import math
import os
import re
import secrets
import time
from collections import deque
from dataclasses import dataclass, field
from pathlib import Path
from time import perf_counter
from typing import Literal

import anyio
import qrcode
from fastapi import Depends, FastAPI, HTTPException, Request
from fastapi.responses import FileResponse, Response
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel, Field
from starlette.middleware.trustedhost import TrustedHostMiddleware
from starlette.requests import ClientDisconnect

from .discovery import LanDiscovery, current_platform
from .telemetry import TelemetryClient, size_bucket
from .trust import TrustStore

COOKIE_AGE = 8 * 60 * 60
INVITE_AGE = 10 * 60
PIN_AGE = 5 * 60
PIN_MAX_ATTEMPTS = 5
DEVICE_PRESENCE_WINDOW = 8
MAX_FILE_BYTES = 8 * 1024**3
MAX_SESSION_BYTES = 16 * 1024**3
MAX_FILES = 256
MAX_UPLOADS = 4
MAX_CHUNK_BYTES = 4 * 1024**2
SYNC_INTERVAL = 8 * 1024**2
TransferMode = Literal["adaptive", "fixed"]


def device_label(base, taken):
    label = base
    index = 2
    while label in taken:
        suffix = f" {index}"
        label = base[:40 - len(suffix)] + suffix
        index += 1
    return label


@dataclass
class UploadStats:
    mode: TransferMode | None
    chunks: int = 0
    last_chunk_bytes: int = 0
    active_seconds: float = 0
    samples: deque[float] = field(default_factory=lambda: deque(maxlen=30))
    resumes: int = 0
    _interval_start: float = field(default_factory=lambda: perf_counter())
    _resuming: bool = False

    def restart_interval(self):
        # Exclude the idle gap. Repeated checkpoint lookups alone are not resumes.
        self._interval_start = perf_counter()
        self._resuming = self.chunks > 0

    def acknowledge(self, size: int):
        # Measure between durable writes, starting at the initial manifest response.
        now = perf_counter()
        seconds = max(now - self._interval_start, 1e-6)
        self._interval_start = now
        self.active_seconds += seconds
        self.chunks += 1
        self.last_chunk_bytes = size
        self.samples.append(size / seconds)
        if self._resuming:
            self.resumes += 1
            self._resuming = False

    def summary(self):
        return {
            "mode": self.mode,
            "chunks": self.chunks,
            "lastChunkBytes": self.last_chunk_bytes,
            "activeMs": self.active_seconds * 1000,
            "samples": list(self.samples),
            "resumes": self.resumes,
        }


@dataclass(frozen=True)
class SharedFile:
    id: str
    name: str
    size: int
    sha256: str
    sender_id: str
    stats: UploadStats | None = None

    def metadata(self):
        return {"id": self.id, "name": self.name, "size": self.size, "sha256": self.sha256}


@dataclass
class GuestInvitation:
    code: str
    revision: int
    expires_at: float


@dataclass
class SessionMember:
    role: str
    expires_at: float
    last_seen: float
    device_id: str = field(default_factory=lambda: secrets.token_hex(16))
    invitation: GuestInvitation | None = None
    name: str = ""


class TransferManifest(BaseModel):
    name: str
    size: int = Field(ge=0, le=MAX_FILE_BYTES)
    sha256: str = Field(pattern=r"^[a-f0-9]{64}$")
    mode: TransferMode | None = None

    def matches(self, source: "TransferManifest | SharedFile") -> bool:
        return (self.name, self.size, self.sha256) == (source.name, source.size, source.sha256)


@dataclass
class PendingTransfer:
    manifest: TransferManifest
    sender_id: str
    stats: UploadStats
    offset: int = 0
    lock: asyncio.Lock = field(default_factory=asyncio.Lock)


@dataclass
class Session:
    origin: str
    directory: Path
    host_key: str = field(default_factory=lambda: secrets.token_urlsafe(32))
    cookie: str = field(default_factory=lambda: f"synq_{secrets.token_hex(8)}")
    host_name: str = "Computer"
    invite: str = ""
    invite_revision: int = 0
    invite_until: float = 0
    pin: str = ""
    pin_until: float = 0
    pin_attempts: int = 0
    guest_joins: int = 0
    members: dict[str, SessionMember] = field(default_factory=dict)
    files: dict[str, SharedFile] = field(default_factory=dict)
    transfers: dict[str, PendingTransfer] = field(default_factory=dict)
    committed_bytes: int = 0
    reserved_bytes: int = 0
    upload_count: int = 0
    trust_store: TrustStore | None = None
    discovery: LanDiscovery | None = None
    telemetry: TelemetryClient | None = None

    @property
    def host_id(self) -> str:
        return self.trust_store.host_id if self.trust_store is not None else self.cookie

    def active_pin(self, now: float | None = None) -> str:
        current = time.monotonic() if now is None else now
        return self.pin if self.pin and self.pin_attempts > 0 and current < self.pin_until else ""

    def renew_pin(self) -> None:
        self.pin = f"{secrets.randbelow(1_000_000):06d}"
        self.pin_until = time.monotonic() + PIN_AGE
        self.pin_attempts = PIN_MAX_ATTEMPTS

    def renew_invite(self) -> None:
        self.invite = secrets.token_urlsafe(24)
        self.invite_revision += 1
        self.invite_until = time.monotonic() + INVITE_AGE


class PairingRequest(BaseModel):
    code: str = Field(min_length=1, max_length=128)
    name: str | None = Field(default=None, max_length=40)
    deviceId: str | None = Field(default=None, max_length=64)
    trust: bool = True


class TrustedPairingRequest(BaseModel):
    deviceId: str = Field(min_length=8, max_length=64)
    trustToken: str = Field(min_length=16, max_length=128)
    name: str | None = Field(default=None, max_length=40)


class DeviceName(BaseModel):
    name: str = Field(min_length=1, max_length=40)


def validate_filename(name: str) -> None:
    if not name or len(name.encode("utf-8")) > 255 or name in {".", ".."} or re.search(
        r'[\x00-\x1f\x7f<>:"/\\|?*]', name
    ):
        raise HTTPException(400, "The file name contains unsupported characters.")


def append_chunk(path: Path, offset: int, data: bytearray, checksum: str, size: int) -> None:
    if not data or hashlib.sha256(data).hexdigest() != checksum:
        raise HTTPException(422, "Chunk checksum verification failed.")
    end = offset + len(data)
    with path.open("r+b") as output:
        if output.seek(0, os.SEEK_END) != offset:
            output.seek(offset)
            output.truncate()
        output.write(data)
        # Resume state lives in this session. Close every write before ACK,
        # and force storage at each boundary and before final verification.
        if end == size or end // SYNC_INTERVAL != offset // SYNC_INTERVAL:
            output.flush()
            os.fsync(output.fileno())


def file_digest(path: Path) -> str:
    with path.open("rb") as source:
        return hashlib.file_digest(source, "sha256").hexdigest()


def create_app(session: Session, web: Path | None = None) -> FastAPI:
    app = FastAPI(docs_url=None, redoc_url=None, openapi_url=None)
    app.add_middleware(
        TrustedHostMiddleware, allowed_hosts=[session.origin.split("://")[1].split(":")[0]]
    )
    session.renew_invite()
    session.renew_pin()

    @app.middleware("http")
    async def browser_policy(request: Request, call_next):
        if request.method in {"POST", "PUT", "DELETE"} and (
            request.headers.get("origin") != session.origin
            or request.headers.get("x-synq-request") != "1"
        ):
            return Response(status_code=403)
        response = await call_next(request)
        response.headers["Cache-Control"] = "no-store"
        response.headers["X-Content-Type-Options"] = "nosniff"
        response.headers["Referrer-Policy"] = "no-referrer"
        response.headers["Content-Security-Policy"] = (
            "default-src 'self'; img-src 'self' blob:; media-src 'self' blob:; "
            "object-src 'none'; base-uri 'none'; frame-ancestors 'none'"
        )
        return response

    async def authenticated_member(request: Request) -> SessionMember:
        credential = session.members.get(request.cookies.get(session.cookie, ""))
        now = time.monotonic()
        if credential is None or credential.expires_at <= now:
            raise HTTPException(401, "Pair with the host to continue.")
        credential.last_seen = now
        return credential

    def active_peers(credential: SessionMember):
        now = time.monotonic()
        return [
            member for member in session.members.values()
            if member is not credential
            and (credential.role == "guest" or member.role == "guest")
            and member.expires_at > now
            and now - member.last_seen < DEVICE_PRESENCE_WINDOW
        ]

    def session_status(credential: SessionMember):
        peers = active_peers(credential)
        status = {
            "role": credential.role,
            "name": credential.name,
            "hostId": session.host_id,
            "hostName": session.host_name,
            "connectedDevices": len(peers),
            "requiresConnectedRecipient": True,
            "resumableUploads": True,
            "devices": [
                {"id": peer.device_id, "name": peer.name, "role": peer.role}
                for peer in peers
            ],
        }
        if credential.role == "host":
            status["guestJoins"] = session.guest_joins
        return status

    def _create_member(
        role: str,
        name: str | None,
        current_token: str,
        response: Response,
        *,
        preferred_device_id: str | None = None,
    ) -> SessionMember:
        now = time.monotonic()
        previous = session.members.pop(current_token, None)
        token = secrets.token_urlsafe(32)
        credential = SessionMember(role, now + COOKIE_AGE, now)
        requested = (name or "").strip()
        if not requested:
            requested = previous.name if previous else ""
        if role == "host":
            credential.name = requested or session.host_name
            session.host_name = credential.name
        else:
            taken = {session.host_name, *(m.name for m in session.members.values())}
            credential.name = device_label(requested or "Browser", taken)
        if preferred_device_id and re.fullmatch(r"[A-Za-z0-9_-]{8,64}", preferred_device_id):
            credential.device_id = preferred_device_id
        elif previous is not None:
            credential.device_id = previous.device_id
        session.members[token] = credential
        response.set_cookie(
            session.cookie, token, max_age=COOKIE_AGE, httponly=True,
            samesite="strict", secure=session.origin.startswith("https://"),
        )
        return credential

    @app.get("/api/info")
    async def host_info():
        return {
            "hostId": session.host_id,
            "hostName": session.host_name,
            "platform": current_platform(),
            "hasPin": bool(session.active_pin()),
            "version": 1,
        }

    @app.get("/api/discovery")
    async def list_discovered():
        return session.discovery.devices() if session.discovery is not None else []

    @app.post("/api/pair")
    async def pair(body: PairingRequest, request: Request, response: Response):
        pair_start = time.monotonic()
        if not body.code.isascii():
            raise HTTPException(401, "This pairing link is invalid or expired.")
        now = time.monotonic()
        session.members = {
            token: entry for token, entry in session.members.items() if entry.expires_at > now
        }
        current_token = request.cookies.get(session.cookie, "")
        pair_method = "pin" if re.fullmatch(r"\d{6}", body.code) else "qr"
        if secrets.compare_digest(body.code, session.host_key):
            role = "host"
        else:
            active_pin = session.active_pin(now)
            pin_match = bool(active_pin) and secrets.compare_digest(body.code, active_pin)
            host_invite = now < session.invite_until and secrets.compare_digest(body.code, session.invite)
            inviter = next((
                entry for entry in session.members.values()
                if entry.invitation is not None
                and entry.invitation.expires_at > now
                and secrets.compare_digest(body.code, entry.invitation.code)
            ), None)
            if not pin_match and not host_invite and inviter is None:
                if session.pin_attempts > 0 and re.fullmatch(r"\d{6}", body.code):
                    session.pin_attempts -= 1
                if session.telemetry is not None:
                    reason = (
                        "rate_limited"
                        if re.fullmatch(r"\d{6}", body.code) and session.pin_attempts <= 0
                        else "expired_pin"
                    )
                    session.telemetry.record(
                        "pair_result",
                        {
                            "method": pair_method,
                            "success": False,
                            "failure_reason": reason,
                            "duration_ms": int((time.monotonic() - pair_start) * 1000),
                        },
                    )
                raise HTTPException(401, "This pairing code or link is invalid or expired.")
            role = "guest"
            current_member = session.members.get(current_token)
            if current_member is not None and current_member.role == "host":
                raise HTTPException(409, "Open the guest invitation on the other device.")
            if inviter is not None and inviter is current_member:
                raise HTTPException(409, "Open this invitation on the other phone.")
            if len(session.members) >= 32 and current_token not in session.members:
                raise HTTPException(409, "The session is full.")
            if pin_match:
                session.pin_attempts = 0
                session.pin_until = 0
            elif inviter is not None:
                inviter.invitation = None
            else:
                session.invite_until = 0
            session.guest_joins += 1
        credential = _create_member(
            role,
            body.name,
            current_token,
            response,
            preferred_device_id=body.deviceId if role == "guest" else None,
        )
        if role == "guest" and session.telemetry is not None:
            session.telemetry.record(
                "pair_result",
                {
                    "method": pair_method,
                    "success": True,
                    "duration_ms": int((time.monotonic() - pair_start) * 1000),
                },
            )
        result = session_status(credential)
        if role == "guest" and body.trust and session.trust_store is not None:
            trust_token = session.trust_store.issue(credential.device_id, credential.name)
            result["trust"] = {
                "hostId": session.host_id,
                "hostName": session.host_name,
                "deviceId": credential.device_id,
                "trustToken": trust_token,
            }
        return result

    @app.post("/api/pair/trusted")
    async def pair_trusted(body: TrustedPairingRequest, request: Request, response: Response):
        pair_start = time.monotonic()
        if session.trust_store is None:
            raise HTTPException(401, "Trusted device reconnection is not enabled.")
        now = time.monotonic()
        session.members = {
            token: entry for token, entry in session.members.items() if entry.expires_at > now
        }
        current_token = request.cookies.get(session.cookie, "")
        current_member = session.members.get(current_token)
        if current_member is not None and current_member.role == "host":
            raise HTTPException(409, "Already signed in as host.")
        if len(session.members) >= 32 and current_token not in session.members:
            raise HTTPException(409, "The session is full.")
        requested = (body.name or "").strip()
        verified = session.trust_store.verify(
            body.deviceId,
            body.trustToken,
            requested or None,
        )
        if verified is None:
            if session.telemetry is not None:
                session.telemetry.record(
                    "pair_result",
                    {
                        "method": "trusted",
                        "success": False,
                        "failure_reason": "invalid_token",
                        "duration_ms": int((time.monotonic() - pair_start) * 1000),
                    },
                )
            raise HTTPException(401, "This device is no longer trusted. Pair again.")
        session.guest_joins += 1
        credential = _create_member(
            "guest",
            requested or verified["name"],
            current_token,
            response,
            preferred_device_id=verified["id"],
        )
        if credential.name != verified["name"]:
            session.trust_store.rename(credential.device_id, credential.name)
        if session.telemetry is not None:
            session.telemetry.record(
                "pair_result",
                {
                    "method": "trusted",
                    "success": True,
                    "duration_ms": int((time.monotonic() - pair_start) * 1000),
                },
            )
        return session_status(credential)

    @app.get("/api/trusted")
    async def list_trusted(credential: SessionMember = Depends(authenticated_member)):
        if credential.role != "host":
            raise HTTPException(403, "Only the host can manage trusted devices.")
        return session.trust_store.list_devices() if session.trust_store is not None else []

    @app.delete("/api/trusted/{device_id}", status_code=204)
    async def revoke_trusted(device_id: str, credential: SessionMember = Depends(authenticated_member)):
        if credential.role != "host":
            raise HTTPException(403, "Only the host can manage trusted devices.")
        if session.trust_store is not None:
            session.trust_store.revoke(device_id)

    @app.get("/api/session")
    async def get_session(credential: SessionMember = Depends(authenticated_member)):
        return session_status(credential)

    @app.post("/api/session/name")
    async def rename_device(body: DeviceName, credential: SessionMember = Depends(authenticated_member)):
        name = body.name.strip()
        if not name or not name.isprintable():
            raise HTTPException(400, "Choose a visible device name.")
        credential.name = name
        if credential.role == "host":
            session.host_name = name
            if session.discovery is not None:
                session.discovery.name = name
        elif session.trust_store is not None:
            session.trust_store.rename(credential.device_id, name)
        return {"name": name}

    @app.post("/api/session/leave", status_code=204)
    async def leave_session(credential: SessionMember = Depends(authenticated_member)):
        credential.last_seen = float("-inf")

    @app.get("/api/invite")
    async def invite(credential: SessionMember = Depends(authenticated_member)):
        invitation = (
            GuestInvitation(session.invite, session.invite_revision, session.invite_until)
            if credential.role == "host" else credential.invitation
        )
        now = time.monotonic()
        if invitation is None or invitation.expires_at <= now:
            raise HTTPException(404, "Create a new invitation to pair another device.")
        payload: dict[str, object] = {
            "url": f"{session.origin}/?pair={invitation.code}",
            "revision": invitation.revision,
            "expiresIn": math.ceil(invitation.expires_at - now),
        }
        if credential.role == "host":
            active_pin = session.active_pin(now)
            if active_pin:
                payload["pin"] = active_pin
                payload["pinExpiresIn"] = math.ceil(session.pin_until - now)
        return payload

    @app.post("/api/invite")
    async def renew_invite(credential: SessionMember = Depends(authenticated_member)):
        if credential.role == "host":
            session.renew_invite()
            if not session.active_pin():
                session.renew_pin()
        else:
            credential.invitation = GuestInvitation(
                secrets.token_urlsafe(24), secrets.randbits(48), time.monotonic() + INVITE_AGE
            )
        return await invite(credential)

    @app.get("/api/pin")
    async def get_pin(credential: SessionMember = Depends(authenticated_member)):
        if credential.role != "host":
            raise HTTPException(403, "Only the host can view the pairing code.")
        now = time.monotonic()
        active_pin = session.active_pin(now)
        if not active_pin:
            raise HTTPException(404, "Generate a new pairing code.")
        return {
            "pin": active_pin,
            "expiresIn": math.ceil(session.pin_until - now),
        }

    @app.post("/api/pin")
    async def renew_pin(credential: SessionMember = Depends(authenticated_member)):
        if credential.role != "host":
            raise HTTPException(403, "Only the host can generate a pairing code.")
        session.renew_pin()
        now = time.monotonic()
        return {
            "pin": session.pin,
            "expiresIn": math.ceil(session.pin_until - now),
        }

    @app.get("/api/invite/qr")
    async def invite_qr(credential: SessionMember = Depends(authenticated_member)):
        details = await invite(credential)
        image = io.BytesIO()
        qrcode.make(details["url"]).save(image, format="PNG")
        return Response(image.getvalue(), media_type="image/png")

    @app.get("/api/files")
    async def list_files(credential: SessionMember = Depends(authenticated_member)):
        names = {member.device_id: member.name for member in session.members.values()}
        return [
            {**file.metadata(), "isOwn": file.sender_id == credential.device_id,
             "senderId": file.sender_id, "sender": names.get(file.sender_id)}
            for file in reversed(session.files.values())
        ]

    def require_recipient(credential: SessionMember) -> None:
        if not active_peers(credential):
            raise HTTPException(412, "Connect a device to share.")

    @app.post("/api/files", status_code=201)
    async def upload(request: Request, name: str, credential: SessionMember = Depends(authenticated_member)):
        validate_filename(name)
        if request.headers.get("content-type") != "application/octet-stream":
            raise HTTPException(415, "Send the file as application/octet-stream.")
        declared = request.headers.get("content-length", "")
        if not re.fullmatch(r"[0-9]{1,20}", declared):
            raise HTTPException(411, "A valid Content-Length is required.")
        expected = int(declared)
        if expected > MAX_FILE_BYTES:
            raise HTTPException(413, "Files are limited to 8 GiB.")
        require_recipient(credential)
        if session.upload_count >= MAX_UPLOADS:
            raise HTTPException(429, "Too many active uploads. Try again shortly.")
        if (
            session.committed_bytes + session.reserved_bytes + expected > MAX_SESSION_BYTES
            or len(session.files) + len(session.transfers) + session.upload_count >= MAX_FILES
        ):
            raise HTTPException(409, "Session storage is full.")

        file_id = secrets.token_hex(16)
        partial = session.directory / f"{file_id}.partial"
        destination = session.directory / file_id
        session.upload_count += 1
        session.reserved_bytes += expected
        digest = hashlib.sha256()
        received = 0
        try:
            async with await anyio.open_file(partial, "xb") as output:
                async with asyncio.timeout(30) as deadline:
                    async for chunk in request.stream():
                        deadline.reschedule(asyncio.get_running_loop().time() + 30)
                        received += len(chunk)
                        if received > expected:
                            raise HTTPException(400, "File exceeds the declared size.")
                        digest.update(chunk)
                        await output.write(chunk)
            if received != expected:
                raise HTTPException(400, "File size differs from the declared size.")
            require_recipient(credential)
            partial.replace(destination)
            file = SharedFile(file_id, name, received, digest.hexdigest(), credential.device_id)
            session.files[file_id] = file
            session.committed_bytes += received
            return file.metadata()
        except (TimeoutError, ClientDisconnect):
            raise HTTPException(408, "Upload was interrupted. Select the file to try again.")
        except OSError:
            raise HTTPException(507, "The host could not write the file.")
        finally:
            session.upload_count -= 1
            session.reserved_bytes -= expected
            partial.unlink(missing_ok=True)

    def owned_transfer(transfer_id: str, credential: SessionMember) -> PendingTransfer:
        transfer = session.transfers.get(transfer_id)
        if transfer is None or transfer.sender_id != credential.device_id:
            raise HTTPException(404, "Transfer is unavailable.")
        return transfer

    @app.put("/api/transfers/{transfer_id}")
    async def begin_transfer(
        transfer_id: str, manifest: TransferManifest,
        credential: SessionMember = Depends(authenticated_member),
    ):
        if not re.fullmatch(r"[a-f0-9]{32}", transfer_id):
            raise HTTPException(400, "Invalid transfer ID.")
        validate_filename(manifest.name)
        completed = session.files.get(transfer_id)
        if completed is not None:
            if completed.sender_id != credential.device_id:
                raise HTTPException(404, "Transfer is unavailable.")
            if not manifest.matches(completed):
                raise HTTPException(409, "The source file changed.")
            return {"offset": completed.size, "complete": True}
        if transfer_id in session.transfers:
            transfer = owned_transfer(transfer_id, credential)
            if not manifest.matches(transfer.manifest):
                raise HTTPException(409, "The source file changed.")
            async with transfer.lock:
                if session.transfers.get(transfer_id) is not transfer:
                    if transfer_id in session.files:
                        return {"offset": manifest.size, "complete": True}
                    raise HTTPException(404, "Transfer is unavailable.")
                if transfer.offset < manifest.size:
                    transfer.stats.restart_interval()
                    if not transfer.offset:
                        transfer.stats.mode = manifest.mode
                    elif manifest.mode != transfer.stats.mode:
                        # No single mode describes a transfer that changed policies.
                        transfer.stats.mode = None
                return {"offset": transfer.offset, "complete": False}
        require_recipient(credential)
        if (
            len(session.transfers) >= 16
            or len(session.files) + len(session.transfers) + session.upload_count >= MAX_FILES
            or session.committed_bytes + session.reserved_bytes + manifest.size > MAX_SESSION_BYTES
        ):
            raise HTTPException(409, "Session storage is full. Cancel unfinished transfers or start a new session.")
        try:
            with (session.directory / f"{transfer_id}.partial").open("xb"):
                pass
        except OSError:
            raise HTTPException(507, "The host could not create the transfer.")
        session.transfers[transfer_id] = PendingTransfer(manifest, credential.device_id, UploadStats(manifest.mode))
        session.reserved_bytes += manifest.size
        return {"offset": 0, "complete": False}

    @app.put("/api/transfers/{transfer_id}/chunk")
    async def put_chunk(
        transfer_id: str, request: Request, offset: int,
        credential: SessionMember = Depends(authenticated_member),
    ):
        transfer = owned_transfer(transfer_id, credential)
        async with transfer.lock:
            if session.transfers.get(transfer_id) is not transfer:
                raise HTTPException(404, "Transfer is unavailable.")
            require_recipient(credential)
            if offset != transfer.offset:
                raise HTTPException(409, "Resume from the last verified offset.")
            limit = min(MAX_CHUNK_BYTES, transfer.manifest.size - offset)
            checksum = request.headers.get("x-chunk-sha256", "")
            if not re.fullmatch(r"[a-f0-9]{64}", checksum):
                raise HTTPException(400, "A chunk SHA-256 is required.")
            data = bytearray()
            try:
                async with asyncio.timeout(60):
                    async for part in request.stream():
                        if len(data) + len(part) > limit:
                            raise HTTPException(413, "Chunk exceeds its allowed size.")
                        data.extend(part)
            except (TimeoutError, ClientDisconnect):
                if session.telemetry is not None:
                    session.telemetry.record(
                        "transfer_failed",
                        {
                            "direction": "receive",
                            "size_bucket": size_bucket(transfer.manifest.size),
                            "mode": transfer.stats.mode or "adaptive",
                            "chunks": transfer.stats.chunks,
                            "resumes": transfer.stats.resumes,
                            "duration_ms": int(transfer.stats.active_seconds * 1000),
                            "error_code": "network_drop",
                        },
                    )
                raise HTTPException(408, "Chunk interrupted. Resume from the last verified offset.")
            try:
                await anyio.to_thread.run_sync(
                    append_chunk, session.directory / f"{transfer_id}.partial", offset,
                    data, checksum, transfer.manifest.size,
                )
            except OSError:
                if session.telemetry is not None:
                    session.telemetry.record(
                        "transfer_failed",
                        {
                            "direction": "receive",
                            "size_bucket": size_bucket(transfer.manifest.size),
                            "mode": transfer.stats.mode or "adaptive",
                            "chunks": transfer.stats.chunks,
                            "resumes": transfer.stats.resumes,
                            "duration_ms": int(transfer.stats.active_seconds * 1000),
                            "error_code": "storage_error",
                        },
                    )
                raise HTTPException(507, "The host could not save the chunk.")
            transfer.offset += len(data)
            transfer.stats.acknowledge(len(data))
            return {"offset": transfer.offset, "complete": False}

    @app.post("/api/transfers/{transfer_id}/complete")
    async def complete_transfer(transfer_id: str, credential: SessionMember = Depends(authenticated_member)):
        transfer = owned_transfer(transfer_id, credential)
        async with transfer.lock:
            if session.transfers.get(transfer_id) is not transfer:
                raise HTTPException(404, "Transfer is unavailable.")
            if transfer.offset != transfer.manifest.size:
                raise HTTPException(409, "The transfer has missing chunks.")
            partial = session.directory / f"{transfer_id}.partial"
            try:
                digest = await anyio.to_thread.run_sync(file_digest, partial)
                if digest != transfer.manifest.sha256:
                    if session.telemetry is not None:
                        session.telemetry.record(
                            "transfer_failed",
                            {
                                "direction": "receive",
                                "size_bucket": size_bucket(transfer.manifest.size),
                                "mode": transfer.stats.mode or "adaptive",
                                "chunks": transfer.stats.chunks,
                                "resumes": transfer.stats.resumes,
                                "duration_ms": int(transfer.stats.active_seconds * 1000),
                                "error_code": "checksum_mismatch",
                            },
                        )
                    raise HTTPException(422, "File verification failed. Cancel and send the file again.")
                require_recipient(credential)
                partial.replace(session.directory / transfer_id)
            except OSError:
                if session.telemetry is not None:
                    session.telemetry.record(
                        "transfer_failed",
                        {
                            "direction": "receive",
                            "size_bucket": size_bucket(transfer.manifest.size),
                            "mode": transfer.stats.mode or "adaptive",
                            "chunks": transfer.stats.chunks,
                            "resumes": transfer.stats.resumes,
                            "duration_ms": int(transfer.stats.active_seconds * 1000),
                            "error_code": "storage_error",
                        },
                    )
                raise HTTPException(507, "The host could not finalize the transfer.")
            file = SharedFile(
                transfer_id, transfer.manifest.name, transfer.offset, digest, credential.device_id, transfer.stats
            )
            session.files[transfer_id] = file
            session.committed_bytes += transfer.offset
            session.reserved_bytes -= transfer.manifest.size
            del session.transfers[transfer_id]
            if session.telemetry is not None:
                active_s = max(transfer.stats.active_seconds, 0.001)
                avg_mbps = round((transfer.offset * 8) / (active_s * 1_000_000), 2)
                peak_bps = max(transfer.stats.samples, default=0.0)
                peak_mbps = round((peak_bps * 8) / 1_000_000, 2)
                session.telemetry.record(
                    "transfer_completed",
                    {
                        "direction": "receive",
                        "size_bucket": size_bucket(transfer.offset),
                        "mode": transfer.stats.mode or "adaptive",
                        "avg_mbps": avg_mbps,
                        "peak_mbps": peak_mbps,
                        "chunks": transfer.stats.chunks,
                        "last_chunk_kb": int(round(transfer.stats.last_chunk_bytes / 1024)),
                        "resumes": transfer.stats.resumes,
                        "duration_ms": int(transfer.stats.active_seconds * 1000),
                    },
                )
            return file.metadata()

    @app.delete("/api/transfers/{transfer_id}", status_code=204)
    async def cancel_transfer(transfer_id: str, credential: SessionMember = Depends(authenticated_member)):
        transfer = session.transfers.get(transfer_id)
        if transfer is None:
            completed = session.files.get(transfer_id)
            if completed is not None and completed.sender_id == credential.device_id:
                raise HTTPException(409, "The file was already sent.")
            return
        owned_transfer(transfer_id, credential)
        async with transfer.lock:
            if session.transfers.get(transfer_id) is transfer:
                (session.directory / f"{transfer_id}.partial").unlink(missing_ok=True)
                session.reserved_bytes -= transfer.manifest.size
                del session.transfers[transfer_id]
                if session.telemetry is not None:
                    session.telemetry.record(
                        "transfer_failed",
                        {
                            "direction": "receive",
                            "size_bucket": size_bucket(transfer.manifest.size),
                            "mode": transfer.stats.mode or "adaptive",
                            "chunks": transfer.stats.chunks,
                            "resumes": transfer.stats.resumes,
                            "duration_ms": int(transfer.stats.active_seconds * 1000),
                            "error_code": "cancelled",
                        },
                    )
            elif transfer_id in session.files:
                raise HTTPException(409, "The file was already sent.")

    @app.get("/api/files/{file_id}/stats")
    async def upload_stats(file_id: str, credential: SessionMember = Depends(authenticated_member)):
        file = session.files.get(file_id)
        if file is None or file.stats is None:
            raise HTTPException(404, "Upload statistics are unavailable.")
        return file.stats.summary()

    @app.get("/api/files/{file_id}")
    async def download(file_id: str, credential: SessionMember = Depends(authenticated_member)):
        file = session.files.get(file_id)
        if file is None:
            raise HTTPException(404, "File is unavailable.")
        if file.sender_id == credential.device_id:
            raise HTTPException(403, "This file was sent from this device.")
        return FileResponse(
            session.directory / file.id, filename=file.name,
            media_type="application/octet-stream", headers={"X-Content-SHA256": file.sha256},
        )

    if web is not None:
        app.mount("/", StaticFiles(directory=web, html=True), name="web")
    return app

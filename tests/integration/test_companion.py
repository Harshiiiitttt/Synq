import hashlib
from urllib.parse import parse_qs, urlsplit

import pytest
from fastapi.testclient import TestClient

from synq.app import Session, create_app

ORIGIN = "http://testserver"
POST = {"Origin": ORIGIN, "X-Synq-Request": "1"}


@pytest.fixture
def companion(tmp_path):
    session = Session(ORIGIN, tmp_path)
    app = create_app(session)
    return session, TestClient(app), TestClient(app)


def pair(client, code):
    return client.post("/api/pair", headers=POST, json={"code": code})


def send(client, name, data):
    return client.post(
        "/api/files", params={"name": name}, content=data,
        headers={**POST, "Content-Type": "application/octet-stream"},
    )


def test_host_device_presence_updates_when_guest_returns(companion):
    session, host, guest = companion
    assert pair(host, session.host_key).json()["connectedDevices"] == 0
    assert pair(guest, session.invite).status_code == 200
    assert host.get("/api/session").json()["connectedDevices"] == 1
    assert host.get("/api/session").json()["devices"][0]["name"] == guest.get("/api/session").json()["name"]
    assert guest.get("/api/session").json()["connectedDevices"] == 1
    session.members[host.cookies[session.cookie]].last_seen -= 21
    assert guest.get("/api/session").json()["connectedDevices"] == 0
    session.members[guest.cookies[session.cookie]].last_seen -= 21
    assert host.get("/api/session").json()["connectedDevices"] == 0
    assert guest.get("/api/files").status_code == 200
    assert host.get("/api/session").json()["connectedDevices"] == 1


def test_guest_invites_a_second_device_to_the_same_session(companion):
    session, host, first_phone = companion
    assert first_phone.post("/api/invite", headers=POST).status_code == 401
    assert pair(host, session.host_key).status_code == 200
    assert pair(first_phone, session.invite).status_code == 200
    host_link = host.post("/api/invite", headers=POST).json()["url"]
    invitation = first_phone.post("/api/invite", headers=POST)
    assert invitation.status_code == 200
    link = urlsplit(invitation.json()["url"])
    code = parse_qs(link.query)["pair"][0]
    assert pair(first_phone, code).status_code == 409

    with TestClient(host.app) as second_phone:
        assert pair(second_phone, code).json()["connectedDevices"] == 2
        assert pair(second_phone, code).status_code == 401
        assert host.get("/api/session").json()["connectedDevices"] == 2
        uploaded = send(first_phone, "phone.txt", b"shared from the first phone")
        assert uploaded.status_code == 201
        file_id = uploaded.json()["id"]
        assert second_phone.get(f"/api/files/{file_id}").content == b"shared from the first phone"

    assert host.get("/api/invite").json()["url"] == host_link
    assert first_phone.get("/api/invite").status_code == 404


def test_room_distinguishes_two_phones_and_follows_renames(companion):
    session, host, first = companion
    me = pair(host, session.host_key).json()
    one = first.post("/api/pair", headers=POST, json={"code": session.invite, "name": "Android phone"}).json()
    with TestClient(host.app) as second:
        host.post("/api/invite", headers=POST)
        two = second.post("/api/pair", headers=POST, json={"code": session.invite, "name": "Android phone"}).json()
        names = {me["name"], one["name"], two["name"]}
        assert names == {me["name"], "Android phone", "Android phone 2"} and len(names) == 3
        for client in (first, second):
            assert send(client, "same.txt", b"file").status_code == 201
        before = host.get("/api/files").json()
        assert len({f["senderId"] for f in before}) == 2
        first.post("/api/session/name", headers=POST, json={"name": "Custom name"})
        after = host.get("/api/files").json()
        assert after[1] == {**before[1], "sender": "Custom name"}


def test_invite_clock_and_device_names(companion):
    session, host, guest = companion
    assert guest.post("/api/session/name", headers=POST, json={"name": "Mine"}).status_code == 401
    pair(host, session.host_key)
    assert 0 < host.get("/api/invite").json()["expiresIn"] <= 600
    session.invite_until -= 60
    assert 0 < host.get("/api/invite").json()["expiresIn"] <= 540
    pair(guest, session.invite)
    assert guest.post("/api/session/name", headers=POST, json={"name": "  "}).status_code == 400
    assert guest.post("/api/session/name", headers=POST, json={"name": " Blue phone "}).is_success
    assert guest.get("/api/session").json()["name"] == "Blue phone"
    assert host.get("/api/session").json()["devices"][0]["name"] == "Blue phone"


def test_bidirectional_file_sharing(companion):
    session, host, guest = companion
    assert guest.get("/api/files").status_code == 401
    assert pair(host, session.host_key).json()["role"] == "host"
    assert host.get("/api/session").json()["guestJoins"] == 0
    assert host.get("/api/invite/qr").content.startswith(b"\x89PNG")
    invitation = urlsplit(host.get("/api/invite").json()["url"])
    assert f"{invitation.scheme}://{invitation.netloc}" == ORIGIN
    code = parse_qs(invitation.query)["pair"][0]
    assert pair(guest, code).json()["role"] == "guest"
    assert host.get("/api/session").json()["guestJoins"] == 1
    assert host.get("/api/invite").status_code == 404
    assert pair(guest, session.invite).status_code == 401
    assert host.get("/api/session").json()["guestJoins"] == 1
    assert guest.get("/api/invite").status_code == 404
    assert host.post("/api/invite", headers=POST).status_code == 200

    for sender, receiver, name, data in (
        (host, guest, "desktop.bin", b"abc" * 350_000),
        (guest, host, "phone-é.txt", b"from the phone"),
        (guest, host, "empty.txt", b""),
    ):
        result = send(sender, name, data)
        assert result.status_code == 201
        shared = result.json()
        assert receiver.get(f"/api/files/{shared['id']}/stats").status_code == 404
        own = sender.get("/api/files").json()[0]
        identity = receiver.get("/api/session").json()["devices"][0]
        assert own == {**shared, "isOwn": True, "sender": identity["name"], "senderId": identity["id"]}
        assert receiver.get("/api/files").json()[0] == {**own, "isOwn": False}
        assert sender.get(f"/api/files/{shared['id']}").status_code == 403
        downloaded = receiver.get(f"/api/files/{shared['id']}")
        assert downloaded.content == data
        assert downloaded.headers["x-content-sha256"] == hashlib.sha256(data).hexdigest()
        assert "attachment" in downloaded.headers["content-disposition"]
        if data:
            partial = receiver.get(f"/api/files/{shared['id']}", headers={"Range": "bytes=0-2"})
            assert partial.status_code == 206
            assert partial.content == data[:3]
    own_file = next(file for file in host.get("/api/files").json() if file["isOwn"])
    assert pair(host, session.host_key).status_code == 200
    assert host.get(f"/api/files/{own_file['id']}").status_code == 403


def test_invalid_uploads_do_not_publish(companion):
    session, host, guest = companion
    assert send(guest, "test.txt", b"x").status_code == 401
    assert pair(host, session.host_key).status_code == 200
    assert pair(guest, session.invite).status_code == 200
    assert send(host, "../outside.txt", b"x").status_code == 400
    headers = {**POST, "Content-Type": "application/octet-stream", "Content-Length": "3"}
    assert host.post("/api/files?name=no.txt", content=b"x", headers=headers).status_code == 400
    assert host.get("/api/files").json() == []
    assert list(session.directory.iterdir()) == []
    assert session.reserved_bytes == 0
    assert session.upload_count == 0


def test_upload_requires_an_active_recipient(companion):
    session, host, guest = companion
    assert pair(host, session.host_key).json()["requiresConnectedRecipient"] is True
    assert send(host, "alone.txt", b"no recipient").status_code == 412
    assert pair(guest, session.invite).status_code == 200
    assert guest.post("/api/session/leave", headers=POST).status_code == 204
    assert send(host, "departed.txt", b"recipient left").status_code == 412
    assert host.get("/api/files").json() == []
    assert list(session.directory.iterdir()) == []
    assert guest.get("/api/session").status_code == 200
    assert send(host, "together.txt", b"recipient returned").status_code == 201


def test_upload_is_discarded_if_recipient_leaves_before_commit(companion, monkeypatch):
    import anyio

    session, host, guest = companion
    assert pair(host, session.host_key).status_code == 200
    assert pair(guest, session.invite).status_code == 200
    recipient = session.members[guest.cookies[session.cookie]]
    open_file = anyio.open_file

    async def open_after_recipient_leaves(*args, **kwargs):
        recipient.last_seen = float("-inf")
        return await open_file(*args, **kwargs)

    monkeypatch.setattr(anyio, "open_file", open_after_recipient_leaves)
    assert send(host, "interrupted.txt", b"recipient left during upload").status_code == 412
    assert host.get("/api/files").json() == []
    assert list(session.directory.iterdir()) == []
    assert session.reserved_bytes == session.upload_count == 0


def test_pairing_requires_same_origin_and_expected_host(companion):
    session, host, guest = companion
    assert guest.post("/api/pair", json={"code": session.invite}).status_code == 403
    assert guest.get("/api/session", headers={"Host": "other.example"}).status_code == 400
    assert pair(guest, "wrong").status_code == 401
    session.invite_until = 0
    assert pair(guest, session.invite).status_code == 401
    assert pair(host, session.host_key).status_code == 200


def test_resumable_transfer_verifies_checkpoints_and_cancel(companion):
    session, host, guest = companion
    assert pair(host, session.host_key).status_code == 200
    assert pair(guest, session.invite).status_code == 200
    path = "/api/transfers/" + "a" * 32
    payload = b"firstsecond"
    manifest = {"name": "transfer.bin", "size": len(payload), "sha256": hashlib.sha256(payload).hexdigest()}

    def chunk(offset, data, digest):
        return host.put(f"{path}/chunk?offset={offset}", headers={
            **POST, "X-Chunk-SHA256": digest,
        }, content=data)

    assert host.put(path, headers=POST, json=manifest).json()["offset"] == 0
    assert guest.put(path, headers=POST, json=manifest).status_code == 404
    assert guest.delete(path, headers=POST).status_code == 404
    assert chunk(0, b"first", "0" * 64).status_code == 422
    assert host.put(path, headers=POST, json=manifest).json()["offset"] == 0
    assert chunk(0, b"first", hashlib.sha256(b"first").hexdigest()).json()["offset"] == 5
    assert host.post(f"{path}/complete", headers=POST).status_code == 409
    assert guest.post("/api/session/leave", headers=POST).status_code == 204
    assert chunk(5, b"second", hashlib.sha256(b"second").hexdigest()).status_code == 412
    assert guest.get("/api/session").status_code == 200
    assert host.put(path, headers=POST, json=manifest).json()["offset"] == 5
    assert chunk(0, b"first", hashlib.sha256(b"first").hexdigest()).status_code == 409
    assert chunk(5, b"second", hashlib.sha256(b"second").hexdigest()).json()["offset"] == len(payload)
    assert host.post(f"{path}/complete", headers=POST).status_code == 200
    assert host.put(path, headers=POST, json=manifest).json()["complete"] is True
    assert guest.get(f"/api/files/{'a' * 32}").content == payload
    stats = guest.get(f"/api/files/{'a' * 32}/stats").json()
    assert stats["chunks"] == 2
    assert stats["resumes"] == 1
    assert stats["mode"] is None

    cancelled = "/api/transfers/" + "b" * 32
    assert host.put(cancelled, headers=POST, json=manifest).status_code == 200
    assert host.delete(cancelled, headers=POST).status_code == 204
    assert not (session.directory / f"{'b' * 32}.partial").exists()
    assert session.reserved_bytes == 0


def test_completed_stats_use_verified_intervals_and_exclude_idle_time(companion, monkeypatch):
    session, host, guest = companion
    pair(host, session.host_key)
    pair(guest, session.invite)
    file_id = "c" * 32
    path = f"/api/transfers/{file_id}"
    stats_path = f"/api/files/{file_id}/stats"
    with TestClient(host.app) as stranger:
        assert stranger.get(stats_path).status_code == 401
    data = b"abcdef"
    manifest = {"name": "sample.bin", "size": len(data), "sha256": hashlib.sha256(data).hexdigest()}
    assert host.put(path, headers=POST, json={**manifest, "mode": "other"}).status_code == 422
    manifest["mode"] = "adaptive"
    now = 1.0
    monkeypatch.setattr("synq.app.perf_counter", lambda: now)
    assert host.put(path, headers=POST, json=manifest).is_success

    def put(offset, chunk):
        headers = {**POST, "X-Chunk-SHA256": hashlib.sha256(chunk).hexdigest()}
        assert host.put(f"{path}/chunk?offset={offset}", content=chunk, headers=headers).is_success

    now += 0.25
    put(0, data[:4])
    assert guest.get(stats_path).status_code == 404
    now += 125
    for _ in range(2):
        assert host.put(path, headers=POST, json=manifest).json()["offset"] == 4
    now += 0.5
    put(4, data[4:])
    assert host.post(f"{path}/complete", headers=POST).is_success
    assert host.put(path, headers=POST, json=manifest).json()["complete"] is True
    expected = {
        "mode": "adaptive", "chunks": 2, "lastChunkBytes": 2, "activeMs": 750,
        "samples": [16, 4], "resumes": 1,
    }
    assert guest.get(stats_path).json() == expected
    assert host.get(stats_path).json() == expected
    assert host.get(f"/api/files/{file_id}").status_code == 403
    assert "stats" not in host.get("/api/files").json()[0]


def test_stats_cap_samples_but_retain_all_chunk_totals(monkeypatch):
    from synq.app import UploadStats

    monkeypatch.setattr("synq.app.perf_counter", iter(range(33)).__next__)
    stats = UploadStats("fixed")
    assert stats.summary() == {
        "mode": "fixed", "chunks": 0, "lastChunkBytes": 0, "activeMs": 0, "samples": [], "resumes": 0,
    }
    for size in range(1, 33):
        stats.acknowledge(size)
    assert stats.summary() == {
        "mode": "fixed", "chunks": 32, "lastChunkBytes": 32, "activeMs": 32000,
        "samples": list(range(3, 33)), "resumes": 0,
    }



def test_six_digit_pin_pairing_and_five_minute_timer(companion):
    session, host, guest = companion
    assert pair(host, session.host_key).status_code == 200
    pin_resp = host.get("/api/pin").json()
    pin = pin_resp["pin"]
    assert len(pin) == 6 and pin.isdigit()
    assert 0 < pin_resp["expiresIn"] <= 300
    invite_resp = host.get("/api/invite").json()
    assert invite_resp["pin"] == pin
    assert 0 < invite_resp["pinExpiresIn"] <= 300

    wrong = "000001" if pin != "000001" else "000002"
    for _ in range(5):
        assert pair(guest, wrong).status_code == 401
    # Locked out after 5 wrong guesses
    assert host.get("/api/pin").status_code == 404
    assert pair(guest, pin).status_code == 401

    fresh = host.post("/api/pin", headers=POST).json()
    assert len(fresh["pin"]) == 6
    assert 0 < fresh["expiresIn"] <= 300
    joined = pair(guest, fresh["pin"])
    assert joined.status_code == 200
    assert joined.json()["role"] == "guest"
    # Single-use PIN is consumed
    assert host.get("/api/pin").status_code == 404
    assert pair(guest, fresh["pin"]).status_code == 401


def test_trusted_devices_and_discovery(tmp_path):
    import json
    from synq.discovery import LanDiscovery
    from synq.trust import TrustStore

    trust_store = TrustStore(tmp_path / "trusted.json")
    discovery = LanDiscovery(
        host_id=trust_store.host_id,
        name="Work PC",
        origin=ORIGIN,
        advertise=False,
    )
    session = Session(ORIGIN, tmp_path / "session", trust_store=trust_store, discovery=discovery)
    (tmp_path / "session").mkdir()
    app = create_app(session)
    host = TestClient(app)
    guest = TestClient(app)

    # Host info & LAN discovery
    info = guest.get("/api/info").json()
    assert info["hostId"] == trust_store.host_id
    assert info["hasPin"] is True

    discovery.ingest(json.dumps({
        "service": "synq",
        "version": 1,
        "id": "phone-peer-1",
        "name": "Pixel 9",
        "platform": "android",
        "origin": "https://192.168.1.44:54321",
        "hasPin": True,
    }).encode("utf-8"))
    found = guest.get("/api/discovery").json()
    assert len(found) == 1
    assert found[0]["name"] == "Pixel 9"
    assert found[0]["origin"] == "https://192.168.1.44:54321"

    # Initial pairing issues a persistent trust token
    assert pair(host, session.host_key).status_code == 200
    paired = guest.post("/api/pair", headers=POST, json={"code": session.invite, "name": "My Phone", "trust": True})
    assert paired.status_code == 200
    trust = paired.json()["trust"]
    assert trust["hostId"] == trust_store.host_id
    assert trust["deviceId"]
    assert trust["trustToken"]

    trusted_list = host.get("/api/trusted").json()
    assert len(trusted_list) == 1
    assert trusted_list[0]["id"] == trust["deviceId"]
    assert trusted_list[0]["name"] == "My Phone"

    # A fresh browser/app session reconnects seamlessly without PIN or QR
    with TestClient(app) as returning_guest:
        reconnected = returning_guest.post(
            "/api/pair/trusted",
            headers=POST,
            json={
                "deviceId": trust["deviceId"],
                "trustToken": trust["trustToken"],
                "name": "My Phone",
            },
        )
        assert reconnected.status_code == 200
        assert reconnected.json()["role"] == "guest"

    # Revoking trust blocks future trusted reconnects
    assert host.delete(f"/api/trusted/{trust['deviceId']}", headers=POST).status_code == 204
    assert host.get("/api/trusted").json() == []
    with TestClient(app) as revoked_guest:
        denied = revoked_guest.post(
            "/api/pair/trusted",
            headers=POST,
            json={
                "deviceId": trust["deviceId"],
                "trustToken": trust["trustToken"],
                "name": "My Phone",
            },
        )
        assert denied.status_code == 401

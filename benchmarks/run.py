import json
import socket
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

import uvicorn

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "apps" / "desktop-host"))

from synq.app import Session, create_app


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="synq-benchmark-") as directory:
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as listener:
            listener.bind(("127.0.0.1", 0))
            origin = f"http://127.0.0.1:{listener.getsockname()[1]}"
            session = Session(origin, Path(directory))
            server = uvicorn.Server(uvicorn.Config(create_app(session), log_level="error"))
            worker = threading.Thread(target=server.run, kwargs={"sockets": [listener]})
            worker.start()
            try:
                deadline = time.monotonic() + 5
                while not server.started:
                    if not worker.is_alive() or time.monotonic() >= deadline:
                        raise RuntimeError("Benchmark host did not start.")
                    time.sleep(0.025)
                return subprocess.run(
                    ["node", "--experimental-strip-types", str(ROOT / "benchmarks" / "transfer.mjs")],
                    input=json.dumps({
                        "origin": origin, "hostCode": session.host_key, "guestCode": session.invite,
                    }),
                    text=True,
                    cwd=ROOT,
                    timeout=150,
                    check=False,
                ).returncode
            finally:
                server.should_exit = True
                worker.join()


if __name__ == "__main__":
    sys.exit(main())

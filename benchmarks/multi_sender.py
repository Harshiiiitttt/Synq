"""Run from repo root. Pass the path to dart as argument to test the TLS phone host."""
import hashlib
import http.client
import json
import os
import secrets
import socket
import ssl
import subprocess
import sys
import tempfile
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from statistics import median
from urllib.parse import urlsplit

import uvicorn

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "apps/desktop-host"))
from synq.app import Session, create_app

MIB = 1024**2
SIZE = 32
CHUNK = 1
clock = time.perf_counter


class Client:
    def __init__(self, origin, code):
        url = urlsplit(origin)
        assert url.hostname == '127.0.0.1'
        if url.scheme == 'https':
            self.conn = http.client.HTTPSConnection(url.netloc, timeout=30, context=ssl._create_unverified_context())
        else:
            self.conn = http.client.HTTPConnection(url.netloc, timeout=30)
        self.headers = {'Origin': origin, 'X-Synq-Request': '1'}
        self.call('POST', '/api/pair', {'code': code})

    def call(self, method, path, body=None, digest=None):
        headers = self.headers.copy()
        if digest:
            headers.update({'Content-Type': 'application/octet-stream', 'X-Chunk-SHA256': digest})
        elif body is not None:
            headers['Content-Type'] = 'application/json'
            body = json.dumps(body)
        self.conn.request(method, path, body, headers)
        response = self.conn.getresponse()
        if response.getheader('set-cookie'):
            self.headers['Cookie'] = response.getheader('set-cookie').split(';')[0]
        data = response.read()
        if response.status >= 300:
            raise RuntimeError((path, response.status, data[:200]))
        return json.loads(data)


def benchmark(origin, invite):
    clients = [Client(origin, invite()) for _ in range(4)]
    blocks = [os.urandom(CHUNK * MIB) for _ in clients]
    count = SIZE // CHUNK
    hashes = [hashlib.sha256(block * count).hexdigest() for block in blocks]
    with ThreadPoolExecutor(4) as pool:
        for n in (1, 2, 4):
            runs = []
            for trial in range(4):
                barrier = threading.Barrier(n, timeout=30)
                for client in clients:
                    client.call('GET', '/api/session')

                def send(i):
                    client = clients[i]
                    path = '/api/transfers/' + secrets.token_hex(16)
                    manifest = dict(name='sample.bin', size=SIZE*MIB, sha256=hashes[i], mode='fixed')
                    client.call('PUT', path, manifest)
                    barrier.wait()
                    start = clock()
                    offset = 0
                    for j in range(count):
                        # Disconnect between durable flushes in the untimed warm-up.
                        if j == count // 2 - 1 and trial == 0:
                            client.conn.close()
                            assert client.call('PUT', path, manifest)['offset'] == offset
                        ack = client.call('PUT', f'{path}/chunk?offset={offset}', blocks[i],
                                          hashlib.sha256(blocks[i]).hexdigest())
                        offset += len(blocks[i])
                        assert ack['offset'] == offset
                    finish = clock()
                    result = client.call('POST', path + '/complete')
                    assert result['sha256'] == hashes[i]
                    return start, finish, clock()

                times = list(pool.map(send, range(n)))
                elapsed = max(t[2] for t in times) - min(t[0] for t in times)
                if trial:
                    runs.append((n*SIZE/elapsed, [round(SIZE/(c-a), 2) for a,b,c in times],
                                 round(median(c-b for a,b,c in times)*1000, 1)))
            print(f'{n} senders: median {median(run[0] for run in runs):.2f} MiB/s')
            for rate, individual, verify in runs:
                print(f'  {rate:.2f} MiB/s, each {individual}, completion {verify} ms', flush=True)
    for client in clients:
        client.conn.close()


if __name__ == '__main__':
    if len(sys.argv) > 1:
        with subprocess.Popen([sys.argv[1], 'apps/mobile/tool/benchmark_host.dart'], text=True,
                              stdin=subprocess.PIPE, stdout=subprocess.PIPE, cwd=ROOT) as proc:
            def invite():
                print('invite', file=proc.stdin, flush=True)
                return proc.stdout.readline().strip()
            benchmark(proc.stdout.readline().strip(), invite)
    else:
        with tempfile.TemporaryDirectory() as directory, socket.socket() as listener:
            listener.bind(('127.0.0.1', 0))
            origin = f'http://127.0.0.1:{listener.getsockname()[1]}'
            session = Session(origin, Path(directory))
            server = uvicorn.Server(uvicorn.Config(create_app(session), log_level='error'))
            thread = threading.Thread(target=server.run, kwargs={'sockets': [listener]})
            thread.start()
            try:
                deadline = clock() + 10
                while not server.started:
                    if not thread.is_alive() or clock() > deadline:
                        raise RuntimeError('Desktop benchmark host failed to start.')
                    time.sleep(.02)
                def invite():
                    session.renew_invite()
                    return session.invite
                benchmark(origin, invite)
            finally:
                server.should_exit = True
                thread.join()

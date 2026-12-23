"""Addresses people type in can't reach the home network."""
import http.server
import socket
import threading
import types

import pytest

from app import netguard, push, sync


@pytest.fixture
def local_server():
    """A stand-in for something on the home network. /to?<url> redirects to <url>."""
    hits = []

    class Handler(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            hits.append(self.path)
            self.rfile.read(int(self.headers.get("Content-Length") or 0))
            if self.path.startswith("/to?"):
                self.send_response(302)
                self.send_header("Location", self.path[4:])
                self.end_headers()
            else:
                self.send_response(200)
                self.end_headers()
                self.wfile.write(b"BEGIN:VCALENDAR")

        do_POST = do_GET

        def log_message(self, *args):
            pass

    s = http.server.HTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=s.serve_forever, daemon=True).start()
    yield types.SimpleNamespace(url=f"http://127.0.0.1:{s.server_port}", port=s.server_port, hits=hits)
    s.shutdown()
    s.server_close()


@pytest.mark.parametrize("ip,public", [
    ("8.8.8.8", True), ("2606:4700::1111", True),
    ("127.0.0.1", False), ("10.0.0.5", False), ("172.17.0.1", False), ("192.168.1.1", False),
    ("169.254.169.254", False), ("100.64.0.1", False), ("0.0.0.0", False), ("224.0.0.1", False),
    ("::1", False), ("fe80::1", False), ("fd00::1", False), ("::ffff:192.168.1.1", False),
])
def test_is_public(ip, public):
    assert netguard.is_public(ip) is public


def test_sync_refuses_private_addresses(local_server):
    for url in (local_server.url, f"http://localhost:{local_server.port}", f"http://2130706433:{local_server.port}"):
        with pytest.raises(sync.SyncError, match="private network"):
            sync._http_get(url)
    assert local_server.hits == []


def _pretend_public(monkeypatch, name, port):
    """Treat one made-up host as a public site, really served by the local server."""
    real = netguard.public_addresses
    monkeypatch.setattr(netguard, "public_addresses",
                        lambda host, p: ["127.0.0.1"] if host == name else real(host, p))


def test_sync_reads_public_sites_but_not_redirects_inside(local_server, monkeypatch):
    _pretend_public(monkeypatch, "school.test", local_server.port)
    site = f"http://school.test:{local_server.port}"
    assert sync._http_get(f"{site}/feed.ics")[0] == b"BEGIN:VCALENDAR"
    assert sync._http_get(f"{site}/to?{site}/feed.ics")[0] == b"BEGIN:VCALENDAR"
    before = len(local_server.hits)
    for target in (f"{local_server.url}/router", "ftp://127.0.0.1/x"):
        with pytest.raises(sync.SyncError, match="private network"):
            sync._http_get(f"{site}/to?{target}")
    assert "/router" not in local_server.hits and len(local_server.hits) == before + 2


def test_mixed_dns_answers_use_only_the_public_one(monkeypatch):
    answers = [(socket.AF_INET, socket.SOCK_STREAM, 6, "", (ip, 443)) for ip in ("192.168.1.1", "8.8.8.8")]
    monkeypatch.setattr(socket, "getaddrinfo", lambda *a, **k: answers)
    assert netguard.public_addresses("school.test", 443) == ["8.8.8.8"]


def _subscription(endpoint):
    import base64
    import os
    from cryptography.hazmat.primitives import serialization
    from cryptography.hazmat.primitives.asymmetric import ec
    raw = ec.generate_private_key(ec.SECP256R1()).public_key().public_bytes(
        serialization.Encoding.X962, serialization.PublicFormat.UncompressedPoint)
    b64 = lambda b: base64.urlsafe_b64encode(b).rstrip(b"=").decode()
    return types.SimpleNamespace(id="1", label="Phone", endpoint=endpoint, p256dh=b64(raw), auth=b64(os.urandom(16)))


def test_push_refuses_private_addresses_and_redirects(local_server, monkeypatch):
    assert push.send(_subscription(f"{local_server.url}/push"), {"title": "x"}) == "failed"
    assert local_server.hits == []
    # Allowed when the address is public, but a redirect isn't followed.
    monkeypatch.setattr(netguard, "public_addresses", lambda host, port: ["127.0.0.1"])
    assert push.send(_subscription(f"{local_server.url}/push"), {"title": "x"}) == "ok"
    assert push.send(_subscription(f"{local_server.url}/to?{local_server.url}/router"), {"title": "x"}) == "failed"
    assert "/router" not in local_server.hits

"""Keeps requests to addresses people type in (calendar feeds, push services) on the
public internet, so an account can't use the server to reach the home network.

The check happens on the address actually connected to, for every connection. That
covers redirects, and names whose DNS answer changes between a check and its use.
"""
import http.client
import ipaddress
import socket
import urllib.parse
import urllib.request


class BlockedAddress(Exception):
    pass


def is_public(ip: str) -> bool:
    addr = ipaddress.ip_address(ip)
    addr = getattr(addr, "ipv4_mapped", None) or addr  # ::ffff:192.168.1.5
    return addr.is_global and not addr.is_multicast


def public_addresses(host: str, port: int) -> list:
    """The host's public IP addresses. Raises BlockedAddress if it only has private ones."""
    found = [info[4][0] for info in socket.getaddrinfo(host, port, type=socket.SOCK_STREAM)]
    public = [ip for ip in dict.fromkeys(found) if is_public(ip)]
    if not public:
        raise BlockedAddress(host)
    return public


def _connect(address, timeout=socket._GLOBAL_DEFAULT_TIMEOUT, source_address=None):
    host, port = address
    error = None
    for ip in public_addresses(host, port):
        try:
            return socket.create_connection((ip, port), timeout, source_address)
        except OSError as e:
            error = e
    raise error


# http.client opens its socket through _create_connection. HTTPS still checks the
# certificate against the host name, not the IP address.
class _HTTPConnection(http.client.HTTPConnection):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        self._create_connection = _connect


class _HTTPSConnection(http.client.HTTPSConnection):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        self._create_connection = _connect


class _HTTPHandler(urllib.request.HTTPHandler):
    def http_open(self, req):
        return self.do_open(_HTTPConnection, req)


class _HTTPSHandler(urllib.request.HTTPSHandler):
    def https_open(self, req):
        return self.do_open(_HTTPSConnection, req)


class _Redirects(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        # urllib would also follow a redirect to ftp://, which skips the check above.
        if urllib.parse.urlparse(newurl).scheme not in ("http", "https"):
            raise BlockedAddress(newurl)
        return super().redirect_request(req, fp, code, msg, headers, newurl)


_opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), _HTTPHandler, _HTTPSHandler, _Redirects)


def urlopen(req, timeout):
    """urllib.request.urlopen, for public addresses only."""
    return _opener.open(req, timeout=timeout)

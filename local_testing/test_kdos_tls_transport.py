# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Akashic's KDOS TLS transport against this computer's OpenSSL, over slirp.

Akashic's cooperative transport, net/transports/kdos-tls.f, opens a
connection one network frame or one bounded TLS phase per poll: DNS, ARP,
TCP, then the handshake through KDOS's TLS client.  This runs it on the
emulator, where the harness's smoke runs, with a slirp network card that
reaches this host (local access on), against a server that Python's ssl
module runs on loopback with a certificate for "localhost" from a test root
of the test's own.  The machine trusts that root for "localhost" alone.
The guest opens the transport's port a poll at a time, sends one request,
reads the reply and closes; one check closes a poll at a time and opens
the port again for a second request, as the Agent's providers do.  A
lease over the transport (net/transports/kdos-tls-lease.f) lends its port
for one hop at a time, as an HTTP resource's bind and release callbacks
take it.  The transport offers http/1.1 by ALPN: a TLS
1.3 server must select it, while a TLS 1.2 server may leave ALPN out, and
HTTPS then runs HTTP/1.1.  A TLS 1.3 server limited to secp256r1 answers
the transport's x25519 share with a HelloRetryRequest, and the transport
sends the second ClientHello KDOS builds.

KDOS asks slirp's DNS forwarder, which asks this host's resolver, and this
host answers at the slirp gateway, so the guest's DNS-PARSE-RESPONSE,
defined before the transport loads, takes any answer as the gateway's
address.  The transport's address policy admits that one address.  Nothing
here reaches beyond this computer.
"""

from __future__ import annotations

import datetime
import socket
import ssl
import sys
import threading
from pathlib import Path

import pytest
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import rsa
from cryptography.x509.oid import NameOID

LOCAL_TESTING = Path(__file__).resolve().parent
sys.path.insert(0, str(LOCAL_TESTING))

import akashic_tui as harness  # noqa: E402

HOST = "localhost"
REQUEST = b"GET / HTTP/1.1\r\nHost: localhost\r\n\r\n"
REPLY = b"HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok"
PROFILE = "kdos-tls-transport-local"


def _name(common: str) -> x509.Name:
    return x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, common)])


def _certificate(subject, key, issuer, issuer_key, *, ca: bool):
    now = datetime.datetime.now(datetime.timezone.utc)
    builder = (
        x509.CertificateBuilder()
        .subject_name(subject)
        .issuer_name(issuer)
        .public_key(key.public_key())
        .serial_number(x509.random_serial_number())
        .not_valid_before(now - datetime.timedelta(days=1))
        .not_valid_after(now + datetime.timedelta(days=30))
        .add_extension(x509.BasicConstraints(ca=ca, path_length=None),
                       critical=True)
    )
    if ca:
        builder = builder.add_extension(
            x509.KeyUsage(digital_signature=True, content_commitment=False,
                          key_encipherment=False, data_encipherment=False,
                          key_agreement=False, key_cert_sign=True,
                          crl_sign=True, encipher_only=False,
                          decipher_only=False),
            critical=True)
    else:
        builder = builder.add_extension(
            x509.SubjectAlternativeName([x509.DNSName(HOST)]),
            critical=False)
        builder = builder.add_extension(
            x509.ExtendedKeyUsage([x509.oid.ExtendedKeyUsageOID.SERVER_AUTH]),
            critical=False)
    return builder.sign(issuer_key, hashes.SHA256())


def _identity():
    """A root of the test's own and a leaf for HOST, both RSA-2048."""

    root_key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    root = _certificate(_name("TLS Transport Test Root"), root_key,
                        _name("TLS Transport Test Root"), root_key,
                        ca=True)
    leaf_key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    leaf = _certificate(_name(HOST), leaf_key, root.subject, root_key,
                        ca=False)
    return root, leaf, leaf_key


class _Server:
    """TLS connections on this host's loopback, served by OpenSSL one after
    another, CONNECTIONS of them."""

    def __init__(self, tmp: Path, *, minimum, maximum, ciphers=None,
                 alpn: bool = True, group: str = "X25519",
                 connections: int = 1):
        self.root, leaf, leaf_key = _identity()
        chain = tmp / "chain.pem"
        chain.write_bytes(
            leaf.public_bytes(serialization.Encoding.PEM)
            + self.root.public_bytes(serialization.Encoding.PEM))
        key = tmp / "key.pem"
        key.write_bytes(leaf_key.private_bytes(
            serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8,
            serialization.NoEncryption()))
        self.context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        self.context.minimum_version = minimum
        self.context.maximum_version = maximum
        if ciphers is not None:
            self.context.set_ciphers(ciphers)
        self.context.set_ecdh_curve(group)
        # The transport offers http/1.1, which an HTTPS server chooses; a
        # server without ALPN chooses nothing.
        if alpn:
            self.context.set_alpn_protocols(["http/1.1"])
        self.context.load_cert_chain(chain, key)
        # Which handshake messages the server read and wrote, to tell a
        # stalled handshake's side.
        self.trace: list[str] = []
        self.context._msg_callback = self._trace
        self.connections = connections
        self.listener = socket.socket()
        self.listener.bind(("127.0.0.1", 0))
        self.listener.listen(1)
        self.listener.settimeout(240)
        self.port = self.listener.getsockname()[1]
        self.version = None
        self.cipher = None
        self.alpn = None
        # Each connection's request, in the order they came.
        self.requests: list[bytes] = []
        self.error = None
        self.thread = threading.Thread(target=self._serve, daemon=True)
        self.thread.start()

    def _trace(self, connection, direction, version, content_type,
               msg_type, data) -> None:
        self.trace.append(
            f"{direction} {getattr(content_type, 'name', content_type)} "
            f"{getattr(msg_type, 'name', msg_type)}")

    @property
    def request(self) -> bytes:
        """The first connection's request, empty before one arrives."""
        return self.requests[0] if self.requests else b""

    def _serve(self) -> None:
        try:
            for _ in range(self.connections):
                self._serve_one()
        except (OSError, ssl.SSLError) as error:
            self.error = repr(error)

    def _serve_one(self) -> None:
        connection, _ = self.listener.accept()
        connection.settimeout(120)
        with self.context.wrap_socket(connection, server_side=True) as tls:
            self.version = tls.version()
            self.cipher = tls.cipher()[0]
            self.alpn = tls.selected_alpn_protocol()
            self.requests.append(b"")
            while len(self.requests[-1]) < len(REQUEST):
                data = tls.recv(256)
                if not data:
                    break
                self.requests[-1] += data
            tls.sendall(REPLY)
            try:
                tls.unwrap()
            except (OSError, ssl.SSLError):
                pass

    def close(self) -> None:
        self.thread.join(timeout=30)
        self.listener.close()


def _bytes(name: str, data: bytes) -> str:
    """A CREATE of NAME holding DATA, sixteen bytes to a line, since each
    line the guest evaluates must fit KDOS's 255-byte input."""

    lines = [f"CREATE {name}"]
    for start in range(0, len(data), 16):
        lines.append(" ".join(f"{byte} C," for byte in data[start:start + 16]))
    return "\n".join(lines) + "\n"


def _autoexec(root_der: bytes, port: int, rounds: int, lease: bool = False) -> str:
    return (
        "\\ autoexec.f - the KDOS TLS transport against this host's OpenSSL\n"
        "ENTER-USERLAND\n"
        '." [akashic] loading the KDOS TLS transport check" CR\n'
        "\n"
        "\\ This host answers at the slirp gateway, so any answer slirp's\n"
        "\\ DNS gives is taken as that address.  It is defined before the\n"
        "\\ transport loads, so the transport's resolver step uses it.\n"
        ": DNS-PARSE-RESPONSE  ( buf len -- ip | 0 )\n"
        "    2DROP 10 64 0 1 DNS-RESULT-IP IP! DNS-RESULT-IP ;\n"
        "\n"
        "REQUIRE net/tls-trust-registry.f\n"
        "REQUIRE net/transports/kdos-tls.f\n"
        + ("REQUIRE net/transports/kdos-tls-lease.f\n" if lease else "")
        + "\n"
        + _bytes("_tt-root", root_der)
        + f"{len(root_der)} CONSTANT _tt-root-u\n"
        + _bytes("_tt-request", REQUEST)
        + f"{len(REQUEST)} CONSTANT _tt-request-u\n"
        + _bytes("_tt-expected", REPLY)
        + f"{len(REPLY)} CONSTANT _tt-expected-u\n"
        + f"{rounds} CONSTANT _tt-rounds\n"
        + r"""CREATE _tt-reply 256 ALLOT
VARIABLE _tt-reply-u
CREATE _tt-gw 4 ALLOT
10 64 0 1 _tt-gw IP!
""" + (_LEASE_ADAPTER if lease else "CREATE _tt-adapter KDOSTLS-SIZE ALLOT\n") + r"""\ The opening phase and handshake state the last poll left, for a failure.
VARIABLE _tt-phase
VARIABLE _tt-hs
VARIABLE _tt-rbuf
VARIABLE _tt-polls
VARIABLE _tt-rx-count
VARIABLE _tt-received
VARIABLE _tt-sent-bytes

: _tt-fail  ( status a u -- )
    ." TLS TRANSPORT FAIL " TYPE ."  status=" .
    ."  error=" _tt-adapter KDOSTLS.LAST-ERROR @ .
    ."  native=" _tt-adapter KDOSTLS.NATIVE-ERROR @ .
    ."  phase=" _tt-phase @ . ."  hs=" _tt-hs @ .
    ."  rbuf=" _tt-rbuf @ . ."  polls=" _tt-polls @ .
    ."  frames=" ETH-RX-COUNT @ . ."  tcb-rx=" _tt-rx-count @ .
    ."  rcv=" _tt-received @ . ."  snd=" _tt-sent-bytes @ .
    CR TX-FLUSH ABORT ;

: _tt-note  ( -- )
    1 _tt-polls +! TLS-RBUF-LEN @ _tt-rbuf !
    _tt-adapter KDOSTLS.PHASE @ _tt-phase !
    _tt-adapter KDOSTLS.CONTEXT @ ?DUP IF
        DUP TLS-CTX.HS-STATE @ _tt-hs !
        TLS-CTX.TCB @ ?DUP IF
            DUP TCB.RX-COUNT @ _tt-rx-count !
            DUP TCB.RCV-NXT @ OVER TCB.IRS @ - _tt-received !
            DUP TCB.SND-NXT @ SWAP TCB.ISS @ - _tt-sent-bytes !
        THEN
    THEN ;

\ Open a poll at a time, as Akashic's callers do, until the transport's
\ own deadline ends a stalled open.
: _tt-open  ( -- )
    _tt-adapter KDOSTLS.PORT NIO-OPEN-START
    BEGIN DUP NIO-S-PENDING = WHILE
        DROP _tt-note NET-IDLE
        _tt-adapter KDOSTLS.PORT NIO-OPEN-POLL
    REPEAT
    DUP NIO-S-OK <> IF S" open" _tt-fail THEN DROP ;

: _tt-emit  ( builder context -- status )
    DROP >R _tt-root _tt-root-u S" localhost" 0 R> MTRUST-ANCHOR+ ;

: _tt-gateway?  ( ip-a context -- flag )  DROP _tt-gw IP= ;

10 64 0 2 IP-SET
10 64 0 1 GW-IP IP!
255 255 255 0 NET-MASK IP!
10 64 0 3 DNS-SERVER-IP IP!

: _tt-trust  ( -- )
    S" test.kdos-tls-transport" ['] _tt-emit 0 MTRUST-REGISTER
    DUP MTRUST-S-OK <> IF S" register" _tt-fail THEN DROP
    MTRUST-FREEZE DUP MTRUST-S-OK <> IF S" trust" _tt-fail THEN DROP ;
_tt-trust

\ The reply comes in real time, after tickets a TLS 1.3 server sends
\ first, so the guest reads until it has it, the stream ends, or 10 s of
\ the machine's clock pass.
VARIABLE _tt-deadline
VARIABLE _tt-eof
: _tt-read  ( -- )
    0 _tt-reply-u !  0 _tt-eof !  MS@ 10000 + _tt-deadline !
    BEGIN
        TCP-POLL NET-IDLE
        _tt-reply _tt-reply-u @ + 256 _tt-reply-u @ -
            _tt-adapter KDOSTLS.PORT NIO-RECV
        DUP NIO-S-EOF = IF 2DROP -1 _tt-eof ! EXIT THEN
        DUP NIO-S-OK <> IF NIP S" receive" _tt-fail THEN
        DROP _tt-reply-u +!
        _tt-reply-u @ _tt-expected-u >=
        MS@ _tt-deadline @ - 0> OR
    UNTIL ;

\ A send may take fewer bytes than offered, none while TCP still holds an
\ unacknowledged record, so the request goes out over several polls.
VARIABLE _tt-sent
: _tt-send  ( -- )
    0 _tt-sent !
    4000 0 DO
        _tt-request _tt-sent @ + _tt-request-u _tt-sent @ -
            _tt-adapter KDOSTLS.PORT NIO-SEND
        DUP NIO-S-OK <> IF NIP S" send" _tt-fail THEN
        DROP _tt-sent +!
        _tt-sent @ _tt-request-u >= IF LEAVE THEN
        TCP-POLL NET-IDLE
    LOOP
    _tt-sent @ _tt-request-u <> IF _tt-sent @ S" short send" _tt-fail THEN ;

\ One request and its reply over a port the exchange opens.
: _tt-exchange  ( round -- )
    _tt-open
    ." TLS TRANSPORT OPEN " . CR TX-FLUSH
    _tt-send
    _tt-read
    _tt-reply _tt-reply-u @ _tt-expected _tt-expected-u COMPARE IF
        ." reply bytes=" _tt-reply-u @ . ."  eof=" _tt-eof @ . CR
        _tt-reply-u @ S" reply" _tt-fail
    THEN ;

\ A close a poll at a time, as the Agent's providers close the port after
\ each reply before they open it again for the turn's next request.
: _tt-close-polled  ( -- )
    _tt-adapter KDOSTLS.PORT NIO-CLOSE-START
    BEGIN DUP NIO-S-PENDING = WHILE
        DROP TCP-POLL NET-IDLE _tt-adapter KDOSTLS.PORT NIO-CLOSE-POLL
    REPEAT
    DUP NIO-S-OK <> IF S" close" _tt-fail THEN DROP ;

\ Every round but the last closes a poll at a time and opens the port
\ again; the last closes as a blocking caller does.
: _tt-run  ( -- )
    _tt-adapter KDOSTLS-INIT
    S" localhost" """ + str(port) + r""" _tt-adapter KDOSTLS-CONFIGURE
    DUP KDOSTLS-E-OK <> IF S" configure" _tt-fail THEN DROP
    0 ['] _tt-gateway? _tt-adapter KDOSTLS-ADDRESS-POLICY!
    DUP KDOSTLS-E-OK <> IF S" policy" _tt-fail THEN DROP
    _tt-rounds 1 ?DO I _tt-exchange _tt-close-polled LOOP
    _tt-rounds _tt-exchange
    _tt-adapter KDOSTLS.PORT NIO-CLOSE
    ." TLS TRANSPORT PASS" CR TX-FLUSH ;

""" + (_lease_run(port) if lease else "") + r"""_tt-run
""")


# With a lease, the transport is the lease's: its adapter comes from the
# heap as the lease is made.
_LEASE_ADAPTER = """CREATE _tt-lease KTLEASE-SIZE ALLOT
CREATE _tt-target HTARGET-SIZE ALLOT
: _tt-adapter  ( -- adapter ) _tt-lease KTL.ADAPTER @ ;
"""


def _lease_run(port: int) -> str:
    """A run word, replacing the transport's, that opens each round's port
    through the lease: bind, exchange, close, release, and free at the end.
    While a hop holds the port, a second bind and the free wait."""

    return r"""
: _tt-run  ( -- )
    _tt-lease KTLEASE-INIT DUP KTLEASE-S-OK <> IF S" lease" _tt-fail THEN DROP
    0 ['] _tt-gateway? _tt-adapter KDOSTLS-ADDRESS-POLICY!
    DUP KDOSTLS-E-OK <> IF S" policy" _tt-fail THEN DROP
    _tt-target HTARGET-INIT
    S" https://localhost:""" + str(port) + r"""/" _tt-target HTARGET-PARSE
    DUP HTARGET-S-OK <> IF S" target" _tt-fail THEN DROP
    _tt-rounds 0 ?DO
        _tt-target _tt-lease KTLEASE-BIND
        DUP KTLEASE-S-OK <> IF NIP S" bind" _tt-fail THEN DROP
        _tt-adapter KDOSTLS.PORT <> IF 0 S" lent port" _tt-fail THEN
        _tt-target _tt-lease KTLEASE-BIND
        KTLEASE-S-BUSY <> IF DROP 0 S" second bind" _tt-fail THEN DROP
        _tt-lease KTLEASE-FREE KTLEASE-S-BUSY <> IF 0 S" free" _tt-fail THEN
        I _tt-exchange _tt-close-polled
        _tt-adapter KDOSTLS.PORT _tt-lease KTLEASE-RELEASE
        DUP KTLEASE-S-OK <> IF S" release" _tt-fail THEN DROP
    LOOP
    _tt-lease KTLEASE-FREE DUP KTLEASE-S-OK <> IF S" free" _tt-fail THEN DROP
    ." TLS TRANSPORT PASS" CR TX-FLUSH ;
"""


def _open(tmp_path, monkeypatch, server, rounds: int = 1, lease: bool = False):
    """Run the guest against SERVER, ROUNDS requests each over a port it
    opens, through a lease when LEASE, and answer whether it passed."""

    pytest.importorskip("_mp64_slirp")
    try:
        root_der = server.root.public_bytes(serialization.Encoding.DER)
        monkeypatch.setattr(harness, "OUTPUT_ROOT", tmp_path)
        monkeypatch.setitem(harness.PROFILES, PROFILE, harness.Profile(
            roots=(
                "net/transports/kdos-tls.f",
                "net/tls-trust-registry.f",
                *(("net/transports/kdos-tls-lease.f",) if lease else ()),
            ),
            resources=(),
            autoexec=_autoexec(root_der, server.port, rounds, lease),
            ready_markers=("TLS TRANSPORT PASS",),
            stable_markers=("TLS TRANSPORT PASS",),
            failure_markers=("TLS TRANSPORT FAIL",),
            include_large_sample=False,
            total_sectors=4096,
        ))
        image = harness.build_image(PROFILE, tmp_path / f"{PROFILE}.img")
        return harness.smoke(PROFILE, image, cols=100, rows=32,
                             max_steps=2_000_000_000, timeout=300,
                             nic="slirp", local_access=True)
    finally:
        server.close()


def test_transport_opens_tls13_with_openssl(tmp_path, monkeypatch):
    server = _Server(tmp_path, minimum=ssl.TLSVersion.TLSv1_2,
                     maximum=ssl.TLSVersion.TLSv1_3)
    passed = _open(tmp_path, monkeypatch, server)
    assert server.error is None, (server.error, server.trace)
    assert server.version == "TLSv1.3"
    assert server.cipher == "TLS_AES_128_GCM_SHA256"
    assert server.alpn == "http/1.1"
    assert server.request == REQUEST
    assert passed


def test_transport_opens_tls12_with_openssl(tmp_path, monkeypatch):
    server = _Server(tmp_path, minimum=ssl.TLSVersion.TLSv1_2,
                     maximum=ssl.TLSVersion.TLSv1_2,
                     ciphers="ECDHE-RSA-AES128-GCM-SHA256")
    passed = _open(tmp_path, monkeypatch, server)
    assert server.error is None, (server.error, server.trace)
    assert server.version == "TLSv1.2"
    assert server.cipher == "ECDHE-RSA-AES128-GCM-SHA256"
    assert server.alpn == "http/1.1"
    assert server.request == REQUEST
    assert passed


def test_transport_opens_tls12_without_alpn(tmp_path, monkeypatch):
    """A TLS 1.2 server that knows no ALPN answers none, and the transport
    runs HTTP/1.1 over it."""
    server = _Server(tmp_path, minimum=ssl.TLSVersion.TLSv1_2,
                     maximum=ssl.TLSVersion.TLSv1_2,
                     ciphers="ECDHE-RSA-AES128-GCM-SHA256", alpn=False)
    passed = _open(tmp_path, monkeypatch, server)
    assert server.error is None, (server.error, server.trace)
    assert server.version == "TLSv1.2"
    assert server.alpn is None
    assert server.request == REQUEST
    assert passed


def test_transport_refuses_tls13_without_alpn(tmp_path, monkeypatch):
    """TLS 1.3 keeps requiring the server's ALPN answer."""
    server = _Server(tmp_path, minimum=ssl.TLSVersion.TLSv1_3,
                     maximum=ssl.TLSVersion.TLSv1_3, alpn=False)
    passed = _open(tmp_path, monkeypatch, server)
    assert server.request == b""
    assert not passed


def test_transport_answers_a_hello_retry_request(tmp_path, monkeypatch):
    """A TLS 1.3 server limited to secp256r1 asks for a second ClientHello,
    and the open completes over it."""
    server = _Server(tmp_path, minimum=ssl.TLSVersion.TLSv1_3,
                     maximum=ssl.TLSVersion.TLSv1_3, group="prime256v1")
    passed = _open(tmp_path, monkeypatch, server)
    assert server.error is None, (server.error, server.trace)
    assert server.version == "TLSv1.3"
    # The HelloRetryRequest is a ServerHello by its type.
    assert server.trace.count("write HANDSHAKE SERVER_HELLO") == 2, server.trace
    assert server.request == REQUEST
    assert passed


def test_transport_opens_again_after_a_close(tmp_path, monkeypatch):
    """A port closed a poll at a time after its reply opens again, and the
    second connection carries its own request, as a turn of the Agent's
    providers does when it sends a tool's result back."""
    server = _Server(tmp_path, minimum=ssl.TLSVersion.TLSv1_2,
                     maximum=ssl.TLSVersion.TLSv1_3, connections=2)
    passed = _open(tmp_path, monkeypatch, server, rounds=2)
    assert server.error is None, (server.error, server.trace)
    assert server.requests == [REQUEST, REQUEST]
    assert passed


def test_lease_lends_its_port_for_one_hop_at_a_time(tmp_path, monkeypatch):
    """A KDOS TLS lease lends its port to two hops in turn, as an HTTP
    resource's bind and release take it: the port opens, carries its
    request and closes, the lease takes it back, and a second bind or the
    lease's free waits while a hop holds it."""
    server = _Server(tmp_path, minimum=ssl.TLSVersion.TLSv1_2,
                     maximum=ssl.TLSVersion.TLSv1_3, connections=2)
    passed = _open(tmp_path, monkeypatch, server, rounds=2, lease=True)
    assert server.error is None, (server.error, server.trace)
    assert server.requests == [REQUEST, REQUEST]
    assert passed

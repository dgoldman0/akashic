"""Durable message identity, due ordering, correlation leases and attempt history."""
from radio_mail_volume import MailVolume


def test_retry_after_cold_boot_and_terminal_receipts():
    m = MailVolume()
    identity, status = m.call("QUEUE", *m.span(b"A:01"), *m.span(b"hello"), 10, 220, 30, results=2)
    assert (identity, status) == (1, 0)
    assert m.call("COUNTS", results=3) == (0, 1, 0)
    assert m.call("DUE", 9, results=2) == (0, 0)
    assert m.call("DUE", 10, results=2) == (1, 0)
    assert m.call("CLAIM", 1, 10, 0, results=2) == (0, 0)
    assert m.call("CLAIM", 1, 12, 1, results=2) == (1, 0)
    m = MailVolume(files=m.files())
    assert m.call("ATTEMPT", 1, 1, results=4) == (12, 0, 1, 0)
    assert m.call("DUE", 41, results=2) == (0, 0)
    assert m.call("CLAIM", 1, 42, 1, results=2) == (2, 0)
    assert m.call("HANDOFF", 1, 2, 43, 1) == 0
    assert m.call("SETTLE", *m.span(b"B:01"), 44, 1, results=2) == (0, 0)
    assert m.call("SETTLE", *m.span(b"A:01"), 45, 1, results=2) == (1, 0)
    assert m.call("STATUS", 1, results=5) == (3, 2, 45, 220, 0)
    assert m.call("ATTEMPT", 1, 2, results=4) == (42, 43, 2, 0)
    a, n, err = m.call("PAYLOAD", 1, results=3)
    assert err == 0 and m.g.read(a, n) == b"hello"
    assert m.call("DUE", 1000, results=2) == (0, 0)


def test_separate_peers_leases_expiry_and_capacity():
    m = MailVolume()
    eq = m.g.call("MAIL-EQUAL-XT")
    def receive(key, body, when):
        return m.call("RECEIVE", *m.span(key), *m.span(body), when, when+60, eq, 0, results=2)
    assert receive(b"A:1", b"one", 0) == (1, 0)
    assert receive(b"A:1", b"one", 1) == (1, 0)
    assert receive(b"A:1", b"different", 2) == (0, 7)
    assert receive(b"B:1", b"two", 3) == (2, 0)
    assert receive(b"", b"repeatable", 4) == (3, 0)
    assert receive(b"", b"repeatable", 5) == (4, 0)
    assert receive(b"A:1", b"new", 61) == (5, 0)
    assert m.call("COUNTS", results=3) == (5, 0, 0)
    ident, err = m.call("QUEUE", *m.span(b"C:1"), *m.span(b"expire"), 10, 20, 4, results=2)
    assert (ident, err) == (6, 0)
    assert m.call("CLAIM", ident, 20, 0, results=2) == (0, 0)
    assert m.call("STATUS", ident, results=5) == (5, 0, 20, 20, 0)
    assert m.call("DUE", 30, results=2) == (0, 0)
    small = MailVolume(limit=4096)
    assert small.call("RECEIVE", *small.span(b"A:1"), *small.span(b"full"), 1, 60,
                      small.g.call("MAIL-EQUAL-XT"), 0, results=2) == (0, 3)
    assert small.call("COUNTS", results=3) == (0, 0, 0)
    assert small.call("USAGE", results=4)[:2] == (0, 0)


def test_local_refusal_ordered_retry_and_peer_rejection():
    m = MailVolume()
    def queue(key, at, expiry):
        return m.call("QUEUE", *m.span(key), *m.span(b"note"), at, expiry, 30, results=2)
    assert queue(b"A", 10, 100) == (1, 0)
    assert queue(b"B", 11, 110) == (2, 0)
    assert m.call("EXPIRING", 99, results=2) == (0, 0)
    assert m.call("EXPIRING", 110, results=2) == (1, 0)
    assert queue(b"A", 12, 102) == (0, 7)
    assert m.call("SETTLE", *m.span(b"A"), 10, 1, results=2) == (0, 0)
    assert m.call("CLAIM", 1, 10, 1, results=2) == (1, 0)
    assert m.call("HANDOFF", 1, 1, 10, 0) == 0
    assert m.call("SETTLE", *m.span(b"A"), 11, 1, results=2) == (0, 0)
    assert m.call("DUE", 40, results=2) == (2, 0)
    assert m.call("CLAIM", 2, 40, 1, results=2) == (1, 0)
    assert m.call("HANDOFF", 2, 1, 40, 1) == 0
    assert m.call("SETTLE", *m.span(b"B"), 41, 0, results=2) == (2, 0)
    assert m.call("SETTLE", *m.span(b"B"), 42, 1, results=2) == (0, 0)
    assert m.call("STATUS", 2, results=5) == (4, 1, 41, 110, 0)
    assert m.call("DUE", 40, results=2) == (1, 0)
    assert m.call("CLAIM", 1, 100, 0, results=2) == (0, 0)
    assert queue(b"A", 129, 200) == (0, 7)
    assert queue(b"A", 130, 200) == (3, 0)
    assert m.call("BIND-OWNER", *m.span(b"station-A")) == 0
    assert m.call("BIND-OWNER", *m.span(b"station-A")) == 0
    assert m.call("BIND-OWNER", *m.span(b"station-B")) == 7

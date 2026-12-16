# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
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


def _statuses(m):
    return {name: m.g.call("PERSIST-S-" + name) for name in ("CONFLICT", "NOT-FOUND", "INVALID")}


def _receiver(m):
    eq = m.g.call("MAIL-EQUAL-XT")

    def receive(key, body, when, window=60):
        return m.call("RECEIVE", *m.span(key), *m.span(body), when, when + window, eq, 0, results=2)
    return receive


def _finish(m, key, at, accepted=1, *, expiry=500, retry=30):
    """Queue a message for KEY at AT and settle it, its final transition at AT+3."""
    identity, err = m.call("QUEUE", *m.span(key), *m.span(b"note"), at, at + expiry, retry, results=2)
    assert err == 0
    assert m.call("CLAIM", identity, at + 1, 1, results=2) == (1, 0)
    assert m.call("HANDOFF", identity, 1, at + 2, 1) == 0
    assert m.call("SETTLE", *m.span(key), at + 3, accepted, results=2) == (identity, 0)
    return identity


def test_removal_keeps_the_duplicate_window_and_counts_the_space():
    m = MailVolume()
    s, receive = _statuses(m), _receiver(m)
    assert receive(b"A:1", b"one", 0) == (1, 0)
    assert receive(b"A:2", b"two", 1) == (2, 0)
    queued, _ = m.call("QUEUE", *m.span(b"B:1"), *m.span(b"waiting"), 5, 500, 30, results=2)
    assert m.call("REMOVED", results=3) == (0, 0, 0)
    assert m.call("REMOVE", 1) == 0
    assert m.call("REMOVE", queued) == s["CONFLICT"]
    assert m.call("REMOVE", 0) == s["INVALID"]
    assert m.call("REMOVE", 1) == s["NOT-FOUND"]
    assert m.call("COUNTS", results=3) == (1, 1, 0)
    count, size, err = m.call("REMOVED", results=3)
    assert (count, err) == (1, 0) and size > 0
    # The binding outlives the entry, so a retry inside the window is known.
    assert receive(b"A:1", b"one", 2) == (1, 0)
    assert receive(b"A:1", b"other", 3) == (0, s["CONFLICT"])
    sent = _finish(m, b"C:1", 10)
    assert m.call("REMOVE", sent) == 0
    assert m.call("COUNTS", results=3) == (1, 1, 0)
    m = MailVolume(files=m.files())
    assert m.call("REMOVED", results=3)[::2] == (2, 0)
    assert m.call("COUNTS", results=3) == (1, 1, 0)


def test_finished_sent_mail_goes_after_the_callers_age_or_stays():
    m = MailVolume()
    s = _statuses(m)
    acked = _finish(m, b"A:1", 10)
    rejected = _finish(m, b"B:1", 20, accepted=0)
    assert m.call("RETENTION!", -2, 0) == s["INVALID"]
    assert m.call("RETENTION!", 100, -1) == s["INVALID"]
    # An opened mailbox keeps finished mail until the caller sets an age.
    assert m.call("PRUNE", 400, results=2) == (0, 0)
    assert m.call("RETENTION!", 100, 0) == 0
    assert m.call("PRUNE", 112, results=2) == (0, 0)
    assert m.call("PRUNE", 113, results=2) == (1, 0)
    assert m.call("STATUS", acked, results=5)[-1] != 0
    assert m.call("PRUNE", 113, results=2) == (0, 0)
    assert m.call("PRUNE", 123, results=2) == (1, 0)
    assert m.call("COUNTS", results=3) == (0, 0, 0)
    assert m.call("REMOVED", results=3)[::2] == (2, 0)
    assert m.call("STATUS", rejected, results=5)[-1] != 0
    kept = _finish(m, b"C:1", 200)
    assert m.call("RETENTION!", -1, 0) == 0
    assert m.call("PRUNE", 400, results=2) == (0, 0)
    assert m.call("COUNTS", results=3) == (0, 1, 0) and m.call("STATUS", kept, results=5)[-1] == 0


def test_the_inbox_limit_removes_the_oldest_received_mail():
    m = MailVolume()
    receive = _receiver(m)
    for number in range(3):
        assert receive(b"A:%d" % number, b"body", number) == (number + 1, 0)
    assert m.call("RETENTION!", -1, 2) == 0
    assert m.call("PRUNE", 5, results=2) == (1, 0)
    assert m.call("PRUNE", 5, results=2) == (0, 0)
    assert m.call("NEXT-IN", 0, results=2) == (2, 0)
    assert m.call("COUNTS", results=3) == (2, 0, 0)
    assert m.call("REMOVED", results=3)[0] == 1


def test_ended_leases_are_pruned_in_order_of_their_end():
    m = MailVolume()
    s, receive = _statuses(m), _receiver(m)
    assert receive(b"A:1", b"one", 0) == (1, 0)
    sent = _finish(m, b"B:1", 10, expiry=100, retry=30)
    assert m.call("REMOVE", 1) == 0 and m.call("REMOVE", sent) == 0
    # The incoming key's lease ends at 60, the outgoing number's at 140.
    assert m.call("PRUNE", 59, results=2) == (0, 0)
    assert receive(b"A:1", b"other", 59) == (0, s["CONFLICT"])
    assert m.call("PRUNE", 60, results=2) == (1, 0)
    assert m.call("PRUNE", 60, results=2) == (0, 0)
    assert receive(b"A:1", b"other", 61) == (3, 0)
    assert m.call("QUEUE", *m.span(b"B:1"), *m.span(b"again"), 139, 300, 30, results=2)[1] == (
        s["CONFLICT"])
    assert m.call("PRUNE", 140, results=2) == (1, 0)
    assert m.call("QUEUE", *m.span(b"B:1"), *m.span(b"again"), 140, 300, 30, results=2)[1] == 0
    assert m.call("PRUNE", -1, results=2) == (0, s["INVALID"])


def test_maintenance_keeps_the_page_file_near_the_live_tree():
    """Each round receives a message and removes it, then gives the mailbox
    two maintenance commits of eight steps, as a station's idle upkeep does.
    The page file stops growing once reused pages cover a round's writes."""
    m = MailVolume()
    receive = _receiver(m)
    pages = []
    for round_ in range(12):
        received, err = receive(b"Q:%d" % round_, b"body", 100 * round_)
        assert err == 0 and m.call("REMOVE", received) == 0
        for _ in range(2):
            assert m.call("MAINTAIN", 8, results=2)[1] == 0
        pages.append(m.call("USAGE", results=4)[0])
    assert pages[-1] == pages[-2] == pages[-3]
    assert m.call("MAINTAIN", 0, results=2)[1] == m.g.call("PERSIST-S-INVALID")


def test_a_cold_reopen_audits_the_reclaim_state_before_reusing_pages():
    m = MailVolume()
    receive = _receiver(m)
    for round_ in range(4):
        identity, err = receive(b"R:%d" % round_, b"body", 10 * round_)
        assert err == 0 and m.call("REMOVE", identity) == 0
        m.call("MAINTAIN", 8, results=2)
    reuse = m.durable_call("DELIVERY-REUSE@", m.d, results=2)
    usage = m.call("USAGE", results=4)
    m = MailVolume(files=m.files())
    receive = _receiver(m)
    # The reopened mailbox holds the same reclaim state, and its first write
    # follows the audit and reuses a page.
    assert m.durable_call("DELIVERY-REUSE@", m.d, results=2) == reuse
    assert m.call("USAGE", results=4) == usage
    assert receive(b"S:1", b"after", 100) == (5, 0)
    assert m.durable_call("DELIVERY-REUSE@", m.d, results=2)[1] < reuse[1]
    assert m.call("COUNTS", results=3) == (1, 0, 0)
    assert m.call("REMOVED", results=3)[::2] == (4, 0)

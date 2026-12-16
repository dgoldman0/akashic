# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Apply backpressure to a guest byte port with a three-byte peer ring."""


def short_port(g, link, *, prefill=b""):
    endpoints = [g.record("NMD-ENDPOINT-SIZE") for _ in range(2)]
    ports = [g.record("NET-IO-PORT-SIZE") for _ in endpoints]
    for ep in endpoints:
        assert g.call("NMD-ENDPOINT-INIT", g.reserve(3), 3, ep) == 0
    assert g.call("NMD-PAIR", *endpoints) == 0
    for ep, port in zip(endpoints, ports):
        assert g.call("NMD-BIND", ep, port) == 0
        assert g.call("NIO-OPEN", port) == 0
    if prefill:
        assert g.call("NIO-SEND", g.put(prefill), len(prefill), ports[0], results=2) == (len(prefill), 0)
    assert g.call("KST-ATTACH", ports[0], link) == 0
    return ports[1]

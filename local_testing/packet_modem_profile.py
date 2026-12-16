# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Common workload for instruction cycles and hosted operation counts."""


def reserve(name, size):
    return f"HERE NEGATE 7 AND ALLOT HERE {size} ALLOT CONSTANT {name}"


def profile_setup():
    frame = bytes.fromhex("82a0a4a64040609c60868298986303f048656c6c6f")
    records = {"t-pcm": "96", "t-wire": len(frame), "t-payload": "300", "t-ring": "48000 AFSK-RX-RING-BYTES",
               "t-rx": "AFSK-RX-SIZE", "t-tx": "AFSK-TX-SIZE",
               "t-stream": "SAMPLE-STREAM-SIZE", "t-block": "SAMPLE-BLOCK-SIZE",
               "t-bank": "64 32 RATE-BANK-BYTES", "t-filter": "67 CELLS"}
    buffers = tuple(reserve(n, size) for n, size in records.items())
    fill = tuple(f"{value} t-wire {i} + C!" for i, value in enumerate(frame))
    return buffers + fill + (
        ": t-ok 0= IF -409 THROW THEN ;",
        "t-payload 300 t-ring 48000 AFSK-RX-RING-BYTES 48000 t-rx AFSK-RX-INIT THROW",
        f"t-wire {len(frame)} 2 3 48000 12000 t-tx AFSK-TX-START THROW",
        "16 1 0 48000 7 t-stream SAMPLE-INIT THROW",
        "48000 44100 64 32 t-bank 64 32 RATE-BANK-BYTES RATE-BANK-INIT THROW",
        "t-bank t-filter 67 CELLS RATE-FIR-INIT THROW",
        ": t-send t-pcm 48 t-tx AFSK-TX-READ 48 = t-ok ;",
        ": t-publish t-pcm 96 t-stream SAMPLE.NEXT @ t-stream t-block SAMPLE-PUBLISH THROW ;",
        ": t-listen t-block 0 t-rx AFSK-RX-BLOCK THROW 48 = t-ok ;",
        ": t-filter-block 48 0 DO t-pcm I 2* + PCM16-LE@ t-filter RATE-FIR-PUT t-ok",
        "   BEGIN t-filter RATE-FIR-NEXT WHILE DROP REPEAT DROP LOOP ;",
        ": t-warm 16 0 DO t-send t-publish t-listen t-filter-block LOOP ;",
        "t-warm",
    )


ROOTS = ("signal/afsk1200-rx.f", "signal/afsk1200-tx.f", "signal/rate-fir.f")
WORK = (("transmitter", (), "t-send"),
        ("receiver", ("t-send", "t-publish"), "t-listen"),
        ("resampler", ("t-send",), "t-filter-block"))

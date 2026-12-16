#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""What the first use of Streams' Bluesky destination costs, in guest steps.

Streams loads its Bluesky destination, a later root, the first time a
person sends a post or reads a delivery (streams.f, utils/later-root.f).
This counts the semantic steps of that first use on MegaPad's simulator,
natively:

- in the image the Desktop's journey boots, desktop-apt1 in the shipping
  form, whose system volume holds the destination's modules in token form:
  the image is built as the harness builds it and booted until its boot
  script has run, and then the words Streams runs on first use run there:
  the module source asked whether it holds the destination
  (LATER-CARRIED?) and the load (LATER-LOAD), with the count of modules
  the system has loaded before and after, a load asked again, which loads
  nothing; and the same for Desk's account part;
- in the posting suite's machine whose system volume carries the
  destination as source (test_streams_posting.FIRST_USE), which has a
  Streams instance: the same question and load, the opening of the
  instance's owner on Streams' store, a first send once all that is done,
  which also writes the account's connector and flow records, and the next;
  a person's first send from nothing, which does all of it at once; and the
  review's path, the preview that asks for the load, the tick that lets
  its notice be painted, the tick that loads, and a tick after.

A semantic step is one guest instruction or primitive the simulator counts;
the counts depend on the modules and the store, not on the host.

Usage: measure_first_use.py OUT.json   (run from Akashic's local_testing,
with MEGAPAD_ROOT naming MegaPad and the e2fsprogs an image's build needs)
"""

from __future__ import annotations

import gc
import json
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import akashic_tui  # noqa: E402
import test_streams_posting as posting  # noqa: E402

BUDGET = 20_000_000_000
PROFILE = "desktop-apt1"


def steps(runtime, line: str) -> tuple[int, str]:
    result = runtime.evaluate((line + "\n").encode(), source_name="measure",
                              step_budget=BUDGET)
    out = runtime.drain_uart_output().decode("utf-8", "replace")
    assert "??" not in out, out[-2000:]
    return result.semantic_steps, out


def shipping_image(report: dict) -> None:
    with tempfile.TemporaryDirectory(prefix="measure-first-use-") as scratch:
        image = akashic_tui.build_image(
            PROFILE, Path(scratch) / "desktop.img", backend="simulator",
            system_volume=True, token_modules=True, user_volume=True,
        )
        runtime = akashic_tui._boot_in_simulator(image, akashic_tui.PROFILES[PROFILE])
        runtime.drain_uart_output()
        rows = {}
        for name, root in (("streams_destination", "_STM-DESTINATION-ROOT"),
                           ("desk_account_part", "_DESK-ACCOUNT-ROOT")):
            _, before = steps(runtime, "_MOD-COUNT .")
            carried, out = steps(runtime, f"{root} LATER-CARRIED? .")
            assert out.split() == ["-1"], out
            loaded, out = steps(runtime, f"{root} LATER-LOAD .")
            assert out.split() == ["0"], out
            _, after = steps(runtime, "_MOD-COUNT .")
            again, out = steps(runtime, f"{root} LATER-LOAD .")
            assert out.split() == ["0"], out
            rows[name] = {
                "path": steps(runtime, f"{root} LATER-PATH$ TYPE")[1],
                "modules_before": int(before.split()[0]),
                "modules_after": int(after.split()[0]),
                "carried_steps": carried,
                "load_steps": loaded,
                "load_again_steps": again,
            }
        _, out = steps(runtime, "SPDEST-ENTRIES @ 0<> . _DESK-ACCOUNT-PART @ 0<> .")
        assert out.split() == ["-1", "-1"], out
        report["shipping_image"] = rows
        del runtime
        gc.collect()


def source_machine(report: dict) -> None:
    # The destination's parts one at a time: the question to the module
    # source, the load, the owner opened on Streams' store, then the first
    # send, which also writes the account's connector and flow records, and
    # the next.
    machine = posting.FIRST_USE.shared()
    runtime = machine.runtime
    _, out = steps(runtime, "T-UP OURS CPRINC-USER T-WHO ! CBR-F-APPROVED T-FLAGS !")
    assert out.split() == ["0"], out
    _, before = steps(runtime, "_MOD-COUNT .")
    carried, out = steps(runtime, "_STM-DESTINATION-ROOT LATER-CARRIED? .")
    assert out.split() == ["-1"], out
    loaded, out = steps(runtime, "_STM-DESTINATION-ROOT LATER-LOAD .")
    assert out.split() == ["0"], out
    _, after = steps(runtime, "_MOD-COUNT .")
    opened, out = steps(runtime, "_STM-DEST-START .")
    assert out.split() == ["-1"], out
    first, out = steps(runtime, "POST$ 1 SEND . CBR-FREE")
    assert out.split() == ["0"], out
    second, out = steps(runtime, "POST$ 2 SEND . CBR-FREE")
    assert out.split() == ["0"], out
    report["source_parts"] = {
        "modules_before": int(before.split()[0]),
        "modules_after": int(after.split()[0]),
        "carried_steps": carried,
        "load_steps": loaded,
        "open_steps": opened,
        "first_send_after_load_steps": first,
        "second_send_steps": second,
    }

    # A person's first send from nothing, which does all of that at once.
    machine = posting.FIRST_USE.shared()
    runtime = machine.runtime
    steps(runtime, "T-UP OURS CPRINC-USER T-WHO ! CBR-F-APPROVED T-FLAGS !")
    first, out = steps(runtime, "POST$ 1 SEND . CBR-FREE")
    assert out.split() == ["0"], out
    second, out = steps(runtime, "POST$ 2 SEND . CBR-FREE")
    assert out.split() == ["0"], out
    report["source_first_send"] = {"first_send_steps": first, "second_send_steps": second}

    # The review's path: the preview asks, a tick lets the notice paint,
    # the next loads and opens, and a tick after has nothing to load.
    machine = posting.FIRST_USE.shared()
    runtime = machine.runtime
    steps(runtime, "T-UP OURS CPRINC-USER T-WHO ! 0 T-FLAGS !")
    preview, out = steps(runtime, "POST$ 1 SEND-REQ DUP SI _STM-CAP-SEND-PREVIEW . CBR-FREE")
    assert out.split() == ["0"], out
    painted, _ = steps(runtime, "TICK")
    loading, out = steps(runtime, "TICK _STM-DEST 0<> .")
    assert out.split() == ["-1"], out
    idle, _ = steps(runtime, "TICK")
    report["source_review_load"] = {
        "preview_steps": preview,
        "tick_while_the_notice_paints_steps": painted,
        "tick_that_loads_steps": loading,
        "tick_after_steps": idle,
    }


def main() -> int:
    out = Path(sys.argv[1])
    report: dict = {}
    source_machine(report)
    shipping_image(report)
    out.write_text(json.dumps(report, indent=1) + "\n", encoding="utf-8")
    print(json.dumps(report, indent=1))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

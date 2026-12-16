#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Focused recovery and fault tests for utils/fs/vfs-replace.f.

The tests use the supported sibling MegaPad checkout.  Each case restores a
compiled Forth snapshot and uses a ram-backed VFS; phase tests materialize the
same target/stage/backup/marker states a persistent binding exposes after a
restart at each VFS-SYNC boundary.

The RAM binding publishes through the marker and the backup.  The cases for
publication by one rename run on the test's own copy of that binding, which
T-DURABLE makes declare VFS-CAP-ATOMIC-MUTATIONS and
VFS-CAP-DURABLE-MUTATIONS as ext4's staged-write binding does in safe mode,
and T-ATOMIC the first alone, as it does in normal mode.  T-TRACE records
the order in which the binding's callbacks run, one letter each.
test_vfs_replace_ext4.py covers the same publication on an ext4 volume,
power cuts included.
"""

from __future__ import annotations

import os
from pathlib import Path
import sys
import time


AKASHIC_ROOT = Path(__file__).resolve().parents[1]
configured_megapad_root = os.environ.get("MEGAPAD_ROOT")
if not configured_megapad_root:
    raise RuntimeError(
        "MEGAPAD_ROOT must name the explicitly selected qualified MegaPad worktree"
    )
MEGAPAD_ROOT = Path(configured_megapad_root).expanduser().resolve()
for required in ("asm.py", "emulator/system.py", "bios.asm", "kdos.f"):
    if not (MEGAPAD_ROOT / required).is_file():
        raise RuntimeError(
            f"MegaPad checkout not found at {MEGAPAD_ROOT}; "
            "set MEGAPAD_ROOT to the qualified emulator worktree"
        )
sys.path.insert(0, str(MEGAPAD_ROOT))

from asm import assemble  # noqa: E402
from emulator.system import MegapadSystem  # noqa: E402
from forth_snapshot import (  # noqa: E402
    failure_message,
    printed_output,
    run_file_tests,
)


BIOS_PATH = MEGAPAD_ROOT / "bios.asm"
KDOS_PATH = MEGAPAD_ROOT / "kdos.f"
EVENT_F = AKASHIC_ROOT / "akashic" / "concurrency" / "event.f"
SEM_F = AKASHIC_ROOT / "akashic" / "concurrency" / "semaphore.f"
GUARD_F = AKASHIC_ROOT / "akashic" / "concurrency" / "guard.f"
UTF8_F = AKASHIC_ROOT / "akashic" / "text" / "utf8.f"
UINT_RANGE_F = AKASHIC_ROOT / "akashic" / "utils" / "uint-range.f"
MEMORY_SPAN_F = AKASHIC_ROOT / "akashic" / "utils" / "memory-span.f"
CRC_F = AKASHIC_ROOT / "akashic" / "math" / "crc.f"
SHA3_F = AKASHIC_ROOT / "akashic" / "math" / "sha3.f"
VFS_F = AKASHIC_ROOT / "akashic" / "utils" / "fs" / "vfs.f"
RECLAIM_F = AKASHIC_ROOT / "akashic" / "utils" / "fs" / "vfs-reclaim.f"
REPLACE_F = AKASHIC_ROOT / "akashic" / "utils" / "fs" / "vfs-replace.f"
EXT_MEM_SIZE = 128 * 1024 * 1024


def _forth_lines(path: Path) -> list[str]:
    source: list[str] = []
    for line in path.read_text().splitlines():
        stripped = line.split("\\", 1)[0].strip()
        if not stripped:
            continue
        if stripped.startswith("REQUIRE ") or stripped.startswith("PROVIDED "):
            continue
        source.append(stripped)
    # Packing cuts UART prompt/idle round trips while allowing colon
    # compilation to span submissions.  Stay below the BIOS input limit.
    packed_lines: list[str] = []
    packed = ""
    for line in source:
        candidate = f"{packed} {line}" if packed else line
        if len(candidate) <= 180:
            packed = candidate
        else:
            packed_lines.append(packed)
            packed = line
    if packed:
        packed_lines.append(packed)
    return packed_lines


def _next_line(data: bytes, pos: int) -> bytes:
    newline = data.find(b"\n", pos)
    return data[pos : newline + 1] if newline >= 0 else data[pos:]


def _capture_uart(system: MegapadSystem) -> bytearray:
    output = bytearray()
    system.uart.on_tx = output.append
    return output


def _uart_text(output: bytearray) -> str:
    return "".join(
        chr(value) if 0x20 <= value < 0x7F or value in (9, 10, 13) else ""
        for value in output
    )


_CPU_FIELDS = (
    "psel", "xsel", "spsel", "dssel",
    "ds_floor", "ds_top", "rs_floor", "rs_top", "stk_status",
    "pc", "flag_z", "flag_c", "flag_n",
    "flag_v", "flag_p", "flag_g", "flag_i", "flag_s", "d_reg",
    "q_out", "t_reg", "ivt_base", "ivec_id", "trap_addr", "halted",
    "idle", "cycle_count", "_ext_modifier",
)


def _save_cpu(cpu) -> dict:
    return {name: getattr(cpu, name) for name in _CPU_FIELDS} | {
        "regs": list(cpu.regs)
    }


def _restore_cpu(cpu, state: dict) -> None:
    cpu.regs[:] = state["regs"]
    for name in _CPU_FIELDS:
        setattr(cpu, name, state[name])


_snapshot: tuple[bytes, bytes, list[dict], bytes] | None = None


def build_snapshot() -> None:
    global _snapshot
    if _snapshot is not None:
        return
    print("[*] Building VFS replacement snapshot ...")
    started = time.monotonic()
    bios = assemble(BIOS_PATH.read_text())
    system = MegapadSystem(
        ram_size=4 * 1024 * 1024,
        ext_mem_size=EXT_MEM_SIZE,
        num_cores=2,
    )
    output = _capture_uart(system)
    system.load_binary(0, bios)
    system.boot()
    helpers = [
        "VARIABLE _TV",
        "CREATE _TR VREPL-SIZE ALLOT",
        "CREATE _TOUT 4096 ALLOT",
        "CREATE _BAD64 64 ALLOT _BAD64 64 88 FILL",
        "CREATE _TV-OPS VFS-OPS-SIZE ALLOT",
        "CREATE _TV-BINDING VFS-BINDING-DESC-SIZE ALLOT",
        "VARIABLE _TS-FD VARIABLE _TS-LEN",
        "VARIABLE _TSL-BUF VARIABLE _TSL-CAP VARIABLE _TSL-IN VARIABLE _TSL-V",
        "VARIABLE _TSL-TA VARIABLE _TSL-TU",
        ": T-SYMLINK-RETURN _TSL-TU ! _TSL-TA ! "
        "_TSL-CAP @ 0= IF _TSL-TU @ 0 EXIT THEN "
        "_TSL-TU @ _TSL-CAP @ > IF 0 VFS-E-OVERFLOW EXIT THEN "
        "_TSL-TA @ _TSL-BUF @ _TSL-TU @ MOVE _TSL-TU @ 0 ;",
        ": T-READLINK _TSL-V ! _TSL-IN ! _TSL-CAP ! _TSL-BUF ! "
        "_TSL-IN @ IN.BID @ DUP 900 = IF DROP S\" /real.txt\" "
        "T-SYMLINK-RETURN EXIT THEN "
        "901 = IF S\" /real\" T-SYMLINK-RETURN EXIT THEN "
        "0 VFS-E-CORRUPT ;",
        "VARIABLE _TCL-A VARIABLE _TCL-U VARIABLE _TCL-BID "
        "VARIABLE _TCL-PARENT",
        ": T-CACHE-SYMLINK _TCL-PARENT ! _TCL-BID ! _TCL-U ! _TCL-A ! "
        "_TCL-A @ _TCL-U @ VFS-T-SYMLINK _TCL-BID @ 1 "
        "_TCL-PARENT @ _TV @ VFS-CACHE-DENTRY ?DUP IF THROW THEN ;",
        ": T-BINDING-RESET VFS-RAM-OPS _TV-OPS VFS-OPS-SIZE CMOVE "
        "VFS-RAM-BINDING _TV-BINDING VFS-BINDING-DESC-SIZE CMOVE "
        "_TV-OPS _TV-BINDING VB.OPS ! "
        "['] T-READLINK _TV-OPS VFS-OP-READLINK CELLS + ! "
        "_TV-BINDING VB.CAPS DUP @ VFS-CAP-READLINK OR SWAP ! ;",
        ": T-VFS-NEW T-BINDING-RESET "
        "524288 A-XMEM ARENA-NEW IF -1 THROW THEN "
        "_TV-BINDING 0 VFS-NEW ?DUP IF THROW THEN ;",
        ": T-SETUP T-VFS-NEW _TV ! "
        "_TV @ _TR VREPL-INIT DROP "
        'S\" /doc.txt\" S\" /doc.new\" S\" /doc.bak\" '
        'S\" /doc.txn\" _TR VREPL-PATHS! DROP _TR _VRO-R ! ;',
        ": T-PUT _TR _VRO-R ! _VREPL-CREATE-WRITE ;",
        ': T-OLD-TARGET S" old" S" /doc.txt" T-PUT ;',
        ': T-NEW-STAGE S" new" S" /doc.new" T-PUT ;',
        ': T-OLD-BACKUP S" old" S" /doc.bak" T-PUT ;',
        ': T-CORRUPT-MARKER _BAD64 64 S" /doc.txn" T-PUT ;',
        ': T-SHORT-MARKER S" short" S" /doc.txn" T-PUT ;',
        "VARIABLE _TP-BUF VARIABLE _TP-LEN VARIABLE _TP-OFF "
        "VARIABLE _TP-IN VARIABLE _TP-VFS VARIABLE _TP-GUARDED",
        ": T-PART-READ _vfs-guard GUARD-MINE? _TP-GUARDED ! "
        "_TP-VFS ! _TP-IN ! _TP-OFF ! _TP-LEN ! "
        "_TP-BUF ! _TP-BUF @ _TP-LEN @ 2 MIN _TP-OFF @ "
        "_TP-IN @ _TP-VFS @ _VFS-RAM-READ ;",
        ": T-PART-WRITE _vfs-guard GUARD-MINE? _TP-GUARDED ! "
        "_TP-VFS ! _TP-IN ! _TP-OFF ! _TP-LEN ! "
        "_TP-BUF ! _TP-BUF @ _TP-LEN @ 2 MIN _TP-OFF @ "
        "_TP-IN @ _TP-VFS @ _VFS-RAM-WRITE ;",
        ": T-ZERO-XFER 2DROP 2DROP DROP 0 0 ;",
        ": T-NEG-XFER 2DROP 2DROP DROP -1 0 ;",
        ": T-LONG-XFER _TP-VFS ! _TP-IN ! _TP-OFF ! _TP-LEN ! "
        "DROP _TP-LEN @ 1+ 0 ;",
        ": T-SYNC _TV @ VFS-SYNC DROP ;",
        ": T-MARK _VRO-ORIGINAL ! S\" new\" _VRO-LEN ! _VRO-DATA ! "
        "_TR _VRO-R ! _VREPL-WRITE-MARKER ;",
        ": T-SHOW _TV @ VFS-OPEN DUP 0= IF DROP .\" <absent> \" EXIT THEN "
        "_TS-FD ! _TS-FD @ VFS-SIZE _TS-LEN ! "
        "_TOUT _TS-LEN @ _TS-FD @ VFS-READ _TS-LEN @ = IF "
        "_TOUT _TS-LEN @ TYPE SPACE ELSE .\" <read-error> \" THEN "
        "_TS-FD @ VFS-CLOSE ;",
        ": T-ARTIFACTS S\" /doc.new\" _TV @ VFS-RESOLVE 0<> . "
        "S\" /doc.bak\" _TV @ VFS-RESOLVE 0<> . "
        "S\" /doc.txn\" _TV @ VFS-RESOLVE 0<> . ;",
        ": T-LIE-WRITE 2DROP DROP NIP 0 ;",
        ": T-FAIL-ALL-SYNC DROP -1 ;",
        ": T-FAIL-COMMIT-SYNC DROP "
        "_VRO-TARGET? 0<> _VRO-BACKUP? 0<> AND "
        "_VRO-MARKER? 0= AND IF -1 ELSE 0 THEN ;",
        ": T-FAIL-CLEANUP-SYNC DROP "
        "_VRO-TARGET? 0<> _VRO-BACKUP? 0= AND "
        "_VRO-MARKER? 0= AND _VRO-STAGE? 0= AND "
        "IF -1 ELSE 0 THEN ;",
        # The capability that selects publication by one rename, declared
        # on the test's copy of the RAM binding.  T-VFS-NEW resets the copy,
        # so these follow T-SETUP.
        ": T-DURABLE _TV-BINDING VB.CAPS DUP @ "
        "VFS-CAP-DURABLE-MUTATIONS OR VFS-CAP-ATOMIC-MUTATIONS OR SWAP ! ;",
        ": T-ATOMIC _TV-BINDING VB.CAPS DUP @ "
        "VFS-CAP-ATOMIC-MUTATIONS OR SWAP ! ;",
        # A sync that fails once the stage is gone, after the rename.
        ": T-FAIL-AFTER-RENAME DROP _VRO-STAGE? 0= IF -1 ELSE 0 THEN ;",
        ": T-NO-REPLACE _TV-BINDING VB.CAPS DUP @ "
        "VFS-CAP-RENAME-REPLACE INVERT AND SWAP ! ;",
        # One letter per binding callback, in the order they run: Create,
        # Write, Read, reName, Unlink, Sync.
        "CREATE _TTR 64 ALLOT VARIABLE _TTR-N",
        ": T-NOTE _TTR-N @ 64 < IF _TTR _TTR-N @ + C! 1 _TTR-N +! "
        "ELSE DROP THEN ;",
        ": T-TR-CREATE 67 T-NOTE _VFS-RAM-CREATE ;",
        ": T-TR-WRITE 87 T-NOTE _VFS-RAM-WRITE ;",
        ": T-TR-READ 82 T-NOTE _VFS-RAM-READ ;",
        ": T-TR-RENAME 78 T-NOTE _VFS-RAM-RENAME ;",
        ": T-TR-UNLINK 85 T-NOTE _VFS-RAM-UNLINK ;",
        ": T-TR-SYNC 83 T-NOTE _VFS-RAM-SYNCFS ;",
        ": T-TRACE 0 _TTR-N ! "
        "['] T-TR-CREATE _TV-OPS VFS-OP-CREATE CELLS + ! "
        "['] T-TR-WRITE _TV-OPS VFS-OP-WRITE CELLS + ! "
        "['] T-TR-READ _TV-OPS VFS-OP-READ CELLS + ! "
        "['] T-TR-RENAME _TV-OPS VFS-OP-RENAME CELLS + ! "
        "['] T-TR-UNLINK _TV-OPS VFS-OP-UNLINK CELLS + ! "
        "['] T-TR-SYNC _TV-OPS VFS-OP-SYNCFS CELLS + ! ;",
        ": T-TRACED _TTR-N @ IF _TTR _TTR-N @ TYPE ELSE .\" none\" THEN "
        "SPACE ;",
        ": T-REFUSE-RENAME 78 T-NOTE 2DROP 2DROP 2DROP DROP VFS-E-IO ;",
        ": T-REFUSE-UNLINK 85 T-NOTE 2DROP VFS-E-IO ;",
        # A STATFS on the test's binding that reports names of at most 23
        # bytes, as MP64FS's does.  The RAM binding reports none, so its
        # names may be as long as the VFS takes.
        ": T-STATFS-23 2DROP DUP VFS-STATFS-SIZE 0 FILL "
        "23 SWAP VSF.NAMEMAX ! 0 ;",
        ": T-NAMEMAX-23 ['] T-STATFS-23 _TV-OPS VFS-OP-STATFS CELLS + ! "
        "_TV-BINDING VB.CAPS DUP @ VFS-CAP-STATFS OR SWAP ! ;",
        # A path buffer longer than VFS-PATH-MAX, and a word that makes a
        # path of LEN bytes in it: names of 199 bytes joined by slashes,
        # with a last slash at LAST-SLASH.
        "CREATE _LONG 4200 ALLOT",
        ": T-LONG-PATH ( len last-slash -- a u ) >R _LONG 4200 97 FILL "
        "4200 0 DO 47 _LONG I + C! 200 +LOOP 47 _LONG R> + C! _LONG SWAP ;",
        # The path of one name of N bytes in the root.
        ": T-NAME-PATH ( n -- a u ) _LONG 4200 97 FILL 47 _LONG C! "
        "_LONG SWAP 1+ ;",
    ]
    sources = [
        EVENT_F, SEM_F, GUARD_F, UTF8_F, UINT_RANGE_F, MEMORY_SPAN_F,
        CRC_F, VFS_F, RECLAIM_F, SHA3_F, REPLACE_F,
    ]
    payload_lines = _forth_lines(KDOS_PATH) + ["ENTER-USERLAND"]
    for source in sources:
        if source == VFS_F:
            payload_lines.append("-1 CONSTANT GUARDED")
        payload_lines += _forth_lines(source)
    payload_lines += helpers
    data = ("\n".join(payload_lines) + "\n").encode()
    pos = 0
    steps = 0
    load_budget = 1_200_000_000
    while steps < load_budget:
        if system.cpu.halted:
            break
        if system.cpu.idle and not system.uart.has_rx_data:
            if pos >= len(data):
                break
            chunk = _next_line(data, pos)
            system.uart.inject_input(chunk)
            pos += len(chunk)
        ran = system.run_batch(min(100_000, load_budget - steps))
        steps += max(ran, 1)
    transcript = _uart_text(output)
    errors = [
        line for line in transcript.splitlines()
        if "? (not found)" in line.lower()
        or line.strip().lower() == "stack underflow"
        or line.strip().lower() == "stack overflow"
        or line.strip().lower() == "dictionary full"
        or line.strip().lower() == "insufficient ext mem for userland dictionary"
        or "branch offset overflow" in line.lower()
    ]
    if pos < len(data) or not system.cpu.idle or errors:
        raise RuntimeError(
            f"VFS replacement load failed at {pos}/{len(data)} bytes; "
            f"idle={system.cpu.idle}, halted={system.cpu.halted}\n"
            + "\n".join(errors)
            + "\n--- transcript tail ---\n"
            + transcript[-16000:]
        )
    _snapshot = (
        bios,
        bytes(system.cpu.mem),
        [_save_cpu(cpu) for cpu in system.cores],
        bytes(system._ext_mem),
    )
    print(
        f"[*] Snapshot ready: {steps:,} steps in "
        f"{time.monotonic() - started:.1f}s"
    )


def run_forth(lines: list[str], max_steps: int = 120_000_000) -> str:
    if _snapshot is None:
        build_snapshot()
    bios, memory, cpu_states, ext_memory = _snapshot
    system = MegapadSystem(
        ram_size=4 * 1024 * 1024,
        ext_mem_size=EXT_MEM_SIZE,
        num_cores=2,
    )
    output = _capture_uart(system)
    system.load_binary(0, bios)
    system.boot()
    for _ in range(5_000_000):
        if system.cpu.idle and not system.uart.has_rx_data:
            break
        system.run_batch(10_000)
    system.cpu.mem[: len(memory)] = memory
    system._ext_mem[: len(ext_memory)] = ext_memory
    for cpu, state in zip(system.cores, cpu_states):
        _restore_cpu(cpu, state)
    tx_ring = system.cpu.regs[19]
    if 0 < tx_ring < len(memory):
        system.uart._tx_ring_base = tx_ring
    output.clear()
    data = ("\n".join(lines) + "\nBYE\n").encode()
    pos = 0
    steps = 0
    while steps < max_steps:
        if system.cpu.halted:
            break
        if system.cpu.idle and not system.uart.has_rx_data:
            if pos >= len(data):
                break
            chunk = _next_line(data, pos)
            system.uart.inject_input(chunk)
            pos += len(chunk)
        ran = system.run_batch(min(100_000, max_steps - steps))
        steps += max(ran, 1)
    transcript = _uart_text(output)
    if pos < len(data):
        raise RuntimeError(
            f"test stalled at {pos}/{len(data)} bytes\n{transcript[-5000:]}"
        )
    return transcript


def check(name: str, forth: list[str], expected: str) -> None:
    """Require EXPECTED among the words the program printed.

    The printed words, without KDOS's ``ok``, ``>`` and ``Bye!``, are joined
    by single spaces, so the expected results may span several output lines.
    The check fails when KDOS reported a failed line.
    """
    output = run_forth(forth)
    printed = printed_output(name, forth, output)
    words = [
        word for word in printed.split() if word not in ("Bye!", "ok", ">")
    ]
    results = " ".join(words) + " "
    wanted = " ".join(expected.split()) + " "
    assert wanted in results, failure_message(
        name, f"expected {expected!r} in the printed words {results!r}", output
    )


def test_paths_must_be_distinct_normalized_same_parent_and_mp64fs_safe():
    check(
        "paths must be distinct, normalized and same-parent",
        [
            "T-VFS-NEW CONSTANT _V _V _TR VREPL-INIT DROP",
            ': TP1 S" /a" S" /a" S" /a.b" S" /a.m" '
            '_TR VREPL-PATHS! . ; TP1',
            ': TP2 S" /a" S" /x/a.s" S" /a.b" S" /a.m" '
            '_TR VREPL-PATHS! . ; TP2',
            ': TP3 S" /a/../b" S" /a.s" S" /a.b" S" /a.m" '
            '_TR VREPL-PATHS! . ; TP3',
        ],
        "3 3 3 ",
    )


def test_names_follow_the_volume_and_paths_the_vfs():
    """A name may be as long as its volume takes: the RAM binding gives no
    limit, so 255 bytes, and a binding whose STATFS reports 23 takes 23.  A
    path may be VFS-PATH-MAX bytes, 4,096."""
    check(
        "names follow the volume and paths the VFS",
        [
            "T-VFS-NEW CONSTANT _V _V _TR VREPL-INIT DROP",
            # 26 bytes, then 255 and 256, on a volume that sets no limit.
            ': TN1 S" /this-component-is-over-23" S" /a.s" S" /a.b" '
            'S" /a.m" _TR VREPL-PATHS! . ; TN1',
            ": TN2 255 T-NAME-PATH _TR VREPL-DERIVE-PATHS! . ; TN2",
            ": TN3 256 T-NAME-PATH _TR VREPL-DERIVE-PATHS! . ; TN3",
            # The volume now reports 23: 26 bytes is refused, 23 taken.
            "T-NAMEMAX-23 _V _TR VREPL-INIT DROP",
            "TN1",
            ': TN4 S" /abcdefghijklmnopqrstuvw" _TR VREPL-DERIVE-PATHS! . '
            '; TN4',
            ': TN5 S" /abcdefghijklmnopqrstuvwx" _TR VREPL-DERIVE-PATHS! . '
            '; TN5',
        ],
        "0 0 3 3 0 3 ",
    )
    check(
        "a path follows VFS-PATH-MAX",
        [
            "T-VFS-NEW CONSTANT _V _V _TR VREPL-INIT DROP",
            # 4,000 and 4,096 bytes, each in a folder that leaves room for
            # a stage name, are taken; 4,097 bytes are refused.
            ": TL1 4000 3800 T-LONG-PATH _TR VREPL-DERIVE-PATHS! . "
            "_TR VREPL-TARGET$ NIP . _TR VREPL-STAGE$ NIP . ; TL1",
            ": TL2 4096 4000 T-LONG-PATH _TR VREPL-DERIVE-PATHS! . ; TL2",
            ": TL3 4097 4000 T-LONG-PATH _TR VREPL-DERIVE-PATHS! . ; TL3",
        ],
        "0 4000 3824 0 3 ",
    )


def test_derived_companions_are_deterministic_distinct_and_mp64fs_safe():
    check(
        "derived companions are deterministic, distinct, and MP64FS-safe",
        [
            "T-VFS-NEW CONSTANT _DV CREATE _TR2 VREPL-SIZE ALLOT "
            "CREATE _TR3 VREPL-SIZE ALLOT",
            "_DV _TR VREPL-INIT DROP _DV _TR2 VREPL-INIT DROP "
            "_DV _TR3 VREPL-INIT DROP",
            ': TD1 S" /nested/abcdefghijklmnopqrstuvw" '
            '_TR VREPL-DERIVE-PATHS! . ; TD1',
            ': TD2 S" /nested/abcdefghijklmnopqrstuvw" '
            '_TR2 VREPL-DERIVE-PATHS! . ; TD2',
            ': TD3 S" /nested/abcdefghijklmnopqrstuvx" '
            '_TR3 VREPL-DERIVE-PATHS! . ; TD3',
            ': TDT S" /nested/abcdefghijklmnopqrstuvw" '
            '_TR VREPL-TARGET$ COMPARE 0= . ; TDT',
            "_TR VREPL-STAGE$ TYPE SPACE",
            "_TR VREPL-STAGE$ NIP . _TR VREPL-BACKUP$ NIP . "
            "_TR VREPL-MARKER$ NIP .",
            "_TR VREPL.BASE @ .",
            "_TR VREPL-STAGE$ DROP _TR VREPL.BASE @ + 1+ C@ EMIT SPACE "
            "_TR VREPL-BACKUP$ DROP _TR VREPL.BASE @ + 1+ C@ EMIT SPACE "
            "_TR VREPL-MARKER$ DROP _TR VREPL.BASE @ + 1+ C@ EMIT SPACE",
            "_TR VREPL-STAGE$ _TR VREPL-BACKUP$ COMPARE 0<> . "
            "_TR VREPL-STAGE$ _TR VREPL-MARKER$ COMPARE 0<> . "
            "_TR VREPL-BACKUP$ _TR VREPL-MARKER$ COMPARE 0<> .",
            "_TR VREPL-STAGE$ _TR2 VREPL-STAGE$ COMPARE 0= . "
            "_TR VREPL-BACKUP$ _TR2 VREPL-BACKUP$ COMPARE 0= . "
            "_TR VREPL-MARKER$ _TR2 VREPL-MARKER$ COMPARE 0= .",
            "_TR VREPL-STAGE$ _TR3 VREPL-STAGE$ COMPARE 0<> .",
            "_TR VREPL-FOLDER$ TYPE SPACE _TR VREPL-TARGET-NAME$ TYPE SPACE "
            "_TR VREPL-STAGE-NAME$ TYPE SPACE",
            ': TDF S" /doc.txt" _TR2 VREPL-DERIVE-PATHS! . '
            '_TR2 VREPL-FOLDER$ TYPE SPACE ; TDF',
        ],
        "0 0 0 -1 /nested/.s-oerpusoag7zz5eenay2w "
        "31 31 31 8 s b m -1 -1 -1 -1 -1 -1 -1 "
        "/nested abcdefghijklmnopqrstuvw .s-oerpusoag7zz5eenay2w 0 / ",
    )


def test_derivation_rejects_reserved_targets_and_parent_length_overflow():
    check(
        "derivation rejects reserved targets and parent-length overflow",
        [
            "T-VFS-NEW CONSTANT _DV _DV _TR VREPL-INIT DROP",
            ': TDR1 S" /.s-user" _TR VREPL-DERIVE-PATHS! . ; TDR1',
            ': TDR2 S" /.b-user" _TR VREPL-DERIVE-PATHS! . ; TDR2',
            ': TDR3 S" /.m-user" _TR VREPL-DERIVE-PATHS! . ; TDR3',
            # A folder of 4,080 bytes leaves no room for the stage's
            # 23-byte name within VFS-PATH-MAX.
            ": TDR4 4090 4080 T-LONG-PATH _TR VREPL-DERIVE-PATHS! . ; TDR4",
        ],
        "3 3 3 3 ",
    )


def test_derived_paths_drive_the_complete_replacement_protocol():
    check(
        "derived paths drive the complete replacement protocol",
        [
            "T-VFS-NEW _TV ! _TV @ _TR VREPL-INIT DROP",
            ': TDP S" /doc.txt" _TR VREPL-DERIVE-PATHS! . ; TDP',
            "_TR _VRO-R !",
            ': _RUN-LINE S" old" S" /doc.txt" T-PUT . T-SYNC ; _RUN-LINE',
            'S" new" _TR VREPL-REPLACE . S" /doc.txt" T-SHOW',
            "_TR VREPL-STAGE$ _TV @ VFS-RESOLVE 0<> . "
            "_TR VREPL-BACKUP$ _TV @ VFS-RESOLVE 0<> . "
            "_TR VREPL-MARKER$ _TV @ VFS-RESOLVE 0<> .",
        ],
        "0 0 0 new 0 0 0 ",
    )


def test_exact_io_loops_legal_partial_transfers_under_one_vfs_guard():
    check(
        "exact I/O loops legal partial transfers under one VFS guard",
        [
            "T-SETUP S\" /exact.txt\" _TV @ VFS-CREATE DROP "
            "S\" /exact.txt\" _TV @ VFS-OPEN CONSTANT _EFD",
            "0 _TP-GUARDED ! ' T-PART-WRITE _TV-OPS "
            "VFS-OP-WRITE CELLS + !",
            'S" hello" _EFD VFS-WRITE-EXACT . _TP-GUARDED @ . '
            '_EFD VFS-TELL .',
            "_EFD VFS-REWIND 0 _TP-GUARDED ! ' T-PART-READ "
            "_TV-OPS VFS-OP-READ CELLS + !",
            "_TOUT 5 _EFD VFS-READ-EXACT . _TP-GUARDED @ . "
            "_TOUT 5 TYPE SPACE _EFD VFS-TELL . _EFD VFS-CLOSE",
        ],
        "0 -1 5 0 -1 hello 5 ",
    )


def test_exact_io_rejects_stalled_and_invalid_binding_counts():
    check(
        "exact I/O rejects stalled and invalid binding counts",
        [
            "T-SETUP S\" /exact.txt\" _TV @ VFS-CREATE DROP "
            "S\" /exact.txt\" _TV @ VFS-OPEN CONSTANT _EFD",
            "' T-ZERO-XFER _TV-OPS VFS-OP-WRITE CELLS + ! "
            'S" ab" _EFD VFS-WRITE-EXACT . _EFD VFS-TELL .',
            "' T-NEG-XFER _TV-OPS VFS-OP-WRITE CELLS + ! "
            'S" ab" _EFD VFS-WRITE-EXACT . _EFD VFS-TELL .',
            "' T-LONG-XFER _TV-OPS VFS-OP-WRITE CELLS + ! "
            'S" ab" _EFD VFS-WRITE-EXACT . _EFD VFS-TELL .',
            "_TOUT -1 _EFD VFS-WRITE-EXACT . "
            "0 2 _EFD VFS-WRITE-EXACT . 0 0 _EFD VFS-WRITE-EXACT .",
            "_EFD VFS-REWIND ' T-ZERO-XFER _TV-OPS "
            "VFS-OP-READ CELLS + ! _TOUT 2 _EFD VFS-READ-EXACT . "
            "_EFD VFS-TELL .",
            "' T-NEG-XFER _TV-OPS VFS-OP-READ CELLS + ! "
            "_TOUT 2 _EFD VFS-READ-EXACT . _EFD VFS-TELL .",
            "' T-LONG-XFER _TV-OPS VFS-OP-READ CELLS + ! "
            "_TOUT 2 _EFD VFS-READ-EXACT . _EFD VFS-TELL .",
        ],
        "9 0 67108874 0 67108874 0 1 1 0 9 0 67108874 0 67108874 0 ",
    )


def test_vfs_transaction_holds_the_recursive_public_guard():
    check(
        "VFS transaction holds the recursive public guard",
        [
            "T-SETUP",
            ': T-TX _vfs-guard GUARD-MINE? . '
            'S" /" _TV @ VFS-RESOLVE _TV @ V.ROOT @ = . ;',
            "' T-TX VFS-TRANSACTION",
        ],
        "-1 -1 ",
    )


def test_vfs_transaction_excludes_an_unrelated_full_core_caller():
    check(
        "VFS transaction excludes an unrelated full-core caller",
        [
            "T-SETUP VARIABLE _TX-START VARIABLE _TX-DONE "
            "0 _TX-START ! 0 _TX-DONE !",
            ": T-TX-WORKER -1 _TX-START ! S\" /\" _TV @ VFS-RESOLVE DROP "
            "-1 _TX-DONE ! ;",
            ": T-TX-HOLDER ['] T-TX-WORKER 1 CORE-RUN "
            "BEGIN _TX-START @ 0= WHILE YIELD? REPEAT "
            "2000 0 DO I DROP LOOP _TX-DONE @ . ;",
            "' T-TX-HOLDER VFS-TRANSACTION",
            "1 CORE-WAIT _TX-DONE @ .",
        ],
        "0 -1 ",
    )


def test_existing_target_replacement_commits_and_cleans_companions():
    check(
        "existing target replacement commits and cleans companions",
        [
            "T-SETUP",
            "T-OLD-TARGET DROP T-SYNC",
            'S" new" _TR VREPL-REPLACE .',
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
        ],
        "0 new 0 0 0 ",
    )


def test_absent_target_can_be_created_through_the_same_protocol():
    check(
        "absent target can be created through the same protocol",
        [
            "T-SETUP",
            'S" new" _TR VREPL-REPLACE .',
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
        ],
        "0 new 0 0 0 ",
    )


def test_owner_precondition_rejects_before_staging():
    check(
        "owner precondition rejects before staging",
        [
            "T-SETUP",
            "T-OLD-TARGET DROP T-SYNC",
            ": T-REJECT 2DROP 17 ;",
            "' T-REJECT 0 _TR VREPL-PRECONDITION! DROP",
            'S" new" _TR VREPL-REPLACE .',
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
        ],
        "5 old 0 0 0 ",
    )


def test_throwing_precondition_fails_closed_without_leaking_stack_cells():
    check(
        "throwing owner precondition fails closed without leaking stack cells",
        [
            "T-SETUP DEPTH CONSTANT _PRE-DEPTH",
            ": T-PRE-THROW 2DROP -77 THROW ;",
            "' T-PRE-THROW 0 _TR VREPL-PRECONDITION! DROP",
            'S" new" _TR VREPL-REPLACE . DEPTH _PRE-DEPTH = .',
            "T-ARTIFACTS",
        ],
        "5 -1 0 0 0 ",
    )


def test_precondition_cannot_recursively_replace_another_descriptor():
    check(
        "precondition cannot recursively replace another descriptor",
        [
            "T-SETUP CREATE _TR2 VREPL-SIZE ALLOT",
            "_TV @ _TR2 VREPL-INIT DROP",
            ': TC2 S" /two.txt" S" /two.new" S" /two.bak" '
            'S" /two.txn" _TR2 VREPL-PATHS! DROP ; TC2',
            "VARIABLE _NESTED",
            ': T-NESTED 2DROP S" nested" _TR2 VREPL-REPLACE '
            '_NESTED ! 0 ;',
            "' T-NESTED 0 _TR VREPL-PRECONDITION! DROP",
            'S" new" _TR VREPL-REPLACE . _NESTED @ .',
        ],
        "0 6 ",
    )


def test_reserved_path_collision_with_directory_fails_closed():
    check(
        "reserved path collision with directory fails closed",
        [
            "T-SETUP",
            'S" doc.txt" _TV @ VFS-MKDIR .',
            'S" new" _TR VREPL-REPLACE .',
            'S" /doc.txt" _TV @ VFS-RESOLVE IN.TYPE @ . T-ARTIFACTS',
        ],
        "0 7 2 0 0 0 ",
    )


def test_missing_transaction_parent_is_recovery_state_not_target_absence():
    check(
        "missing transaction parent is recovery state, not target absence",
        [
            "T-VFS-NEW _TV ! _TV @ _TR VREPL-INIT DROP",
            ': TMP S" /missing/doc.txt" S" /missing/doc.new" '
            'S" /missing/doc.bak" S" /missing/doc.txn" '
            '_TR VREPL-PATHS! . ; TMP',
            "_TR VREPL-RECOVER .",
            'S" new" _TR VREPL-REPLACE .',
        ],
        "0 7 7 ",
    )


def test_target_and_every_companion_reject_terminal_symlink_redirects():
    check(
        "target and every companion reject terminal symlink redirects",
        [
            ': T-LINK-TYPE VFS-RP-NOFOLLOW-FINAL _TV @ '
            'VFS-RESOLVE-POLICY? ?DUP IF THROW THEN IN.TYPE @ . ;',
            ": _RUN-LINE T-SETUP S\" real\" S\" /real.txt\" T-PUT DROP "
            "S\" doc.txt\" 900 _TV @ V.ROOT @ T-CACHE-SYMLINK DROP ; _RUN-LINE",
            "_TR VREPL-RECOVER . S\" /doc.txt\" T-LINK-TYPE",
            ": _RUN-LINE T-SETUP S\" real\" S\" /real.txt\" T-PUT DROP "
            "S\" doc.new\" 900 _TV @ V.ROOT @ T-CACHE-SYMLINK DROP ; _RUN-LINE",
            "_TR VREPL-RECOVER . S\" /doc.new\" T-LINK-TYPE",
            ": _RUN-LINE T-SETUP S\" real\" S\" /real.txt\" T-PUT DROP "
            "S\" doc.bak\" 900 _TV @ V.ROOT @ T-CACHE-SYMLINK DROP ; _RUN-LINE",
            "_TR VREPL-RECOVER . S\" /doc.bak\" T-LINK-TYPE",
            ": _RUN-LINE T-SETUP S\" real\" S\" /real.txt\" T-PUT DROP "
            "S\" doc.txn\" 900 _TV @ V.ROOT @ T-CACHE-SYMLINK DROP ; _RUN-LINE",
            "_TR VREPL-RECOVER . S\" /doc.txn\" T-LINK-TYPE",
        ],
        "7 3 7 3 7 3 7 3 ",
    )


def test_symlinked_shared_parent_retains_ordinary_intermediate_traversal():
    check(
        "symlinked shared parent retains ordinary intermediate traversal",
        [
            "T-VFS-NEW _TV ! _TV @ _TR VREPL-INIT DROP",
            'S" real" _TV @ VFS-MKDIR DROP '
            'S" alias" 901 _TV @ V.ROOT @ T-CACHE-SYMLINK DROP',
            ': TPP S" /alias/doc.txt" S" /alias/doc.new" '
            'S" /alias/doc.bak" S" /alias/doc.txn" '
            '_TR VREPL-PATHS! . ; TPP',
            'S" new" _TR VREPL-REPLACE .',
            'S" /real/doc.txt" T-SHOW',
            'S" /alias" VFS-RP-NOFOLLOW-FINAL _TV @ '
            'VFS-RESOLVE-POLICY? ?DUP IF THROW THEN IN.TYPE @ .',
        ],
        "0 0 new 3 ",
    )


def test_lying_write_is_caught_by_readback_before_target_mutation():
    check(
        "lying write is caught by readback before target mutation",
        [
            "T-SETUP",
            "T-OLD-TARGET DROP T-SYNC",
            "' T-LIE-WRITE _TV-OPS VFS-OP-WRITE CELLS + !",
            'S" new" _TR VREPL-REPLACE .',
            "' _VFS-RAM-WRITE _TV-OPS VFS-OP-WRITE CELLS + !",
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
        ],
        "4 old 0 0 0 ",
    )


def test_pre_rotation_sync_failure_retains_old_target():
    check(
        "pre-rotation sync failure retains old target",
        [
            "T-SETUP T-OLD-TARGET DROP T-SYNC",
            "' T-FAIL-ALL-SYNC _TV-OPS VFS-OP-SYNCFS CELLS + !",
            'S" new" _TR VREPL-REPLACE .',
            "' _VFS-RAM-SYNCFS _TV-OPS VFS-OP-SYNCFS CELLS + !",
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
        ],
        "4 old 0 0 0 ",
    )


def test_commit_marker_sync_failure_reports_uncertain_and_keeps_backup():
    check(
        "commit-marker sync failure reports uncertain and keeps backup",
        [
            "T-SETUP T-OLD-TARGET DROP T-SYNC",
            "' T-FAIL-COMMIT-SYNC _TV-OPS VFS-OP-SYNCFS CELLS + !",
            'S" new" _TR VREPL-REPLACE .',
            "' _VFS-RAM-SYNCFS _TV-OPS VFS-OP-SYNCFS CELLS + !",
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
        ],
        "9 new 0 -1 0 ",
    )


def test_post_commit_cleanup_sync_failure_reports_committed_cleanup():
    check(
        "post-commit cleanup sync failure reports committed cleanup",
        [
            "T-SETUP T-OLD-TARGET DROP T-SYNC",
            "' T-FAIL-CLEANUP-SYNC _TV-OPS VFS-OP-SYNCFS CELLS + !",
            'S" new" _TR VREPL-REPLACE .',
            "' _VFS-RAM-SYNCFS _TV-OPS VFS-OP-SYNCFS CELLS + !",
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
        ],
        "2 new 0 0 0 ",
    )


def test_recover_phase_verified_stage_without_marker():
    # Crash after stage sync, before marker creation.
    check(
        "recover phase: verified stage without marker",
        [
            "T-SETUP",
            "T-OLD-TARGET DROP",
            "T-NEW-STAGE DROP T-SYNC",
            "_TR VREPL-RECOVER .",
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
        ],
        "0 old 0 0 0 ",
    )


def test_recover_phase_durable_marker_before_rotation():
    # Crash after intent sync, before target rotation.
    check(
        "recover phase: durable marker before rotation",
        [
            "T-SETUP",
            "T-OLD-TARGET DROP",
            "T-NEW-STAGE DROP T-SYNC",
            "-1 T-MARK DROP T-SYNC",
            "_TR VREPL-RECOVER .",
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
        ],
        "1 old 0 0 0 ",
    )


def test_recover_phase_backup_and_stage_restore_old_target():
    # Crash after old target has become backup.
    check(
        "recover phase: backup and stage restore old target",
        [
            "T-SETUP",
            "T-OLD-TARGET DROP",
            "T-NEW-STAGE DROP T-SYNC",
            "-1 T-MARK DROP T-SYNC",
            "_VRO-TARGET>BACKUP DROP T-SYNC",
            "_TR VREPL-RECOVER .",
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
        ],
        "1 old 0 0 0 ",
    )


def test_recover_phase_marked_promoted_target_rolls_back():
    # Crash after candidate has target name but marker still denotes rollback.
    check(
        "recover phase: marked promoted target rolls back",
        [
            "T-SETUP",
            "T-OLD-TARGET DROP",
            "T-NEW-STAGE DROP T-SYNC",
            "-1 T-MARK DROP T-SYNC",
            "_VRO-TARGET>BACKUP DROP T-SYNC",
            "_VRO-STAGE>TARGET DROP T-SYNC",
            "_TR VREPL-RECOVER .",
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
        ],
        "1 old 0 0 0 ",
    )


def test_recover_phase_unmarked_promoted_target_wins():
    # Crash after marker removal was synced, before backup cleanup.
    check(
        "recover phase: unmarked promoted target wins",
        [
            "T-SETUP",
            "T-OLD-TARGET DROP",
            "T-NEW-STAGE DROP T-SYNC",
            "-1 T-MARK DROP T-SYNC",
            "_VRO-TARGET>BACKUP DROP T-SYNC",
            "_VRO-STAGE>TARGET DROP T-SYNC",
            "_VRO-RM-MARKER DROP T-SYNC",
            "_TR VREPL-RECOVER .",
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
        ],
        "0 new 0 0 0 ",
    )


def test_recover_phase_absent_original_rolls_back_to_absence():
    check(
        "recover phase: absent original rolls back to absence",
        [
            "T-SETUP",
            "T-NEW-STAGE DROP T-SYNC",
            "0 T-MARK DROP T-SYNC",
            "_VRO-STAGE>TARGET DROP T-SYNC",
            "_TR VREPL-RECOVER .",
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
        ],
        "1 <absent> 0 0 0 ",
    )


def test_unmarked_missing_target_restores_known_backup():
    check(
        "unmarked missing target restores known backup",
        [
            "T-SETUP",
            "T-OLD-BACKUP DROP T-SYNC",
            "_TR VREPL-RECOVER .",
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
        ],
        "1 old 0 0 0 ",
    )


def test_corrupt_marker_fails_closed_and_preserves_backup():
    check(
        "corrupt marker fails closed and preserves backup",
        [
            "T-SETUP",
            "T-OLD-BACKUP DROP",
            "T-NEW-STAGE DROP",
            "T-CORRUPT-MARKER DROP T-SYNC",
            "_TR VREPL-RECOVER . T-ARTIFACTS",
        ],
        "8 -1 -1 -1 ",
    )


def test_marker_target_hash_mismatch_fails_closed_and_preserves_artifacts():
    check(
        "marker target-hash mismatch fails closed and preserves artifacts",
        [
            "T-SETUP T-OLD-BACKUP DROP T-NEW-STAGE DROP "
            "-1 T-MARK DROP T-SYNC",
            ': T-REBIND S" /other.txt" S" /doc.new" S" /doc.bak" '
            'S" /doc.txn" _TR VREPL-PATHS! . ; T-REBIND',
            "_TR VREPL-RECOVER . T-ARTIFACTS",
        ],
        "0 8 -1 -1 -1 ",
    )


def test_short_marker_read_has_distinct_fail_closed_status():
    check(
        "short marker read has distinct fail-closed status",
        [
            "T-SETUP",
            "T-OLD-BACKUP DROP",
            "T-NEW-STAGE DROP",
            "T-SHORT-MARKER DROP T-SYNC",
            "_TR VREPL-RECOVER . T-ARTIFACTS",
        ],
        "8 -1 -1 -1 ",
    )


def test_marked_publication_runs_its_steps_in_order_with_six_syncs():
    # The protocol of a binding without the capability, as the RAM binding:
    # stage, marker, target to backup, stage to target, marker removal and
    # backup removal, each followed by its sync.
    check(
        "marked publication runs its steps in order with six syncs",
        [
            "T-SETUP T-OLD-TARGET DROP T-TRACE",
            'S" new" _TR VREPL-REPLACE . T-TRACED',
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
        ],
        "0 CWRSCWRSNSNSUSUS new 0 0 0 ",
    )


def test_rename_publication_writes_reads_back_and_renames_without_sync():
    check(
        "rename publication writes, reads back and renames without sync",
        [
            "T-SETUP T-DURABLE T-OLD-TARGET DROP T-TRACE",
            'S" new" _TR VREPL-REPLACE . T-TRACED',
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
        ],
        "0 CWRN new 0 0 0 ",
    )


def test_rename_publication_creates_an_absent_target():
    check(
        "rename publication creates an absent target",
        [
            "T-SETUP T-DURABLE T-TRACE",
            'S" new" _TR VREPL-REPLACE . T-TRACED',
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
        ],
        "0 CWRN new 0 0 0 ",
    )


def test_rename_publication_never_consults_a_failing_sync():
    check(
        "rename publication never consults a failing sync",
        [
            "T-SETUP T-DURABLE T-OLD-TARGET DROP",
            "' T-FAIL-ALL-SYNC _TV-OPS VFS-OP-SYNCFS CELLS + !",
            'S" new" _TR VREPL-REPLACE .',
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
        ],
        "0 new 0 0 0 ",
    )


def test_atomic_binding_publishes_by_rename_and_syncs_after_it():
    # Atomic mutations that become durable only at a sync: the barrier
    # after the verified stage syncs it, and the one after the rename makes
    # the save durable.
    check(
        "atomic binding publishes by rename and syncs after it",
        [
            "T-SETUP T-ATOMIC T-OLD-TARGET DROP T-TRACE",
            'S" new" _TR VREPL-REPLACE . T-TRACED',
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
        ],
        "0 CWRSNS new 0 0 0 ",
    )


def test_rename_publication_reports_a_failed_sync_after_the_rename_uncertain():
    check(
        "rename publication reports a failed sync after the rename uncertain",
        [
            "T-SETUP T-ATOMIC T-OLD-TARGET DROP",
            "' T-FAIL-AFTER-RENAME _TV-OPS VFS-OP-SYNCFS CELLS + !",
            'S" new" _TR VREPL-REPLACE .',
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
        ],
        "9 new 0 0 0 ",
    )


def test_durable_binding_without_rename_replace_keeps_the_marker_protocol():
    # Durable mutations alone drop the syncs; publication by one rename
    # also needs a rename that can take the target as its victim.
    check(
        "durable binding without rename-replace keeps the marker protocol",
        [
            "T-SETUP T-DURABLE T-NO-REPLACE T-OLD-TARGET DROP T-TRACE",
            'S" new" _TR VREPL-REPLACE . T-TRACED',
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
        ],
        "0 CWRCWRNNUU new 0 0 0 ",
    )


def test_rename_publication_failed_readback_leaves_target_and_removes_stage():
    check(
        "rename publication: failed readback leaves target, removes stage",
        [
            "T-SETUP T-DURABLE T-OLD-TARGET DROP T-TRACE",
            "' T-LIE-WRITE _TV-OPS VFS-OP-WRITE CELLS + !",
            'S" new" _TR VREPL-REPLACE . T-TRACED',
            "' _VFS-RAM-WRITE _TV-OPS VFS-OP-WRITE CELLS + !",
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
        ],
        "4 CRU old 0 0 0 ",
    )


def test_rename_publication_refused_rename_leaves_target_and_removes_stage():
    check(
        "rename publication: refused rename leaves target, removes stage",
        [
            "T-SETUP T-DURABLE T-OLD-TARGET DROP T-TRACE",
            "' T-REFUSE-RENAME _TV-OPS VFS-OP-RENAME CELLS + !",
            'S" new" _TR VREPL-REPLACE . T-TRACED',
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
        ],
        "4 CWRNU old 0 0 0 ",
    )


def test_rename_publication_refused_rename_keeps_an_absent_target_absent():
    check(
        "rename publication: refused rename keeps an absent target absent",
        [
            "T-SETUP T-DURABLE T-TRACE",
            "' T-REFUSE-RENAME _TV-OPS VFS-OP-RENAME CELLS + !",
            'S" new" _TR VREPL-REPLACE . T-TRACED',
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
        ],
        "4 CWRNU <absent> 0 0 0 ",
    )


def test_rename_publication_refused_rename_and_cleanup_reports_recovery():
    # The rename and then the stage's removal are both refused, as on a
    # volume that a fault has turned read-only.  The old target stands and
    # the stage waits for VREPL-RECOVER.
    check(
        "rename publication: refused rename and cleanup reports recovery",
        [
            "T-SETUP T-DURABLE T-OLD-TARGET DROP T-TRACE",
            "' T-REFUSE-RENAME _TV-OPS VFS-OP-RENAME CELLS + !",
            "' T-REFUSE-UNLINK _TV-OPS VFS-OP-UNLINK CELLS + !",
            'S" new" _TR VREPL-REPLACE . T-TRACED',
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
            "' _VFS-RAM-UNLINK _TV-OPS VFS-OP-UNLINK CELLS + !",
            "_TR VREPL-RECOVER . S\" /doc.txt\" T-SHOW T-ARTIFACTS",
        ],
        "7 CWRNU old -1 0 0 0 old 0 0 0 ",
    )


def test_rename_publication_leaves_an_open_old_target_readable():
    # The rename takes the open target as its victim: its name moves to
    # the new file and the open descriptor keeps the old bytes.
    check(
        "rename publication leaves an open old target readable",
        [
            "T-SETUP T-DURABLE T-OLD-TARGET DROP",
            'S" /doc.txt" _TV @ VFS-OPEN CONSTANT _OFD',
            'S" new" _TR VREPL-REPLACE .',
            "_TOUT 3 _OFD VFS-READ . _TOUT 3 TYPE SPACE _OFD VFS-CLOSE",
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
        ],
        "0 3 old new 0 0 0 ",
    )


def test_recover_durable_binding_removes_a_stage_beside_the_target():
    # Power cut while the stage was being written, or before the rename.
    check(
        "recover on a durable binding removes a stage beside the target",
        [
            "T-SETUP T-DURABLE T-OLD-TARGET DROP T-NEW-STAGE DROP T-TRACE",
            "_TR VREPL-RECOVER . T-TRACED",
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
        ],
        "0 U old 0 0 0 ",
    )


def test_recover_durable_binding_removes_a_stage_without_a_target():
    # The same power cut during the first save of a file.
    check(
        "recover on a durable binding removes a stage without a target",
        [
            "T-SETUP T-DURABLE T-NEW-STAGE DROP T-TRACE",
            "_TR VREPL-RECOVER . T-TRACED",
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
        ],
        "0 U <absent> 0 0 0 ",
    )


def test_recover_durable_binding_keeps_a_renamed_target():
    # Power cut after the rename: the new target and no companion.
    check(
        "recover on a durable binding keeps a renamed target",
        [
            "T-SETUP T-DURABLE T-OLD-TARGET DROP T-NEW-STAGE DROP",
            "_VRO-STAGE-OVER-TARGET . T-TRACE",
            "_TR VREPL-RECOVER . T-TRACED",
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
        ],
        "0 0 none new 0 0 0 ",
    )


def test_recover_durable_binding_rolls_back_a_marked_state_without_sync():
    # One recovery serves both publications: a marker and a backup found
    # under a durable binding roll back as they do anywhere else.
    check(
        "recover on a durable binding rolls back a marked state",
        [
            "T-SETUP T-DURABLE T-OLD-TARGET DROP T-NEW-STAGE DROP",
            "-1 T-MARK DROP _VRO-TARGET>BACKUP DROP T-TRACE",
            "_TR VREPL-RECOVER . T-TRACED",
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
        ],
        "1 RNUU old 0 0 0 ",
    )


def test_recover_unmarked_stage_without_target_restores_absence():
    # Crash after the stage sync of a first save, before its marker.
    check(
        "recover: unmarked stage without target restores absence",
        [
            "T-SETUP T-NEW-STAGE DROP T-SYNC T-TRACE",
            "_TR VREPL-RECOVER . T-TRACED",
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
        ],
        "0 US <absent> 0 0 0 ",
    )


if __name__ == "__main__":
    run_file_tests(__file__)


def test_read_only_replacement_refuses_and_changes_nothing():
    """A replacement marked read-only answers VREPL-S-READ-ONLY to a save
    and writes nothing; marked writable again, it saves."""
    check(
        "a read-only replacement refuses to replace",
        [
            "T-SETUP T-OLD-TARGET DROP T-SYNC T-TRACE",
            "-1 _TR VREPL-READ-ONLY! .",
            'S" new" _TR VREPL-REPLACE . T-TRACED',
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
            "0 _TR VREPL-READ-ONLY! .",
            'S" new" _TR VREPL-REPLACE .',
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
        ],
        "0 10 none old 0 0 0 0 0 new 0 0 0 ",
    )


def test_read_only_recovery_reports_and_changes_nothing():
    """Recovery of a read-only replacement changes nothing.  It answers OK
    where the target as found is the committed file, stale stage and all,
    and VREPL-S-READ-ONLY where only a change settles the state: a marker,
    or a backup in place of a missing target."""
    check(
        "a stale stage beside the target is left, and the target stands",
        [
            "T-SETUP T-OLD-TARGET DROP T-NEW-STAGE DROP T-SYNC",
            "-1 _TR VREPL-READ-ONLY! DROP T-TRACE",
            "_TR VREPL-RECOVER . T-TRACED",
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
        ],
        "0 none old -1 0 0 ",
    )
    check(
        "a marker needs a change, so recovery says so and leaves it",
        [
            "T-SETUP T-OLD-TARGET DROP T-NEW-STAGE DROP -1 T-MARK DROP",
            "-1 _TR VREPL-READ-ONLY! DROP T-TRACE",
            "_TR VREPL-RECOVER . T-TRACED",
            "T-ARTIFACTS",
            "0 _TR VREPL-READ-ONLY! DROP _TR VREPL-RECOVER .",
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
        ],
        "10 none -1 0 -1 1 old 0 0 0 ",
    )
    check(
        "a backup in place of the target needs a change too",
        [
            "T-SETUP T-OLD-BACKUP DROP T-SYNC",
            "-1 _TR VREPL-READ-ONLY! DROP",
            "_TR VREPL-RECOVER .",
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
            "0 _TR VREPL-READ-ONLY! DROP _TR VREPL-RECOVER .",
            'S" /doc.txt" T-SHOW T-ARTIFACTS',
        ],
        "10 <absent> 0 -1 0 1 old 0 0 0 ",
    )


def test_fini_gives_back_the_paths_and_init_makes_it_ready_again():
    check(
        "FINI clears the descriptor; INIT and the paths make it ready again",
        [
            "T-SETUP",
            "_TR VREPL.PATHS @ 0<> . _TR VREPL-CONFIGURED? .",
            "_TR VREPL-FINI . _TR VREPL-VALID? . _TR VREPL.PATHS @ .",
            "_TR VREPL-FINI .",
            "_TV @ _TR VREPL-INIT . "
            ': TFI S" /doc.txt" _TR VREPL-DERIVE-PATHS! . ; TFI',
            "T-OLD-TARGET DROP T-SYNC",
            'S" new" _TR VREPL-REPLACE . S" /doc.txt" T-SHOW',
        ],
        "-1 -1 0 0 0 3 0 0 0 new ",
    )

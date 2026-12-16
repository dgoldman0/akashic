#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Qualify the Bluesky account owner: a localhost OAuth client's sign-in,
check, renewal and sign-out, its session lent to a borrower's exchange and
let go before a sign-out wipes it, a saved session opened again across a
restart, a handle that only DNS verifies, and signing out at the server,
end to end over a scripted network."""

from __future__ import annotations

import argparse
import re
import sys
import tempfile
from pathlib import Path


LOCAL_TESTING = Path(__file__).resolve().parent
ROOT = LOCAL_TESTING.parent
SOURCE_ROOT = ROOT / "akashic"
sys.path.insert(0, str(LOCAL_TESTING))

import akashic_tui as harness  # noqa: E402
import test_at_xrpc_auth_read as auth_read  # noqa: E402
from toolchain.image.closure import dependency_order  # noqa: E402
from test_oauth2_p256_key import P256_JWK_DOUBLES  # noqa: E402


PROFILE = "at-account-vertical"
IMAGE = Path(tempfile.gettempdir()) / "akashic-at-account-vertical.img"
PASS_MARKER = "AT ACCOUNT VERTICAL PASS"
BOOT_MARKER = "AT ACCOUNT USERLAND READY"
MAX_PHASE_STEPS = 180_000_000
EXT_MEM_SIZE = 128 << 20
NUM_CORES = 1
LINKED = False
BUNDLE_BYTES = 64 * 1024

ACCOUNT = SOURCE_ROOT / "atproto" / "account.f"
CONTRACT = LOCAL_TESTING / "at-account-vertical.f"

REPLACED_CRYPTO_MODULES = auth_read.REPLACED_CRYPTO_MODULES
REPLACED_TRANSPORT_MODULES = frozenset(
    {"net/transports/kdos-tls.f", "net/transports/kdos-dns.f"}
)

# The KDOS TLS adapter's shape, with no TLS: configuring an adapter wires
# its port to the fixture's scripted network, so every HTTPS hop the owner
# makes, its XRPC exchange's included, reaches the same scripted server.
TRANSPORT_DOUBLE = """
PROVIDED akashic-kdos-tls
0 CONSTANT KDOSTLS-STATE-CLOSED
0 CONSTANT KDOSTLS-E-OK
0 CONSTANT _ACVT-KDOS-STATE
8 CONSTANT _ACVT-KDOS-PORT
_ACVT-KDOS-PORT NET-IO-PORT-SIZE + CONSTANT KDOSTLS-SIZE
VARIABLE ACVT-WIRE-XT
: KDOSTLS.STATE  ( adapter -- field )
    _ACVT-KDOS-STATE + ;
: KDOSTLS.PORT  ( adapter -- port )
    _ACVT-KDOS-PORT + ;
: KDOSTLS-CLOSED?  ( adapter -- flag )
    KDOSTLS.STATE @ KDOSTLS-STATE-CLOSED = ;
: KDOSTLS-INIT  ( adapter -- )
    DUP KDOSTLS-SIZE 0 FILL
    DUP KDOSTLS.PORT NIO-INIT
    KDOSTLS-STATE-CLOSED SWAP KDOSTLS.STATE ! ;
: KDOSTLS-CONFIGURE  ( host-a host-u remote-port adapter -- status )
    NIP NIP NIP KDOSTLS.PORT ACVT-WIRE-XT @ EXECUTE KDOSTLS-E-OK ;
"""

# The KDOS DNS adapter's shape, with no network: a query is answered at
# once by the fixture's scripted name server, in the adapter's arena.
DNS_DOUBLE = """
PROVIDED akashic-kdos-dns
0 CONSTANT KDOSDNS-S-OK
8 CONSTANT KDOSDNS-S-PENDING
9 CONSTANT KDOSDNS-S-TIMEOUT
65535 CONSTANT KDOSDNS-RESPONSE-MAX
24 CONSTANT KDOSDNS-SIZE
VARIABLE ACVT-DNS-XT
: KDOSDNS-INIT  ( arena-a arena-u adapter -- status )
    >R R@ KDOSDNS-SIZE 0 FILL R@ 8 + ! R> ! KDOSDNS-S-OK ;
: KDOSDNS-START  ( query-a query-u server-ip adapter -- status )
    NIP >R R@ @ ACVT-DNS-XT @ EXECUTE R> 16 + ! KDOSDNS-S-PENDING ;
: KDOSDNS-POLL  ( adapter -- status )
    16 + @ IF KDOSDNS-S-OK ELSE KDOSDNS-S-TIMEOUT THEN ;
: KDOSDNS-CANCEL  ( adapter -- status )  DROP KDOSDNS-S-OK ;
: KDOSDNS-WIPE  ( adapter -- status )  KDOSDNS-SIZE 0 FILL KDOSDNS-S-OK ;
: KDOSDNS-RESPONSE$  ( adapter -- a u status )
    DUP @ SWAP 16 + @ KDOSDNS-S-OK ;
"""

SEAMS = {
    "net/transports/kdos-tls.f": (
        "scripted-transport-seam",
        "local_testing/acv-net.f",
        "AT ACCOUNT TRANSPORT SEAM READY",
        TRANSPORT_DOUBLE,
    ),
    "net/transports/kdos-dns.f": (
        "scripted-dns-seam",
        "local_testing/acv-dns.f",
        "AT ACCOUNT DNS SEAM READY",
        DNS_DOUBLE,
    ),
}

RAW_MODULES = dependency_order(
    SOURCE_ROOT,
    (
        "security/passphrase-keyring.f",
        "atproto/account.f",
        "utils/fs/vfs.f",
    ),
)


def _module_items() -> tuple[auth_read.LoadItem, ...]:
    """Preserve dependency and seam order before coalescing source."""
    items: list[auth_read.LoadItem] = []
    sequence = 0
    crypto_seam_inserted = False
    seams_inserted = set()
    for module in RAW_MODULES:
        if module in REPLACED_CRYPTO_MODULES:
            continue
        if module in REPLACED_TRANSPORT_MODULES:
            name, guest, marker, inline = SEAMS[module]
            items.append(
                auth_read.LoadItem(
                    name=name,
                    guest=guest,
                    marker=marker,
                    inline=inline,
                    remove_requires=False,
                )
            )
            seams_inserted.add(module)
            continue
        if module == "security/oauth2/key-p256.f":
            items.append(
                auth_read.LoadItem(
                    name="deterministic-crypto-seam",
                    guest="local_testing/acv-seam.f",
                    marker="AT ACCOUNT CRYPTO SEAM READY",
                    inline=P256_JWK_DOUBLES,
                    remove_requires=False,
                )
            )
            crypto_seam_inserted = True
        sequence += 1
        items.append(
            auth_read.LoadItem(
                name=f"module-{sequence:02d}",
                guest=f"local_testing/acv-m{sequence:02d}.f",
                marker=f"AT ACCOUNT MODULE {sequence:02d} READY",
                source=SOURCE_ROOT / module,
            )
        )
    assert crypto_seam_inserted
    assert seams_inserted == REPLACED_TRANSPORT_MODULES
    return tuple(items)


MODULE_ITEMS = _module_items()
NEEDS_NETWORKING = auth_read.consumes_megapad_networking(MODULE_ITEMS)
FIXTURE_ITEMS = (
    auth_read.LoadItem(
        name="profile-fixture",
        guest="local_testing/acv-prof.f",
        marker="AT ACCOUNT PROFILE FIXTURE READY",
        source=auth_read.PROFILE_FIXTURE,
        remove_requires=False,
    ),
    auth_read.LoadItem(
        name="client-fixture",
        guest="local_testing/acv-client.f",
        marker="AT ACCOUNT CLIENT FIXTURE READY",
        source=auth_read.CLIENT_FIXTURE,
        remove_requires=False,
    ),
    auth_read.LoadItem(
        name="keyring-fixture",
        guest="local_testing/acv-auth.f",
        marker="AT ACCOUNT KEYRING FIXTURE READY",
        source=auth_read.CONTRACT,
    ),
    auth_read.LoadItem(
        name="account-fixture",
        guest="local_testing/acv-test.f",
        marker="AT ACCOUNT FIXTURE READY",
        source=CONTRACT,
    ),
)


def _bundle_source(item: auth_read.LoadItem) -> bytes:
    if item.inline is not None:
        source = item.inline
    else:
        assert item.source is not None
        source = item.source.read_text(encoding="utf-8")
    return harness._minify_forth(  # noqa: SLF001
        source,
        remove_requires=True,
    ).encode("utf-8")


def _bundle_files() -> tuple[tuple[str, bytes], ...]:
    """Greedily pack ordered top-level units under the audited ceiling."""
    bundles: list[bytes] = []
    current = bytearray()
    for item in (*MODULE_ITEMS, *FIXTURE_ITEMS):
        for unit in auth_read.top_level_units(_bundle_source(item), "account"):
            if len(unit) > BUNDLE_BYTES:
                raise RuntimeError(f"account source unit too large: {item.name}")
            if current and len(current) + len(unit) > BUNDLE_BYTES:
                bundles.append(bytes(current))
                current.clear()
            current.extend(unit)
    if current:
        bundles.append(bytes(current))
    return tuple(
        (
            f"local_testing/acv-b{index:02d}.f",
            harness._coalesce_audited_forth_lines(  # noqa: SLF001
                source,
                harness.MEGAPAD_EVALUATE_SOURCE_MAX_BYTES,
            ),
        )
        for index, source in enumerate(bundles, start=1)
    )


BUNDLE_FILES = _bundle_files()


def _bundle_marker(index: int) -> str:
    return f"AT ACCOUNT BUNDLE {index:02d} READY"


RUNTIME_STAGES = (
    ("setup", "_ACV-SETUP", "AT ACCOUNT SETUP READY"),
    ("sign-in-link", "_ACV-SIGN-IN-LINK", "AT ACCOUNT LINK READY"),
    ("answers", "_ACV-ANSWERS", "AT ACCOUNT SIGNED IN"),
    ("check-fresh", "_ACV-CHECK-FRESH", "AT ACCOUNT CHECKED"),
    ("lend", "_ACV-LEND", "AT ACCOUNT SESSION LENT"),
    ("renew-claim", "_ACV-RENEW-CLAIM", "AT ACCOUNT RENEWAL CLAIMED"),
    ("renew-send", "_ACV-RENEW-SEND", "AT ACCOUNT RENEWAL SENT"),
    ("renew-commit", "_ACV-RENEW-COMMIT", "AT ACCOUNT RENEWAL COMMITTED"),
    ("renew-confirm", "_ACV-RENEW-CONFIRM", "AT ACCOUNT RENEWED"),
    ("refused-claim", "_ACV-REFUSED-CLAIM", "AT ACCOUNT REFUSAL CLAIMED"),
    ("refused-send", "_ACV-REFUSED-SEND", "AT ACCOUNT REFUSAL SENT"),
    ("refused", "_ACV-REFUSED", "AT ACCOUNT RENEWAL REFUSED"),
    ("refused-out", "_ACV-REFUSED-OUT", "AT ACCOUNT REFUSAL SIGNED OUT"),
    ("declined-link", "_ACV-LINK", "AT ACCOUNT SECOND LINK READY"),
    ("declined", "_ACV-DECLINED", "AT ACCOUNT DECLINED"),
    ("other-link", "_ACV-LINK", "AT ACCOUNT THIRD LINK READY"),
    ("other-account", "_ACV-OTHER-ACCOUNT", "AT ACCOUNT OTHER REFUSED"),
    ("did-link", "_ACV-DID-LINK", "AT ACCOUNT DID LINK READY"),
    ("did-sign-in", "_ACV-DID-SIGN-IN", "AT ACCOUNT DID SIGNED IN"),
    ("saved", "_ACV-SAVED", "AT ACCOUNT SAVED"),
    ("restart", "_ACV-RESTART", "AT ACCOUNT RESTART WAITS FOR KEYRING"),
    ("reopened", "_ACV-REOPENED", "AT ACCOUNT REOPENED"),
    ("reopen-claim", "_ACV-REOPEN-CLAIM", "AT ACCOUNT REOPEN RENEWAL CLAIMED"),
    ("reopen-send", "_ACV-RENEW-SEND", "AT ACCOUNT REOPEN RENEWAL SENT"),
    ("reopen-commit", "_ACV-REOPEN-COMMIT", "AT ACCOUNT REOPEN RENEWAL COMMITTED"),
    ("reopen-confirm", "_ACV-REOPEN-CONFIRM", "AT ACCOUNT REOPEN CONFIRMED"),
    ("restart-unlocked", "_ACV-RESTART-2", "AT ACCOUNT REOPENED UNLOCKED"),
    ("ended", "_ACV-ENDED", "AT ACCOUNT ENDED SESSION WIPED"),
    ("ended-out", "_ACV-ENDED-OUT", "AT ACCOUNT ENDED SIGNED OUT"),
    ("unknown-handle", "_ACV-UNKNOWN-HANDLE", "AT ACCOUNT UNKNOWN HANDLE STOPPED"),
    ("dns-handle", "_ACV-DNS-HANDLE", "AT ACCOUNT DNS HANDLE DECLINED"),
    ("unverified-did", "_ACV-UNVERIFIED-DID", "AT ACCOUNT UNVERIFIED DID DECLINED"),
    ("out-link", "_ACV-LINK", "AT ACCOUNT FOURTH LINK READY"),
    ("out-sign-in", "_ACV-DID-SIGN-IN", "AT ACCOUNT FOURTH SIGNED IN"),
    ("out-saved", "_ACV-SAVED", "AT ACCOUNT FOURTH SAVED"),
    ("restart-out", "_ACV-RESTART-OUT", "AT ACCOUNT SIGN OUT WAITS FOR KEYRING"),
    ("restart-wiped", "_ACV-RESTART-WIPED", "AT ACCOUNT SAVED SESSION WIPED"),
    ("restart-signed-out", "_ACV-RESTART-SIGNED-OUT", "AT ACCOUNT NOTHING SAVED"),
    ("revoke-link", "_ACV-LINK", "AT ACCOUNT REVOKE LINK READY"),
    ("revoke-sign-in", "_ACV-DID-SIGN-IN", "AT ACCOUNT REVOKE SIGNED IN"),
    ("revoked", "_ACV-REVOKED", "AT ACCOUNT REVOKED AT THE SERVER"),
    ("revoked-wiped", "_ACV-REVOKED-WIPED", "AT ACCOUNT REVOKED SESSION WIPED"),
    ("revoked-out", "_ACV-REVOKED-OUT", "AT ACCOUNT REVOKED SIGNED OUT"),
    ("refusing-link", "_ACV-LINK", "AT ACCOUNT REFUSING LINK READY"),
    ("refusing-sign-in", "_ACV-DID-SIGN-IN", "AT ACCOUNT REFUSING SIGNED IN"),
    ("revoke-refused", "_ACV-REVOKE-REFUSED", "AT ACCOUNT REVOCATION REFUSED"),
    ("revoke-refused-wiped", "_ACV-REFUSED-WIPED", "AT ACCOUNT REFUSED SESSION WIPED"),
    ("revoke-refused-out", "_ACV-REFUSED-SIGNED-OUT", "AT ACCOUNT REFUSED SIGNED OUT"),
    ("silent-link", "_ACV-LINK", "AT ACCOUNT SILENT LINK READY"),
    ("silent-sign-in", "_ACV-DID-SIGN-IN", "AT ACCOUNT SILENT SIGNED IN"),
    ("revoke-silent", "_ACV-REVOKE-SILENT", "AT ACCOUNT REVOCATION UNANSWERED"),
    ("silent-wiped", "_ACV-SILENT-WIPED", "AT ACCOUNT SILENT SESSION WIPED"),
    ("silent-out", "_ACV-SILENT-SIGNED-OUT", "AT ACCOUNT SILENT SIGNED OUT"),
    ("no-endpoint-link", "_ACV-NE-LINK", "AT ACCOUNT NO ENDPOINT LINK READY"),
    ("no-endpoint-sign-in", "_ACV-DID-SIGN-IN", "AT ACCOUNT NO ENDPOINT SIGNED IN"),
    ("no-endpoint", "_ACV-NO-ENDPOINT", "AT ACCOUNT NO ENDPOINT NOT ASKED"),
    ("no-endpoint-wiped", "_ACV-NE-WIPED", "AT ACCOUNT NO ENDPOINT SESSION WIPED"),
    ("no-endpoint-out", "_ACV-NE-SIGNED-OUT", "AT ACCOUNT NO ENDPOINT SIGNED OUT"),
    ("finish", "_ACV-FINISH", PASS_MARKER),
)

FAILURE_MARKERS = (
    *auth_read.FAILURE_MARKERS,
    "AT ACCOUNT FAIL",
    "AT ACCOUNT ASSERT",
    "AT ACCOUNT STATUS",
    "AT ACCOUNT STACK",
    "AT ACCOUNT LOAD STACK FAIL",
)


def _requires(path: Path) -> list[str]:
    return re.findall(
        r"(?mi)^[ \t]*REQUIRE[ \t]+(\S+)",
        path.read_text(encoding="utf-8"),
    )


def _forth_code(source: str) -> str:
    return "\n".join(line.split("\\", 1)[0] for line in source.splitlines())


def _assert_static() -> None:
    auth_read.assert_distinct_fixture_names(FIXTURE_ITEMS)
    account = ACCOUNT.read_text(encoding="utf-8")
    fixture = CONTRACT.read_text(encoding="utf-8")

    assert "atproto/account.f" in RAW_MODULES
    assert "atproto/oauth-token-p256.f" in RAW_MODULES
    assert "atproto/oauth-revocation.f" in RAW_MODULES
    assert "atproto/xrpc-exchange.f" in RAW_MODULES
    assert "net/transports/kdos-tls.f" in RAW_MODULES
    assert "net/transports/kdos-dns.f" in RAW_MODULES
    assert REPLACED_CRYPTO_MODULES < set(RAW_MODULES)
    assert NUM_CORES == 1
    assert EXT_MEM_SIZE == 128 << 20
    assert MAX_PHASE_STEPS == 180_000_000
    assert BUNDLE_FILES
    assert all(len(source) <= BUNDLE_BYTES for _, source in BUNDLE_FILES)

    # The owner is the localhost client, signs in through the shared
    # OAuth library, and reads no clock of its own but the monotonic one.
    for marker in (
        'S" http://localhost?scope=atproto%20transition%3Ageneric"',
        'S" http://127.0.0.1/"',
        "AT-OAUTH-PAR-P256-BUILD",
        "AT-OAUTH-AUTHORIZATION-LAUNCH",
        "O2CODE-ACCEPT-CALLBACK",
        "AT-OAUTH-TOKEN-PREPARE-REFRESH",
        "O2SESSION-REFRESH-EXPOSE",
        "O2SESSION-LOGOUT",
        "O2SESSION-OPEN",
        "AT-OAUTH-REVOKE-BUILD",
        "AT-OAUTH-REVOKE-ACCEPT",
        "AT-OAUTH-PROFILE-REVOCATION-TARGET@",
        "OAUTH2-P256-KEY-SLOT-LOAD-DPOP",
        "VREPL-REPLACE",
        "VREPL-RECOVER",
        "CVAULT-REVOKE",
        "AT-GETSESSION-ADMIT",
        "XIO-SUBMIT",
        "ATID-DNS-QUERY-BUILD",
        "ATID-DNS-RESPONSE!",
        "KDOSDNS-START",
    ):
        assert marker in account
    assert "DT-NOW-MS" not in _forth_code(account)

    assert _requires(CONTRACT) == ["at-xrpc-auth-read-test.f"]
    for marker in (
        "ATACCT-BEGIN",
        "ATACCT-ANSWER",
        "ATACCT-CHECK",
        "ATACCT-SIGN-OUT",
        "ATACCT-OPENING",
        "ATACCT-R-ENDED",
        "KEYRING-LOCK",
        "ATACCT-S-ANSWER",
        "ATACCT-R-DECLINED",
        "ATACCT-R-RENEWAL",
        "ATACCT-R-GRANT",
        "use_dpop_nonce",
        "grant_type=refresh_token",
        "invalid_grant",
        "access_denied",
        "POST /revoke ",
        "ATACCT-R-OUT-REVOKED",
        "ATACCT-R-OUT-REFUSED",
        "ATACCT-R-OUT-UNANSWERED",
        "ATACCT-R-OUT-NO-ENDPOINT",
        "ATACCT-R-OUT-UNASKED",
        "_O2PKD-DPOP-HTU-A",
    ):
        assert marker in fixture
    assert not re.search(
        r"(?i)(?<![A-Za-z0-9_-])(?:\?DO|DO|\+LOOP|LOOP)(?![A-Za-z0-9_-])",
        _forth_code(fixture),
    ), "fixture must not borrow the DO-loop return stack"

    all_items = (*MODULE_ITEMS, *FIXTURE_ITEMS)
    assert len({item.name for item in all_items}) == len(all_items)
    for item in all_items:
        assert len(Path(item.guest).name.encode("utf-8")) <= 23
        assert (item.source is None) != (item.inline is None)
    for guest, _ in BUNDLE_FILES:
        assert len(Path(guest).name.encode("utf-8")) <= 23
    for path in {*(item.source for item in all_items if item.source), CONTRACT}:
        auth_read._assert_physical_comments(  # noqa: SLF001
            path, path.read_text(encoding="utf-8")
        )


def _autoexec() -> str:
    lines = [
        "\\ autoexec.f - the Bluesky account owner's vertical\n",
        "ENTER-USERLAND\n",
        f'." {BOOT_MARKER}" CR TX-FLUSH\n',
        "KEY DROP\n",
    ]
    if NEEDS_NETWORKING:
        lines[2:2] = auth_read.networking_stage_lines()
    for index, (guest, _) in enumerate(BUNDLE_FILES, start=1):
        lines.extend(
            (
                f"REQUIRE {guest}\n",
                'DEPTH IF ." AT ACCOUNT LOAD STACK FAIL '
                f'bundle-{index:02d}" CR TX-FLUSH THEN\n',
                f'." {_bundle_marker(index)}" CR TX-FLUSH\n',
                "KEY DROP\n",
            )
        )
    for _, word, marker in RUNTIME_STAGES:
        if marker == PASS_MARKER:
            lines.extend((f"{word}\n", "TX-FLUSH\n"))
        else:
            lines.extend((f"{word}\n", f'." {marker}" CR TX-FLUSH\n', "KEY DROP\n"))
    return "".join(lines)


def _run_vertical(timeout: float) -> int:
    harness.PROFILES[PROFILE] = harness.Profile(
        roots=(),
        resources=(),
        autoexec=_autoexec(),
        ready_markers=(PASS_MARKER,),
        stable_markers=(PASS_MARKER,),
        failure_markers=FAILURE_MARKERS,
        initial_files=BUNDLE_FILES,
        linked=LINKED,
        megapad_networking=NEEDS_NETWORKING,
        include_large_sample=False,
        total_sectors=8192,
    )
    image_path = harness.build_image(PROFILE, IMAGE)
    profile = harness.PROFILES[PROFILE]
    stages = (
        *(
            ((auth_read.NETWORKING_STAGE, auth_read.NETWORKING_MARKER),)
            if NEEDS_NETWORKING
            else ()
        ),
        ("boot", BOOT_MARKER),
        *(
            (f"bundle-{index:02d}", _bundle_marker(index))
            for index in range(1, len(BUNDLE_FILES) + 1)
        ),
        *((name, marker) for name, _, marker in RUNTIME_STAGES),
    )
    with harness.MachineSession.from_bios(
        harness.MEGAPAD_ROOT / "bios.asm",
        storage_image=image_path,
        cols=120,
        rows=44,
        batch_steps=500_000,
        ext_mem_size=EXT_MEM_SIZE,
        num_cores=NUM_CORES,
    ) as machine:
        machine.boot()
        for index, (stage_name, marker) in enumerate(stages):
            if index:
                machine.clear_output()
                machine.send_text("x")
            report = machine.run(
                max_steps=auth_read.stage_steps(stage_name, MAX_PHASE_STEPS),
                wall_timeout_s=timeout,
                until_text=marker,
                text_scope="raw",
            )
            raw_text = machine.raw_text()
            failures = tuple(
                dict.fromkeys(
                    (
                        *harness._has_forth_error(raw_text),  # noqa: SLF001
                        *harness._matched_failure_markers(  # noqa: SLF001
                            profile, raw_text, machine.screen_text()
                        ),
                    )
                )
            )
            if marker not in raw_text or failures:
                print(f"AT ACCOUNT {stage_name}: FAIL")
                print(
                    f"  {report.steps:,} steps in {report.elapsed_s:.2f}s; "
                    f"stop={report.reason}"
                )
                for failure in failures:
                    print(f"  {failure}")
                print(raw_text[-5000:])
                return 1
            print(
                f"AT ACCOUNT {stage_name}: PASS "
                f"({report.steps:,} steps, {report.elapsed_s:.2f}s)",
                flush=True,
            )
    print("AT ACCOUNT vertical: PASS")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser()
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--static-only", action="store_true")
    mode.add_argument("--vertical", action="store_true")
    parser.add_argument("--timeout", type=float, default=180.0)
    args = parser.parse_args()
    _assert_static()
    if args.static_only:
        print("AT ACCOUNT STATIC PASS")
        return 0
    return _run_vertical(args.timeout)


def test_static(tmp_path: Path, monkeypatch) -> None:
    """Check the static contracts without a guest."""
    from contract_script import run_as_test

    run_as_test(sys.modules[__name__], tmp_path, monkeypatch, "--static-only")


def test_vertical(tmp_path: Path, monkeypatch) -> None:
    """Run the account owner's vertical."""
    from contract_script import run_as_test

    run_as_test(sys.modules[__name__], tmp_path, monkeypatch, "--vertical")


if __name__ == "__main__":
    raise SystemExit(main())

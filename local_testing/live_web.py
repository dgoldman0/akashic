#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Manual live check of the Akashic web framework over TAP networking.

A tool, not a test unit: it needs a TAP device that only a person can
create, so its name keeps the test tool from collecting it.

Boots BIOS + KDOS + all web framework files, configures TAP networking,
registers demo routes with middleware + templates, then starts SERVE on
port 8080.  The emulator keeps running so you can hit it from a browser.

After boot the script also fires a few automated HTTP requests from the
Python side to verify end-to-end connectivity.

Requires: mp64tap0 TAP device configured.  Set up with:
    sudo ip tuntap add dev mp64tap0 mode tap user $USER
    sudo ip addr add 10.64.0.1/24 dev mp64tap0
    sudo ip link set mp64tap0 up

Usage:
    python live_web.py                # boot + auto-test + keep alive
    python live_web.py --auto-only    # boot + auto-test, then exit
    python live_web.py --serve-only   # boot + keep alive (no auto-tests)

Browse to:    http://10.64.0.2:8080/
API endpoint: http://10.64.0.2:8080/api/status
"""
from __future__ import annotations

import os
import sys
import time
import signal
import socket
import threading
import argparse

# ---------------------------------------------------------------------------
#  Paths
# ---------------------------------------------------------------------------

SCRIPT_DIR   = os.path.dirname(os.path.abspath(__file__))
ROOT_DIR     = os.path.abspath(os.path.join(SCRIPT_DIR, ".."))
EMU_DIR      = os.environ.get(
    "MEGAPAD_ROOT", os.path.abspath(os.path.join(ROOT_DIR, "..", "megapad"))
)

# Source files — dependency order (no REQUIRE resolution needed)
AKASHIC      = os.path.join(ROOT_DIR, "akashic")
LIB_FILES = [
    os.path.join(AKASHIC, "utils",  "string.f"),
    os.path.join(AKASHIC, "utils",  "table.f"),
    os.path.join(AKASHIC, "utils",  "datetime.f"),
    os.path.join(AKASHIC, "net",    "url.f"),
    os.path.join(AKASHIC, "net",    "headers.f"),
    os.path.join(AKASHIC, "markup", "core.f"),
    os.path.join(AKASHIC, "markup", "html.f"),
    os.path.join(AKASHIC, "web",    "request.f"),
    os.path.join(AKASHIC, "web",    "response.f"),
    os.path.join(AKASHIC, "web",    "router.f"),
    os.path.join(AKASHIC, "web",    "server.f"),
    os.path.join(AKASHIC, "web",    "template.f"),
    os.path.join(AKASHIC, "web",    "middleware.f"),
]

sys.path.insert(0, EMU_DIR)
from asm import assemble             # noqa: E402
from emulator.system import MegapadSystem     # noqa: E402
from nic_backends import TAPBackend, tap_available  # noqa: E402

# ---------------------------------------------------------------------------
#  Config
# ---------------------------------------------------------------------------

TAP_NAME = os.environ.get("MP64_TAP",     "mp64tap0")
HOST_IP  = os.environ.get("MP64_HOST_IP", "10.64.0.1")
EMU_IP   = os.environ.get("MP64_EMU_IP",  "10.64.0.2")
PORT     = int(os.environ.get("MP64_PORT", "8080"))

BIOS_PATH = os.path.join(EMU_DIR, "bios.asm")
KDOS_PATH = os.path.join(EMU_DIR, "kdos.f")

# ---------------------------------------------------------------------------
#  Helpers
# ---------------------------------------------------------------------------

def _load_bios():
    with open(BIOS_PATH) as f:
        return assemble(f.read())


def _load_forth_lines(path):
    with open(path) as f:
        lines = []
        for line in f.read().splitlines():
            s = line.strip()
            if not s or s.startswith('\\'):
                continue
            if s.startswith('REQUIRE ') or s.startswith('PROVIDED '):
                continue
            lines.append(line)
        return lines


def _next_line_chunk(data: bytes, pos: int) -> bytes:
    nl = data.find(b'\n', pos)
    return data[pos:nl + 1] if nl != -1 else data[pos:]


def capture_uart(sys_obj):
    buf = []
    sys_obj.uart.on_tx = lambda b: buf.append(b)
    return buf


def uart_text(buf):
    return "".join(
        chr(b) if (0x20 <= b < 0x7F or b in (10, 13, 9)) else ""
        for b in buf
    )


def save_cpu_state(cpu):
    return {k: getattr(cpu, k) for k in
            ['psel', 'xsel', 'spsel', 'dssel', 'ds_floor', 'ds_top', 'rs_floor', 'rs_top', 'stk_status', 'pc',
             'flag_z', 'flag_c', 'flag_n', 'flag_v',
             'flag_p', 'flag_g', 'flag_i', 'flag_s',
             'd_reg', 'q_out', 't_reg',
             'ivt_base', 'ivec_id', 'trap_addr',
             'halted', 'idle', 'cycle_count',
             '_ext_modifier']} | {'regs': list(cpu.regs)}


def restore_cpu_state(cpu, state):
    cpu.regs[:] = state['regs']
    for k, v in state.items():
        if k != 'regs':
            setattr(cpu, k, v)


# ---------------------------------------------------------------------------
#  Demo Application (Forth source)
# ---------------------------------------------------------------------------
#  This is the Forth code that registers routes, middleware, and handlers.
#  Generated by Python because JSON strings contain " which S" can't handle.


def _forth_create_string(name: str, s: str) -> list[str]:
    """Generate Forth code: CREATE <name> <bytes...> and a -LEN variable."""
    # Build compact C, line (max ~80 chars per line)
    chunks = []
    cur = []
    for ch in s:
        cur.append(f"{ord(ch)} C,")
        if len(" ".join(cur)) > 70:
            chunks.append("  " + " ".join(cur))
            cur = []
    if cur:
        chunks.append("  " + " ".join(cur))
    return [f"CREATE {name}"] + chunks + [f"{len(s)} CONSTANT {name}-LEN"]


def build_demo_app(port: int) -> list[str]:
    """Return Forth source lines for the demo application."""
    lines = []

    # Pre-build JSON string constants that contain " characters
    json_status = '{"status":"ok","server":"akashic","port":' + str(port) + '}'
    lines += _forth_create_string("_DEMO-JSON", json_status)
    lines.append("")

    # TPL-EXPAND template for hello (contains {{ }} but no quotes)
    hello_tpl = "<h1>Hello, {{ name }}!</h1><p>Welcome to Akashic Web.</p>"
    lines += _forth_create_string("_DEMO-HELLO-TPL", hello_tpl)
    lines.append("")

    lines += [
        r'\ ===========================',
        r'\  HTML output buffer setup',
        r'\ ===========================',
        'CREATE _HTML-BUF 8192 ALLOT',
        '_HTML-BUF 8192 HTML-SET-OUTPUT',
        '',
        r'\ ===========================',
        r'\  Demo handler words',
        r'\ ===========================',
        '',
        r'\ --- Home page (HTML) ---',
        ': _DEMO-HOME-BODY  ( -- )',
        '    S" h1" HTML-< HTML->',
        '        S" Welcome to Akashic Web" HTML-TEXT!',
        '    S" h1" HTML-</',
        '    S" p" HTML-< HTML->',
        '        S" This page is served by the Megapad-64 emulator" HTML-TEXT!',
        '    S" p" HTML-</',
        '    S" p" HTML-< HTML->',
        '        S" running a full Forth TCP/IP stack over a TAP device." HTML-TEXT!',
        '    S" p" HTML-</',
        '    S" h2" HTML-< HTML->  S" Routes" HTML-TEXT!  S" h2" HTML-</',
        '    S" ul" HTML-< HTML->',
        '        S" li" HTML-< HTML->  S" / - This page" HTML-TEXT!  S" li" HTML-</',
        '        S" li" HTML-< HTML->  S" /about - About page" HTML-TEXT!  S" li" HTML-</',
        '        S" li" HTML-< HTML->  S" /api/status - JSON status" HTML-TEXT!  S" li" HTML-</',
        '        S" li" HTML-< HTML->  S" /api/echo - POST echo" HTML-TEXT!  S" li" HTML-</',
        '        S" li" HTML-< HTML->  S" /hello/:name - Greeting" HTML-TEXT!  S" li" HTML-</',
        '    S" ul" HTML-</',
        ';',
        '',
        ': HANDLE-HOME  ( -- )',
        '    200 RESP-STATUS',
        '    S" text/html" RESP-CONTENT-TYPE',
        '    HTML-OUTPUT-RESET',
        "    S\" Akashic Web\" ['] _DEMO-HOME-BODY TPL-PAGE",
        '    HTML-OUTPUT-RESULT RESP-BODY',
        '    RESP-SEND ;',
        '',
        r'\ --- About page ---',
        ': _DEMO-ABOUT-BODY  ( -- )',
        '    S" h1" HTML-< HTML->  S" About" HTML-TEXT!  S" h1" HTML-</',
        '    S" p" HTML-< HTML->',
        '        S" Akashic is a Forth library suite for Megapad-64." HTML-TEXT!',
        '    S" p" HTML-</',
        '    S" p" HTML-< HTML->',
        '        S" The web framework includes: request, response," HTML-TEXT!',
        '    S" p" HTML-</',
        '    S" p" HTML-< HTML->',
        '        S" router, server, template, and middleware." HTML-TEXT!',
        '    S" p" HTML-</',
        ';',
        '',
        ': HANDLE-ABOUT  ( -- )',
        '    200 RESP-STATUS',
        '    S" text/html" RESP-CONTENT-TYPE',
        '    HTML-OUTPUT-RESET',
        "    S\" About Akashic\" ['] _DEMO-ABOUT-BODY TPL-PAGE",
        '    HTML-OUTPUT-RESULT RESP-BODY',
        '    RESP-SEND ;',
        '',
        r'\ --- JSON status endpoint (uses pre-built byte array) ---',
        ': HANDLE-STATUS  ( -- )',
        '    200 RESP-STATUS',
        '    S" application/json" RESP-CONTENT-TYPE',
        '    _DEMO-JSON _DEMO-JSON-LEN RESP-BODY',
        '    RESP-SEND ;',
        '',
        r'\ --- POST echo endpoint ---',
        ': HANDLE-ECHO  ( -- )',
        '    200 RESP-STATUS',
        '    S" application/json" RESP-CONTENT-TYPE',
        '    REQ-BODY RESP-BODY',
        '    RESP-SEND ;',
        '',
        r'\ --- Parameterised greeting (uses pre-built template) ---',
        ': HANDLE-HELLO  ( -- )',
        '    200 RESP-STATUS',
        '    S" text/html" RESP-CONTENT-TYPE',
        '    TPL-VAR-CLEAR',
        '    S" name" ROUTE-PARAM S" name" TPL-VAR!',
        '    _DEMO-HELLO-TPL _DEMO-HELLO-TPL-LEN TPL-EXPAND',
        '    RESP-BODY',
        '    RESP-SEND ;',
        '',
        r'\ ===========================',
        r'\  Route registration',
        r'\ ===========================',
        '',
        ': SETUP-ROUTES  ( -- )',
        '    ROUTE-CLEAR',
        "    S\" GET\"  S\" /\"            ['] HANDLE-HOME   ROUTE",
        "    S\" GET\"  S\" /about\"       ['] HANDLE-ABOUT  ROUTE",
        "    S\" GET\"  S\" /api/status\"  ['] HANDLE-STATUS ROUTE",
        "    S\" POST\" S\" /api/echo\"    ['] HANDLE-ECHO   ROUTE",
        "    S\" GET\"  S\" /hello/:name\" ['] HANDLE-HELLO  ROUTE",
        ';',
        'SETUP-ROUTES',
        '',
        r'\ ===========================',
        r'\  Middleware setup',
        r'\ ===========================',
        '',
        'MW-CLEAR',
        "' MW-CORS MW-USE",
        "' MW-LOG  MW-USE",
        "' MW-RUN SRV-SET-DISPATCH",
        '',
        r'\ ===========================',
        r'\  Inline server with debug',
        r'\ ===========================',
        '',
        r'\ We redefine SERVE itself so our debug loop is called',
        r'\ Also redefine SRV-HANDLE with debug output',
        ': SRV-HANDLE  ( sd -- )',
        '    DUP _SRV-CONN-SD !',
        '    REQ-CLEAR',
        '    RESP-CLEAR',
        '    DUP RESP-SET-SD',
        r'    \ poll-then-recv loop (RECV is non-blocking)',
        '    0',
        '    BEGIN',
        '        _SRV-POLL',
        '        OVER _SRV-RECV-BUF SRV-MAX-REQUEST _SRV-RECV',
        '        DUP 0> IF',
        '            _SRV-RECV-LEN ! DROP TRUE',
        '        ELSE',
        '            DROP 1+ DUP 100 >= IF',
        '                DROP 0 _SRV-RECV-LEN ! TRUE',
        '            ELSE _SRV-IDLE FALSE THEN',
        '        THEN',
        '    UNTIL',
        '    ." [DBG] RECV=" _SRV-RECV-LEN @ DUP . CR',
        '    1 < IF',
        '        ." [DBG] no data, closing" CR',
        '        DROP _SRV-CONN-SD @ _SRV-CLOSE EXIT',
        '    THEN',
        '    _SRV-RECV-BUF _SRV-RECV-LEN @ REQ-PARSE',
        '    ." [DBG] REQ-OK?=" REQ-OK? . CR',
        '    REQ-OK? 0= IF',
        '        ." [DBG] bad request" CR',
        '        400 RESP-ERROR',
        '        DROP _SRV-CONN-SD @ _SRV-CLOSE EXIT',
        '    THEN',
        '    ." [DBG] method=" REQ-METHOD TYPE',
        '    ."  path=" REQ-PATH TYPE CR',
        '    _SRV-DISPATCH-XT @ CATCH',
        '    IF',
        '        ." [DBG] dispatch threw!" CR',
        '        RESP-CLEAR 500 RESP-ERROR',
        '    THEN',
        '    ." [DBG] resp-code=" _RESP-CODE @ . CR',
        '    DROP _SRV-CONN-SD @ _SRV-CLOSE ;',
        '',
        ': SERVE  ( port -- )',
        '    SRV-INIT',
        '    SRV-OK? 0= IF ." [DBG] SRV-INIT failed" CR EXIT THEN',
        '    ." [DBG] SRV-LOOP enter, sd=" _SRV-SD @ . CR',
        '    BEGIN',
        '        _SRV-RUNNING @ 0<>',
        '    WHILE',
        '        _SRV-POLL',
        '        _SRV-SD @ _SRV-ACCEPT',
        '        DUP -1 <> IF',
        '            ." [DBG] ACCEPT=" DUP . CR',
        '            SRV-HANDLE',
        '            ." [DBG] HANDLE done" CR',
        '        ELSE',
        '            DROP',
        '        THEN',
        '        _SRV-IDLE',
        '    REPEAT',
        '    SRV-CLEANUP ;',
        '',
        r'\ ===========================',
        r'\  Start server',
        r'\ ===========================',
        '',
        f'." [LIVE] Starting Akashic Web on port {port} ..." CR',
        f'{port} SERVE',
    ]

    return lines

# ---------------------------------------------------------------------------
#  Build snapshot (BIOS + KDOS + all libs, no TAP needed yet)
# ---------------------------------------------------------------------------

def build_snapshot():
    """Compile BIOS + KDOS + library files.  Returns (mem, cpu_state, ext_mem)."""
    print("[*] Building snapshot: BIOS + KDOS + web framework ...")
    t0 = time.time()

    bios_code = _load_bios()

    # Collect all Forth source
    all_lines = _load_forth_lines(KDOS_PATH) + ["ENTER-USERLAND"]
    for path in LIB_FILES:
        all_lines.extend(_load_forth_lines(path))

    sys_obj = MegapadSystem(ram_size=1024 * 1024, ext_mem_size=16 * (1 << 20))
    buf = capture_uart(sys_obj)
    sys_obj.load_binary(0, bios_code)
    sys_obj.boot()

    payload = "\n".join(all_lines) + "\n"
    data = payload.encode()
    pos = 0
    steps = 0
    mx = 800_000_000

    while steps < mx:
        if sys_obj.cpu.halted:
            break
        if sys_obj.cpu.idle and not sys_obj.uart.has_rx_data:
            if pos < len(data):
                chunk = _next_line_chunk(data, pos)
                sys_obj.uart.inject_input(chunk)
                pos += len(chunk)
            else:
                break
            continue
        batch = sys_obj.run_batch(min(100_000, mx - steps))
        steps += max(batch, 1)

    text = uart_text(buf)
    errs = [l for l in text.strip().split('\n')
            if '?' in l and ('not found' in l.lower() or 'undefined' in l.lower())]
    if errs:
        print("[!] Compilation errors detected:")
        for ln in errs[-15:]:
            print(f"    {ln}")
    else:
        print("[*] No compilation errors detected.")

    snapshot = (bios_code,
                bytes(sys_obj.cpu.mem), save_cpu_state(sys_obj.cpu),
                bytes(sys_obj._ext_mem) if hasattr(sys_obj, '_ext_mem') else b'')
    elapsed = time.time() - t0
    print(f"[*] Snapshot ready.  {steps:,} steps in {elapsed:.1f}s")
    return snapshot


# ---------------------------------------------------------------------------
#  Run with TAP
# ---------------------------------------------------------------------------

def run_server(snapshot, keep_alive=True, auto_test=True):
    """Restore snapshot, attach TAP, inject demo app, run SERVE."""
    bios_code, mem_bytes, cpu_state, ext_mem = snapshot

    if not tap_available(TAP_NAME):
        print(f"[!] TAP device '{TAP_NAME}' not available.")
        print("    Set up with:")
        print(f"      sudo ip tuntap add dev {TAP_NAME} mode tap user $USER")
        print(f"      sudo ip addr add {HOST_IP}/24 dev {TAP_NAME}")
        print(f"      sudo ip link set {TAP_NAME} up")
        sys.exit(1)

    print(f"\n[*] Attaching TAP backend: {TAP_NAME}")
    backend = TAPBackend(tap_name=TAP_NAME)
    sys_obj = MegapadSystem(ram_size=1024 * 1024, ext_mem_size=16 * (1 << 20),
                            nic_backend=backend)
    buf = capture_uart(sys_obj)

    # Boot-to-idle so the C++ accelerator wires up MMIO routing
    sys_obj.load_binary(0, bios_code)
    sys_obj.boot()
    for _ in range(5_000_000):
        if sys_obj.cpu.idle and not sys_obj.uart.has_rx_data:
            break
        sys_obj.run_batch(10_000)

    # Restore memory + CPU from snapshot
    sys_obj.cpu.mem[:len(mem_bytes)] = mem_bytes
    if ext_mem and hasattr(sys_obj, '_ext_mem'):
        sys_obj._ext_mem[:len(ext_mem)] = ext_mem
    restore_cpu_state(sys_obj.cpu, cpu_state)
    buf.clear()  # discard boot banner

    # Build injection payload: IP config + demo app
    ip_parts = EMU_IP.split(".")
    gw_parts = HOST_IP.split(".")
    ip_config = [
        f"{ip_parts[0]} {ip_parts[1]} {ip_parts[2]} {ip_parts[3]} IP-SET",
        f"{gw_parts[0]} {gw_parts[1]} {gw_parts[2]} {gw_parts[3]} GW-IP IP!",
        "255 255 255 0 NET-MASK IP!",
    ]

    demo_lines = build_demo_app(PORT)
    all_inject = ip_config + demo_lines
    payload = "\n".join(all_inject) + "\n"
    data = payload.encode()
    pos = 0

    print(f"[*] Injecting IP config ({EMU_IP}) + demo app ({len(demo_lines)} lines)")
    print(f"[*] Server will listen on {EMU_IP}:{PORT}")

    # Hook NIC frame callbacks for debug logging
    _rx_count = [0]
    _tx_count = [0]

    # --- TX hook: wrap backend.send ---
    _orig_send = backend.send
    def _debug_send(frame: bytes) -> bool:
        _tx_count[0] += 1
        eth_type = int.from_bytes(frame[12:14], 'big') if len(frame) >= 14 else 0
        label = {0x0806: 'ARP', 0x0800: 'IPv4'}.get(eth_type, f'0x{eth_type:04x}')
        if _tx_count[0] <= 20 or _tx_count[0] % 50 == 0:
            print(f"  [NIC TX #{_tx_count[0]}] {len(frame)}B {label}")
        return _orig_send(frame)
    backend.send = _debug_send

    # --- RX hook: wrap on_rx_frame (set by MegapadSystem constructor) ---
    _orig_on_rx = backend.on_rx_frame   # nic_inject_frame lambda
    def _debug_rx(frame: bytes):
        _rx_count[0] += 1
        eth_type = int.from_bytes(frame[12:14], 'big') if len(frame) >= 14 else 0
        label = {0x0806: 'ARP', 0x0800: 'IPv4'}.get(eth_type, f'0x{eth_type:04x}')
        proto = ''
        if eth_type == 0x0800 and len(frame) >= 24:
            ip_proto = frame[23]
            proto = {1: ' ICMP', 6: ' TCP', 17: ' UDP'}.get(ip_proto, f' proto={ip_proto}')
            if ip_proto == 6 and len(frame) >= 34 + 14:
                dst_port = int.from_bytes(frame[36:38], 'big')
                src_port = int.from_bytes(frame[34:36], 'big')
                flags = frame[47] if len(frame) > 47 else 0
                flag_str = ''
                if flags & 0x02: flag_str += 'SYN '
                if flags & 0x10: flag_str += 'ACK '
                if flags & 0x01: flag_str += 'FIN '
                if flags & 0x04: flag_str += 'RST '
                if flags & 0x08: flag_str += 'PSH '
                proto += f' {src_port}->{dst_port} [{flag_str.strip()}]'
        if _rx_count[0] <= 30 or _rx_count[0] % 50 == 0:
            print(f"  [NIC RX #{_rx_count[0]}] {len(frame)}B {label}{proto}")
        if _orig_on_rx:
            _orig_on_rx(frame)
    backend.on_rx_frame = _debug_rx

    # Shutdown flag
    shutdown = threading.Event()
    auto_done = threading.Event()

    def on_sigint(sig, frame):
        print("\n[*] Caught Ctrl+C — shutting down ...")
        shutdown.set()

    signal.signal(signal.SIGINT, on_sigint)

    # --- Emulator loop ---
    steps = 0
    t0 = time.time()
    server_ready = False
    idle_polls = 0
    last_uart_len = 0          # track UART output for live streaming
    last_status_time = 0.0     # periodic status prints

    try:
        while not shutdown.is_set():
            if sys_obj.cpu.halted:
                print("[*] CPU halted.")
                break

            if sys_obj.cpu.idle:
                # Feed pending UART input
                if not sys_obj.uart.has_rx_data and pos < len(data):
                    chunk = _next_line_chunk(data, pos)
                    sys_obj.uart.inject_input(chunk)
                    pos += len(chunk)
                    idle_polls = 0
                elif sys_obj._any_nic_rx():
                    idle_polls = 0
                else:
                    idle_polls += 1

                # Once server is ready, sleep longer to reduce CPU usage
                if server_ready:
                    time.sleep(0.02)
                else:
                    time.sleep(0.005)

                sys_obj.cpu.idle = False

                # Stream new UART output lines while server is running
                if server_ready and len(buf) > last_uart_len:
                    new_text = "".join(
                        chr(b) if (0x20 <= b < 0x7F or b in (10, 13, 9)) else ""
                        for b in buf[last_uart_len:]
                    )
                    last_uart_len = len(buf)
                    for ln in new_text.split('\n'):
                        ln = ln.strip()
                        if ln and ln != 'ok' and not ln.startswith('>'):
                            print(f"  [UART] {ln}")

                # Periodic status when idle
                now = time.time()
                if server_ready and now - last_status_time > 15.0:
                    last_status_time = now
                    elapsed = now - t0
                    print(f"  [STATUS] {elapsed:.0f}s  steps={steps:,}  "
                          f"NIC rx={_rx_count[0]} tx={_tx_count[0]}  "
                          f"idle_polls={idle_polls}")

                # Check if server has started
                if not server_ready:
                    text = uart_text(buf)
                    if "Listening on" in text or "[LIVE]" in text:
                        server_ready = True
                        last_uart_len = len(buf)   # don't replay boot output
                        last_status_time = time.time()
                        elapsed = time.time() - t0
                        print(f"[*] Server is READY  ({elapsed:.1f}s boot time)")
                        print(f"[*] Browse to: http://{EMU_IP}:{PORT}/")
                        print(f"[*] TAP link_up: {backend.link_up}")
                        if keep_alive:
                            print(f"[*] Press Ctrl+C to stop.\n")

                        if auto_test:
                            # Run automated tests in a background thread
                            def _run_and_signal():
                                run_auto_tests()
                                auto_done.set()
                            t = threading.Thread(target=_run_and_signal,
                                                 daemon=True)
                            t.start()
                        elif not keep_alive:
                            break

                # If auto-only mode: exit once tests finish
                if not keep_alive and auto_done.is_set():
                    # Let the emulator process any remaining frames
                    time.sleep(0.5)
                    break

                continue

            batch = sys_obj.run_batch(min(100_000, 1_000_000_000))
            steps += max(batch, 1)

    finally:
        elapsed = time.time() - t0
        print(f"\n[*] Shutting down after {steps:,} steps, {elapsed:.1f}s")
        print(f"[*] NIC stats: rx_frames={_rx_count[0]}  tx_frames={_tx_count[0]}  "
              f"rx_bytes={backend.rx_bytes}  tx_bytes={backend.tx_bytes}")
        try:
            sys_obj.nic.stop()
        except Exception:
            pass

    # Print last UART output
    text = uart_text(buf)
    if text:
        lines = text.strip().split('\n')
        print(f"\n[*] Last UART lines ({min(30, len(lines))} of {len(lines)}):")
        for ln in lines[-30:]:
            print(f"    {ln}")


# ---------------------------------------------------------------------------
#  Automated HTTP tests from Python side
# ---------------------------------------------------------------------------

def http_get(path: str, timeout: float = 5.0) -> tuple[int, dict, str]:
    """Send a raw HTTP GET to the emulator and return (status, headers, body)."""
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.settimeout(timeout)
    try:
        s.connect((EMU_IP, PORT))
        req = f"GET {path} HTTP/1.1\r\nHost: {EMU_IP}:{PORT}\r\nConnection: close\r\n\r\n"
        s.sendall(req.encode())

        # Read response
        chunks = []
        while True:
            try:
                data = s.recv(4096)
                if not data:
                    break
                chunks.append(data)
            except socket.timeout:
                break

        raw = b''.join(chunks)
        text = raw.decode('utf-8', errors='replace')

        # Parse status
        first_line = text.split('\r\n', 1)[0]
        status = int(first_line.split(' ', 2)[1]) if ' ' in first_line else 0

        # Parse headers + body
        if '\r\n\r\n' in text:
            hdr_part, body = text.split('\r\n\r\n', 1)
        else:
            hdr_part, body = text, ''

        headers = {}
        for line in hdr_part.split('\r\n')[1:]:
            if ':' in line:
                k, v = line.split(':', 1)
                headers[k.strip().lower()] = v.strip()

        return (status, headers, body)

    except Exception as e:
        return (0, {}, f"ERROR: {e}")
    finally:
        s.close()


def http_post(path: str, body: str, content_type: str = "application/json",
              timeout: float = 5.0) -> tuple[int, dict, str]:
    """Send a raw HTTP POST and return (status, headers, body)."""
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.settimeout(timeout)
    try:
        s.connect((EMU_IP, PORT))
        req = (f"POST {path} HTTP/1.1\r\n"
               f"Host: {EMU_IP}:{PORT}\r\n"
               f"Content-Type: {content_type}\r\n"
               f"Content-Length: {len(body)}\r\n"
               f"Connection: close\r\n"
               f"\r\n"
               f"{body}")
        s.sendall(req.encode())

        chunks = []
        while True:
            try:
                data = s.recv(4096)
                if not data:
                    break
                chunks.append(data)
            except socket.timeout:
                break

        raw = b''.join(chunks)
        text = raw.decode('utf-8', errors='replace')

        first_line = text.split('\r\n', 1)[0]
        status = int(first_line.split(' ', 2)[1]) if ' ' in first_line else 0

        if '\r\n\r\n' in text:
            hdr_part, resp_body = text.split('\r\n\r\n', 1)
        else:
            hdr_part, resp_body = text, ''

        headers = {}
        for line in hdr_part.split('\r\n')[1:]:
            if ':' in line:
                k, v = line.split(':', 1)
                headers[k.strip().lower()] = v.strip()

        return (status, headers, resp_body)

    except Exception as e:
        return (0, {}, f"ERROR: {e}")
    finally:
        s.close()


def run_auto_tests():
    """Run automated HTTP tests against the live server."""
    # Give the server a moment to settle
    time.sleep(1.0)

    print("=" * 60)
    print("  Automated Integration Tests")
    print("=" * 60)

    passed = 0
    failed = 0
    tests = []

    def check(name, condition, detail=""):
        nonlocal passed, failed
        if condition:
            passed += 1
            tests.append(("PASS", name))
            print(f"  [PASS] {name}")
        else:
            failed += 1
            tests.append(("FAIL", name))
            print(f"  [FAIL] {name}{' — ' + detail if detail else ''}")

    # --- Test 1: GET / ---
    print("\n  Testing GET / ...")
    status, hdrs, body = http_get("/")
    check("GET / — status 200", status == 200, f"got {status}")
    check("GET / — has HTML",
          "<h1>" in body.lower() or "welcome" in body.lower(),
          f"body[:200]={body[:200]}")
    check("GET / — content-type",
          "text/html" in hdrs.get("content-type", ""),
          f"got {hdrs.get('content-type', 'missing')}")

    # --- Test 2: GET /about ---
    time.sleep(0.3)
    print("\n  Testing GET /about ...")
    status, hdrs, body = http_get("/about")
    check("GET /about — status 200", status == 200, f"got {status}")
    check("GET /about — has About",
          "about" in body.lower(),
          f"body[:200]={body[:200]}")

    # --- Test 3: GET /api/status ---
    time.sleep(0.3)
    print("\n  Testing GET /api/status ...")
    status, hdrs, body = http_get("/api/status")
    check("GET /api/status — status 200", status == 200, f"got {status}")
    check("GET /api/status — JSON body",
          '"status"' in body or '"ok"' in body,
          f"body={body[:200]}")
    check("GET /api/status — content-type json",
          "application/json" in hdrs.get("content-type", ""),
          f"got {hdrs.get('content-type', 'missing')}")

    # --- Test 4: POST /api/echo ---
    time.sleep(0.3)
    print("\n  Testing POST /api/echo ...")
    echo_body = '{"message":"hello from python"}'
    status, hdrs, body = http_post("/api/echo", echo_body)
    check("POST /api/echo — status 200", status == 200, f"got {status}")
    check("POST /api/echo — echoes body",
          "hello from python" in body,
          f"body={body[:200]}")

    # --- Test 5: GET /hello/:name ---
    time.sleep(0.3)
    print("\n  Testing GET /hello/World ...")
    status, hdrs, body = http_get("/hello/World")
    check("GET /hello/World — status 200", status == 200, f"got {status}")
    check("GET /hello/World — has greeting",
          "World" in body,
          f"body={body[:200]}")

    # --- Test 6: CORS headers ---
    time.sleep(0.3)
    print("\n  Testing CORS headers ...")
    status, hdrs, body = http_get("/api/status")
    has_cors = ("access-control-allow-origin" in hdrs
                or "access-control" in str(hdrs).lower())
    check("CORS headers present", has_cors,
          f"headers={list(hdrs.keys())}")

    # --- Test 7: 404 for unknown route ---
    time.sleep(0.3)
    print("\n  Testing GET /nonexistent ...")
    status, hdrs, body = http_get("/nonexistent")
    check("GET /nonexistent — status 404", status == 404, f"got {status}")

    # --- Summary ---
    print(f"\n{'=' * 60}")
    print(f"  Results: {passed} passed, {failed} failed, {passed + failed} total")
    print(f"{'=' * 60}\n")

    if failed > 0:
        print("  Failed tests:")
        for result, name in tests:
            if result == "FAIL":
                print(f"    - {name}")
        print()


# ---------------------------------------------------------------------------
#  Main
# ---------------------------------------------------------------------------

def main():
    parser = argparse.ArgumentParser(description="Live Akashic web server over TAP")
    parser.add_argument("--auto-only", action="store_true",
                        help="Run auto-tests then exit (don't keep server alive)")
    parser.add_argument("--serve-only", action="store_true",
                        help="Start server only (no auto-tests)")
    args = parser.parse_args()

    keep_alive = not args.auto_only
    auto_test = not args.serve_only

    print(f"[*] Akashic Live Web Test")
    print(f"[*] TAP: {TAP_NAME}  Host: {HOST_IP}  Emu: {EMU_IP}  Port: {PORT}")
    print()

    snapshot = build_snapshot()
    run_server(snapshot, keep_alive=keep_alive, auto_test=auto_test)


if __name__ == "__main__":
    main()

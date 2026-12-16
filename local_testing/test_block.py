#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Test suite for Akashic block.f (akashic/store/block.f).

Tests:
  - Constants (BLK-MAX-TXS, BLK-HDR-SIZE, BLK-PROOF-MAX, CHAIN-HISTORY,
               BLK-STRUCT-SIZE, ST-SNAPSHOT-SIZE)
  - BLK-INIT (zeroes struct, sets version)
  - Setters / getters (height, prev_hash, timestamp, proof, version)
  - BLK-ADD-TX (add txs, count increments, retrieval via BLK-TX@)
  - BLK-FINALIZE (produces tx root + state root, leaves the state as it was)
  - BLK-HASH (non-zero, deterministic, changes when header changes)
  - BLK-VERIFY (full non-destructive validation)
  - BLK-ENCODE / BLK-DECODE (round-trip header fields)
  - ST-SNAPSHOT / ST-RESTORE (save/restore state)
  - CHAIN-INIT (genesis block, height=0)
  - CHAIN-APPEND (validate and apply)
  - CHAIN-HEIGHT / CHAIN-HEAD / CHAIN-BLOCK@
"""
import hashlib, os, sys, time

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
ROOT_DIR   = os.path.abspath(os.path.join(SCRIPT_DIR, ".."))
EMU_DIR    = os.environ.get(
    "MEGAPAD_ROOT", os.path.abspath(os.path.join(ROOT_DIR, "..", "megapad"))
)

# Dependency file paths (in load order)

sys.path.insert(0, EMU_DIR)
from asm import assemble
from emulator.system import MegapadSystem
from forth_snapshot import KDOS_DIAGNOSTICS, _run_input, program_output, run_file_tests, transcript_checks, module_source_lines

BIOS_PATH = os.path.join(EMU_DIR, "bios.asm")
KDOS_PATH = os.path.join(EMU_DIR, "kdos.f")

# BLK-FINALIZE and BLK-VERIFY snapshot the state into one 4.7 MB buffer
# they share, and test_snapshot_restore takes a second of its own.  KDOS
# gives ALLOCATE and XMEM-ALLOT half of extended memory, so 16 MiB held
# only one of them ("Ext mem overflow"); 32 MiB leaves 16 MiB for both,
# the state's pages and its tree.
EXT_MEM_SIZE = 32 << 20


def _load_errors(text, lines):
    """The lines KDOS printed while loading LINES that report a refused line.

    The echo of the source is dropped first, since the source itself names
    some of these messages.
    """
    printed = program_output(text, lines)
    return [line.strip() for line in printed.split('\n')
            if ('?' in line and 'not found' in line.lower())
            or 'dictionary full' in line.lower()
            or any(item in line for item in KDOS_DIAGNOSTICS)]

# ── Emulator helpers ──

_snapshot = None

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
            if s.startswith('REQUIRE '):
                continue
            if s.startswith('PROVIDED '):
                continue
            lines.append(line)
        return lines

def capture_uart(sys_obj):
    buf = bytearray()
    sys_obj.uart.on_tx = buf.append
    return buf

def uart_text(buf):
    return "".join(
        chr(b) if (0x20 <= b < 0x7F or b in (10, 13, 9)) else ""
        for b in buf)

def save_cpu_state(cpu):
    return {k: getattr(cpu, k) for k in
            ['psel','xsel','spsel','dssel','ds_floor','ds_top','rs_floor','rs_top','stk_status','pc','flag_z','flag_c','flag_n','flag_v',
             'flag_p','flag_g','flag_i','flag_s','d_reg','q_out','t_reg',
             'ivt_base','ivec_id','trap_addr','halted','idle','cycle_count',
             '_ext_modifier']} | {'regs': list(cpu.regs)}

def restore_cpu_state(cpu, state):
    cpu.regs[:] = state['regs']
    for k, v in state.items():
        if k != 'regs':
            setattr(cpu, k, v)

def build_snapshot():
    global _snapshot
    if _snapshot: return _snapshot
    print("[*] Building snapshot: BIOS + KDOS + all block.f dependencies ...")
    t0 = time.time()
    bios_code   = _load_bios()
    kdos_lines  = _load_forth_lines(KDOS_PATH)

    dep_lines = module_source_lines((
        "concurrency/event.f",
        "concurrency/semaphore.f",
        "concurrency/guard.f",
        "math/fp16.f",
        "math/crypto-acc.f",
        "math/sha512.f",
        "math/field.f",
        "math/sha3.f",
        "math/random.f",
        "math/ed25519.f",
        "math/sphincs-plus.f",
        "cbor/cbor.f",
        "utils/fmt.f",
        "math/merkle.f",
        "store/tx.f",
        "store/smt.f",
        "store/state.f",
        "store/block.f",
    ))

    helpers = [
        'CREATE _TB 512 ALLOT  VARIABLE _TL',
        ': TR  0 _TL ! ;',
        ': TC  ( c -- ) _TB _TL @ + C!  1 _TL +! ;',
        ': TA  ( -- addr u ) _TB _TL @ ;',
        ': .HEX  ( addr n -- ) FMT-.HEX ;',
    ]

    sys_obj = MegapadSystem(ram_size=1024*1024, ext_mem_size=EXT_MEM_SIZE)
    buf = capture_uart(sys_obj)
    sys_obj.load_binary(0, bios_code)
    sys_obj.boot()

    all_lines = (kdos_lines + ["ENTER-USERLAND"]
                 + dep_lines
                 + helpers)
    payload = "\n".join(all_lines) + "\n"
    steps = _run_input(sys_obj, payload.encode(), 800_000_000, buf)
    text = uart_text(buf)
    errors = _load_errors(text, all_lines)
    if errors:
        tail = "\n".join(text.strip().split('\n')[-30:])
        raise AssertionError(
            f"{len(errors)} line(s) failed to load:\n" + "\n".join(errors[-10:])
            + "\n--- transcript tail ---\n" + tail)
    _snapshot = (bios_code, bytes(sys_obj.cpu.mem), save_cpu_state(sys_obj.cpu),
                 bytes(sys_obj._ext_mem))
    print(f"[*] Snapshot ready.  {steps:,} steps in {time.time()-t0:.1f}s")
    return _snapshot

def run_forth(lines, max_steps=800_000_000):
    if _snapshot is None:
        build_snapshot()
    bios_code, mem_bytes, cpu_state, ext_mem_bytes = _snapshot
    sys_obj = MegapadSystem(ram_size=1024*1024, ext_mem_size=EXT_MEM_SIZE)
    buf = capture_uart(sys_obj)
    sys_obj.load_binary(0, bios_code)
    sys_obj.boot()
    for _ in range(5_000_000):
        if sys_obj.cpu.idle and not sys_obj.uart.has_rx_data:
            break
        sys_obj.run_batch(10_000)
    sys_obj.cpu.mem[:len(mem_bytes)] = mem_bytes
    sys_obj._ext_mem[:len(ext_mem_bytes)] = ext_mem_bytes
    restore_cpu_state(sys_obj.cpu, cpu_state)
    buf.clear()
    payload = "\n".join(lines) + "\nBYE\n"
    _run_input(sys_obj, payload.encode(), max_steps, buf)
    return uart_text(buf)

# ── Test framework ──

# The checks read only what the program printed, and fail their test when a
# check fails or KDOS reports a failed line (forth_snapshot.transcript_checks).
check, check_fn, _ = transcript_checks(run_forth)


# ── Forth helpers ──

def create_hex_buf(var_name, hex_str):
    bs = bytes.fromhex(hex_str)
    n = len(bs)
    lines = [f'CREATE {var_name} {n} ALLOT']
    for i, b in enumerate(bs):
        lines.append(f'{b} {var_name} {i} + C!')
    return lines

# ── Test vector keys (from RFC 8032 TV1 & TV2) ──

TV1_SEED = "9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60"
TV1_PUB  = "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a"

TV2_SEED = "4ccd089b28ff96da9db6c346ec114e0f5b8a319f35aba624da8cf6ed4fb8a6fb"
TV2_PUB  = "3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c"

TV3_SEED = "c5aa8df43f9f837bedb7442f31dcb7b166d38535076f094b85ce3a2e0b4458f7"
TV3_PUB  = "fc51cd8e6218a1a38da47ed00230f0580816ed13ba3303ac5deb911548908025"


def _ed25519_private(seed_hex):
    """The 64 bytes ED25519-KEYGEN writes as a seed's private key: SHA-512
    of the seed, its first half clamped into the secret scalar (RFC 8032
    section 5.1.5), its second half kept as the signing prefix."""
    digest = bytearray(hashlib.sha512(bytes.fromhex(seed_hex)).digest())
    digest[0] &= 0xF8
    digest[31] &= 0x3F
    digest[31] |= 0x40
    return digest.hex()


def _key_pair(n, seed_hex, pub_hex):
    """Key pair n from an RFC 8032 vector, and the address of its public key."""
    return (create_hex_buf(f'_PUB{n}', pub_hex)
            + create_hex_buf(f'_PRIV{n}', _ed25519_private(seed_hex))
            + [f'CREATE _ADDR{n} 32 ALLOT', f'_PUB{n} _ADDR{n} ST-ADDR-FROM-KEY'])


def _key_preamble():
    """Three key pairs and their addresses, then the state initialized.

    The pairs are RFC 8032's vectors 1 to 3, written as ED25519-KEYGEN
    writes them rather than derived by it: test_ed25519 checks that
    derivation, and signing with it, on these same vectors. A derivation
    costs about 54M emulator steps, which the two-block case cannot spare
    within its budget.
    """
    return (_key_pair(1, TV1_SEED, TV1_PUB)
            + _key_pair(2, TV2_SEED, TV2_PUB)
            + _key_pair(3, TV3_SEED, TV3_PUB)
            + ['ST-INIT'])


def _make_tx_lines(tx_var, sender_pub, sender_priv, recip_pub, amount, nonce):
    """Return Forth lines that CREATE, init, populate, and sign a tx buffer."""
    return [
        f'CREATE {tx_var} TX-BUF-SIZE ALLOT',
        f'{tx_var} TX-INIT',
        f'{sender_pub} {tx_var} TX-SET-FROM',
        f'{recip_pub} {tx_var} TX-SET-TO',
        f'{amount} {tx_var} TX-SET-AMOUNT',
        f'{nonce} {tx_var} TX-SET-NONCE',
        f'{tx_var} {sender_priv} {sender_pub} TX-SIGN',
    ]


def _blk_preamble():
    """Keygen + state init + create block buffer."""
    return _key_preamble() + [
        'CREATE _BK BLK-STRUCT-SIZE ALLOT',
        '_BK BLK-INIT',
    ]


def _funded_state():
    """Keygen + state init with account1 having 10000 balance."""
    return _key_preamble() + [
        '_ADDR1 10000 ST-CREATE DROP',
    ]


def _funded_blk():
    """Funded state + block buffer."""
    return _funded_state() + [
        'CREATE _BK BLK-STRUCT-SIZE ALLOT',
        '_BK BLK-INIT',
    ]


# =================================================================
#  Tests
# =================================================================

def test_compile():
    print("\n=== Compile check ===")
    check("Module loaded", ['1 2 + .'], "3")


def test_constants():
    print("\n=== Constants ===")
    check("BLK-MAX-TXS",     ['BLK-MAX-TXS .'],     "256")
    check("BLK-HDR-SIZE",    ['BLK-HDR-SIZE .'],     "248")
    check("BLK-PROOF-MAX",   ['BLK-PROOF-MAX .'],    "128")
    check("CHAIN-HISTORY",   ['CHAIN-HISTORY .'],     "256")
    check("BLK-STRUCT-SIZE", ['BLK-STRUCT-SIZE .'],   "2304")
    check_fn("ST-SNAPSHOT-SIZE", ['ST-SNAPSHOT-SIZE .'],
             lambda out: any(s.isdigit() and int(s) > 0
                            for s in out.replace('\n', ' ').split()),
             "ST-SNAPSHOT-SIZE should be positive")


def test_init():
    print("\n=== BLK-INIT ===")
    lines = [
        f'CREATE _BK BLK-STRUCT-SIZE ALLOT',
        '_BK BLK-INIT',
        '_BK BLK-VERSION@ .',
    ]
    check("version is 1", lines, "1")

    lines2 = [
        f'CREATE _BK BLK-STRUCT-SIZE ALLOT',
        '_BK BLK-INIT',
        '_BK BLK-HEIGHT@ .',
    ]
    check("height is 0", lines2, "0")

    lines3 = [
        f'CREATE _BK BLK-STRUCT-SIZE ALLOT',
        '_BK BLK-INIT',
        '_BK BLK-TX-COUNT@ .',
    ]
    check("tx count is 0", lines3, "0")

    lines4 = [
        f'CREATE _BK BLK-STRUCT-SIZE ALLOT',
        '_BK BLK-INIT',
        '_BK BLK-TIME@ .',
    ]
    check("timestamp is 0", lines4, "0")


def test_setters():
    print("\n=== Setters / Getters ===")
    # Height
    check("set/get height", [
        f'CREATE _BK BLK-STRUCT-SIZE ALLOT',
        '_BK BLK-INIT',
        '42 _BK BLK-SET-HEIGHT',
        '_BK BLK-HEIGHT@ .',
    ], "42")

    # Timestamp
    check("set/get timestamp", [
        f'CREATE _BK BLK-STRUCT-SIZE ALLOT',
        '_BK BLK-INIT',
        '1700000000 _BK BLK-SET-TIME',
        '_BK BLK-TIME@ .',
    ], "1700000000")

    # Prev hash — set 32 bytes, check first byte
    check("set/get prev_hash", [
        f'CREATE _BK BLK-STRUCT-SIZE ALLOT',
        '_BK BLK-INIT',
        'CREATE _PH 32 ALLOT',
        '_PH 32 0 FILL',
        '171 _PH C!',
        '_PH _BK BLK-SET-PREV',
        '_BK BLK-PREV-HASH@ C@ .',
    ], "171")

    # Proof
    check("set/get proof", [
        f'CREATE _BK BLK-STRUCT-SIZE ALLOT',
        '_BK BLK-INIT',
        'CREATE _PR 10 ALLOT',
        '_PR 10 0 FILL  99 _PR C!',
        '_PR 10 _BK BLK-SET-PROOF',
        '_BK BLK-PROOF@ . .',
    ], "10")

    # Proof too long rejected
    check("proof >128 rejected", [
        f'CREATE _BK BLK-STRUCT-SIZE ALLOT',
        '_BK BLK-INIT',
        'CREATE _PR 200 ALLOT',
        '_PR 200 _BK BLK-SET-PROOF',
        '_BK BLK-PROOF@ NIP .',
    ], "0")


def test_add_tx():
    print("\n=== BLK-ADD-TX ===")
    lines = _funded_blk() + _make_tx_lines(
        '_TX1', '_PUB1', '_PRIV1', '_PUB2', 100, 0
    ) + [
        '_TX1 _BK BLK-ADD-TX IF ." ADDOK" ELSE ." ADDFAIL" THEN',
        '_BK BLK-TX-COUNT@ .',
    ]
    check("add first tx", lines, "ADDOK")
    check("count is 1 after add", lines, "1")

    # Retrieve tx pointer
    lines2 = _funded_blk() + _make_tx_lines(
        '_TX1', '_PUB1', '_PRIV1', '_PUB2', 100, 0
    ) + [
        '_TX1 _BK BLK-ADD-TX DROP',
        '0 _BK BLK-TX@ _TX1 = IF ." PTROK" ELSE ." PTRFAIL" THEN',
    ]
    check("tx pointer matches", lines2, "PTROK")

    # Add two txs
    lines3 = _funded_blk() + _make_tx_lines(
        '_TX1', '_PUB1', '_PRIV1', '_PUB2', 100, 0
    ) + _make_tx_lines(
        '_TX2', '_PUB1', '_PRIV1', '_PUB2', 200, 1
    ) + [
        '_TX1 _BK BLK-ADD-TX DROP',
        '_TX2 _BK BLK-ADD-TX DROP',
        '_BK BLK-TX-COUNT@ .',
    ]
    check("count is 2 after two adds", lines3, "2")


def test_finalize():
    print("\n=== BLK-FINALIZE ===")
    # Finalize sets tx_root (non-zero with txs)
    lines = _funded_blk() + _make_tx_lines(
        '_TX1', '_PUB1', '_PRIV1', '_PUB2', 100, 0
    ) + [
        '_TX1 _BK BLK-ADD-TX DROP',
        # Set required header fields
        '1 _BK BLK-SET-HEIGHT',
        '1700000000 _BK BLK-SET-TIME',
        'CREATE _PH 32 ALLOT  _PH 32 0 FILL  _PH _BK BLK-SET-PREV',
        # Finalize
        '_BK BLK-FINALIZE',
        # Check tx_root not all zero
        ': _RUN-LOOP _BK BLK-TX-ROOT@ 32 0 DO DUP I + C@ OR LOOP ; _RUN-LOOP',
        'IF ." TXRNZ" ELSE ." TXRZ" THEN',
    ]
    check("tx root non-zero after finalize", lines, "TXRNZ")

    # State root non-zero
    lines2 = _funded_blk() + _make_tx_lines(
        '_TX1', '_PUB1', '_PRIV1', '_PUB2', 100, 0
    ) + [
        '_TX1 _BK BLK-ADD-TX DROP',
        '1 _BK BLK-SET-HEIGHT',
        '1700000000 _BK BLK-SET-TIME',
        'CREATE _PH 32 ALLOT  _PH 32 0 FILL  _PH _BK BLK-SET-PREV',
        '_BK BLK-FINALIZE',
        ': _RUN-LOOP _BK BLK-STATE-ROOT@ 32 0 DO DUP I + C@ OR LOOP ; _RUN-LOOP',
        'IF ." SRNZ" ELSE ." SRZ" THEN',
    ]
    check("state root non-zero after finalize", lines2, "SRNZ")

    # Finalize takes its state root from a tentative apply and gives the
    # state back; CHAIN-APPEND applies the block
    lines3 = _funded_blk() + _make_tx_lines(
        '_TX1', '_PUB1', '_PRIV1', '_PUB2', 100, 0
    ) + [
        '_TX1 _BK BLK-ADD-TX DROP',
        '1 _BK BLK-SET-HEIGHT',
        '1700000000 _BK BLK-SET-TIME',
        'CREATE _PH 32 ALLOT  _PH 32 0 FILL  _PH _BK BLK-SET-PREV',
        '_BK BLK-FINALIZE',
        ': _T ." bal1=" _ADDR1 ST-BALANCE@ .  ." bal2=" _ADDR2 ST-BALANCE@ .',
        '  ." nonce=" _ADDR1 ST-NONCE@ .  ." count=" ST-COUNT . ; _T',
    ]
    check("state unchanged after finalize", lines3,
          "bal1=10000 bal2=0 nonce=0 count=1 ")


def test_hash():
    print("\n=== BLK-HASH ===")
    # Each loop keeps a running value under the loop: the OR of the hash's
    # 32 bytes, or the OR of the two hashes' bytes XORed, which is zero only
    # when every byte matches.
    # Hash is non-zero
    lines = [
        f'CREATE _BK BLK-STRUCT-SIZE ALLOT',
        '_BK BLK-INIT',
        'CREATE _H 32 ALLOT',
        '_BK _H BLK-HASH',
        ': _RUN-LOOP 0 32 0 DO _H I + C@ OR LOOP ; _RUN-LOOP',
        'IF ." HNZ" ELSE ." HZ" THEN',
    ]
    check("hash is non-zero", lines, "HNZ")

    # Deterministic
    lines2 = [
        f'CREATE _BK BLK-STRUCT-SIZE ALLOT',
        '_BK BLK-INIT  42 _BK BLK-SET-HEIGHT',
        'CREATE _H1 32 ALLOT  CREATE _H2 32 ALLOT',
        '_BK _H1 BLK-HASH  _BK _H2 BLK-HASH',
        ': _RUN-LOOP 0 32 0 DO _H1 I + C@ _H2 I + C@ XOR OR LOOP ; _RUN-LOOP',
        'IF ." DIFF" ELSE ." SAME" THEN',
    ]
    check("hash is deterministic", lines2, "SAME")

    # Different height -> different hash
    lines3 = [
        f'CREATE _BK1 BLK-STRUCT-SIZE ALLOT  CREATE _BK2 BLK-STRUCT-SIZE ALLOT',
        '_BK1 BLK-INIT  1 _BK1 BLK-SET-HEIGHT',
        '_BK2 BLK-INIT  2 _BK2 BLK-SET-HEIGHT',
        'CREATE _H1 32 ALLOT  CREATE _H2 32 ALLOT',
        '_BK1 _H1 BLK-HASH  _BK2 _H2 BLK-HASH',
        ': _RUN-LOOP 0 32 0 DO _H1 I + C@ _H2 I + C@ XOR OR LOOP ; _RUN-LOOP',
        'IF ." DIFF" ELSE ." SAME" THEN',
    ]
    check("different height -> different hash", lines3, "DIFF")


def test_snapshot_restore():
    print("\n=== ST-SNAPSHOT / ST-RESTORE ===")
    # Basic: snapshot, mutate, restore, check original value
    lines = _key_preamble() + [
        '_ADDR1 1000 ST-CREATE DROP',
        'ST-SNAPSHOT-SIZE XMEM-ALLOT CONSTANT _SNAP',
        '_SNAP ST-SNAPSHOT',
        # Mutate: create another account
        '_ADDR2 500 ST-CREATE DROP',
        'ST-COUNT .',   # should be 2
    ]
    check("count=2 before restore", lines, "2")

    lines2 = _key_preamble() + [
        '_ADDR1 1000 ST-CREATE DROP',
        'ST-SNAPSHOT-SIZE XMEM-ALLOT CONSTANT _SNAP',
        '_SNAP ST-SNAPSHOT',
        '_ADDR2 500 ST-CREATE DROP',
        '_SNAP ST-RESTORE',
        'ST-COUNT .',   # should be back to 1
    ]
    check("count=1 after restore", lines2, "1")

    # Balance preserved after restore
    lines3 = _key_preamble() + [
        '_ADDR1 1000 ST-CREATE DROP',
        'ST-SNAPSHOT-SIZE XMEM-ALLOT CONSTANT _SNAP',
        '_SNAP ST-SNAPSHOT',
    ] + _make_tx_lines('_TX1', '_PUB1', '_PRIV1', '_PUB2', 500, 0) + [
        '_TX1 ST-APPLY-TX DROP',
        '_ADDR1 ST-BALANCE@ .',       # 500 after tx
    ]
    check("balance after tx is 500", lines3, "500")

    lines4 = _key_preamble() + [
        '_ADDR1 1000 ST-CREATE DROP',
        'ST-SNAPSHOT-SIZE XMEM-ALLOT CONSTANT _SNAP',
        '_SNAP ST-SNAPSHOT',
    ] + _make_tx_lines('_TX1', '_PUB1', '_PRIV1', '_PUB2', 500, 0) + [
        '_TX1 ST-APPLY-TX DROP',
        '_SNAP ST-RESTORE',
        '_ADDR1 ST-BALANCE@ .',       # back to 1000
    ]
    check("balance restored to 1000", lines4, "1000")


def test_verify_valid():
    """Build a valid block (via finalize) and verify it."""
    print("\n=== BLK-VERIFY (valid block) ===")
    lines = _funded_state() + _make_tx_lines(
        '_TX1', '_PUB1', '_PRIV1', '_PUB2', 100, 0
    ) + [
        f'CREATE _BK BLK-STRUCT-SIZE ALLOT',
        '_BK BLK-INIT',
        '1 _BK BLK-SET-HEIGHT',
        '1700000000 _BK BLK-SET-TIME',
        'CREATE _PH 32 ALLOT  _PH 32 0 FILL  _PH _BK BLK-SET-PREV',
        '_TX1 _BK BLK-ADD-TX DROP',
        # Finalize leaves the state as it was, so the block verifies
        # against the state it was built on
        '_BK BLK-FINALIZE',

        # Verify should succeed (non-destructive)
        '_BK _PH BLK-VERIFY IF ." VOK" ELSE ." VFAIL" THEN',

        # State should be unchanged after verify (snapshot-and-restore)
        '_ADDR1 ST-BALANCE@ .',
    ]
    check("valid block verifies", lines, "VOK")
    check("state unchanged after verify", lines, "10000")


def test_verify_bad_prev():
    """Verify rejects block with wrong prev_hash."""
    print("\n=== BLK-VERIFY (bad prev_hash) ===")
    lines = _funded_state() + _make_tx_lines(
        '_TX1', '_PUB1', '_PRIV1', '_PUB2', 100, 0
    ) + [
        f'CREATE _BK BLK-STRUCT-SIZE ALLOT',
        '_BK BLK-INIT',
        '1 _BK BLK-SET-HEIGHT',
        '1700000000 _BK BLK-SET-TIME',
        'CREATE _PH 32 ALLOT  _PH 32 0 FILL  _PH _BK BLK-SET-PREV',
        '_TX1 _BK BLK-ADD-TX DROP',
        '_BK BLK-FINALIZE',

        # Try verify with WRONG prev hash -> should fail
        'CREATE _BAD 32 ALLOT  _BAD 32 0 FILL  255 _BAD C!',
        '_BK _BAD BLK-VERIFY IF ." VOK" ELSE ." VFAIL" THEN',
    ]
    check("wrong prev_hash rejected", lines, "VFAIL")


def test_verify_bad_state_root():
    """Verify rejects block with tampered state root."""
    print("\n=== BLK-VERIFY (bad state_root) ===")
    lines = _funded_state() + _make_tx_lines(
        '_TX1', '_PUB1', '_PRIV1', '_PUB2', 100, 0
    ) + [
        f'CREATE _BK BLK-STRUCT-SIZE ALLOT',
        '_BK BLK-INIT',
        '1 _BK BLK-SET-HEIGHT',
        '1700000000 _BK BLK-SET-TIME',
        'CREATE _PH 32 ALLOT  _PH 32 0 FILL  _PH _BK BLK-SET-PREV',
        '_TX1 _BK BLK-ADD-TX DROP',
        '_BK BLK-FINALIZE',

        # Tamper with state root
        '0 _BK BLK-STATE-ROOT@ C!',

        '_BK _PH BLK-VERIFY IF ." VOK" ELSE ." VFAIL" THEN',
    ]
    check("tampered state root rejected", lines, "VFAIL")


def test_verify_no_mutation():
    """Verify that BLK-VERIFY does not mutate state."""
    print("\n=== BLK-VERIFY (no mutation) ===")
    lines = _funded_state() + _make_tx_lines(
        '_TX1', '_PUB1', '_PRIV1', '_PUB2', 100, 0
    ) + [
        f'CREATE _BK BLK-STRUCT-SIZE ALLOT',
        '_BK BLK-INIT',
        '1 _BK BLK-SET-HEIGHT',
        '1700000000 _BK BLK-SET-TIME',
        'CREATE _PH 32 ALLOT  _PH 32 0 FILL  _PH _BK BLK-SET-PREV',
        '_TX1 _BK BLK-ADD-TX DROP',
        '_BK BLK-FINALIZE',

        # Check balance before verify
        '_ADDR1 ST-BALANCE@ .',           # 10000
        '_BK _PH BLK-VERIFY DROP',
        # Check balance after verify — should still be 10000
        '_ADDR1 ST-BALANCE@ .',           # 10000
    ]
    check("balance unchanged after verify", lines, "10000")


def _verifiable_block():
    """A funded state and a one-transaction block, finalized.

    BLK-FINALIZE takes the block's state root from a tentative apply and
    leaves the state as it was, so BLK-VERIFY checks the block against the
    state it was built on.
    """
    return _funded_state() + _make_tx_lines(
        '_TX1', '_PUB1', '_PRIV1', '_PUB2', 100, 0
    ) + [
        'CREATE _BK BLK-STRUCT-SIZE ALLOT',
        '_BK BLK-INIT',
        '1 _BK BLK-SET-HEIGHT',
        '1700000000 _BK BLK-SET-TIME',
        'CREATE _PH 32 ALLOT  _PH 32 0 FILL  _PH _BK BLK-SET-PREV',
        '_TX1 _BK BLK-ADD-TX DROP',
        '_BK BLK-FINALIZE',
        'CREATE _BAD 32 ALLOT  _BAD 32 0 FILL  255 _BAD C!',
        # _V verifies _BK against PREV and prints the cells BLK-VERIFY
        # left, then its flag.
        ': _V  ( prev -- ) DEPTH 1- >R _BK SWAP BLK-VERIFY',
        '  DEPTH R> - ." cells=" . ." flag=" . ;',
    ]


def test_verify_leaves_one_cell():
    """BLK-VERIFY leaves its flag alone, on success and on rejection.

    Each of its three hash comparisons left a cell behind, so a verified
    block returned four cells."""
    print("\n=== BLK-VERIFY cells ===")
    lines = _verifiable_block() + [
        ': _T ." valid: " _PH _V ." prev: " _BAD _V',
        '  _BK BLK-STATE-ROOT@ DUP C@ 1 XOR SWAP C!',
        '  ." state: " _PH _V ; _T',
    ]
    check("one cell for a valid block and for each rejection", lines,
          "valid: cells=1 flag=-1 prev: cells=1 flag=0 state: cells=1 flag=0 ")


def test_verify_checks_claimed_tx_root():
    """BLK-VERIFY rejects a block whose claimed tx root is wrong.

    Computing the root writes it into the block, and the check compared
    that root with itself, so any claimed root passed.  A rejected block
    keeps the root it claimed."""
    print("\n=== BLK-VERIFY tx root ===")
    lines = _verifiable_block() + [
        'VARIABLE _CLAIM',
        ': _T _BK BLK-TX-ROOT@ DUP C@ 1 XOR DUP _CLAIM ! SWAP C!',
        '  ." txroot: " _PH _V',
        '  ." kept=" _BK BLK-TX-ROOT@ C@ _CLAIM @ = . ; _T',
    ]
    check("a wrong tx root is rejected and kept", lines,
          "txroot: cells=1 flag=0 kept=-1 ")


def test_encode_decode():
    print("\n=== BLK-ENCODE / BLK-DECODE ===")
    # Round-trip header fields
    lines = [
        f'CREATE _BK BLK-STRUCT-SIZE ALLOT',
        '_BK BLK-INIT',
        '42 _BK BLK-SET-HEIGHT',
        '1700000000 _BK BLK-SET-TIME',
        'CREATE _PH 32 ALLOT  _PH 32 0 FILL  171 _PH C!  _PH _BK BLK-SET-PREV',
        'CREATE _PR 5 ALLOT  _PR 5 0 FILL  99 _PR C!  _PR 5 _BK BLK-SET-PROOF',

        # Encode
        'CREATE _EBUF 4096 ALLOT',
        '_BK _EBUF 4096 BLK-ENCODE',
        'VARIABLE _ELEN  _ELEN !',

        # Decode into new block
        f'CREATE _BK2 BLK-STRUCT-SIZE ALLOT',
        '_EBUF _ELEN @ _BK2 BLK-DECODE IF ." DECOK" ELSE ." DECFAIL" THEN',

        # Check fields
        '_BK2 BLK-HEIGHT@ .',
        '_BK2 BLK-TIME@ .',
        '_BK2 BLK-VERSION@ .',
        '_BK2 BLK-PREV-HASH@ C@ .',
        '_BK2 BLK-PROOF@ . .',          # len first, then addr (we check len)
    ]
    check("decode succeeds", lines, "DECOK")
    check("height round-trips", lines, "42")
    check("timestamp round-trips", lines, "1700000000")
    check("prev_hash first byte", lines, "171")


def test_chain_init():
    print("\n=== CHAIN-INIT ===")
    lines = _key_preamble() + [
        'CHAIN-INIT',
        'CHAIN-HEIGHT .',
    ]
    check("genesis height is 0", lines, "0")

    # Chain head exists
    lines2 = _key_preamble() + [
        'CHAIN-INIT',
        'CHAIN-HEAD 0<> IF ." HEADOK" ELSE ." HEADNIL" THEN',
    ]
    check("chain head is non-null", lines2, "HEADOK")

    # Block at height 0 exists
    lines3 = _key_preamble() + [
        'CHAIN-INIT',
        '0 CHAIN-BLOCK@ 0<> IF ." B0OK" ELSE ." B0NIL" THEN',
    ]
    check("block@0 exists", lines3, "B0OK")

    # Block at height 1 doesn't exist yet
    lines4 = _key_preamble() + [
        'CHAIN-INIT',
        '1 CHAIN-BLOCK@ 0= IF ." B1NIL" ELSE ." B1OK" THEN',
    ]
    check("block@1 doesn't exist", lines4, "B1NIL")


def test_chain_append():
    """Build a valid block 1 and append it to the chain."""
    print("\n=== CHAIN-APPEND ===")
    lines = _funded_state() + [
        'CHAIN-INIT',

        # Get genesis hash for prev_hash of block 1
        'CREATE _GH 32 ALLOT',
        'CHAIN-HEAD _GH BLK-HASH',
    ] + _make_tx_lines('_TX1', '_PUB1', '_PRIV1', '_PUB2', 100, 0) + [
        # Build block 1
        f'CREATE _BK1 BLK-STRUCT-SIZE ALLOT',
        '_BK1 BLK-INIT',
        '1 _BK1 BLK-SET-HEIGHT',
        '1700000000 _BK1 BLK-SET-TIME',
        '_GH _BK1 BLK-SET-PREV',
        '_TX1 _BK1 BLK-ADD-TX DROP',

        # Finalize and append, as the producer does: finalize leaves the
        # state as it was, and the append applies the block
        '_BK1 BLK-FINALIZE',

        # Append
        '_BK1 CHAIN-APPEND IF ." APPOK" ELSE ." APPFAIL" THEN',
        'CHAIN-HEIGHT .',
    ]
    check("append succeeds", lines, "APPOK")
    check("height is 1 after append", lines, "1")


def test_chain_append_mutates():
    """CHAIN-APPEND should permanently apply txs to state."""
    print("\n=== CHAIN-APPEND (state mutation) ===")
    lines = _funded_state() + [
        'CHAIN-INIT',
        'CREATE _GH 32 ALLOT',
        'CHAIN-HEAD _GH BLK-HASH',
    ] + _make_tx_lines('_TX1', '_PUB1', '_PRIV1', '_PUB2', 100, 0) + [
        f'CREATE _BK1 BLK-STRUCT-SIZE ALLOT',
        '_BK1 BLK-INIT',
        '1 _BK1 BLK-SET-HEIGHT',
        '1700000000 _BK1 BLK-SET-TIME',
        '_GH _BK1 BLK-SET-PREV',
        '_TX1 _BK1 BLK-ADD-TX DROP',
        '_BK1 BLK-FINALIZE',
        '_BK1 CHAIN-APPEND DROP',
        '_ADDR1 ST-BALANCE@ .',
    ]
    check("sender balance 9900 after append", lines, "9900")


def test_chain_append_bad_height():
    """CHAIN-APPEND rejects block with wrong height."""
    print("\n=== CHAIN-APPEND (bad height) ===")
    lines = _funded_state() + [
        'CHAIN-INIT',
        'CREATE _GH 32 ALLOT',
        'CHAIN-HEAD _GH BLK-HASH',
    ] + _make_tx_lines('_TX1', '_PUB1', '_PRIV1', '_PUB2', 100, 0) + [
        f'CREATE _BK1 BLK-STRUCT-SIZE ALLOT',
        '_BK1 BLK-INIT',
        '5 _BK1 BLK-SET-HEIGHT',        # wrong height (should be 1)
        '1700000000 _BK1 BLK-SET-TIME',
        '_GH _BK1 BLK-SET-PREV',
        '_TX1 _BK1 BLK-ADD-TX DROP',
        '_BK1 BLK-FINALIZE',
        '_BK1 CHAIN-APPEND IF ." APPOK" ELSE ." APPFAIL" THEN',
    ]
    check("wrong height rejected", lines, "APPFAIL")


def test_chain_two_blocks():
    """Append two consecutive blocks, each finalized and then appended.

    That is the producer's order.  BLK-FINALIZE leaves the state as it
    was, so each append applies its block once: the sender pays each
    amount once and its nonce counts both transactions."""
    print("\n=== CHAIN two blocks ===")
    lines = _funded_state() + [
        'CHAIN-INIT',
        'CREATE _GH 32 ALLOT',
        'CHAIN-HEAD _GH BLK-HASH',
    ] + _make_tx_lines('_TX1', '_PUB1', '_PRIV1', '_PUB2', 100, 0) + [
        # Block 1
        f'CREATE _BK1 BLK-STRUCT-SIZE ALLOT',
        '_BK1 BLK-INIT',
        '1 _BK1 BLK-SET-HEIGHT',
        '1700000000 _BK1 BLK-SET-TIME',
        '_GH _BK1 BLK-SET-PREV',
        '_TX1 _BK1 BLK-ADD-TX DROP',
        '_BK1 BLK-FINALIZE',
        '_BK1 CHAIN-APPEND ." app1=" .',

        # Get block 1 hash for block 2's prev_hash
        'CREATE _H1 32 ALLOT',
        'CHAIN-HEAD _H1 BLK-HASH',
    ] + _make_tx_lines('_TX2', '_PUB1', '_PRIV1', '_PUB2', 200, 1) + [
        # Block 2
        f'CREATE _BK2 BLK-STRUCT-SIZE ALLOT',
        '_BK2 BLK-INIT',
        '2 _BK2 BLK-SET-HEIGHT',
        '1700000100 _BK2 BLK-SET-TIME',
        '_H1 _BK2 BLK-SET-PREV',
        '_TX2 _BK2 BLK-ADD-TX DROP',
        '_BK2 BLK-FINALIZE',
        ': _T ." app2=" _BK2 CHAIN-APPEND .  ." height=" CHAIN-HEIGHT .',
        '  ." bal1=" _ADDR1 ST-BALANCE@ .  ." bal2=" _ADDR2 ST-BALANCE@ .',
        '  ." nonce=" _ADDR1 ST-NONCE@ . ; _T',
    ]
    check("two blocks appended, each applied once", lines,
          "app2=-1 height=2 bal1=9700 bal2=300 nonce=2 ",
          not_expected="app1=0")


def test_empty_block():
    """A block with zero transactions should still work."""
    print("\n=== Empty block ===")
    lines = _key_preamble() + [
        'CHAIN-INIT',
        'CREATE _GH 32 ALLOT',
        'CHAIN-HEAD _GH BLK-HASH',

        f'CREATE _BK BLK-STRUCT-SIZE ALLOT',
        '_BK BLK-INIT',
        '1 _BK BLK-SET-HEIGHT',
        '1700000000 _BK BLK-SET-TIME',
        '_GH _BK BLK-SET-PREV',
        # No txs added
        '_BK BLK-FINALIZE',
        '_BK CHAIN-APPEND IF ." EMPTYOK" ELSE ." EMPTYFAIL" THEN',
        'CHAIN-HEIGHT .',
    ]
    check("empty block appended", lines, "EMPTYOK")
    check("height 1 after empty block", lines, "1")


# =================================================================
#  Phase 6.6 hardening tests
# =================================================================

def test_finalize_truncate_p22():
    """P22: BLK-FINALIZE truncates on tx failure instead of DROP.

    The block keeps the transactions before the first that fails, and its
    tx root covers only those.  The root used to be computed before the
    truncation, over every transaction, so CHAIN-APPEND refused the block
    it had truncated.  The state stays as it was until CHAIN-APPEND
    applies the kept transaction."""
    print("\n=== P22: BLK-FINALIZE truncate on tx failure ===")
    # Build a block with 2 txs: tx1 (valid), tx2 (insufficient balance → fail)
    lines = _funded_state() + [
        'CHAIN-INIT',
        'CREATE _GH 32 ALLOT',
        'CHAIN-HEAD _GH BLK-HASH',
    ] + _make_tx_lines(
        '_TX1', '_PUB1', '_PRIV1', '_PUB2', 100, 0
    ) + _make_tx_lines(
        '_TX2', '_PUB1', '_PRIV1', '_PUB2', 999999, 1  # nonce 1, but balance too low after tx1
    ) + [
        'CREATE _BK BLK-STRUCT-SIZE ALLOT',
        '_BK BLK-INIT',
        '1 _BK BLK-SET-HEIGHT',
        '1700000000 _BK BLK-SET-TIME',
        '_GH _BK BLK-SET-PREV',
        '_TX1 _BK BLK-ADD-TX DROP',
        '_TX2 _BK BLK-ADD-TX DROP',
        ': _T ." before=" _BK BLK-TX-COUNT@ .',
        '  _BK BLK-FINALIZE ." after=" _BK BLK-TX-COUNT@ .',
        '  ." bal=" _ADDR1 ST-BALANCE@ .',
        '  ." append=" _BK CHAIN-APPEND .  ." height=" CHAIN-HEIGHT .',
        '  ." bal1=" _ADDR1 ST-BALANCE@ .  ." bal2=" _ADDR2 ST-BALANCE@ .',
        '  ." nonce=" _ADDR1 ST-NONCE@ . ; _T',
    ]
    check("the block keeps tx1, and its append applies tx1 once", lines,
          "before=2 after=1 bal=10000 append=-1 height=1 bal1=9900 bal2=100 nonce=1 ")


def test_chain_append_truncate_a02():
    """A02: CHAIN-APPEND truncates on tx failure."""
    print("\n=== A02: CHAIN-APPEND truncate on tx failure ===")
    # Build a valid block with 1 tx (via finalize), then verify CHAIN-APPEND
    # also truncates. We test with a block where tx1 succeeds normally.
    # (The truncation path was already exercised in finalize test.)
    # Here we verify CHAIN-APPEND still works for valid blocks.
    lines = _funded_state() + [
        'CHAIN-INIT',
        'CREATE _GH 32 ALLOT',
        'CHAIN-HEAD _GH BLK-HASH',
    ] + _make_tx_lines('_TX1', '_PUB1', '_PRIV1', '_PUB2', 100, 0) + [
        'CREATE _BK1 BLK-STRUCT-SIZE ALLOT',
        '_BK1 BLK-INIT',
        '1 _BK1 BLK-SET-HEIGHT',
        '1700000000 _BK1 BLK-SET-TIME',
        '_GH _BK1 BLK-SET-PREV',
        '_TX1 _BK1 BLK-ADD-TX DROP',
        '_BK1 BLK-FINALIZE',
        '_BK1 CHAIN-APPEND IF ." AOK" ELSE ." AFAIL" THEN',
        '_ADDR1 ST-BALANCE@ .',
    ]
    check("append with truncate logic succeeds", lines, "AOK")
    check("balance after append is 9900", lines, "9900")


def test_decode_txs_b06():
    """B06: BLK-DECODE now parses transaction bodies."""
    print("\n=== B06: BLK-DECODE tx body parsing ===")
    # Encode a block with txs, decode it, check tx count matches
    lines = _funded_blk() + _make_tx_lines(
        '_TX1', '_PUB1', '_PRIV1', '_PUB2', 100, 0
    ) + [
        '_TX1 _BK BLK-ADD-TX DROP',
        '1 _BK BLK-SET-HEIGHT',
        '1700000000 _BK BLK-SET-TIME',
        'CREATE _PH 32 ALLOT  _PH 32 0 FILL  _PH _BK BLK-SET-PREV',
        '_BK BLK-FINALIZE',

        # Encode
        'CREATE _EBUF 65536 ALLOT',
        '_BK _EBUF 65536 BLK-ENCODE',
        'VARIABLE _ELEN  _ELEN !',

        # Length should be > 0
        '_ELEN @ 0> IF ." ENCOK" ELSE ." ENCFAIL" THEN',

        # Decode into new block
        'CREATE _BK2 BLK-STRUCT-SIZE ALLOT',
        '_EBUF _ELEN @ _BK2 BLK-DECODE IF ." DECOK" ELSE ." DECFAIL" THEN',

        # Check decoded tx count (B06: should now be 1, not 0)
        '_BK2 BLK-TX-COUNT@ .',

        # Check header round-tripped
        '_BK2 BLK-HEIGHT@ .',
    ]
    check("encode succeeds", lines, "ENCOK")
    check("decode with txs succeeds", lines, "DECOK")
    check("decoded tx count is 1", lines, "1")
    check("decoded height is 1", lines, "1")


def test_decode_reuses_buffers():
    """BLK-DECODE decodes transactions into buffers it reuses.

    Each decode used to ALLOT a fresh transaction buffer in the
    dictionary, so the dictionary grew with every block decoded.  A
    second decode of the same block must leave HERE and the heap where
    they were, and hand back the same buffer holding the same
    transaction."""
    print("\n=== BLK-DECODE buffers ===")
    lines = _funded_blk() + _make_tx_lines(
        '_TX1', '_PUB1', '_PRIV1', '_PUB2', 100, 0
    ) + [
        '_TX1 _BK BLK-ADD-TX DROP',
        'CREATE _EBUF 16384 ALLOT',
        '_BK _EBUF 16384 BLK-ENCODE CONSTANT _ELEN',
        'CREATE _BK2 BLK-STRUCT-SIZE ALLOT',
        'VARIABLE _T1  VARIABLE _H0  VARIABLE _X1',
        ': _T HERE _H0 !',
        '  _EBUF _ELEN _BK2 BLK-DECODE ." first=" .',
        '  0 _BK2 BLK-TX@ _T1 !  XMEM-HERE @ _X1 !',
        '  _EBUF _ELEN _BK2 BLK-DECODE ." second=" .',
        '  ." count=" _BK2 BLK-TX-COUNT@ .',
        '  ." same=" 0 _BK2 BLK-TX@ _T1 @ = .',
        '  ." here=" HERE _H0 @ - .',
        '  ." heap=" XMEM-HERE @ _X1 @ - .',
        '  ." amount=" 0 _BK2 BLK-TX@ TX-AMOUNT@ . ; _T',
    ]
    check("a second decode reuses the first's buffer", lines,
          "first=-1 second=-1 count=1 same=-1 here=0 heap=0 amount=100 ")


def test_encode_decode_two_txs():
    """BLK-ENCODE and BLK-DECODE carry every transaction of a block.

    TX-ENCODE reset the CBOR encoder BLK-ENCODE was writing with, and
    TX-DECODE left the decoder at the end of the first transaction, so a
    block lost its transactions on the way out and its second one on the
    way in.  Each keeps its caller's CBOR cursors now.  A decoded
    transaction must encode to the bytes its original encodes to, which
    covers every field TX-ENCODE writes, the signature among them."""
    print("\n=== BLK-ENCODE / BLK-DECODE two transactions ===")
    lines = _funded_blk() + _make_tx_lines(
        '_TX1', '_PUB1', '_PRIV1', '_PUB2', 100, 0
    ) + _make_tx_lines(
        '_TX2', '_PUB1', '_PRIV1', '_PUB3', 250, 1
    ) + [
        '_TX1 _BK BLK-ADD-TX DROP  _TX2 _BK BLK-ADD-TX DROP',
        '7 _BK BLK-SET-HEIGHT  1700000000 _BK BLK-SET-TIME',
        'CREATE _EBUF 65536 ALLOT',
        '_BK _EBUF 65536 BLK-ENCODE CONSTANT _ELEN',
        'CREATE _BK2 BLK-STRUCT-SIZE ALLOT',
        'CREATE _ENA 16384 ALLOT  CREATE _ENB 16384 ALLOT',
        # _SAME: TRUE when two transactions encode to the same bytes.
        ': _SAME  ( tx1 tx2 -- flag )',
        '  _ENB 16384 TX-ENCODE >R  _ENA 16384 TX-ENCODE R>',
        '  OVER <> IF DROP 0 EXIT THEN',
        '  -1 SWAP 0 ?DO _ENA I + C@ _ENB I + C@ <> IF DROP 0 LEAVE THEN LOOP ;',
        ': _T _EBUF _ELEN _BK2 BLK-DECODE ." dec=" .',
        '  ." count=" _BK2 BLK-TX-COUNT@ .  ." height=" _BK2 BLK-HEIGHT@ .',
        '  ." tx0=" 0 _BK2 BLK-TX@ _TX1 _SAME .',
        '  ." tx1=" 1 _BK2 BLK-TX@ _TX2 _SAME . ; _T',
    ]
    check("both transactions round-trip", lines,
          "dec=-1 count=2 height=7 tx0=-1 tx1=-1 ")


def test_encode_reports_overflow():
    """TX-ENCODE and BLK-ENCODE return 0 when their item does not fit.

    Each keeps its caller's CBOR cursors, the overflow flag among them, so
    the length it returns is its only report of its own overflow, and the
    caller's encoding goes on unharmed."""
    print("\n=== TX-ENCODE / BLK-ENCODE overflow ===")
    lines = _funded_blk() + [
        'CREATE _TX1 TX-BUF-SIZE ALLOT  _TX1 TX-INIT',
        '_PUB1 _TX1 TX-SET-FROM  _PUB2 _TX1 TX-SET-TO  100 _TX1 TX-SET-AMOUNT',
        '_TX1 _BK BLK-ADD-TX DROP',
        'CREATE _SMALL 64 ALLOT  CREATE _OUT 64 ALLOT',
        ': _T _OUT 64 CBOR-RESET  1 CBOR-ARRAY',
        '  _TX1 _SMALL 64 TX-ENCODE ." tx=" .',
        '  _BK _SMALL 64 BLK-ENCODE ." blk=" .',
        '  7 CBOR-UINT  ." ok=" CBOR-OK? .  ." len=" CBOR-RESULT NIP .',
        '  ." bytes=" _OUT C@ . _OUT 1+ C@ . ; _T',
    ]
    check("an item too big reports 0 and spares its caller", lines,
          "tx=0 blk=0 ok=-1 len=2 bytes=129 7 ")

# The byte-string case: a 60,000-byte string encoded whole and into 1,000
# bytes, within a budget of steps.
CBOR_COPY_LINES = [
    '60000 XMEM-ALLOT CONSTANT _SRC  70000 XMEM-ALLOT CONSTANT _DST',
    ': _FILL  60000 0 DO I _SRC I + C! LOOP ;  _FILL',
    ': _T  _DST 70000 CBOR-RESET  _SRC 60000 CBOR-BSTR',
    '  ." ok=" CBOR-OK? .  ." size=" CBOR-SIZE .  ." len=" CBOR-RESULT NIP .',
    '  ." head=" _DST C@ . _DST 1+ C@ . _DST 2 + C@ .',
    '  ." same=" _SRC 60000 _DST 3 + 60000 COMPARE 0= .',
    '  _DST 70000 0 FILL  _DST 1000 CBOR-RESET  _SRC 60000 CBOR-BSTR',
    '  ." ok2=" CBOR-OK? .  ." size2=" CBOR-SIZE .  ." len2=" CBOR-RESULT NIP .',
    '  ." same2=" _SRC 997 _DST 3 + 997 COMPARE 0= .',
    '  ." past=" _DST 1000 + C@ . CR ;  _T',
]

def test_cbor_byte_string_copies_whole():
    """CBOR-BSTR moves a byte string into its buffer whole.

    The encoder copied a byte string one byte at a time through _CB-EMIT,
    274 steps a byte, so the two encodings here took 32.9 million steps,
    and at that rate a transaction's SPHINCS+ signature, 7,856 bytes, took
    about 2.2 million.  It moves the part that fits with CMOVE now, 40
    thousand steps for both encodings, and drops and counts the rest as
    before: the bytes, the size and the overflow flag are what they were.
    The program's budget, 12 million steps, holds the copy and not the
    byte loop."""
    print("\n=== CBOR-BSTR of 60,000 bytes ===")
    check("a byte string encodes whole, byte for byte", CBOR_COPY_LINES,
          "ok=-1 size=60003 len=60003 head=89 234 96 same=-1 "
          "ok2=0 size2=60003 len2=1000 same2=-1 past=0 ",
          max_steps=12_000_000)

def test_chain_history_b09():
    """B09: CHAIN-HISTORY raised to 256."""
    print("\n=== B09: CHAIN-HISTORY = 256 ===")
    check("CHAIN-HISTORY is 256", ['CHAIN-HISTORY .'], "256")


def test_decode_version_check_c07():
    """C07: BLK-DECODE rejects blocks with unknown version."""
    print("\n=== C07: BLK-DECODE version validation ===")
    # Encode a valid block, tamper the version byte in CBOR, decode should fail
    lines = [
        'CREATE _BK BLK-STRUCT-SIZE ALLOT',
        '_BK BLK-INIT',
        '42 _BK BLK-SET-HEIGHT',

        # Encode
        'CREATE _EBUF 4096 ALLOT',
        '_BK _EBUF 4096 BLK-ENCODE',
        'VARIABLE _ELEN  _ELEN !',

        # Decode normally — should succeed
        'CREATE _BK2 BLK-STRUCT-SIZE ALLOT',
        '_EBUF _ELEN @ _BK2 BLK-DECODE IF ." D1OK" ELSE ." D1FAIL" THEN',

        # Now tamper: set version to 99 in the decoded block and re-encode
        'CREATE _BK3 BLK-STRUCT-SIZE ALLOT',
        '_BK3 BLK-INIT',
        '42 _BK3 BLK-SET-HEIGHT',
        '99 _BK3 C!',                    # overwrite version byte directly
        'CREATE _EBUF2 4096 ALLOT',
        '_BK3 _EBUF2 4096 BLK-ENCODE',
        'VARIABLE _ELEN2  _ELEN2 !',

        # Decode tampered — version check should reject
        'CREATE _BK4 BLK-STRUCT-SIZE ALLOT',
        '_EBUF2 _ELEN2 @ _BK4 BLK-DECODE IF ." D2OK" ELSE ." D2FAIL" THEN',
    ]
    check("valid version decodes", lines, "D1OK")
    check("version 99 rejected", lines, "D2FAIL")


def _cbor_head(major, n):
    if n < 24:
        return bytes([major << 5 | n])
    for addl, size in ((24, 1), (25, 2), (26, 4), (27, 8)):
        if n < 1 << (8 * size):
            return bytes([major << 5 | addl]) + n.to_bytes(size, "big")


def _cbor_text(text):
    return _cbor_head(3, len(text)) + text.encode()


def _block_cbor(prev_hash):
    """[ {version: 1, height: 7, prev_hash: PREV_HASH}, [] ]"""
    header = (_cbor_head(5, 3) + _cbor_text("version") + _cbor_head(0, 1)
              + _cbor_text("height") + _cbor_head(0, 7)
              + _cbor_text("prev_hash") + _cbor_head(2, len(prev_hash)) + prev_hash)
    return _cbor_head(4, 2) + header + _cbor_head(4, 0)


def test_decode_refuses_a_short_hash_and_a_decode_error():
    """BLK-DECODE copies a hash only from a 32-byte byte string, and refuses
    a block whose CBOR does not decode, which cbor.f reports through
    CBOR-INPUT-OK?."""
    print("\n=== BLK-DECODE: hash lengths and decode errors ===")
    whole = _block_cbor(bytes(range(1, 33)))
    short = _block_cbor(bytes(range(1, 6)))
    # The header's height announces a 4-byte argument and the input ends
    # after two of them.
    cut = (_cbor_head(4, 2) + _cbor_head(5, 2) + _cbor_text("version") + _cbor_head(0, 1)
           + _cbor_text("height") + bytes([0x1A, 0x00, 0x01]))
    lines = (create_hex_buf("_WHOLE", whole.hex()) + create_hex_buf("_SHORT", short.hex())
             + create_hex_buf("_CUT", cut.hex()) + [
        'CREATE _BK BLK-STRUCT-SIZE ALLOT',
        f'_WHOLE {len(whole)} _BK BLK-DECODE IF ." WHOLEOK" ELSE ." WHOLEFAIL" THEN',
        '_BK BLK-HEIGHT@ . _BK BLK-PREV-HASH@ C@ .',
        f'_SHORT {len(short)} _BK BLK-DECODE IF ." SHORTOK" ELSE ." SHORTFAIL" THEN',
        f'_CUT {len(cut)} _BK BLK-DECODE IF ." CUTOK" ELSE ." CUTFAIL" THEN',
    ])
    check("a 32-byte hash decodes", lines, "WHOLEOK")
    check("its height and hash arrive", lines, "7 1")
    check("a 5-byte hash is refused", lines, "SHORTFAIL")
    check("a decode error refuses the block", lines, "CUTFAIL")


def test_cbuf_size_d07():
    """D07: _BLK-CBUF raised to 2048."""
    print("\n=== D07: _BLK-CBUF-SZ = 2048 ===")
    check("CBUF size is 2048", ['_BLK-CBUF-SZ .'], "2048")


# =================================================================
#  Main
# =================================================================


if __name__ == "__main__":
    run_file_tests(__file__)

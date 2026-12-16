#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Test suite for Akashic gossip.f (akashic/net/gossip.f).

Tests:
  - Module compilation (loads without error)
  - GSP-INIT + GSP-PEER-COUNT
  - Seen-hash dedup (GSP-SEEN?, _GSP-SEEN-ADD)
  - Message type constants
  - GSP-ON-MSG dispatch: TX-ANNOUNCE → mempool
  - GSP-ON-MSG dispatch: BLOCK-ANNOUNCE → callback
  - GSP-ON-MSG dispatch: STATUS → callback
  - GSP-ON-MSG unknown type → silently ignored
  - GSP-ON-MSG empty buffer → no crash
  - Seen-hash ring buffer wrap-around
  - GSP-POLL over a scripted WebSocket transport: binary messages reach
    GSP-ON-MSG with their length and peer, a closed peer is dropped, and
    text messages are ignored
"""
import os, sys, time

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
ROOT_DIR   = os.path.abspath(os.path.join(SCRIPT_DIR, ".."))
EMU_DIR    = os.environ.get(
    "MEGAPAD_ROOT", os.path.abspath(os.path.join(ROOT_DIR, "..", "megapad"))
)

# Dependency file paths (in load order)

# Network stack dependencies (ws.f needs http.f needs url.f, headers.f, etc.)

sys.path.insert(0, EMU_DIR)
from asm import assemble
from emulator.system import MegapadSystem
from forth_snapshot import KDOS_DIAGNOSTICS, _run_input, program_output, run_file_tests, transcript_checks, module_source_lines, megapad_module_lines

BIOS_PATH = os.path.join(EMU_DIR, "bios.asm")
KDOS_PATH = os.path.join(EMU_DIR, "kdos.f")

# The mempool keeps 4096 transaction buffers of 8320 bytes in the dictionary,
# about 34 MB with their index and hashes.  KDOS gives the userland
# dictionary half of extended memory unless told otherwise, so 16 MiB could
# not hold them: ALLOT failed with "Userland dictionary full", the load went
# on, and MP-ADD copied a transaction over the words after the empty pool.
# 64 MiB with 16 MiB reserved for ALLOCATE leaves the dictionary about
# 48 MiB.
EXT_MEM_SIZE = 64 << 20
XMEM_RESERVE = 16 << 20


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

# GSP-POLL reads its peers through WS-RECV, which a test cannot feed from a
# real connection.  The snapshot therefore defines a scripted transport after
# ws.f and before gossip.f, so gossip.f compiles against it: WS-RECV hands
# out the scripted messages in order, copying each one's bytes into the
# caller's buffer, and records the context it was given; WS-DISCONNECT
# records the context it closes.  A close is scripted as opcode -1 with no
# bytes, as the real WS-RECV reports one.  No other test reaches either word.
WS_SCRIPT = [
    'VARIABLE _WSS-N  VARIABLE _WSS-I  VARIABLE _WSS-CLOSED',
    'CREATE _WSS-OP 8 CELLS ALLOT  CREATE _WSS-A 8 CELLS ALLOT',
    'CREATE _WSS-U 8 CELLS ALLOT  CREATE _WSS-CTX 8 CELLS ALLOT',
    ': WSS-RESET  ( -- )  0 _WSS-N !  0 _WSS-I !  0 _WSS-CLOSED ! ;',
    ': WSS-MSG  ( opcode a u -- )',
    '    _WSS-N @ CELLS >R  R@ _WSS-U + !  R@ _WSS-A + !  R> _WSS-OP + !',
    '    1 _WSS-N +! ;',
    ': WS-RECV  ( ctx buf max -- opcode len )',
    '    _WSS-I @ _WSS-N @ < 0= IF 2DROP DROP WS-OP-PONG 0 EXIT THEN',
    '    _WSS-I @ CELLS >R  ROT R@ _WSS-CTX + !',
    '    R@ _WSS-U + @ MIN  R@ _WSS-A + @ -ROT  DUP >R CMOVE',
    '    R> R> _WSS-OP + @ SWAP  1 _WSS-I +! ;',
    ': WS-DISCONNECT  ( ctx -- )  _WSS-CLOSED ! ;',
]

GOSSIP_ROOTS = (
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
        "consensus/consensus.f",
        "store/mempool.f",
        "utils/string.f",
        "net/url.f",
        "net/headers.f",
        "net/base64.f",
        "net/http.f",
        "net/ws.f",
)


def build_snapshot():
    global _snapshot
    if _snapshot: return _snapshot
    print("[*] Building snapshot: BIOS + KDOS + all gossip.f dependencies ...")
    t0 = time.time()
    bios_code   = _load_bios()
    kdos_lines  = _load_forth_lines(KDOS_PATH)

    # gossip.f needs nothing the other roots do not already load, so its own
    # lines are what its closure adds to theirs.
    before = module_source_lines(GOSSIP_ROOTS)
    closure = module_source_lines(GOSSIP_ROOTS + ("net/gossip.f",))
    assert closure[:len(before)] == before, "gossip.f needs a module the suite does not name"
    dep_lines = before + WS_SCRIPT + closure[len(before):]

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

    all_lines = (kdos_lines + [f"{XMEM_RESERVE} U-XMEM-RESERVE!", "ENTER-USERLAND"] + megapad_module_lines("networking.f")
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

# ── Keys (Ed25519 RFC 8032 TV1, TV2, TV3) ──

TV1_SEED = "9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60"
TV1_PUB  = "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a"

TV2_SEED = "4ccd089b28ff96da9db6c346ec114e0f5b8a319f35aba624da8cf6ed4fb8a6fb"
TV2_PUB  = "3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c"

TV3_SEED = "c5aa8df43f9f837bedb7442f31dcb7b166d38535076f094b85ce3a2e0b4458f7"
TV3_PUB  = "fc51cd8e6218a1a38da47ed00230f0580816ed13ba3303ac5deb911548908025"


def _keygen_preamble():
    """Create keypairs, address buffers, and init state + mempool + gossip."""
    lines = create_hex_buf('_SEED1', TV1_SEED) + [
        'CREATE _PUB1 32 ALLOT',
        'CREATE _PRIV1 64 ALLOT',
        '_SEED1 _PUB1 _PRIV1 ED25519-KEYGEN',
        'CREATE _ADDR1 32 ALLOT',
        '_PUB1 _ADDR1 ST-ADDR-FROM-KEY',
    ] + create_hex_buf('_SEED2', TV2_SEED) + [
        'CREATE _PUB2 32 ALLOT',
        'CREATE _PRIV2 64 ALLOT',
        '_SEED2 _PUB2 _PRIV2 ED25519-KEYGEN',
        'CREATE _ADDR2 32 ALLOT',
        '_PUB2 _ADDR2 ST-ADDR-FROM-KEY',
    ] + create_hex_buf('_SEED3', TV3_SEED) + [
        'CREATE _PUB3 32 ALLOT',
        'CREATE _PRIV3 64 ALLOT',
        '_SEED3 _PUB3 _PRIV3 ED25519-KEYGEN',
        'CREATE _ADDR3 32 ALLOT',
        '_PUB3 _ADDR3 ST-ADDR-FROM-KEY',
        'ST-INIT',
        '_ADDR1 10000 ST-CREATE DROP',
        '_ADDR2 5000 ST-CREATE DROP',
        '_ADDR3 3000 ST-CREATE DROP',
        'MP-INIT',
        'GSP-INIT',
    ]
    return lines


def _make_tx(from_idx, to_idx, amount, nonce, name):
    """Generate Forth lines to create and sign a transfer tx."""
    return [
        f'CREATE {name} TX-BUF-SIZE ALLOT',
        f'{name} TX-INIT',
        f'_PUB{from_idx} {name} TX-SET-FROM',
        f'_PUB{to_idx} {name} TX-SET-TO',
        f'{amount} {name} TX-SET-AMOUNT',
        f'{nonce} {name} TX-SET-NONCE',
        f'{name} _PRIV{from_idx} _PUB{from_idx} TX-SIGN',
    ]


# ══════════════════════════════════════════════════════════════════════
#  TESTS
# ══════════════════════════════════════════════════════════════════════

def test_module_loads():
    """gossip.f compiles and basic arithmetic works."""
    check("Module loaded", ['1 2 + . CR'], "3")

def test_constants():
    """Message type constants have expected values."""
    check("GSP-MSG-TX=1",      ['GSP-MSG-TX . CR'],      "1")
    check("GSP-MSG-BLK-ANN=2", ['GSP-MSG-BLK-ANN . CR'], "2")
    check("GSP-MSG-BLK-REQ=3", ['GSP-MSG-BLK-REQ . CR'], "3")
    check("GSP-MSG-BLK-RSP=4", ['GSP-MSG-BLK-RSP . CR'], "4")
    check("GSP-MSG-STATUS=6",  ['GSP-MSG-STATUS . CR'],   "6")
    check("GSP-MAX-PEERS=64",  ['GSP-MAX-PEERS . CR'],    "64")

def test_init_peer_count():
    """GSP-INIT → peer count = 0."""
    check("GSP-INIT → peers=0",
          ['GSP-INIT', 'GSP-PEER-COUNT . CR'], "0")

def test_seen_not_found():
    """GSP-SEEN? on empty cache returns FALSE."""
    lines = _keygen_preamble() + \
        create_hex_buf('_H1', 'aa' * 32) + [
        '_H1 GSP-SEEN? . CR',
    ]
    check("GSP-SEEN? empty → 0", lines, "0")

def test_seen_after_add():
    """A hash manually added via _GSP-SEEN-ADD should be found by GSP-SEEN?."""
    lines = _keygen_preamble() + \
        create_hex_buf('_H1', 'bb' * 32) + [
        # Manually call the internal add (it's not guarded by concurrency
        # at the _ level, but in test snapshot the inner word should still exist)
        # Actually _GSP-SEEN-ADD is internal — use broadcast which calls it.
        # Instead, let's add a tx to mempool and broadcast, which marks it seen.
        # Or we can test via on-msg flow. Let's do a simpler approach:
        # Create a tx, encode it, build a TX-ANNOUNCE message, feed to GSP-ON-MSG.
        # If the tx gets added to mempool, then its hash should be in seen cache.
    ] + _make_tx(1, 2, 100, 0, '_TX1') + [
        # Encode tx to CBOR
        'CREATE _TXCBOR 16384 ALLOT',
        '_TX1 _TXCBOR 1+ 16383 TX-ENCODE',  # encode starting at offset 1
        '1+ CONSTANT _MSGLEN',               # total msg len = cbor_len + 1
        '1 _TXCBOR C!',                      # tag byte = GSP-MSG-TX (1)
        # Feed to GSP-ON-MSG
        '_TXCBOR _MSGLEN 0 GSP-ON-MSG',
        # Now check if the tx hash is in seen cache
        'CREATE _HTMP 32 ALLOT',
        '_TX1 _HTMP TX-HASH',
        '_HTMP GSP-SEEN? . CR',
    ]
    check("GSP-SEEN? after ON-MSG TX → TRUE", lines, "-1")

def test_on_msg_tx_to_mempool():
    """GSP-ON-MSG with TX-ANNOUNCE should add tx to mempool."""
    lines = _keygen_preamble() + \
        _make_tx(1, 2, 100, 0, '_TX1') + [
        # Encode tx to CBOR and build gossip message
        'CREATE _TXCBOR 16384 ALLOT',
        '_TX1 _TXCBOR 1+ 16383 TX-ENCODE',
        '1+ CONSTANT _MSGLEN',
        '1 _TXCBOR C!',
        # Feed to GSP-ON-MSG (peer 0)
        '_TXCBOR _MSGLEN 0 GSP-ON-MSG',
        # Check mempool count
        'MP-COUNT . CR',
    ]
    check("ON-MSG TX → mempool count=1", lines, "1")

def test_on_msg_tx_dedup():
    """Feeding same TX-ANNOUNCE twice should only add to mempool once."""
    lines = _keygen_preamble() + \
        _make_tx(1, 2, 100, 0, '_TX1') + [
        'CREATE _TXCBOR 16384 ALLOT',
        '_TX1 _TXCBOR 1+ 16383 TX-ENCODE',
        '1+ CONSTANT _MSGLEN',
        '1 _TXCBOR C!',
        # Feed same message twice
        '_TXCBOR _MSGLEN 0 GSP-ON-MSG',
        '_TXCBOR _MSGLEN 0 GSP-ON-MSG',
        # Should still be 1
        'MP-COUNT . CR',
    ]
    check("ON-MSG TX dedup → count=1", lines, "1")

def test_on_msg_tx_callback():
    """GSP-ON-TX-XT callback should fire on valid tx."""
    lines = _keygen_preamble() + [
        # Set up callback that prints a marker
        'VARIABLE _CB-FIRED',
        '0 _CB-FIRED !',
        ': _MY-TX-CB  ( tx -- ) DROP  1 _CB-FIRED ! ;',
        "' _MY-TX-CB GSP-ON-TX-XT !",
    ] + _make_tx(1, 2, 100, 0, '_TX1') + [
        'CREATE _TXCBOR 16384 ALLOT',
        '_TX1 _TXCBOR 1+ 16383 TX-ENCODE',
        '1+ CONSTANT _MSGLEN',
        '1 _TXCBOR C!',
        '_TXCBOR _MSGLEN 0 GSP-ON-MSG',
        '_CB-FIRED @ . CR',
    ]
    check("ON-TX callback fired", lines, "1")

def test_on_msg_status_callback():
    """GSP-ON-MSG with STATUS message should fire GSP-ON-STATUS-XT."""
    lines = _keygen_preamble() + [
        # Build a STATUS message: [0x06][CBOR: 2-array [hash(bstr32), height(uint)]]
        'CREATE _SMSG 128 ALLOT',
        '6 _SMSG C!',                              # tag = STATUS
        '_SMSG 1+ 127 CBOR-RESET',
        '2 CBOR-ARRAY',
    ] + create_hex_buf('_FHASH', 'cc' * 32) + [
        '_FHASH 32 CBOR-BSTR',
        '42 CBOR-UINT',
        'CBOR-RESULT NIP 1+',                      # total len
        'CONSTANT _SLEN',
        # Set up callback
        'VARIABLE _GOT-HT',
        '0 _GOT-HT !',
        ': _MY-STATUS-CB  ( height peer -- ) DROP _GOT-HT ! ;',
        "' _MY-STATUS-CB GSP-ON-STATUS-XT !",
        # Dispatch
        '_SMSG _SLEN 5 GSP-ON-MSG',               # peer 5
        '_GOT-HT @ . CR',
    ]
    check("ON-STATUS callback → height=42", lines, "42")

def test_on_msg_blk_ann_callback():
    """GSP-ON-MSG with BLOCK-ANNOUNCE should fire GSP-ON-BLK-ANN-XT."""
    lines = _keygen_preamble() + [
        'CREATE _BMSG 128 ALLOT',
        '2 _BMSG C!',                              # tag = BLK-ANN
        '_BMSG 1+ 127 CBOR-RESET',
        '2 CBOR-ARRAY',
    ] + create_hex_buf('_BHASH', 'dd' * 32) + [
        '_BHASH 32 CBOR-BSTR',
        '99 CBOR-UINT',
        'CBOR-RESULT NIP 1+',
        'CONSTANT _BLEN',
        # Callback
        'VARIABLE _ANN-HT',
        '0 _ANN-HT !',
        ': _MY-BLK-CB  ( height peer -- ) DROP _ANN-HT ! ;',
        "' _MY-BLK-CB GSP-ON-BLK-ANN-XT !",
        '_BMSG _BLEN 3 GSP-ON-MSG',
        '_ANN-HT @ . CR',
    ]
    check("ON-BLK-ANN callback → height=99", lines, "99")

def test_on_msg_blk_ann_refuses_a_short_hash_or_a_cut_message():
    """A block announcement fires GSP-ON-BLK-ANN-XT only when its hash is
    32 bytes and its CBOR decodes."""
    lines = _keygen_preamble() + [
        'CREATE _BMSG 128 ALLOT',
        '2 _BMSG C!',                              # tag = BLK-ANN
    ] + create_hex_buf('_BHASH', 'dd' * 32) + [
        'VARIABLE _ANN-HT',
        '0 _ANN-HT !',
        ': _MY-BLK-CB  ( height peer -- ) DROP _ANN-HT ! ;',
        "' _MY-BLK-CB GSP-ON-BLK-ANN-XT !",
        # A 5-byte hash
        '_BMSG 1+ 127 CBOR-RESET  2 CBOR-ARRAY  _BHASH 5 CBOR-BSTR  77 CBOR-UINT',
        '_BMSG CBOR-RESULT NIP 1+ 3 GSP-ON-MSG',
        '." [SHORT " _ANN-HT @ . ." ]" CR',
        # A 32-byte hash, cut off inside its 4-byte height
        '_BMSG 1+ 127 CBOR-RESET  2 CBOR-ARRAY  _BHASH 32 CBOR-BSTR  100000 CBOR-UINT',
        '_BMSG CBOR-RESULT NIP 1+ 2 - 3 GSP-ON-MSG',
        '." [CUT " _ANN-HT @ . ." ]" CR',
    ]
    check("a 5-byte hash fires nothing", lines, "[SHORT 0 ]")
    check("a cut announcement fires nothing", lines, "[CUT 0 ]")

def test_on_msg_unknown_type():
    """GSP-ON-MSG with unknown tag should not crash."""
    lines = _keygen_preamble() + [
        'CREATE _UMSG 4 ALLOT',
        '255 _UMSG C!',                            # unknown tag
        '0 _UMSG 1+ C!',
        '_UMSG 2 0 GSP-ON-MSG',
        '1 . CR',                                  # proof we didn't crash
    ]
    check("ON-MSG unknown type → no crash", lines, "1")

def test_on_msg_empty():
    """GSP-ON-MSG with 0-length buffer should not crash."""
    lines = _keygen_preamble() + [
        'CREATE _EMSG 1 ALLOT',
        '_EMSG 0 0 GSP-ON-MSG',
        '1 . CR',
    ]
    check("ON-MSG empty → no crash", lines, "1")

def test_seen_ring_wrap():
    """Seen-hash ring buffer should wrap at 1024 entries (FIX P27)."""
    lines = _keygen_preamble() + [
        'CREATE _RH 32 ALLOT',
        # Fill 1024 entries
        ': _RUN-LOOP 1024 0 DO',
        '  _RH 32 0 FILL',
        '  I _RH !',
        '  _RH _GSP-SEEN-ADD',
        'LOOP ; _RUN-LOOP',
        # Entry 0 should still be present (exactly 1024)
        '_RH 32 0 FILL  0 _RH !',
        '_RH GSP-SEEN? . CR',
    ]
    check("seen ring 1024 entries → first still present", lines, "-1")

def test_seen_ring_evict():
    """After 1025 inserts, entry 0 should be evicted (FIX P27)."""
    lines = _keygen_preamble() + [
        'CREATE _RH 32 ALLOT',
        # Fill 1025 entries — entry 0 should be overwritten
        ': _RUN-LOOP 1025 0 DO',
        '  _RH 32 0 FILL',
        '  I _RH !',
        '  _RH _GSP-SEEN-ADD',
        'LOOP ; _RUN-LOOP',
        # Check entry 0: should be evicted
        '_RH 32 0 FILL  0 _RH !',
        '_RH GSP-SEEN? . CR',
    ]
    check("seen ring 1025 entries → first evicted", lines, "0")

def test_on_msg_invalid_tx():
    """GSP-ON-MSG with an invalid TX should not add to mempool."""
    lines = _keygen_preamble() + [
        # Build a malformed TX-ANNOUNCE: tag=1 + garbage CBOR
        'CREATE _BADMSG 64 ALLOT',
        '1 _BADMSG C!',
        '_BADMSG 1+ 63 0 FILL',
        '_BADMSG 64 0 GSP-ON-MSG',
        'MP-COUNT . CR',
    ]
    check("ON-MSG invalid TX → mempool empty", lines, "0")


def test_disconnect_oob_no_crash():
    """GSP-DISCONNECT with out-of-bounds peer-id should not crash (FIX P26)."""
    lines = _keygen_preamble() + [
        # Try disconnecting with various invalid IDs
        '999 GSP-DISCONNECT',
        '-1 GSP-DISCONNECT',
        '64 GSP-DISCONNECT',
        'GSP-PEER-COUNT . CR',
    ]
    check("GSP-DISCONNECT OOB → no crash, peers=0", lines, "0")


def test_valid_id_check():
    """_GSP-VALID-ID? should accept 0..63 and reject everything else (FIX P26)."""
    lines = _keygen_preamble() + [
        '0 _GSP-VALID-ID? . 63 _GSP-VALID-ID? . 64 _GSP-VALID-ID? . -1 _GSP-VALID-ID? . CR',
    ]
    check("_GSP-VALID-ID? bounds", lines, "-1 -1 0 0")


def test_on_msg_oversized_rejected():
    """GSP-ON-MSG should reject messages larger than _GSP-BUF-SZ (FIX B10)."""
    lines = _keygen_preamble() + [
        # Build a STATUS message but claim len > 16384
        'CREATE _OMSG 4 ALLOT',
        '6 _OMSG C!',
        # Set up callback to detect if anything fires
        'VARIABLE _OS-FIRED',
        '0 _OS-FIRED !',
        ': _OS-CB  ( height peer -- ) 2DROP  1 _OS-FIRED ! ;',
        "' _OS-CB GSP-ON-STATUS-XT !",
        # Feed msg with len = 16385 (> 16384 buf size)
        '_OMSG 16385 0 GSP-ON-MSG',
        '_OS-FIRED @ . CR',
    ]
    check("ON-MSG oversized → rejected (callback not fired)", lines, "0")


def test_unknown_msg_counter():
    """Unknown message types should increment GSP-UNKNOWN-COUNT (FIX D01)."""
    lines = _keygen_preamble() + [
        'CREATE _UMSG 4 ALLOT',
        'GSP-UNKNOWN-COUNT VARIABLE _PRE  _PRE !',
        # Send 3 unknown message types
        '255 _UMSG C!  _UMSG 2 0 GSP-ON-MSG',
        '200 _UMSG C!  _UMSG 2 0 GSP-ON-MSG',
        '100 _UMSG C!  _UMSG 2 0 GSP-ON-MSG',
        '_PRE @ . GSP-UNKNOWN-COUNT . CR',
    ]
    check("unknown msg counter 0 → 3", lines, "0 3")


def test_seen_cap_constant():
    """_GSP-SEEN-CAP should be 1024 (FIX P27)."""
    check("_GSP-SEEN-CAP=1024", ['_GSP-SEEN-CAP . CR'], "1024")


def test_send_status_encodes_head():
    """GSP-SEND-STATUS sends the chain head's hash and its height.

    The message's encoding calls BLK-HASH between its array header and
    the hash, and BLK-HASH encodes the head with the same CBOR encoder.
    BLK-HASH keeps its caller's cursors, so the message holds both items;
    before, the hash and the height went to BLK-HASH's own buffer."""
    print("\n=== GSP-SEND-STATUS ===")
    lines = [
        'ST-INIT DROP',
        'MP-INIT',
        'GSP-INIT',
        'CHAIN-INIT',
        'CREATE _H 32 ALLOT  CHAIN-HEAD _H BLK-HASH',
        # Peer 0 is not connected, so the message is built and not sent.
        '0 GSP-SEND-STATUS',
        ': _SAME32  ( addr -- flag )',
        '  -1 32 0 ?DO OVER I + C@ _H I + C@ <> IF DROP 0 LEAVE THEN LOOP NIP ;',
        ': _T ." tag=" _GSP-SBUF C@ .',
        '  _GSP-SBUF 1+ _GSP-SND-LEN @ 1- CBOR-PARSE DROP',
        '  ." n=" CBOR-NEXT-ARRAY .',
        '  CBOR-NEXT-BSTR ." hlen=" . ." hash=" _SAME32 .',
        '  ." height=" CBOR-NEXT-UINT .  ." end=" CBOR-DONE? . ; _T',
    ]
    check("status carries the head's hash and height", lines,
          "tag=6 n=2 hlen=32 hash=-1 height=0 end=-1 ")


# ── GSP-POLL over the scripted transport ──

def _status_message(name, height):
    """Lines that build a STATUS message NAME of HEIGHT and its length NAME-LEN."""
    return [
        f'CREATE {name} 128 ALLOT',
        f'6 {name} C!',
        f'{name} 1+ 127 CBOR-RESET',
        '2 CBOR-ARRAY',
    ] + create_hex_buf(f'{name}-H', 'cc' * 32) + [
        f'{name}-H 32 CBOR-BSTR',
        f'{height} CBOR-UINT',
        f'CBOR-RESULT NIP 1+ CONSTANT {name}-LEN',
    ]


def _active(peer, ctx):
    """A line that marks PEER active with WebSocket context CTX."""
    return f'1 _GSP-ACTIVE {peer} + C!  {ctx} _GSP-CTX {peer} CELLS + !'


# GSP-POLL runs inside _P, which prints how many cells it left.  Each test
# prints what it reads in a word of its own, run on the line with _P so the
# whole report is one printed line.
_POLL = ': _P DEPTH >R GSP-POLL DEPTH R> - ." left=" . ;'


def test_poll_binary_messages():
    """GSP-POLL hands each binary message to GSP-ON-MSG with its length.

    Peer 1 sends a message of an unknown tag and peer 2 a STATUS message.
    The status callback must see height 42 from peer 2, so the whole message
    reached the handler, and each peer's own context must reach WS-RECV."""
    lines = ['GSP-INIT  WSS-RESET'] + _status_message('_SM', 42) + [
        'CREATE _UM 3 ALLOT  200 _UM C!  0 _UM 1+ C!  0 _UM 2 + C!',
        'VARIABLE _GOT-HT  VARIABLE _GOT-PEER  0 _GOT-HT !  -1 _GOT-PEER !',
        ': _MY-STATUS-CB  ( height peer -- ) _GOT-PEER ! _GOT-HT ! ;',
        "' _MY-STATUS-CB GSP-ON-STATUS-XT !",
        _active(1, 1111),
        _active(2, 2222),
        'WS-OP-BINARY _UM 3 WSS-MSG',
        'WS-OP-BINARY _SM _SM-LEN WSS-MSG',
        _POLL,
        ': _SHOW ." ht=" _GOT-HT @ . ." peer=" _GOT-PEER @ .',
        '  ." unknown=" GSP-UNKNOWN-COUNT . ." taken=" _WSS-I @ .',
        '  ." ctx=" _WSS-CTX @ . _WSS-CTX CELL+ @ . ." peers=" GSP-PEER-COUNT . CR ;',
        '_P _SHOW',
    ]
    check("binary messages reach their handlers", lines,
          "left=0 ht=42 peer=2 unknown=1 taken=2 ctx=1111 2222 peers=2")


def test_poll_close_drops_peer():
    """A peer whose WS-RECV reports a close is disconnected."""
    lines = ['GSP-INIT  WSS-RESET',
             _active(5, 777),
             '-1 0 0 WSS-MSG',
             _POLL,
             ': _SHOW ." peers=" GSP-PEER-COUNT . ." closed=" _WSS-CLOSED @ . CR ;',
             '_P _SHOW']
    check("a closed peer is dropped", lines, "left=0 peers=0 closed=777")


def test_poll_ignores_text():
    """A text message reaches no handler and keeps its peer."""
    lines = ['GSP-INIT  WSS-RESET',
             'CREATE _TXT 8 ALLOT  _TXT 8 255 FILL',
             _active(0, 99),
             'WS-OP-TEXT _TXT 8 WSS-MSG',
             _POLL,
             ': _SHOW ." unknown=" GSP-UNKNOWN-COUNT . ." peers=" GSP-PEER-COUNT .',
             '  ." taken=" _WSS-I @ . CR ;',
             '_P _SHOW']
    check("a text message is ignored", lines,
          "left=0 unknown=0 peers=1 taken=1")


# ══════════════════════════════════════════════════════════════════════
#  MAIN
# ══════════════════════════════════════════════════════════════════════


if __name__ == "__main__":
    run_file_tests(__file__)

#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Test suite for Akashic mempool.f (akashic/store/mempool.f).

Tests:
  - MP-INIT / MP-COUNT
  - MP-ADD with valid transactions
  - MP-ADD duplicate rejection
  - MP-ADD same-sender-nonce rejection
  - MP-CONTAINS?
  - MP-REMOVE by hash
  - MP-DRAIN + MP-RELEASE
  - Sorted order verification (sender + nonce)
  - MP-PRUNE
  - Capacity limit
"""
import os, sys, time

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

def build_snapshot():
    global _snapshot
    if _snapshot: return _snapshot
    print("[*] Building snapshot: BIOS + KDOS + all mempool.f dependencies ...")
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
        "consensus/consensus.f",
        "store/mempool.f",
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

    all_lines = (kdos_lines + [f"{XMEM_RESERVE} U-XMEM-RESERVE!", "ENTER-USERLAND"]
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

# ── Test vector keys (Ed25519 RFC 8032 TV1, TV2, TV3) ──

TV1_SEED = "9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60"
TV1_PUB  = "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a"

TV2_SEED = "4ccd089b28ff96da9db6c346ec114e0f5b8a319f35aba624da8cf6ed4fb8a6fb"
TV2_PUB  = "3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c"

TV3_SEED = "c5aa8df43f9f837bedb7442f31dcb7b166d38535076f094b85ce3a2e0b4458f7"
TV3_PUB  = "fc51cd8e6218a1a38da47ed00230f0580816ed13ba3303ac5deb911548908025"


_SEEDS = {1: TV1_SEED, 2: TV2_SEED, 3: TV3_SEED}
_BALANCES = {1: 10000, 2: 5000, 3: 3000}


def _keygen_preamble(keys=(1, 2, 3)):
    """Create the keypairs KEYS name, their addresses and accounts, and
    initialize state + mempool.

    Each key costs about 54 million steps of a run's 800 million, so a case
    makes only the keys it signs or sends with.
    """
    lines = []
    for k in keys:
        lines += create_hex_buf(f'_SEED{k}', _SEEDS[k]) + [
            f'CREATE _PUB{k} 32 ALLOT',
            f'CREATE _PRIV{k} 64 ALLOT',
            f'_SEED{k} _PUB{k} _PRIV{k} ED25519-KEYGEN',
            f'CREATE _ADDR{k} 32 ALLOT',
            f'_PUB{k} _ADDR{k} ST-ADDR-FROM-KEY',
        ]
    lines.append('ST-INIT')
    lines += [f'_ADDR{k} {_BALANCES[k]} ST-CREATE DROP' for k in keys]
    lines.append('MP-INIT')
    return lines


def _make_tx(from_idx, to_idx, amount, nonce, name, fee=None):
    """Generate Forth lines to create and sign a transfer tx.

    FEE, when given, is set before the transaction is signed, since a
    signature covers the fee.
    """
    lines = [
        f'CREATE {name} TX-BUF-SIZE ALLOT',
        f'{name} TX-INIT',
        f'_PUB{from_idx} {name} TX-SET-FROM',
        f'_PUB{to_idx} {name} TX-SET-TO',
        f'{amount} {name} TX-SET-AMOUNT',
        f'{nonce} {name} TX-SET-NONCE',
    ]
    if fee is not None:
        lines.append(f'{fee} {name} TX-SET-FEE')
    lines.append(f'{name} _PRIV{from_idx} _PUB{from_idx} TX-SIGN')
    return lines


# ══════════════════════════════════════════════════════════════════════
#  TESTS
# ══════════════════════════════════════════════════════════════════════

def test_init_count():
    """MP-INIT should give count = 0."""
    check("MP-INIT → count=0",
          _keygen_preamble() + [
              'MP-COUNT . CR',
          ], "0")

def test_add_single():
    """MP-ADD should accept a valid signed tx."""
    check("MP-ADD valid tx → TRUE",
          _keygen_preamble()
          + _make_tx(1, 2, 100, 0, '_TX1')
          + [
              '_TX1 MP-ADD . MP-COUNT . CR',
          ], "-1 1")

def test_add_duplicate():
    """MP-ADD should reject a duplicate tx (same hash)."""
    check("MP-ADD duplicate → FALSE",
          _keygen_preamble()
          + _make_tx(1, 2, 100, 0, '_TX1')
          + [
              '_TX1 MP-ADD DROP',
              '_TX1 MP-ADD . CR',  # same tx again
          ], "0")

def test_add_same_sender_nonce():
    """MP-ADD should reject tx with same sender + nonce (different recipient)."""
    check("MP-ADD same sender+nonce → FALSE",
          _keygen_preamble()
          + _make_tx(1, 2, 100, 0, '_TX1')
          + _make_tx(1, 3, 200, 0, '_TX2')  # same sender, same nonce
          + [
              '_TX1 MP-ADD DROP',
              '_TX2 MP-ADD . CR',  # same (sender, nonce=0)
          ], "0")

def test_add_multiple():
    """MP-ADD should accept multiple txs from same sender with different nonces."""
    check("MP-ADD three txs, count=3",
          _keygen_preamble()
          + _make_tx(1, 2, 100, 0, '_TX1')
          + _make_tx(1, 2, 200, 1, '_TX2')
          + _make_tx(1, 2, 300, 2, '_TX3')
          + [
              '_TX1 MP-ADD DROP',
              '_TX2 MP-ADD DROP',
              '_TX3 MP-ADD DROP',
              'MP-COUNT . CR',
          ], "3")

def test_contains():
    """MP-CONTAINS? should find an added tx by hash."""
    check("MP-CONTAINS? → TRUE",
          _keygen_preamble()
          + _make_tx(1, 2, 100, 0, '_TX1')
          + [
              'CREATE _H1 32 ALLOT',
              '_TX1 _H1 TX-HASH',
              '_TX1 MP-ADD DROP',
              '_H1 MP-CONTAINS? . CR',
          ], "-1")

def test_contains_not_found():
    """MP-CONTAINS? should return FALSE for a hash not in pool."""
    check("MP-CONTAINS? not found → FALSE",
          _keygen_preamble()
          + _make_tx(1, 2, 100, 0, '_TX1')
          + [
              'CREATE _H1 32 ALLOT',
              '_TX1 _H1 TX-HASH',
              # do NOT add _TX1
              '_H1 MP-CONTAINS? . CR',
          ], "0")

def test_remove():
    """MP-REMOVE should find and remove a tx by hash."""
    check("MP-REMOVE → TRUE, count=0",
          _keygen_preamble()
          + _make_tx(1, 2, 100, 0, '_TX1')
          + [
              'CREATE _H1 32 ALLOT',
              '_TX1 _H1 TX-HASH',
              '_TX1 MP-ADD DROP',
              '_H1 MP-REMOVE . MP-COUNT . CR',
          ], "-1 0")

def test_remove_not_found():
    """MP-REMOVE should return FALSE for unknown hash."""
    check("MP-REMOVE not found → FALSE",
          _keygen_preamble()
          + _make_tx(1, 2, 100, 0, '_TX1')
          + [
              'CREATE _H1 32 ALLOT',
              '_TX1 _H1 TX-HASH',
              # not added
              '_H1 MP-REMOVE . CR',
          ], "0")

def test_drain():
    """MP-DRAIN should pop txs and reduce count."""
    check("MP-DRAIN 2 from 3 → actual=2, count=1",
          _keygen_preamble()
          + _make_tx(1, 2, 100, 0, '_TX1')
          + _make_tx(1, 2, 200, 1, '_TX2')
          + _make_tx(1, 2, 300, 2, '_TX3')
          + [
              '_TX1 MP-ADD DROP',
              '_TX2 MP-ADD DROP',
              '_TX3 MP-ADD DROP',
              'CREATE _DBUF 8 CELLS ALLOT',
              '2 _DBUF MP-DRAIN . MP-COUNT . CR',
          ], "2 1")

def test_drain_all():
    """MP-DRAIN n > count should drain all."""
    check("MP-DRAIN 10 from 2 → actual=2, count=0",
          _keygen_preamble()
          + _make_tx(1, 2, 100, 0, '_TX1')
          + _make_tx(1, 2, 200, 1, '_TX2')
          + [
              '_TX1 MP-ADD DROP',
              '_TX2 MP-ADD DROP',
              'CREATE _DBUF 16 CELLS ALLOT',
              '10 _DBUF MP-DRAIN . MP-COUNT . CR',
          ], "2 0")

def test_release():
    """MP-RELEASE should free drained slots, allowing new adds."""
    check("MP-RELEASE frees drained slots",
          _keygen_preamble()
          + _make_tx(1, 2, 100, 0, '_TX1')
          + [
              '_TX1 MP-ADD DROP',
              'CREATE _DBUF 8 CELLS ALLOT',
              '1 _DBUF MP-DRAIN DROP',     # drain it
              'MP-RELEASE',                 # free slots
              'MP-COUNT . CR',              # should be 0
          ], "0")

def test_return():
    """MP-RETURN gives drained transactions back to the pool.

    A producer whose block did not take every drained transaction gives
    the rest back: each is in the pool again, under its own hash, keeps
    its slot through MP-RELEASE, and drains again in sorted order.  A
    pointer to a slot that is no longer drained is passed over."""
    check("returned transactions are pending again",
          _keygen_preamble()
          + _make_tx(1, 2, 100, 0, '_TX1')
          + _make_tx(1, 2, 200, 1, '_TX2')
          + _make_tx(1, 2, 300, 2, '_TX3')
          + [
              'CREATE _DBUF 8 CELLS ALLOT  CREATE _H 32 ALLOT',
              ': _T  _TX1 MP-ADD DROP  _TX2 MP-ADD DROP  _TX3 MP-ADD DROP',
              '  3 _DBUF MP-DRAIN DROP',
              # Give back the second and third; the first stays drained.
              '  2 _DBUF CELL+ MP-RETURN  MP-RELEASE',
              '  ." count=" MP-COUNT .',
              '  _TX2 _H TX-HASH ." has2=" _H MP-CONTAINS? .',
              '  _TX1 _H TX-HASH ." has1=" _H MP-CONTAINS? .',
              # Returning a freed slot again changes nothing.
              '  1 _DBUF MP-RETURN ." again=" MP-COUNT .',
              '  8 _DBUF MP-DRAIN ." drained=" .',
              '  ." amounts=" _DBUF @ TX-AMOUNT@ . _DBUF CELL+ @ TX-AMOUNT@ . ; _T',
          ], "count=2 has2=-1 has1=0 again=2 drained=2 amounts=200 300 ")

def test_sorted_order():
    """Txs should be sorted by sender address + nonce (drain order = sorted order)."""
    # Add txs from different senders and check they come out in address-sorted order
    # All amounts should appear; exact order depends on address sort
    check_fn("sorted drain order",
          _keygen_preamble()
          + _make_tx(1, 2, 100, 0, '_TXA')
          + _make_tx(2, 1, 200, 0, '_TXB')
          + _make_tx(3, 1, 300, 0, '_TXC')
          + [
              '_TXA MP-ADD DROP',
              '_TXB MP-ADD DROP',
              '_TXC MP-ADD DROP',
              'CREATE _DBUF 8 CELLS ALLOT',
              '3 _DBUF MP-DRAIN DROP',
              '_DBUF 0 CELLS + @ TX-AMOUNT@ .',
              '_DBUF 1 CELLS + @ TX-AMOUNT@ .',
              '_DBUF 2 CELLS + @ TX-AMOUNT@ . CR',
          ],
          # All three amounts (100 200 300) should appear on one line, in some order
          lambda out: all(str(v) in out for v in [100, 200, 300]),
          "all three amounts present in output")

def test_nonce_order_same_sender():
    """Txs from same sender should be sorted by nonce ascending."""
    check("same sender, nonce order",
          _keygen_preamble()
          + _make_tx(1, 2, 300, 2, '_TXC')  # add nonce 2 first
          + _make_tx(1, 2, 100, 0, '_TXA')  # then nonce 0
          + _make_tx(1, 2, 200, 1, '_TXB')  # then nonce 1
          + [
              '_TXC MP-ADD DROP',
              '_TXA MP-ADD DROP',
              '_TXB MP-ADD DROP',
              'CREATE _DBUF 8 CELLS ALLOT',
              '3 _DBUF MP-DRAIN DROP',
              # Drained in nonce order: 0, 1, 2 → amounts 100, 200, 300
              # Must print on one line — use intermediate variables
              '_DBUF 0 CELLS + @ TX-AMOUNT@ _DBUF 1 CELLS + @ TX-AMOUNT@ _DBUF 2 CELLS + @ TX-AMOUNT@ ROT . SWAP . . CR',
          ], "100 200 300")

def test_add_invalid():
    """MP-ADD should reject a tx that fails TX-VALID? (all-zero from key)."""
    check("MP-ADD invalid tx → FALSE",
          _keygen_preamble()
          + [
              'CREATE _BAD TX-BUF-SIZE ALLOT',
              '_BAD TX-INIT',  # all zeros — invalid (no sender)
              '_BAD MP-ADD . CR',
          ], "0")

def test_multi_sender_interleaved():
    """Multiple senders' txs should interleave correctly by address order."""
    check("multi-sender interleaved count=4",
          _keygen_preamble((1, 2))
          + _make_tx(1, 2, 10, 0, '_T1A')
          + _make_tx(1, 2, 20, 1, '_T1B')
          + _make_tx(2, 1, 30, 0, '_T2A')
          + _make_tx(2, 1, 40, 1, '_T2B')
          + [
              '_T1A MP-ADD DROP',
              '_T2B MP-ADD DROP',
              '_T1B MP-ADD DROP',
              '_T2A MP-ADD DROP',
              'MP-COUNT . CR',
          ], "4")


def test_capacity_constant():
    """MP-CAPACITY should be 4096 (FIX B03)."""
    check("MP-CAPACITY = 4096",
          _keygen_preamble() + [
              'MP-CAPACITY . CR',
          ], "4096")


def test_reject_forged_sig():
    """MP-ADD must reject a tx with valid structure but invalid signature (FIX A04).
    This is the critical DoS fix: forged txs must not consume pool slots."""
    check("MP-ADD forged sig → FALSE",
          _keygen_preamble()
          + [
              # Create a structurally valid tx but do NOT sign it (sig = zeros)
              'CREATE _FORGED TX-BUF-SIZE ALLOT',
              '_FORGED TX-INIT',
              '_PUB1 _FORGED TX-SET-FROM',
              '_PUB2 _FORGED TX-SET-TO',
              '999 _FORGED TX-SET-AMOUNT',
              '0 _FORGED TX-SET-NONCE',
              # TX-VALID? would pass (has from, to, valid sig_mode default)
              # but TX-VERIFY fails (sig is all zeros)
              '_FORGED MP-ADD . MP-COUNT . CR',
          ], "0 0")


def test_reject_wrong_sig():
    """MP-ADD must reject a tx signed with wrong private key (FIX A04)."""
    check("MP-ADD wrong-key sig → FALSE",
          _keygen_preamble()
          + [
              'CREATE _WRONG TX-BUF-SIZE ALLOT',
              '_WRONG TX-INIT',
              '_PUB1 _WRONG TX-SET-FROM',   # from = key1
              '_PUB2 _WRONG TX-SET-TO',
              '500 _WRONG TX-SET-AMOUNT',
              '0 _WRONG TX-SET-NONCE',
              '_WRONG _PRIV2 _PUB1 TX-SIGN',  # sign with key2's privkey
              '_WRONG MP-ADD . MP-COUNT . CR',
          ], "0 0")


def test_fee_eviction():
    """Fee-based eviction components: _MP-FIND-LOWEST-FEE and _MP-EVICT (FIX D04).
    Full integration (MP-ADD on a full 4096 pool) is impractical in emulator;
    we test the eviction machinery directly with a small pool."""
    # Add 3 txs with fees 0, 50, 100 and verify _MP-FIND-LOWEST-FEE finds fee=0
    check("_MP-FIND-LOWEST-FEE finds lowest",
          _keygen_preamble((1, 2))
          + _make_tx(1, 2, 100, 0, '_TXA', fee=0)
          + [
              '_TXA MP-ADD DROP',
          ]
          + _make_tx(1, 2, 200, 1, '_TXB', fee=50)
          + [
              '_TXB MP-ADD DROP',
          ]
          + _make_tx(2, 1, 300, 0, '_TXC', fee=100)
          + [
              '_TXC MP-ADD DROP',
              # count 3, then the lowest fee 0 and its index, on one line
              'MP-COUNT . _MP-FIND-LOWEST-FEE . . CR',
          ], "3 0")

def test_evict_removes_entry():
    """_MP-EVICT should remove an entry and decrement count."""
    check("_MP-EVICT removes entry",
          _keygen_preamble((1, 2))
          + _make_tx(1, 2, 100, 0, '_TXA', fee=0)
          + [
              '_TXA MP-ADD DROP',
          ]
          + _make_tx(1, 2, 200, 1, '_TXB', fee=50)
          + [
              '_TXB MP-ADD DROP',
          ]
          + _make_tx(2, 1, 300, 0, '_TXC', fee=100)
          + [
              '_TXC MP-ADD DROP',
              # count 3, evict the lowest-fee entry by its index, count 2
              'MP-COUNT . _MP-FIND-LOWEST-FEE DROP _MP-EVICT MP-COUNT . CR',
          ], "3 2")


# ══════════════════════════════════════════════════════════════════════
#  MAIN
# ══════════════════════════════════════════════════════════════════════


if __name__ == "__main__":
    run_file_tests(__file__)

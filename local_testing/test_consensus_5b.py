#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Test suite for Phase 5b consensus hardening + PoSA.

Tests:
  - CON-POSA constant
  - CON-SET-KEYS / signing context
  - CON-SEAL unified dispatch with stored keys (PoA, PoS)
  - Anti-grinding: _CON-ANCHOR-HASH uses block[height-2]
  - PoSA election + check + seal
  - Genesis encode / decode round-trip
"""
import os, re, sys, time

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
ROOT_DIR   = os.path.abspath(os.path.join(SCRIPT_DIR, ".."))
EMU_DIR    = os.environ.get(
    "MEGAPAD_ROOT", os.path.abspath(os.path.join(ROOT_DIR, "..", "megapad"))
)

# Dependency file paths (in load order)

sys.path.insert(0, EMU_DIR)
from asm import assemble
from emulator.system import MegapadSystem
from forth_snapshot import run_file_tests, transcript_checks, module_source_lines

BIOS_PATH = os.path.join(EMU_DIR, "bios.asm")
KDOS_PATH = os.path.join(EMU_DIR, "kdos.f")

# ── Emulator helpers (same pattern as test_consensus.py) ──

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

def _next_line_chunk(data, pos):
    nl = data.find(b'\n', pos)
    return data[pos:nl+1] if nl != -1 else data[pos:]

def capture_uart(sys_obj):
    buf = []
    sys_obj.uart.on_tx = lambda b: buf.append(b)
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
    print("[*] Building snapshot: BIOS + KDOS + consensus.f + genesis.f ...")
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
        "store/genesis.f",
    ))

    helpers = [
        'CREATE _TB 512 ALLOT  VARIABLE _TL',
        ': TR  0 _TL ! ;',
        ': TC  ( c -- ) _TB _TL @ + C!  1 _TL +! ;',
        ': TA  ( -- addr u ) _TB _TL @ ;',
        ': .HEX  ( addr n -- ) FMT-.HEX ;',
    ]

    sys_obj = MegapadSystem(ram_size=1024*1024, ext_mem_size=16 * (1 << 20))
    buf = capture_uart(sys_obj)
    sys_obj.load_binary(0, bios_code)
    sys_obj.boot()

    all_lines = (kdos_lines + ["ENTER-USERLAND"]
                 + dep_lines
                 + helpers)
    payload = "\n".join(all_lines) + "\n"
    data = payload.encode(); pos = 0; steps = 0; mx = 800_000_000
    while steps < mx:
        if sys_obj.cpu.halted: break
        if sys_obj.cpu.idle and not sys_obj.uart.has_rx_data:
            if pos < len(data):
                chunk = _next_line_chunk(data, pos)
                sys_obj.uart.inject_input(chunk); pos += len(chunk)
            else: break
            continue
        batch = sys_obj.run_batch(min(100_000, mx - steps))
        steps += max(batch, 1)
    text = uart_text(buf)
    errors = []
    for l in text.strip().split('\n'):
        if '?' in l and 'not found' in l.lower():
            errors.append(l.strip())
            print(f"  [!] {l.strip()}")
    if errors:
        print(f"  [FATAL] {len(errors)} 'not found' errors during load!")
        print(f"  Aborting — modules failed to compile cleanly.")
        for l in text.strip().split('\n')[-30:]:
            print(f"    {l}")
        sys.exit(1)
    _snapshot = (bios_code, bytes(sys_obj.cpu.mem), save_cpu_state(sys_obj.cpu),
                 bytes(sys_obj._ext_mem))
    print(f"[*] Snapshot ready.  {steps:,} steps in {time.time()-t0:.1f}s")
    return _snapshot

def run_forth(lines, max_steps=800_000_000):
    if _snapshot is None:
        build_snapshot()
    bios_code, mem_bytes, cpu_state, ext_mem_bytes = _snapshot
    sys_obj = MegapadSystem(ram_size=1024*1024, ext_mem_size=16 * (1 << 20))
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
    data = payload.encode(); pos = 0; steps = 0
    while steps < max_steps:
        if sys_obj.cpu.halted: break
        if sys_obj.cpu.idle and not sys_obj.uart.has_rx_data:
            if pos < len(data):
                chunk = _next_line_chunk(data, pos)
                sys_obj.uart.inject_input(chunk); pos += len(chunk)
            else: break
            continue
        batch = sys_obj.run_batch(min(100_000, max_steps - steps))
        steps += max(batch, 1)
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


# ── Test vector keys (from RFC 8032) ──

TV1_SEED = "9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60"
TV2_SEED = "4ccd089b28ff96da9db6c346ec114e0f5b8a319f35aba624da8cf6ed4fb8a6fb"
TV3_SEED = "c5aa8df43f9f837bedb7442f31dcb7b166d38535076f094b85ce3a2e0b4458f7"


def _keygen_preamble():
    """Create three keypairs, address buffers, initialize state."""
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
    ]
    return lines


# =================================================================
#  Tests — Phase 5b
# =================================================================

def test_compile():
    """Verify all modules load without errors."""
    print("\n=== Compile check (5b) ===")
    check("Module loaded (consensus + genesis)", ['1 2 + .'], "3")


def test_posa_constant():
    """CON-POSA = 3."""
    print("\n=== CON-POSA constant ===")
    check("CON-POSA", ['CON-POSA .'], "3")


def test_mode_posa():
    """Set consensus mode to PoSA and read back."""
    print("\n=== Mode selection: PoSA ===")
    check("set mode to PoSA",
          ['CON-POSA CON-MODE!  CON-MODE@ .'], "3")


def test_set_keys():
    """CON-SET-KEYS stores signing keys for CON-SEAL."""
    print("\n=== CON-SET-KEYS ===")
    lines = _keygen_preamble() + [
        '_PRIV1 _PUB1 CON-SET-KEYS',
        '." keys-set"',
    ]
    check("CON-SET-KEYS succeeds", lines, "keys-set")


def test_seal_poa_with_stored_keys():
    """CON-SEAL in PoA mode uses stored keys instead of being a no-op."""
    print("\n=== CON-SEAL PoA with stored keys ===")
    lines = _keygen_preamble() + [
        # Create account, add authority, set mode
        '_ADDR1 10000 ST-CREATE DROP',
        '_PUB1 CON-POA-ADD',
        'CON-POA CON-MODE!',
        # Store signing keys
        '_PRIV1 _PUB1 CON-SET-KEYS',
        # Create block
        f'CREATE _BK {2304} ALLOT',
        '_BK BLK-INIT',
        '1 _BK BLK-SET-HEIGHT',
        '1000 _BK BLK-SET-TIME',
        # Seal via unified dispatch
        '_BK CON-SEAL',
        # Check via unified dispatch
        '_BK CON-CHECK IF ." seal-ok" ELSE ." seal-fail" THEN',
    ]
    check("CON-SEAL PoA with stored keys", lines, "seal-ok")


def test_seal_poa_no_keys():
    """CON-SEAL in PoA mode without keys set should not crash."""
    print("\n=== CON-SEAL PoA without keys ===")
    lines = _keygen_preamble() + [
        '_ADDR1 10000 ST-CREATE DROP',
        '_PUB1 CON-POA-ADD',
        'CON-POA CON-MODE!',
        # Do NOT set keys
        f'CREATE _BK {2304} ALLOT',
        '_BK BLK-INIT',
        '1 _BK BLK-SET-HEIGHT',
        # Try seal — should be no-op, check should fail
        '_BK CON-SEAL',
        '_BK CON-CHECK IF ." check-ok" ELSE ." check-fail" THEN',
    ]
    check("CON-SEAL PoA no keys → check fails", lines, "check-fail")


def test_posa_elect_and_check():
    """Full PoSA cycle: add authority, stake, elect leader, seal, check."""
    print("\n=== PoSA elect + seal + check ===")
    lines = _keygen_preamble() + [
        # Create accounts with enough balance to stake
        '_ADDR1 10000 ST-CREATE DROP',
        # Add as PoA authority
        '_PUB1 CON-POA-ADD',
        # Set PoSA mode
        'CON-POSA CON-MODE!',
        # Manually stake: write stake amount into state
        # (In production this happens via stake tx, but we test directly)
        '200 0 _ST-STAKED-AT !',    # set account 0 stake to 200
        '0 0 _ST-UNSTAKE-AT !',     # not unstaking
        # Force epoch rebuild
        'CON-POS-EPOCH',
        # Verify validator set
        'CON-POS-VALIDATORS .',      # should be 1
        # Store signing keys
        '_PRIV1 _PUB1 CON-SET-KEYS',
        # Create block
        f'CREATE _BK {2304} ALLOT',
        '_BK BLK-INIT',
        '1 _BK BLK-SET-HEIGHT',
        '1000 _BK BLK-SET-TIME',
        # Seal via unified dispatch (PoSA path)
        '_BK CON-SEAL',
        # Check
        '_BK CON-CHECK IF ." posa-ok" ELSE ." posa-fail" THEN',
    ]
    check("PoSA elect+seal+check", lines, "posa-ok")


def test_posa_unauthorized():
    """PoSA check fails for a staker who is NOT an authority."""
    print("\n=== PoSA unauthorized staker ===")
    lines = _keygen_preamble() + [
        # Create two accounts
        '_ADDR1 10000 ST-CREATE DROP',
        '_ADDR2 10000 ST-CREATE DROP',
        # Only add key1 as authority
        '_PUB1 CON-POA-ADD',
        'CON-POSA CON-MODE!',
        # Stake account 2 (not an authority)
        '200 1 _ST-STAKED-AT !',
        '0 1 _ST-UNSTAKE-AT !',
        # Also stake account 1 (the authority)
        '200 0 _ST-STAKED-AT !',
        '0 0 _ST-UNSTAKE-AT !',
        'CON-POS-EPOCH',
        # Sign with key2 (staked but not authorized)
        '_PRIV2 _PUB2 CON-SET-KEYS',
        f'CREATE _BK {2304} ALLOT',
        '_BK BLK-INIT',
        '1 _BK BLK-SET-HEIGHT',
        '_BK CON-SEAL',
        # Check should fail (key2 not in authority table)
        '_BK CON-CHECK IF ." auth-ok" ELSE ." auth-fail" THEN',
    ]
    check("PoSA: unauthorized staker rejected", lines, "auth-fail")


def test_posa_count():
    """CON-POSA-COUNT returns number of staked authorities."""
    print("\n=== CON-POSA-COUNT ===")
    lines = _keygen_preamble() + [
        '_ADDR1 10000 ST-CREATE DROP',
        '_ADDR2 10000 ST-CREATE DROP',
        # Add both as authorities
        '_PUB1 CON-POA-ADD',
        '_PUB2 CON-POA-ADD',
        # Only stake account 1
        '200 0 _ST-STAKED-AT !',
        '0 0 _ST-UNSTAKE-AT !',
        'CON-POS-EPOCH',
        # Build PoSA set by electing on dummy block
        f'CREATE _BK {2304} ALLOT',
        '_BK BLK-INIT',
        '1 _BK BLK-SET-HEIGHT',
        '_BK CON-POSA-ELECT DROP',
        'CON-POSA-COUNT .',    # should be 1 (only account 1 is staked)
    ]
    check("CON-POSA-COUNT = 1 (one staked authority)", lines, "1")


def test_posa_words_keep_their_cells():
    """CON-POSA-ELECT ( blk -- addr ) and CON-POSA-CHECK ( blk -- flag )
    leave one cell each.  ELECT's stake walk once left its running total
    under the leader's address, and CHECK's authority test dropped a cell
    more than the index it had already compared, so a leader mismatch
    returned two cells and only an authorized block came out even."""
    print("\n=== PoSA words keep their cells ===")
    setup = _keygen_preamble() + [
        '_ADDR1 10000 ST-CREATE DROP',
        '_ADDR2 10000 ST-CREATE DROP',
        '_PUB1 CON-POA-ADD',
        'CON-POSA CON-MODE!',
        '200 0 _ST-STAKED-AT !',
        '0 0 _ST-UNSTAKE-AT !',
        'CON-POS-EPOCH',
        f'CREATE _BK {2304} ALLOT',
        '_BK BLK-INIT',
        '1 _BK BLK-SET-HEIGHT',
        '1000 _BK BLK-SET-TIME',
        'VARIABLE _D0',
    ]
    check("ELECT leaves the address alone", setup + [
        ': _T DEPTH _D0 !  _BK CON-POSA-ELECT DROP',
        '  DEPTH _D0 @ - ." left=" . ; _T',
    ], "left=0 ")
    check("CHECK on the elected authority's seal", setup + [
        '_PRIV1 _PUB1 CON-SET-KEYS  _BK CON-SEAL',
        ': _T DEPTH _D0 !  _BK CON-POSA-CHECK ." flag=" .',
        '  DEPTH _D0 @ - ." left=" . ; _T',
    ], "flag=-1 left=0 ")
    check("CHECK on a seal by someone else", setup + [
        '_PRIV2 _PUB2 CON-SET-KEYS  _BK CON-SEAL',
        ': _T DEPTH _D0 !  _BK CON-POSA-CHECK ." flag=" .',
        '  DEPTH _D0 @ - ." left=" . ; _T',
    ], "flag=0 left=0 ")


def _leader_pairs(out):
    """The validator stakes, and each ( seed leader ) pair, a run of the
    leader walk printed: seed is the seed hash's first eight bytes read
    as a big-endian unsigned number, leader the elected index."""
    m = re.search(r"stakes=\s*(\d+)\s+(\d+)\s+pairs:([\d\s]*)", out)
    assert m, "no stakes and pairs printed"
    stakes = [int(m.group(1)), int(m.group(2))]
    numbers = [int(n) for n in m.group(3).split()]
    return stakes, list(zip(numbers[0::2], numbers[1::2]))


def _documented_leader(seed, stakes):
    """docs/consensus/consensus.md: target = BE_u64(seed[0..7]) MOD the
    total stake, then the first validator whose running stake passes the
    target."""
    target = seed % sum(stakes)
    total = 0
    for index, stake in enumerate(stakes):
        total += stake
        if total > target:
            return index
    return len(stakes) - 1


def _check_leaders(out):
    stakes, pairs = _leader_pairs(out)
    assert len(pairs) == 32, f"expected 32 pairs, got {len(pairs)}"
    # The seeds with their top bit set, about half of them, are the ones a
    # signed reduction gets wrong: their target came out negative, so the
    # first validator led every time.  The sample must hold one whose
    # documented leader is another validator.
    high = [seed for seed, _ in pairs if seed >= 1 << 63]
    assert len(high) >= 8, f"only {len(high)} seeds with the top bit set"
    assert any(_documented_leader(seed, stakes) != 0 for seed in high), (
        "no top-bit seed whose documented leader is another validator")
    return all(leader == _documented_leader(seed, stakes) for seed, leader in pairs)


_LEADER_SETUP = [
    '_ADDR1 10000 ST-CREATE DROP',
    '_ADDR2 10000 ST-CREATE DROP',
    '100 0 _ST-STAKED-AT !  0 0 _ST-UNSTAKE-AT !',
    '300 1 _ST-STAKED-AT !  0 1 _ST-UNSTAKE-AT !',
    'CON-POS-EPOCH',
    f'CREATE _BK {2304} ALLOT',
    '_BK BLK-INIT',
]


def test_pos_leader_reads_the_seed_unsigned():
    """CON-POS-LEADER takes the seed's first eight bytes as an unsigned
    number, as docs/consensus/consensus.md defines it, so validators lead
    in proportion to stake.  The reduction was a signed MOD: a seed with
    its top bit set gave a negative target, and the first validator led
    for half of all seeds."""
    print("\n=== PoS leader reads the seed unsigned ===")
    lines = _keygen_preamble() + _LEADER_SETUP + [
        ': _ONE  ( h -- )  _BK BLK-SET-HEIGHT  _BK CON-POS-LEADER',
        '  0 CON-POS-VAL-KEY = IF 0 ELSE 1 THEN  _CON-SEED>U64 U. . ;',
        ': _RUN  ." stakes=" 0 CON-POS-VAL-STAKE . 1 CON-POS-VAL-STAKE .',
        '  ." pairs:" 33 1 DO I _ONE LOOP ; _RUN',
    ]
    check_fn("PoS leaders follow the unsigned seed", lines, _check_leaders,
             "a leader differs from BE_u64(seed) MOD total stake")


def test_posa_leader_reads_the_seed_unsigned():
    """CON-POSA-ELECT reduces the same seed the same way."""
    print("\n=== PoSA leader reads the seed unsigned ===")
    lines = _keygen_preamble() + _LEADER_SETUP + [
        '_PUB1 CON-POA-ADD  _PUB2 CON-POA-ADD',
        ': _ONE  ( h -- )  _BK BLK-SET-HEIGHT  _BK CON-POSA-ELECT',
        '  0 CON-POS-VAL-KEY = IF 0 ELSE 1 THEN  _CON-SEED>U64 U. . ;',
        ': _RUN  ." stakes=" 0 CON-POS-VAL-STAKE . 1 CON-POS-VAL-STAKE .',
        '  ." pairs:" 33 1 DO I _ONE LOOP ; _RUN',
    ]
    check_fn("PoSA leaders follow the unsigned seed", lines, _check_leaders,
             "a leader differs from BE_u64(seed) MOD total stake")


def test_genesis_chain_id():
    """GEN-CHAIN-ID! / GEN-CHAIN-ID@ round-trip."""
    print("\n=== Genesis chain ID ===")
    check("default chain ID",
          ['GEN-CHAIN-ID@ .'], "1")
    check("set chain ID",
          ['42 GEN-CHAIN-ID!  GEN-CHAIN-ID@ .'], "42")


def test_genesis_encode():
    """GEN-CREATE produces a non-empty CBOR payload."""
    print("\n=== Genesis encode ===")
    lines = _keygen_preamble() + [
        '_ADDR1 10000 ST-CREATE DROP',
        '_PUB1 CON-POA-ADD',
        'CON-POSA CON-MODE!',
        '42 GEN-CHAIN-ID!',
        'GEN-CREATE',
        'GEN-RESULT NIP .',  # print length (should be > 0)
    ]
    check_fn("GEN-CREATE produces payload",
             lines,
             lambda out: any(int(w) > 0 for w in out.split() if w.isdigit()),
             desc="expected non-zero length")


def _cbor_head(major, n):
    if n < 24:
        return bytes([major << 5 | n])
    for addl, size in ((24, 1), (25, 2), (26, 4), (27, 8)):
        if n < 1 << (8 * size):
            return bytes([major << 5 | addl]) + n.to_bytes(size, "big")


def _cbor_text(text):
    return _cbor_head(3, len(text)) + text.encode()


def _genesis(settings, authorities, balances):
    """A genesis map: SETTINGS as (key, CBOR value) pairs, then the
    authorities and [address, amount] balances."""
    out = _cbor_head(5, 8)
    for key, value in settings:
        out += _cbor_text(key) + value
    out += _cbor_text("authorities") + _cbor_head(4, len(authorities))
    for key in authorities:
        out += _cbor_head(2, len(key)) + key
    out += _cbor_text("balances") + _cbor_head(4, len(balances))
    for address, amount in balances:
        out += _cbor_head(4, 2) + _cbor_head(2, len(address)) + address + _cbor_head(0, amount)
    return out


def test_genesis_load_changes_nothing_when_refused():
    """GEN-LOAD checks the whole genesis before it applies any of it, so a
    genesis refused after its first setting, or at its last account,
    leaves the chain ID, the consensus settings, the authorities and the
    state as they were."""
    print("\n=== Genesis load is all or nothing ===")
    settings = [("chain_id", _cbor_head(0, 42)), ("con_mode", _cbor_head(0, 3)),
                ("stark", _cbor_head(0, 1)), ("epoch_len", _cbor_head(0, 10)),
                ("min_stake", _cbor_head(0, 500)), ("lock_period", _cbor_head(0, 7))]
    authorities = [bytes([0xA1]) * 32, bytes([0xA2]) * 32]
    accounts = [(bytes([1]) * 32, 1000), (bytes([2]) * 32, 2000)]
    whole = _genesis(settings, authorities, accounts)
    # The mode, read right after the chain ID, is text instead of a number.
    wrong_type = _genesis(settings[:1] + [("con_mode", _cbor_text("posa"))] + settings[2:],
                          authorities, accounts)
    # The last account repeats the first address.
    repeated = _genesis(settings, authorities, accounts + [(bytes([1]) * 32, 5)])
    lines = (create_hex_buf("_GWHOLE", whole.hex())
             + create_hex_buf("_GTYPE", wrong_type.hex())
             + create_hex_buf("_GREP", repeated.hex()) + [
        "ST-INIT",
        "5 GEN-CHAIN-ID!  CON-POW CON-MODE!  0 CON-STARK!",
        "32 CON-POS-EPOCH-LEN !  100 CON-POS-MIN-STAKE !  64 _ST-LOCK-PERIOD !",
        ": _GSET.  ( -- )  GEN-CHAIN-ID@ . CON-MODE@ . CON-STARK? . CON-POS-EPOCH-LEN @ . "
        "CON-POS-MIN-STAKE @ . _ST-LOCK-PERIOD @ . CON-POA-COUNT . ST-COUNT . ;",
        f'_GTYPE {len(wrong_type)} GEN-LOAD ." [GTYPE " . _GSET. ." ]" CR',
        f'_GREP {len(repeated)} GEN-LOAD ." [GREP " . _GSET. ." ]" CR',
        f'_GWHOLE {len(whole)} GEN-LOAD ." [GWHOLE " . _GSET. ." ]" CR',
    ])
    check("a wrong type after the first setting changes nothing", lines,
          "[GTYPE 0 5 0 0 32 100 64 0 0 ]")
    check("a repeated account changes nothing", lines,
          "[GREP 0 5 0 0 32 100 64 0 0 ]")
    check("a sound genesis applies everything", lines,
          "[GWHOLE -1 42 3 -1 10 500 7 2 2 ]")


def test_genesis_round_trip():
    """GEN-CREATE writes the values GEN-LOAD reads back: the chain ID, the
    mode, STARK, the epoch length, the minimum stake, the state's lock
    period, the authorities and the accounts with their balances."""
    print("\n=== Genesis round trip ===")
    lines = (create_hex_buf("_GK1", "a1" * 32) + create_hex_buf("_GK2", "a2" * 32)
             + create_hex_buf("_GA1", "01" * 32) + create_hex_buf("_GA2", "02" * 32) + [
        "ST-INIT",
        "7 GEN-CHAIN-ID!  CON-POSA CON-MODE!  -1 CON-STARK!",
        "12 CON-POS-EPOCH-LEN !  345 CON-POS-MIN-STAKE !  9 _ST-LOCK-PERIOD !",
        "_GK1 CON-POA-ADD  _GK2 CON-POA-ADD",
        "_GA1 1000 ST-CREATE DROP  _GA2 2000 ST-CREATE DROP",
        "CREATE _GCOPY 4096 ALLOT",
        "GEN-CREATE GEN-RESULT DUP CONSTANT _GLEN _GCOPY SWAP CMOVE",
        # Another configuration, then the genesis loaded over it.
        "ST-INIT  0 _CON-POA-COUNT !",
        "1 GEN-CHAIN-ID!  CON-POW CON-MODE!  0 CON-STARK!",
        "32 CON-POS-EPOCH-LEN !  100 CON-POS-MIN-STAKE !  64 _ST-LOCK-PERIOD !",
        ": _GSET.  ( -- )  GEN-CHAIN-ID@ . CON-MODE@ . CON-STARK? . CON-POS-EPOCH-LEN @ . "
        "CON-POS-MIN-STAKE @ . _ST-LOCK-PERIOD @ . CON-POA-COUNT . ST-COUNT . ;",
        '_GCOPY _GLEN GEN-LOAD ." [GTRIP " . _GSET. ." ]" CR',
        '." [GTRIP-DATA " _GA1 ST-BALANCE@ . _GA2 ST-BALANCE@ . '
        '_CON-POA-KEYS C@ . _CON-POA-KEYS 32 + C@ . ." ]" CR',
    ])
    check("the settings and counts come back", lines, "[GTRIP -1 7 3 -1 12 345 9 2 2 ]")
    check("the balances and authorities come back", lines, "[GTRIP-DATA 1000 2000 161 162 ]")


def test_pow_testing_flag():
    """_CON-POW-TESTING-ONLY constant exists and is -1 (true)."""
    print("\n=== PoW testing-only flag ===")
    check("_CON-POW-TESTING-ONLY = -1",
          ['_CON-POW-TESTING-ONLY .'], "-1")


# =================================================================
#  Main
# =================================================================


if __name__ == "__main__":
    run_file_tests(__file__)

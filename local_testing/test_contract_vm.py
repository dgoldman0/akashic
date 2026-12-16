#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Test suite for Akashic contract-vm.f (akashic/store/contract-vm.f).

Tests covering:
  - VM-INIT (whitelist population)
  - Bounds-checked @/! (inside, outside, code-region, R-stack)
  - Gas exhaustion
  - Deploy & call simple contract
  - Chain state words (VM-BALANCE, VM-CALLER, VM-SELF)
  - Contract storage (VM-ST-GET / VM-ST-PUT)
  - VM-TRANSFER, VM-SHA3, VM-RETURN, VM-REVERT
  - TX integration (deploy & call via Transaction)
  - Gas accounting
  - Security: dictionary escape, memory escape, R-stack isolation
  - The rules of docs/store/contract-vm.md's "Faults, Return Data and
    Logs": what VM-CALL returns, a fault ending the call, the
    contract's own area, return data
  - Entries looked up in each contract's own image, images with no
    entry points, source that would reach the caller's stack, lazy
    zeroing of the data region, and allocation failures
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
from forth_snapshot import run_file_tests, transcript_checks, module_source_lines

BIOS_PATH = os.path.join(EMU_DIR, "bios.asm")
KDOS_PATH = os.path.join(EMU_DIR, "kdos.f")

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
    print("[*] Building snapshot: BIOS + KDOS + all contract-vm.f dependencies ...")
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
        "utils/string.f",
        "utils/itc.f",
        "store/contract-vm.f",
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
        print(f"  Aborting — contract-vm.f failed to compile cleanly.")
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

# ── Common preamble: init the VM for every test that needs it ──
#    The snapshot already loaded contract-vm.f, but VM-INIT has not
#    yet been called.

VM_INIT = ['VM-INIT']

# A contract entry runs on its caller's data stack.  VM-CALL takes
# ( contract-addr entry-addr entry-len gas ) from the top, so the entry's
# arguments go under the contract address, and whatever the entry leaves
# comes back under the fault code VM-CALL pushes.

# Simple counter contract: defines a word 'inc' that does 1+
# and a word 'double' that does DUP +
COUNTER_SRC  = ': inc 1+ ; : double DUP + ;'
STORAGE_SRC  = ': store-val VM-ST-PUT ; : load-val VM-ST-GET ; : has-val VM-ST-HAS? ;'
BALANCE_SRC  = ': get-bal VM-BALANCE ; : get-self-bal VM-SELF-BALANCE ;'
CALLER_SRC   = ': who VM-CALLER ; : me VM-SELF ;'
HASH_SRC     = ': do-hash VM-SHA3 ;'
RETURN_SRC   = ': do-ret VM-RETURN ; : do-rev VM-REVERT ;'
LOG_SRC      = ': do-log VM-LOG ;'

# =====================================================================
#  Tests
# =====================================================================

def test_01_vm_init():
    """VM-INIT — whitelist populated, count > 0."""
    check("01 VM-INIT whitelist count",
          VM_INIT + ['_ITC-WL-COUNT @ .'],
          # We register ~60 words; exact count may vary.
          # Just verify it's at least 50.
          "")
    # Use check_fn for a numeric predicate
    check_fn("01 VM-INIT whitelist count >= 50",
             VM_INIT + ['_ITC-WL-COUNT @ .'],
             lambda out: any(int(w) >= 50 for w in out.split() if w.lstrip('-').isdigit()),
             "expected >= 50 whitelist entries")

def test_02_bounds_checked_at_store():
    """Bounds-checked @ and ! — inside data region works."""
    check("02 Bounds-checked @/! inside arena",
          VM_INIT + [
              # Manually allocate an arena for testing
              '_VM-ARENA-ALLOC DROP',
              # Store 42 at arena base, read it back
              '42 _VM-ARENA-BASE @ VM-!',
              '_VM-ARENA-BASE @ VM-@ .',
              '_VM-ARENA-FREE',
          ], "42")

def test_03_bounds_outside_faults():
    """Write outside data region → OOB fault code set."""
    check("03 Write outside arena faults",
          VM_INIT + [
              '_VM-ARENA-ALLOC DROP',
              '0 _VM-FAULT-CODE !',
              # Try writing to address 0 (way outside arena)
              '99 0 VM-!',
              '_VM-FAULT-CODE @ .',
              '_VM-ARENA-FREE',
          ], "10")  # VM-FAULT-OOB = 10

def test_04_write_code_region_faults():
    """Write to code region → OOB fault (security test)."""
    check("04 Write to code region faults",
          VM_INIT + [
              '_VM-ARENA-ALLOC DROP',
              '0 _VM-FAULT-CODE !',
              '99 _VM-ARENA-CODE-BASE @ VM-!',
              '_VM-FAULT-CODE @ .',
              '_VM-ARENA-FREE',
          ], "10")

def test_05_write_rstk_region_faults():
    """Write to R-stack region → OOB fault (security test)."""
    check("05 Write to R-stack region faults",
          VM_INIT + [
              '_VM-ARENA-ALLOC DROP',
              '0 _VM-FAULT-CODE !',
              '99 _VM-ARENA-RSTK-BASE @ VM-!',
              '_VM-FAULT-CODE @ .',
              '_VM-ARENA-FREE',
          ], "10")

def test_06_gas_exhaustion():
    """Gas exhaustion — call with tiny gas → VM-FAULT-GAS."""
    # Deploy a simple contract, call it with only 1 gas —
    # DUP costs 1 (succeeds), + costs 1 (exhausts gas).
    check("06 Gas exhaustion",
          VM_INIT + [
              '_VM-CALLER-ADDR 32 170 FILL',
              f'S" {COUNTER_SRC}" VM-DEPLOY',
              'DUP 0<> IF  5 SWAP S" double" 1 VM-CALL .  ELSE  DROP ." DEPLOY-FAIL"  THEN',
          ], "11")

def test_07_deploy_simple():
    """Deploy contract — compile succeeds, code map count = 1."""
    check("07 Deploy simple contract",
          VM_INIT + [
              '_VM-CALLER-ADDR 32 170 FILL',
              f'S" {COUNTER_SRC}" VM-DEPLOY',
              'DUP 0<> IF ." DEPLOYED" ELSE ." FAIL" THEN DROP',
              'VM-CODE-COUNT .',
          ], "DEPLOYED")

def test_08_call_contract():
    """Call contract entry point — verify result on stack."""
    # 10 goes under the contract address; inc leaves 11 under the fault code.
    check("08 Call contract (inc)",
          VM_INIT + [
              '_VM-CALLER-ADDR 32 170 FILL',
              f'S" {COUNTER_SRC}" VM-DEPLOY',
              'DUP 0<> IF',
              '  10 SWAP S" inc" VM-DEFAULT-GAS VM-CALL',
              '  DUP 0= IF DROP ." RESULT:" . ELSE ." FAULT:" . DROP THEN',
              'ELSE DROP ." DEPLOY-FAIL" THEN',
          ], "RESULT:11 ")
    # Also check the fault code is 0 (success)
    check("08b Call returns ITC-OK",
          VM_INIT + [
              '_VM-CALLER-ADDR 32 170 FILL',
              f'S" {COUNTER_SRC}" VM-DEPLOY',
              'DUP 0<> IF',
              '  10 SWAP S" inc" VM-DEFAULT-GAS VM-CALL ." fault=" . DROP',
              'ELSE DROP ." DEPLOY-FAIL" THEN',
          ], "fault=0 ")

def test_09_vm_balance():
    """VM-BALANCE — uses ST-BALANCE@ for caller address."""
    # Just verify it runs without crashing; balance will be 0
    # for an unknown address.
    check("09 VM-BALANCE runs",
          VM_INIT + [
              '_VM-CALLER-ADDR 32 0 FILL',
              f'S" {BALANCE_SRC}" VM-DEPLOY',
              'DUP 0<> IF',
              '  S" get-bal" VM-DEFAULT-GAS VM-CALL .',
              'ELSE DROP ." DEPLOY-FAIL" THEN',
          ], "0")

def test_10_vm_caller_self():
    """VM-CALLER / VM-SELF — identity words return addresses."""
    check("10 VM-CALLER returns addr",
          VM_INIT + [
              '_VM-CALLER-ADDR 32 187 FILL',  # 0xBB
              f'S" {CALLER_SRC}" VM-DEPLOY',
              'DUP 0<> IF',
              '  S" who" VM-DEFAULT-GAS VM-CALL',
              '  0= IF ." OK" ELSE ." FAULT" THEN',
              'ELSE DROP ." DEPLOY-FAIL" THEN',
          ], "OK")

def test_11_contract_storage():
    """VM-ST-GET / VM-ST-PUT / VM-ST-HAS? — CRUD operations.

    Each storage word leaves exactly the cells docs/store/contract-vm.md
    gives it, so every check also counts the cells left after its calls
    (DEPTH against _D0; the snapshot holds a cell of its own under them).
    """
    storage = VM_INIT + [
        '_VM-CALLER-ADDR 32 204 FILL',  # 0xCC
        f'S" {STORAGE_SRC}" VM-DEPLOY CONSTANT _C',
        'VARIABLE _D0',
    ]
    # Store value 777 at key 1, then read it back
    check("11 Contract storage put+get",
          storage + [
              ': _T DEPTH _D0 !',
              '  777 1 _C S" store-val" VM-DEFAULT-GAS VM-CALL ." put=" .',
              '  1 _C S" load-val" VM-DEFAULT-GAS VM-CALL ." get=" .',
              '  ." flag=" . ." val=" .  DEPTH _D0 @ - ." left=" . ; _T',
          ], "put=0 get=0 flag=-1 val=777 left=0 ")

    # A second put to the same key replaces the value
    check("11b Contract storage update",
          storage + [
              ': _T DEPTH _D0 !',
              '  777 1 _C S" store-val" VM-DEFAULT-GAS VM-CALL DROP',
              '  888 1 _C S" store-val" VM-DEFAULT-GAS VM-CALL DROP',
              '  1 _C S" load-val" VM-DEFAULT-GAS VM-CALL DROP',
              '  ." flag=" . ." val=" .  DEPTH _D0 @ - ." left=" . ; _T',
          ], "flag=-1 val=888 left=0 ")

    # Before the first put the contract has no storage: 0 0 and false
    check("11c Contract storage before any put",
          storage + [
              ': _T DEPTH _D0 !',
              '  1 _C S" load-val" VM-DEFAULT-GAS VM-CALL DROP',
              '  ." flag=" . ." val=" .',
              '  1 _C S" has-val" VM-DEFAULT-GAS VM-CALL DROP ." has=" .',
              '  DEPTH _D0 @ - ." left=" . ; _T',
          ], "flag=0 val=0 has=0 left=0 ")

    # After a put, VM-ST-HAS? knows the key and not another
    check("11d Contract storage has",
          storage + [
              ': _T DEPTH _D0 !',
              '  777 1 _C S" store-val" VM-DEFAULT-GAS VM-CALL DROP',
              '  1 _C S" has-val" VM-DEFAULT-GAS VM-CALL DROP ." has1=" .',
              '  2 _C S" has-val" VM-DEFAULT-GAS VM-CALL DROP ." has2=" .',
              '  2 _C S" load-val" VM-DEFAULT-GAS VM-CALL DROP',
              '  ." flag=" . ." val=" .  DEPTH _D0 @ - ." left=" . ; _T',
          ], "has1=-1 has2=0 flag=0 val=0 left=0 ")

def test_12_vm_sha3():
    """VM-SHA3 — compute hash from within contract."""
    # do-hash takes ( addr len ), here the caller's 32 bytes of 0xDD, which
    # VM-CALLER hands a contract and so lie in its own area.  The digest
    # goes to a buffer of the VM's own: the address VM-DEPLOY returned
    # still names the contract, so a second call finds it.  VM-SHA3 costs
    # its table entry, 20, once.
    digest = hashlib.sha3_256(bytes([0xDD]) * 32).hexdigest()
    check_fn("12 VM-SHA3 runs",
             VM_INIT + [
                 '_VM-CALLER-ADDR 32 221 FILL',  # 0xDD
                 f'S" {HASH_SRC}" VM-DEPLOY CONSTANT _C',
                 '_VM-CALLER-ADDR 32 _C S" do-hash" VM-DEFAULT-GAS VM-CALL',
                 '0= IF ." HASH-OK " .HEX ELSE ." FAULT" THEN ." gas=" VM-GAS-USED .',
                 '_VM-CALLER-ADDR 32 _C S" do-hash" VM-DEFAULT-GAS VM-CALL'
                 ' ." again=" . 2DROP',
             ],
             lambda out: ("hash-ok " + digest) in out.lower()
             and "gas=20 " in out and "again=0 " in out,
             f"expected HASH-OK, the SHA3-256 of 32 bytes of 0xDD ({digest}),"
             " gas=20 and again=0")

def test_13_vm_return():
    """VM-RETURN — set return buffer from contract."""
    # hello writes five bytes into its own data region and returns them.
    check("13 VM-RETURN of the contract's own bytes",
          VM_INIT + [
              '_VM-CALLER-ADDR 32 238 FILL',  # 0xEE
              'S" VARIABLE M : hello 104 M C! 101 M 1+ C! 108 M 2 + C!'
              ' 108 M 3 + C! 111 M 4 + C! M 5 VM-RETURN ;" VM-DEPLOY CONSTANT _C',
              '_C S" hello" VM-DEFAULT-GAS VM-CALL ." fault=" .'
              ' VM-RETURN-DATA ." len=" DUP . ." data=" TYPE',
          ], "fault=0 len=5 data=hello")
    # VM-CALLER's 32 bytes are a buffer the VM hands the contract.
    check_fn("13b VM-RETURN of the caller's address",
             VM_INIT + [
                 '_VM-CALLER-ADDR 32 238 FILL',
                 'S" : who-ret VM-CALLER 32 VM-RETURN ;" VM-DEPLOY CONSTANT _C',
                 '_C S" who-ret" VM-DEFAULT-GAS VM-CALL ." fault=" .'
                 ' VM-RETURN-DATA ." len=" DUP . ." data=" .HEX',
             ],
             lambda out: ("fault=0 len=32 data=" + "ee" * 32) in out.lower(),
             "expected the 32 bytes of 0xEE")
    # do-ret takes ( addr len ): _MSG is the caller's memory, outside the
    # contract's area, so VM-RETURN faults and sets nothing.
    check("13c VM-RETURN of memory outside the contract faults",
          VM_INIT + [
              '_VM-CALLER-ADDR 32 238 FILL',
              'CREATE _MSG 5 ALLOT  S" hello" _MSG SWAP CMOVE',
              f'S" {RETURN_SRC}" VM-DEPLOY CONSTANT _C',
              '_MSG 5 _C S" do-ret" VM-DEFAULT-GAS VM-CALL ." fault=" .'
              ' VM-RETURN-DATA ." len=" . DROP',
          ], "fault=10 len=0 ")
    # A return longer than the 256-byte buffer is a fault too.
    check("13d VM-RETURN longer than its buffer faults",
          VM_INIT + [
              '_VM-CALLER-ADDR 32 238 FILL',
              'S" VARIABLE M : big M 257 VM-RETURN ;" VM-DEPLOY CONSTANT _C',
              '_C S" big" VM-DEFAULT-GAS VM-CALL ." fault=" .'
              ' VM-RETURN-DATA ." len=" . DROP',
          ], "fault=10 len=0 ")

def test_14_vm_revert():
    """VM-REVERT — sets failed flag, causes gas-fault return."""
    check("14 VM-REVERT sets fault",
          VM_INIT + [
              '_VM-CALLER-ADDR 32 17 FILL',
              'S" : bomb 0 0 VM-REVERT ;" VM-DEPLOY',
              'DUP 0<> IF  S" bomb" VM-DEFAULT-GAS VM-CALL .  ELSE  DROP ." DEPLOY-FAIL"  THEN',
          ], "11")

def test_15_gas_accounting():
    """Gas accounting — verify gas-used > 0 after call."""
    # inc runs 1+ and double runs DUP and +, one gas each in the documented
    # cost table; the LIT and EXIT pseudo-ops cost nothing.
    check("15 Gas accounting",
          VM_INIT + [
              '_VM-CALLER-ADDR 32 34 FILL',
              f'S" {COUNTER_SRC}" VM-DEPLOY',
              'DUP 0<> IF',
              '  DUP 10 SWAP S" inc" VM-DEFAULT-GAS VM-CALL DROP DROP',
              '  ." inc-gas=" VM-GAS-USED .',
              '  10 SWAP S" double" VM-DEFAULT-GAS VM-CALL DROP DROP',
              '  ." double-gas=" VM-GAS-USED .',
              'ELSE DROP ." DEPLOY-FAIL" THEN',
          ], "inc-gas=1 double-gas=2 ")

def test_16_dictionary_escape():
    """Dictionary escape — BYE/REQUIRE not in whitelist → compile error."""
    check("16 Dictionary escape BYE",
          VM_INIT + [
              '_VM-CALLER-ADDR 32 51 FILL',
              'S" : exploit BYE ;" VM-DEPLOY',
              'DUP 0= IF ." REJECTED" ELSE ." ESCAPED" THEN DROP',
          ], "REJECTED")

def test_17_dictionary_escape_require():
    """Dictionary escape — REQUIRE not in whitelist → compile error."""
    check("17 Dictionary escape REQUIRE",
          VM_INIT + [
              '_VM-CALLER-ADDR 32 52 FILL',
              'S" : exploit2 REQUIRE foo.f ;" VM-DEPLOY',
              'DUP 0= IF ." REJECTED" ELSE ." ESCAPED" THEN DROP',
          ], "REJECTED")

def test_18_memory_escape():
    """Forge address outside arena → OOB fault (memory escape)."""
    # ! is VM-!, which faults on the address 12345678, outside the arena.
    # The fault is VM-CALL's result and ends the call: the 5 after the
    # store never reaches the stack.
    check("18 Memory escape",
          VM_INIT + [
              '_VM-CALLER-ADDR 32 68 FILL',
              'VARIABLE _D0',
              'S" : escape 99 12345678 ! 5 ;" VM-DEPLOY CONSTANT _C',
              ': _T DEPTH _D0 !  _C S" escape" VM-DEFAULT-GAS VM-CALL',
              '  ." fault=" .  DEPTH _D0 @ - ." left=" . ; _T',
          ], "fault=10 left=0 ")
    # A fetch outside the arena gives 0, faults and ends the call there.
    check("18b Read escape",
          VM_INIT + [
              '_VM-CALLER-ADDR 32 68 FILL',
              'VARIABLE _D0',
              'S" : peek 12345680 @ 7 ;" VM-DEPLOY CONSTANT _C',
              ': _T DEPTH _D0 !  _C S" peek" VM-DEFAULT-GAS VM-CALL',
              '  ." fault=" .  ." got=" .  DEPTH _D0 @ - ." left=" . ; _T',
          ], "fault=10 got=0 left=0 ")

def test_19_rstk_isolation():
    """R-stack isolation — >R/R> use ITC's software R-stack, not host."""
    # This test verifies that the ITC interpreter's R-stack is separate
    # from the host.  A simple DO/LOOP exercises R-stack internally.
    check("19 R-stack isolation (DO/LOOP)",
          VM_INIT + [
              '_VM-CALLER-ADDR 32 85 FILL',
              'S" : count-10 0 10 0 DO 1+ LOOP ;" VM-DEPLOY',
              'DUP 0<> IF',
              '  S" count-10" VM-DEFAULT-GAS VM-CALL .',
              'ELSE DROP ." DEPLOY-FAIL" THEN',
          ], "0")  # fault-code 0 = success

def test_20_image_without_entries():
    """A contract compiled from source with no colon definitions has no
    entry to call: VM-CALL answers ITC-FAULT-COMPILE and leaves nothing.
    It once took the image for one that failed to load and left the
    body's address and length under VM-FAULT-NO-CODE."""
    check("20 Image without entry points",
          VM_INIT + [
              '_VM-CALLER-ADDR 32 86 FILL',
              'VARIABLE _D0',
              'S" 5 CONSTANT FIVE" VM-DEPLOY CONSTANT _C',
              ': _T _C 0<> ." deployed=" .',
              '  DEPTH _D0 !  _C S" FIVE" VM-DEFAULT-GAS VM-CALL',
              '  ." fault=" .  DEPTH _D0 @ - ." left=" . ; _T',
          ], "deployed=-1 fault=4 left=0 ")


def test_21_entries_come_from_each_contracts_image():
    """VM-CALL finds the entry in the called contract's own image.  It
    once searched the entry table of the last contract compiled, so a
    call to an earlier contract found the later one's entries."""
    check("21 Two contracts",
          VM_INIT + [
              'CREATE _C1 32 ALLOT  CREATE _C2 32 ALLOT',
              '_VM-CALLER-ADDR 32 170 FILL',
              f'S" {COUNTER_SRC}" VM-DEPLOY _C1 32 CMOVE',
              '_VM-CALLER-ADDR 32 187 FILL',
              f'S" {STORAGE_SRC}" VM-DEPLOY _C2 32 CMOVE',
              ': _T 10 _C1 S" inc" VM-DEFAULT-GAS VM-CALL ." inc=" . ." result=" .',
              '  777 1 _C2 S" store-val" VM-DEFAULT-GAS VM-CALL ." put=" .',
              '  1 _C2 S" load-val" VM-DEFAULT-GAS VM-CALL ." get=" . . .',
              '  _C1 S" store-val" VM-DEFAULT-GAS VM-CALL ." missing=" . ; _T',
          ], "inc=0 result=11 put=0 get=0 -1 777 missing=4 ")


def test_22_spans_stay_in_the_contracts_area():
    """VM-LOG, TYPE and VM-SHA3 read their ( addr len ) only from the
    contract's own area.  Memory of the caller's is out of bounds: the
    word faults and writes nothing, and VM-SHA3 leaves 0 0."""
    check("22 Spans outside the contract fault",
          VM_INIT + [
              '_VM-CALLER-ADDR 32 102 FILL',
              'VARIABLE _D0',
              'CREATE _MSG 5 ALLOT  S" hello" _MSG SWAP CMOVE',
              'S" : do-log VM-LOG ; : do-type TYPE ; : do-hash VM-SHA3 ;"'
              ' VM-DEPLOY CONSTANT _C',
              ': _T DEPTH _D0 !',
              '  _MSG 5 _C S" do-log" VM-DEFAULT-GAS VM-CALL ." log=" .',
              '  _MSG 5 _C S" do-type" VM-DEFAULT-GAS VM-CALL ." type=" .',
              '  _MSG 5 _C S" do-hash" VM-DEFAULT-GAS VM-CALL ." hash=" .',
              '  ." len=" . DROP  DEPTH _D0 @ - ." left=" . ; _T',
          ], "log=10 type=10 hash=10 len=0 left=0 ", not_expected="hello")
    check("22b Spans in the data region pass",
          VM_INIT + [
              '_VM-CALLER-ADDR 32 102 FILL',
              'S" VARIABLE M : say 104 M C! 105 M 1+ C! M 2 VM-LOG M 2 TYPE ;"'
              ' VM-DEPLOY CONSTANT _C',
              '." [" _C S" say" VM-DEFAULT-GAS VM-CALL ." ] fault=" .',
          ], "[hihi] fault=0 ")


def test_23_storage_full_ends_the_call():
    """VM-ST-PUT with all 256 slots taken faults with VM-FAULT-STORAGE,
    which VM-CALL returns."""
    check("23 Storage full",
          VM_INIT + [
              '_VM-CALLER-ADDR 32 103 FILL',
              'VARIABLE _D0',
              'S" : fill 0 256 0 DO DUP DUP VM-ST-PUT 1+ LOOP DROP ;'
              ' : one VM-ST-PUT ;" VM-DEPLOY CONSTANT _C',
              ': _T DEPTH _D0 !',
              '  _C S" fill" VM-DEFAULT-GAS VM-CALL ." fill=" .',
              '  999 999 _C S" one" VM-DEFAULT-GAS VM-CALL ." one=" .',
              '  DEPTH _D0 @ - ." left=" . ; _T',
          ], "fill=0 one=14 left=0 ")


def test_24_data_region_reads_as_zero_until_written():
    """A call reads only bytes it wrote, or zeros.  put leaves 77 in C;
    the next call's arena lands on the same memory, and peek's store to D
    once moved the high-water mark past C without zeroing it, so C read
    the 77 the earlier call left."""
    check("24 Lazy zeroing",
          VM_INIT + [
              '_VM-CALLER-ADDR 32 104 FILL',
              'S" VARIABLE A VARIABLE B VARIABLE C VARIABLE D'
              ' : put 77 C ! ; : peek 1 D ! C @ ;" VM-DEPLOY CONSTANT _C',
              ': _T _C S" put" VM-DEFAULT-GAS VM-CALL ." put=" .',
              '  _C S" peek" VM-DEFAULT-GAS VM-CALL ." peek=" . ." c=" . ; _T',
          ], "put=0 peek=0 c=0 ")


def test_27_gas_is_taken_once_per_charge():
    """Each charge takes its cost from the gas left.  _VM-BURN once took
    the whole gas used so far at every charge, so 1,000 gas ran out after
    44 words of one gas each."""
    check("27 Gas meters word by word",
          VM_INIT + [
              '_VM-CALLER-ADDR 32 107 FILL',
              'S" : spin 1000 0 DO 1+ LOOP ;" VM-DEPLOY CONSTANT _C',
              ': _T 0 _C S" spin" 1000 VM-CALL ." fault=" . ." n=" .',
              '  ." used=" VM-GAS-USED .',
              '  0 _C S" spin" 999 VM-CALL ." short=" . DROP ; _T',
          ], "fault=0 n=1000 used=1000 short=11 ")


# The allocation checks take ext mem until requests of each size fail,
# after keeping one block of a chosen size to give back.
XMEM_EXHAUST = [
    'VARIABLE _KEEP  VARIABLE _D0',
    ': _EAT  ( u -- )  BEGIN DUP XMEM-ALLOT? 0= WHILE DROP REPEAT 2DROP ;',
    ': _EXHAUST  ( -- )  65536 _EAT 4096 _EAT 256 _EAT 16 _EAT ;',
    ': _ONLY  ( u -- )  DUP XMEM-ALLOT? DROP _KEEP !  _EXHAUST'
    '  _KEEP @ SWAP XMEM-FREE-BLOCK ;',
]


def test_25_allocation_failures_return():
    """A VM allocation that fails gives the documented result instead of
    aborting: VM-DEPLOY 0, VM-CALL VM-FAULT-DEPLOY, VM-ST-PUT
    VM-FAULT-STORAGE, each with the cells its stack comment gives."""
    # 16384 free bytes hold the deploy's 10240-byte arena, not its
    # 8192-byte image buffer as well.
    check("25 Deploy without room for its image buffer",
          VM_INIT + XMEM_EXHAUST + [
              '_VM-CALLER-ADDR 32 105 FILL',
              ': _T 16384 _ONLY  DEPTH _D0 !',
              f'  S" {COUNTER_SRC}" VM-DEPLOY ." deploy=" .',
              '  DEPTH _D0 @ - ." left=" . ; _T',
          ], "deploy=0 left=0 ")
    check("25b Call without room for its arena",
          VM_INIT + XMEM_EXHAUST + [
              '_VM-CALLER-ADDR 32 105 FILL',
              f'S" {COUNTER_SRC}" VM-DEPLOY CONSTANT _C',
              ': _T _EXHAUST  DEPTH _D0 !',
              '  _C S" double" VM-DEFAULT-GAS VM-CALL ." fault=" .',
              '  DEPTH _D0 @ - ." left=" . ; _T',
          ], "fault=13 left=0 ")
    # 12288 free bytes hold the call's arena, not the 4104-byte storage.
    check("25c Put without room for storage",
          VM_INIT + XMEM_EXHAUST + [
              '_VM-CALLER-ADDR 32 105 FILL',
              f'S" {STORAGE_SRC}" VM-DEPLOY CONSTANT _C',
              ': _T 12288 _ONLY  DEPTH _D0 !',
              '  777 1 _C S" store-val" VM-DEFAULT-GAS VM-CALL ." put=" .',
              '  DEPTH _D0 @ - ." left=" . ; _T',
          ], "put=14 left=0 ")


def test_26_source_never_reaches_the_callers_stack():
    """A number in contract source waits for CONSTANT on the compiler's
    own stack.  A number no CONSTANT takes fails the deploy, and CONSTANT
    with no number fails it, where they once added a cell to the caller's
    stack or took one of the caller's."""
    check("26 Stray number",
          VM_INIT + [
              '_VM-CALLER-ADDR 32 106 FILL',
              'VARIABLE _D0',
              ': _T DEPTH _D0 !  S" 5 : inc 1+ ;" VM-DEPLOY ." deploy=" .',
              '  DEPTH _D0 @ - ." left=" . ; _T',
          ], "deploy=0 left=0 ")
    check("26b CONSTANT without a number",
          VM_INIT + [
              '_VM-CALLER-ADDR 32 106 FILL',
              ': _T 77 S" CONSTANT X : inc 1+ ;" VM-DEPLOY ." deploy=" .',
              '  ." under=" . ; _T',
          ], "deploy=0 under=77 ")


# =====================================================================
#  Main
# =====================================================================


if __name__ == "__main__":
    run_file_tests(__file__)

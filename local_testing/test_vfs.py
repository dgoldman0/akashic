#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Test suite for Akashic vfs.f (akashic/utils/fs/vfs.f).

Tests:
  - VFS-NEW creates a valid VFS instance (descriptor fields non-zero)
  - Root inode exists and has type VFS-T-DIR
  - VFS-MKFILE creates a file in cwd
  - VFS-MKDIR creates a subdirectory
  - VFS-OPEN / VFS-CLOSE / VFS-READ / VFS-WRITE file I/O round-trip
  - VFS-SEEK / VFS-REWIND / VFS-TELL cursor management
  - VFS-SIZE returns correct file size
  - VFS-RESOLVE path resolution (absolute, relative, dot, dotdot, symlinks)
  - VFS-INODE-PATH builds a deep inode's whole path, or the length it needs
  - bounded symlink traversal and explicit terminal-link policy
  - VFS-DIR lists directory contents
  - VFS-CD changes cwd
  - VFS-STAT prints file/dir metadata
  - VFS-RM removes files and empty directories
  - VFS-SYNC flushes dirty inodes
  - VFS-SET-CACHE-BUDGET sets the cache budget and its eviction mark
  - VFS-DESTROY tears down without crash
  - Multiple VFS instances coexist
  - Write-then-read round-trip through ramdisk binding

Run under pytest, for example ``python3 -m pytest -q local_testing/test_vfs.py``.
"""
import os, sys, tempfile, time

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
ROOT_DIR   = os.path.abspath(os.path.join(SCRIPT_DIR, ".."))
configured_megapad = os.environ.get("MEGAPAD_ROOT")
if configured_megapad:
    EMU_DIR = os.path.abspath(os.path.expanduser(configured_megapad))
else:
    EMU_DIR = os.path.abspath(os.path.join(ROOT_DIR, "..", "megapad"))
missing_megapad = [
    name for name in ("asm.py", "bios.asm", "kdos.f", "emulator/system.py")
    if not os.path.isfile(os.path.join(EMU_DIR, name))
]
if missing_megapad:
    raise RuntimeError(
        f"MegaPad checkout not found at {EMU_DIR} "
        f"(missing: {', '.join(missing_megapad)}). Set MEGAPAD_ROOT."
    )
TEST_STORAGE = os.path.join(tempfile.gettempdir(),
                            "akashic-vfs-contract-volume.img")

# Dependency file paths (in topological load order)
EVENT_F    = os.path.join(ROOT_DIR, "akashic", "concurrency", "event.f")
SEM_F      = os.path.join(ROOT_DIR, "akashic", "concurrency", "semaphore.f")
GUARD_F    = os.path.join(ROOT_DIR, "akashic", "concurrency", "guard.f")
UTF8_F     = os.path.join(ROOT_DIR, "akashic", "text", "utf8.f")
UINT_RANGE_F = os.path.join(ROOT_DIR, "akashic", "utils", "uint-range.f")
MEMORY_SPAN_F = os.path.join(ROOT_DIR, "akashic", "utils", "memory-span.f")
VFS_F      = os.path.join(ROOT_DIR, "akashic", "utils", "fs", "vfs.f")

sys.path.insert(0, EMU_DIR)
from asm import assemble
from emulator.system import MegapadSystem
from forth_snapshot import run_file_tests, transcript_checks
from heap_hog import HEAP_HOG_LINES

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
    if _snapshot:
        return _snapshot
    print("[*] Building snapshot: BIOS + KDOS + utf8 + vfs ...")
    t0 = time.time()
    bios_code  = _load_bios()
    kdos_lines = _load_forth_lines(KDOS_PATH)

    dep_lines = []
    for path in [
        EVENT_F, SEM_F, GUARD_F, UTF8_F, UINT_RANGE_F, MEMORY_SPAN_F, VFS_F
    ]:
        dep_lines += _load_forth_lines(path)

    helpers = [
        # Temp buffer for I/O tests
        'CREATE _TB 4096 ALLOT  VARIABLE _TL',
        ': TR  0 _TL ! ;',
        ': TC  ( c -- ) _TB _TL @ + C!  1 _TL +! ;',
        ': TA  ( -- addr u ) _TB _TL @ ;',
        # Read buffer
        'CREATE _RB 4096 ALLOT',
        # VFS init helper: create a ramdisk VFS in ext-mem arena
        'VARIABLE _TARN',
        'VARIABLE _TC-BIND VARIABLE _TC-VOL',
        'CREATE _TC-OPS VFS-OPS-SIZE ALLOT',
        'CREATE _TC-BINDING VFS-BINDING-DESC-SIZE ALLOT',
        ': T-BINDING-CLONE  ( -- binding )',
        '    VFS-RAM-OPS _TC-OPS VFS-OPS-SIZE MOVE',
        '    VFS-RAM-BINDING _TC-BINDING VFS-BINDING-DESC-SIZE MOVE',
        '    _TC-OPS _TC-BINDING VB.OPS !  _TC-BINDING ;',
        ': T-VFS-NEW-WITH  ( binding volume -- vfs )',
        '    _TC-VOL ! _TC-BIND !',
        '    524288 A-XMEM ARENA-NEW  IF -1 THROW THEN  _TARN !',
        '    _TARN @ _TC-BIND @ _TC-VOL @ VFS-NEW ?DUP IF THROW THEN ;',
        ': T-VFS-NEW  ( -- vfs )  VFS-RAM-BINDING 0 T-VFS-NEW-WITH ;',
    ]

    sys_obj = MegapadSystem(ram_size=1024*1024,
                            ext_mem_size=16 * (1 << 20),
                            storage_image=TEST_STORAGE)
    buf = capture_uart(sys_obj)
    sys_obj.load_binary(0, bios_code)
    sys_obj.boot()

    all_lines = (kdos_lines + ["ENTER-USERLAND"]
                 + dep_lines + helpers)
    payload = "\n".join(all_lines) + "\n"
    data = payload.encode(); pos = 0; steps = 0; mx = 800_000_000
    while steps < mx:
        if sys_obj.cpu.halted:
            break
        if sys_obj.cpu.idle and not sys_obj.uart.has_rx_data:
            if pos < len(data):
                chunk = _next_line_chunk(data, pos)
                sys_obj.uart.inject_input(chunk); pos += len(chunk)
            else:
                break
            continue
        batch = sys_obj.run_batch(min(100_000, mx - steps))
        steps += max(batch, 1)
    text = uart_text(buf)
    errors = [
        l.strip() for l in text.strip().split('\n')
        if '?' in l and ('not found' in l.lower() or 'undefined' in l.lower())
    ]
    assert not errors, (
        f"{len(errors)} errors during load:\n" + "\n".join(errors)
        + "\n" + "\n".join(text.strip().split('\n')[-30:])
    )
    _snapshot = (bios_code, bytes(sys_obj.cpu.mem), save_cpu_state(sys_obj.cpu),
                 bytes(sys_obj._ext_mem))
    print(f"[*] Snapshot ready.  {steps:,} steps in {time.time()-t0:.1f}s")
    return _snapshot

def run_forth(lines, max_steps=800_000_000):
    if _snapshot is None:
        build_snapshot()
    bios_code, mem_bytes, cpu_state, ext_mem_bytes = _snapshot
    sys_obj = MegapadSystem(ram_size=1024*1024,
                            ext_mem_size=16 * (1 << 20),
                            storage_image=TEST_STORAGE)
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
        if sys_obj.cpu.halted:
            break
        if sys_obj.cpu.idle and not sys_obj.uart.has_rx_data:
            if pos < len(data):
                chunk = _next_line_chunk(data, pos)
                sys_obj.uart.inject_input(chunk); pos += len(chunk)
            else:
                break
            continue
        batch = sys_obj.run_batch(min(100_000, max_steps - steps))
        steps += max(batch, 1)
    return uart_text(buf)

# ── Test framework ──
#
# The checks read only what the program printed, and fail their test when a
# check fails or KDOS reports a failed line (forth_snapshot.transcript_checks).

check, check_fn, check_emitted = transcript_checks(run_forth)

def _symlink_binding_lines():
    """Build a RAM-derived binding whose cached symlinks have fixed targets."""
    return [
        'VARIABLE _SRL-BUF VARIABLE _SRL-CAP VARIABLE _SRL-IN VARIABLE _SRL-V',
        'VARIABLE _SRL-TA VARIABLE _SRL-TU VARIABLE _SRL-CALLS',
        ': T-SRL-RETURN  _SRL-TU ! _SRL-TA !',
        '  _SRL-CAP @ 0= IF _SRL-TU @ 0 EXIT THEN',
        '  _SRL-TU @ _SRL-CAP @ > IF 0 VFS-E-OVERFLOW EXIT THEN',
        '  _SRL-TA @ _SRL-BUF @ _SRL-TU @ MOVE _SRL-TU @ 0 ;',
        ': T-SRL  _SRL-V ! _SRL-IN ! _SRL-CAP ! _SRL-BUF !',
        '  1 _SRL-CALLS +! _SRL-IN @ IN.BID @',
        '  DUP 100 = IF DROP S" real" T-SRL-RETURN EXIT THEN',
        '  DUP 101 = IF DROP S" real/file" T-SRL-RETURN EXIT THEN',
        '  DUP 102 = IF DROP S" ../dest" T-SRL-RETURN EXIT THEN',
        '  DUP 103 = IF DROP S" /dest" T-SRL-RETURN EXIT THEN',
        '  DUP 104 = IF DROP S" loop" T-SRL-RETURN EXIT THEN',
        '  DUP 105 = IF DROP S" cycle-b" T-SRL-RETURN EXIT THEN',
        '  DUP 106 = IF DROP S" cycle-a" T-SRL-RETURN EXIT THEN',
        '  DUP 108 = IF DROP S" missing" T-SRL-RETURN EXIT THEN',
        '  DUP 110 = IF DROP S" target" T-SRL-RETURN EXIT THEN',
        '  DUP 111 = IF DROP 0 VFS-E-IO EXIT THEN',
        '  DUP 112 = IF DROP VFS-PATH-MAX 1+ 0 EXIT THEN',
        '  DUP 113 = IF DROP 0 0 EXIT THEN',
        '  DROP 0 VFS-E-CORRUPT ;',
        'VARIABLE _SCL-A VARIABLE _SCL-U VARIABLE _SCL-BID',
        'VARIABLE _SCL-PARENT VARIABLE _SCL-V',
        ': T-CACHE-SYMLINK  _SCL-V ! _SCL-PARENT ! _SCL-BID !',
        '  _SCL-U ! _SCL-A !',
        '  _SCL-A @ _SCL-U @ VFS-T-SYMLINK _SCL-BID @ 1',
        '  _SCL-PARENT @ _SCL-V @ VFS-CACHE-DENTRY ?DUP IF THROW THEN ;',
        'T-BINDING-CLONE CONSTANT _SL-BIND',
        "' T-SRL _SL-BIND VB.OPS @ VFS-OP-READLINK CELLS + !",
        '_SL-BIND VB.CAPS DUP @ VFS-CAP-READLINK OR SWAP !',
        '_SL-BIND 0 T-VFS-NEW-WITH CONSTANT _V1',
    ]

# ═══════════════════════════════════════════════════════════════════
#  Test Cases
# ═══════════════════════════════════════════════════════════════════

# ── VFS-NEW / basic descriptor ──

def test_vfs_new():
    """VFS-NEW returns a non-zero handle, sets root and cwd."""
    check("vfs-new returns non-zero", [
        'T-VFS-NEW',
        'DUP 0<> IF ." OK" ELSE ." FAIL" THEN DROP',
    ], "OK")

def test_root_inode_type():
    """Root inode has type VFS-T-DIR (2)."""
    check("root inode type = VFS-T-DIR", [
        'T-VFS-NEW',
        'V.ROOT @ IN.TYPE @ . CR',
    ], "2")

def test_root_inode_name():
    """Root inode name is '/'."""
    check_emitted("root inode name = /", [
        'T-VFS-NEW',
        'V.ROOT @ IN.NAME @ _VFS-STR-GET TYPE CR',
    ], ["/"])

def test_cwd_equals_root():
    """After VFS-NEW, cwd = root."""
    check("cwd = root after new", [
        'T-VFS-NEW',
        'DUP V.CWD @  OVER V.ROOT @  = IF ." OK" ELSE ." FAIL" THEN DROP',
    ], "OK")

def test_binding_descriptor_validation():
    """The ABI major is exact; same-major additive minors use caps and sizes."""
    check("binding descriptor validation", [
        'CREATE _BAD-OPS VFS-OPS-SIZE ALLOT',
        '_BAD-OPS VFS-OPS-SIZE 0 FILL',
        'CREATE _BAD-BIND',
        'VFS-BINDING-MAGIC , VFS-BINDING-ABI-MAJOR , 0 ,',
        'VFS-BINDING-DESC-SIZE , VFS-OPS-SIZE , VFS-CAP-MOUNT ,',
        '0 , _BAD-OPS , 0 , 0 ,',
        'T-BINDING-CLONE CONSTANT _VERSIONED-BIND',
        ': T-BIND-VALID',
        '  VFS-RAM-BINDING VFS-BINDING-VALID? IF ." RAM " THEN',
        '  7 _VERSIONED-BIND VB.MINOR !',
        '  _VERSIONED-BIND VFS-BINDING-VALID? IF ." MINOR " THEN',
        '  VFS-BINDING-ABI-MAJOR 1+ _VERSIONED-BIND VB.MAJOR !',
        '  _VERSIONED-BIND VFS-BINDING-VALID? 0= IF ." MAJOR " THEN',
        '  _BAD-BIND VFS-BINDING-VALID? 0= IF ." MISSING-XT " THEN',
        '  0 _BAD-BIND VB.MAGIC !',
        '  _BAD-BIND VFS-BINDING-VALID? 0= IF ." MAGIC" THEN ;',
        'T-BIND-VALID CR',
    ], "RAM MINOR MAJOR MISSING-XT MAGIC")

def test_binding_semantic_capability_validation():
    """Semantic claims and namespace flags require their ABI prerequisites."""
    check("binding semantic capability validation", [
        'T-BINDING-CLONE CONSTANT _BIND',
        ': T-SEMANTIC-VALIDATION',
        '  _BIND VB.CAPS DUP @ VFS-CAP-RENAME INVERT AND SWAP !',
        '  _BIND VFS-BINDING-VALID? 0= IF ." RENAME " THEN',
        '  T-BINDING-CLONE DROP',
        '  _BIND VB.CAPS DUP @ VFS-CAP-FSYNC INVERT AND VFS-CAP-DATA-ONLY-FSYNC OR SWAP !',
        '  _BIND VFS-BINDING-VALID? 0= IF ." DATA-FSYNC " THEN',
        '  T-BINDING-CLONE DROP',
        '  0 _BIND VB.FLAGS !',
        '  _BIND VFS-BINDING-VALID? 0= IF ." STABLE-HANDLE " THEN',
        '  T-BINDING-CLONE DROP',
        '  _BIND VB.CAPS DUP @ VFS-CAP-GETATTR INVERT AND SWAP !',
        '  _BIND VFS-BINDING-VALID? 0= IF ." STABLE-ID " THEN',
        '  T-BINDING-CLONE DROP',
        '  _BIND VB.FLAGS DUP @ VFS-BF-CASE-INSENSITIVE OR SWAP !',
        '  _BIND VFS-BINDING-VALID? 0= IF ." CASE-FOLD" THEN ;',
        'T-SEMANTIC-VALIDATION CR',
    ], "RENAME DATA-FSYNC STABLE-HANDLE STABLE-ID CASE-FOLD")

def test_probe_capability_and_dispatch():
    """PROBE dispatch is cap-gated and validates the standardized score."""
    check("probe capability and dispatch", [
        'VARIABLE _PROBE-CALLS',
        ': T-PROBE  DROP 1 _PROBE-CALLS +! 42 0 ;',
        ': T-BAD-PROBE  DROP 1 _PROBE-CALLS +! 101 0 ;',
        'T-BINDING-CLONE CONSTANT _BIND',
        "' T-PROBE _BIND VB.OPS @ VFS-OP-PROBE CELLS + !",
        ': T-PROBE-ABI',
        '  _BIND 0 VFS-PROBE DUP VFS-IOR-REASON 11 = IF ." UNSUPPORTED " THEN SWAP 0= IF ." ZERO " THEN DROP',
        '  _PROBE-CALLS @ 0= IF ." NO-CALL " THEN',
        '  _BIND VB.CAPS DUP @ VFS-CAP-PROBE OR SWAP !',
        '  _BIND 0 VFS-PROBE 0= SWAP 42 = AND IF ." SCORE " THEN',
        '  _PROBE-CALLS @ 1 = IF ." CALLED " THEN',
        "  ['] T-BAD-PROBE _BIND VB.OPS @ VFS-OP-PROBE CELLS + !",
        '  _BIND 0 VFS-PROBE DUP VFS-IOR-REASON 10 = IF ." RANGE " THEN SWAP 0= IF ." BAD-ZERO" THEN DROP ;',
        'T-PROBE-ABI CR',
    ], "UNSUPPORTED ZERO NO-CALL SCORE CALLED RANGE BAD-ZERO")

def test_structured_ior_round_trip():
    """Distinct nonzero fields survive VFS ior packing without transposition."""
    check("structured ior asymmetric round trip", [
        '0xAA12345678 0x1A5 0x13C 0x1BEEF VFS-IOR-MAKE CONSTANT _IOR',
        ': T-IOR-ROUNDTRIP  _IOR VFS-IOR-DETAIL 0x12345678 = IF ." DETAIL " THEN  _IOR VFS-IOR-FLAGS 0xA5 = IF ." FLAGS " THEN  _IOR VFS-IOR-DOMAIN 0x3C = IF ." DOMAIN " THEN  _IOR VFS-IOR-REASON 0xBEEF = IF ." REASON" THEN ;',
        'T-IOR-ROUNDTRIP CR',
    ], "DETAIL FLAGS DOMAIN REASON")

def test_volume_required_rejects_null_attachment():
    """A binding that requires a volume cannot mount with volume=0."""
    check("volume-required binding rejects null", [
        'T-BINDING-CLONE CONSTANT _BIND',
        '_BIND VB.FLAGS DUP @ VFS-BF-NEEDS-VOLUME OR SWAP !',
        '131072 A-XMEM ARENA-NEW IF -1 THROW THEN',
        '_BIND 0 VFS-NEW',
        'SWAP DROP VFS-IOR-REASON . CR',
    ], "21")

def test_volume_attachment_snapshot_and_stale_transition():
    """A required volume is snapshotted and attachment drift is terminal."""
    check("volume snapshot and stale transition", [
        'CREATE _BD /BLOCK-DEVICE ALLOT CREATE _VOL /VOLUME ALLOT',
        '_BD BD-OPEN ?DUP IF THROW THEN _BD _VOL VOL-RAW ?DUP IF THROW THEN',
        'T-BINDING-CLONE CONSTANT _BIND',
        '_BIND VB.FLAGS DUP @ VFS-BF-NEEDS-VOLUME OR SWAP !',
        '_BIND _VOL T-VFS-NEW-WITH CONSTANT _V1',
        ': T-VOLUME-SNAPSHOT  _V1 V.VOLUME @ _VOL = IF ." VOLUME " THEN  _V1 V.VOL-COOKIE @ _VOL VOL.COOKIE = IF ." COOKIE " THEN  _V1 V.MEDIA-GEN @ _VOL VOL.MEDIA-GEN = IF ." GEN " THEN  _VOL 40 + DUP @ 1+ SWAP !  _V1 VFS-SYNC VFS-IOR-REASON 13 = IF ." STALE " THEN  _V1 V.LIFECYCLE @ VFS-L-STALE = IF ." TERMINAL" THEN ;',
        'T-VOLUME-SNAPSHOT CR',
    ], "VOLUME COOKIE GEN STALE TERMINAL")

def test_volume_readonly_authority_propagates():
    """A read-only volume makes the VFS read-only even with a writable binding."""
    check("volume read-only authority propagates", [
        'CREATE _BD /BLOCK-DEVICE ALLOT CREATE _VOL /VOLUME ALLOT',
        '_BD BD-OPEN ?DUP IF THROW THEN _BD _VOL VOL-RAW ?DUP IF THROW THEN',
        '_VOL 72 + DUP @ VOL-F-READONLY OR SWAP !',
        'T-BINDING-CLONE CONSTANT _BIND',
        '_BIND VB.FLAGS DUP @ VFS-BF-NEEDS-VOLUME OR SWAP !',
        '_BIND _VOL T-VFS-NEW-WITH CONSTANT _V1',
        ': T-VOL-RO  _V1 V.FLAGS @ VFS-F-RO AND IF ." RO " THEN  S" f" _V1 VFS-MKFILE? DUP VFS-IOR-REASON 7 = IF ." BLOCKED " THEN  SWAP 0= IF ." NO-FILE" THEN DROP ;',
        'T-VOL-RO CR',
    ], "RO BLOCKED NO-FILE")

def test_lookup_capability_and_dispatch():
    """LOOKUP falls back to READDIR and never redispatches a cached dentry."""
    check("lookup capability and dispatch", [
        'VARIABLE _LOOKUP-CALLS VARIABLE _LOOKUP-A VARIABLE _LOOKUP-U',
        'VARIABLE _LOOKUP-P VARIABLE _LOOKUP-V',
        ': T-LOOKUP  _LOOKUP-V ! _LOOKUP-P ! _LOOKUP-U ! _LOOKUP-A !',
        '  1 _LOOKUP-CALLS +!',
        '  _LOOKUP-A @ _LOOKUP-U @ VFS-T-FILE 99 7 _LOOKUP-P @ _LOOKUP-V @ VFS-CACHE-DENTRY ;',
        'T-BINDING-CLONE CONSTANT _BIND',
        "' T-LOOKUP _BIND VB.OPS @ VFS-OP-LOOKUP CELLS + !",
        '_BIND 0 T-VFS-NEW-WITH CONSTANT _V1',
        ': T-LOOKUP-ABI',
        '  S" disk" _V1 V.ROOT @ _V1 VFS-LOOKUP DUP VFS-IOR-REASON VFS-R-NOENT = IF ." NOENT " THEN SWAP 0= IF ." ZERO " THEN DROP',
        '  _LOOKUP-CALLS @ 0= IF ." NO-CALL " THEN',
        '  _BIND VB.CAPS DUP @ VFS-CAP-LOOKUP OR SWAP !',
        '  S" disk" _V1 V.ROOT @ _V1 VFS-LOOKUP ?DUP IF THROW THEN',
        '  DUP IN.BID @ 99 = OVER D.VNODE @ VN.GEN @ 7 = AND IF ." FOUND " THEN DROP',
        '  _BIND VB.CAPS DUP @ VFS-CAP-LOOKUP INVERT AND SWAP !',
        '  S" disk" _V1 V.ROOT @ _V1 VFS-LOOKUP ?DUP IF THROW THEN DROP',
        '  _LOOKUP-CALLS @ 1 = IF ." CACHED" THEN ;',
        'T-LOOKUP-ABI CR',
    ], "NOENT ZERO NO-CALL FOUND CACHED")

def test_unadvertised_operation_is_unsupported():
    """A populated XT is unavailable when its capability is not advertised."""
    check("unadvertised operation is unsupported", [
        'T-BINDING-CLONE CONSTANT _BIND',
        '_BIND VB.CAPS DUP @ VFS-CAP-LINK INVERT AND SWAP !',
        '_BIND 0 T-VFS-NEW-WITH CONSTANT _V1',
        'S" source" _V1 VFS-MKFILE CONSTANT _SRC',
        'S" alias" _SRC _V1 V.ROOT @ _V1 VFS-LINK',
        'SWAP 0= IF VFS-IOR-REASON . ELSE DROP ." BAD" THEN CR',
    ], "11")

def test_absent_metadata_cap_does_not_invoke_xt():
    """Capability refusal wins even when a private table contains an XT."""
    check("absent metadata cap does not invoke", [
        'VARIABLE _META-CALLS',
        ': T-GETXATTR  2DROP 2DROP 2DROP 1 _META-CALLS +! 0 0 ;',
        'T-BINDING-CLONE CONSTANT _BIND',
        "' T-GETXATTR _BIND VB.OPS @ VFS-OP-GETXATTR CELLS + !",
        '_BIND 0 T-VFS-NEW-WITH CONSTANT _V1 S" f" _V1 VFS-MKFILE CONSTANT _IN',
        ': T-NO-META-CAP  S" user.test" 0 0 _IN _V1 VFS-GETXATTR  DUP VFS-IOR-REASON 11 = IF ." UNSUPPORTED " THEN  SWAP 0= IF ." ZERO " THEN  DROP  _META-CALLS @ 0= IF ." NO-CALL" THEN ;',
        'T-NO-META-CAP CR',
    ], "UNSUPPORTED ZERO NO-CALL")

def test_mount_error_keeps_instance_unmounted():
    """A mount failure is returned and never publishes a mounted instance."""
    check("mount failure is not published", [
        ': T-MOUNT-FAIL  DROP VFS-E-IO ;',
        'T-BINDING-CLONE CONSTANT _BIND',
        "' T-MOUNT-FAIL _BIND VB.OPS @ VFS-OP-MOUNT CELLS + !",
        '131072 A-XMEM ARENA-NEW IF -1 THROW THEN',
        '_BIND 0 VFS-NEW',
        ': T-MOUNT-STATE  DUP VFS-IOR-REASON 9 = IF ." IOR " THEN  DROP DUP V.LIFECYCLE @ VFS-L-NEW = IF ." NEW " THEN  V.LAST-IOR @ VFS-IOR-REASON 9 = IF ." LAST" THEN ;',
        'T-MOUNT-STATE CR',
    ], "IOR NEW LAST")

def test_constructor_nospace_rolls_back_arena():
    """Pre-mount allocation failure returns NOMEM with no arena consumption."""
    check("constructor NOMEM rolls back arena", [
        '512 A-XMEM ARENA-NEW IF -1 THROW THEN CONSTANT _AR',
        '_AR ARENA-USED CONSTANT _BEFORE',
        '_AR VFS-RAM-BINDING 0 VFS-NEW',
        ': T-SMALL-ARENA  DUP VFS-IOR-REASON 20 = IF ." NOMEM " THEN  DROP 0= IF ." NO-VFS " THEN  _AR ARENA-USED _BEFORE = IF ." ROLLED-BACK" THEN ;',
        'T-SMALL-ARENA CR',
    ], "NOMEM NO-VFS ROLLED-BACK")

def test_slab_growth_nospace_is_transactional():
    """A dentry page the heap refuses leaves the tree and count unchanged."""
    check("slab growth NOMEM is transactional", [
        *HEAP_HOG_LINES,
        '40000 A-XMEM ARENA-NEW IF -1 THROW THEN CONSTANT _AR',
        '_AR VFS-RAM-BINDING 0 VFS-NEW ?DUP IF THROW THEN CONSTANT _V1',
        'CREATE _NAME 2 ALLOT',
        ': T-FILL-SLAB  _VFS-SLAB-SLOTS 1- 0 DO  102 _NAME C! I 64 + _NAME 1+ C!  _NAME 2 _V1 VFS-MKFILE? ?DUP IF THROW THEN DROP  LOOP ;',
        'T-FILL-SLAB  HOG',
        ': T-SLAB-NOMEM  S" overflow" _V1 VFS-MKFILE? DUP VFS-IOR-REASON 20 = IF ." NOMEM " THEN  DROP 0= IF ." NO-INODE " THEN  _V1 V.ICOUNT @ _VFS-SLAB-SLOTS = IF ." COUNT " THEN  S" overflow" _V1 VFS-RESOLVE 0= IF ." NO-NAME" THEN ;',
        'T-SLAB-NOMEM UNHOG CR',
    ], "NOMEM NO-INODE COUNT NO-NAME")

def test_entry_makers_answer_nomem_with_their_stack_effect():
    """With the dentry slab full and the heap refusing a page, each word
    that makes an entry answers VFS-E-NOMEM and leaves the stack as its
    stack effect says: no entry and the ior, or the ior alone for
    VFS-MKDIR.  VFS-CACHE-DENTRY runs both ways, for a new identity and as
    a second name of a cached file."""
    check("entry makers answer NOMEM cleanly", [
        *HEAP_HOG_LINES,
        ': T-SYMLINK-OP  ( ta tu inode vfs -- ior )  2DROP 2DROP 0 ;',
        'T-BINDING-CLONE CONSTANT _BIND',
        "' T-SYMLINK-OP _BIND VB.OPS @ VFS-OP-SYMLINK CELLS + !",
        '_BIND VB.CAPS DUP @ VFS-CAP-SYMLINK OR SWAP !',
        '40000 A-XMEM ARENA-NEW IF -1 THROW THEN CONSTANT _AR',
        '_AR _BIND 0 VFS-NEW ?DUP IF THROW THEN CONSTANT _V1',
        'S" first" _V1 VFS-MKFILE? ?DUP IF THROW THEN CONSTANT _FILE',
        'CREATE _NAME 2 ALLOT',
        ': T-FILL-SLAB  BEGIN _V1 V.IFREE @ WHILE',
        '  102 _NAME C! _V1 V.ICOUNT @ 64 + _NAME 1+ C!',
        '  _NAME 2 _V1 VFS-MKFILE? ?DUP IF THROW THEN DROP REPEAT ;',
        'T-FILL-SLAB  HOG',
        'VARIABLE _D0',
        ': T-NOMEM  ( ior -- )',
        '  VFS-IOR-REASON VFS-R-NOMEM = IF ." NOMEM " ELSE ." OTHER " THEN ;',
        ': T-NONE  ( entry -- )  0= IF ." NONE " ELSE ." ENTRY " THEN ;',
        ': T-KEPT  DEPTH _D0 @ = IF ." KEPT " ELSE ." DEPTH " THEN ;',
        ': T-ID  ( -- bid gen )  _FILE IN.BID @ _FILE D.VNODE @ VN.GEN @ ;',
        ': T-ALL',
        '  _V1 V.IFREE @ 0= IF ." FULL " THEN',
        '  DEPTH _D0 !  S" over" _V1 VFS-MKFILE? T-NOMEM T-NONE T-KEPT',
        '  DEPTH _D0 !  S" over" _V1 VFS-MKDIR T-NOMEM T-KEPT',
        '  DEPTH _D0 !  S" over" _FILE _V1 V.CWD @ _V1 VFS-LINK',
        '  T-NOMEM T-NONE T-KEPT',
        '  DEPTH _D0 !  S" first" S" over" _V1 V.CWD @ _V1 VFS-SYMLINK',
        '  T-NOMEM T-NONE T-KEPT',
        '  DEPTH _D0 !  S" over" VFS-T-FILE 9000 1 _V1 V.CWD @ _V1',
        '  VFS-CACHE-DENTRY T-NOMEM T-NONE T-KEPT',
        '  DEPTH _D0 !  S" over" VFS-T-FILE T-ID _V1 V.CWD @ _V1',
        '  VFS-CACHE-DENTRY T-NOMEM T-NONE T-KEPT ;',
        'T-ALL UNHOG CR',
    ], "FULL NOMEM NONE KEPT NOMEM KEPT NOMEM NONE KEPT NOMEM NONE KEPT "
       "NOMEM NONE KEPT NOMEM NONE KEPT")

def test_a_refused_create_gives_back_the_pages_it_grew():
    """A create the binding refuses when the dentry slab or the vnode slab
    is full gives back the page its allocation added, so both page chains
    and both free lists are as they were: for files, folders, second
    names and symbolic links on a full dentry slab, and for files, folders
    and symbolic links on a full vnode slab.

    Every refused create uses the same name.  The first refusal of each
    round, before the note, leaves the name on the pool's free list and
    files it once in the parent's index, so the refusals after it take
    nothing new from the pool or the index, and the cache's byte count
    holds still with the pages."""
    check("refused create gives pages back", [
        'VARIABLE _REFUSE  VARIABLE _RAM-CREATE',
        ': T-CREATE  ( inode vfs -- ior )',
        '  _REFUSE @ IF 2DROP VFS-E-IO EXIT THEN _RAM-CREATE @ EXECUTE ;',
        ': T-LINK  ( dentry target vfs -- ior )  DROP 2DROP VFS-E-IO ;',
        ': T-SYMLINK  ( ta tu inode vfs -- ior )  2DROP 2DROP VFS-E-IO ;',
        'T-BINDING-CLONE CONSTANT _BIND',
        '_BIND VB.OPS @ VFS-OP-CREATE CELLS + @ _RAM-CREATE !',
        "' T-CREATE _BIND VB.OPS @ VFS-OP-CREATE CELLS + !",
        "' T-CREATE _BIND VB.OPS @ VFS-OP-MKDIR CELLS + !",
        "' T-LINK _BIND VB.OPS @ VFS-OP-LINK CELLS + !",
        "' T-SYMLINK _BIND VB.OPS @ VFS-OP-SYMLINK CELLS + !",
        '_BIND VB.CAPS DUP @ VFS-CAP-SYMLINK OR SWAP !',
        '_BIND 0 T-VFS-NEW-WITH CONSTANT _V1',
        'S" first" _V1 VFS-MKFILE? ?DUP IF THROW THEN CONSTANT _FILE',
        'CREATE _NAME 4 ALLOT  102 _NAME C!',
        ': T-NAME  ( i -- a u )  DUP 100 / 48 + _NAME 1+ C!',
        '  DUP 10 / 10 MOD 48 + _NAME 2 + C!  10 MOD 48 + _NAME 3 + C!  _NAME 4 ;',
        'VARIABLE _N',
        ': T-MAKE  _N @ T-NAME _V1 VFS-MKFILE? ?DUP IF THROW THEN DROP 1 _N +! ;',
        'VARIABLE _IS VARIABLE _VS VARIABLE _IF VARIABLE _VF',
        'VARIABLE _B VARIABLE _IC',
        ': T-NOTE  _V1 V.ISLAB @ _IS !  _V1 V.VSLAB @ _VS !',
        '  _V1 V.IFREE @ _IF !  _V1 V.VFREE @ _VF !',
        '  _V1 VFS-CACHE-BYTES _B !  _V1 V.ICOUNT @ _IC ! ;',
        ': T-SAME?  ( -- flag )  _V1 V.ISLAB @ _IS @ =  _V1 V.VSLAB @ _VS @ = AND',
        '  _V1 V.IFREE @ _IF @ = AND  _V1 V.VFREE @ _VF @ = AND',
        '  _V1 VFS-CACHE-BYTES _B @ = AND  _V1 V.ICOUNT @ _IC @ = AND ;',
        ': T-SHOW  ( flag -- )  IF ." SAME " ELSE ." CHANGED " THEN ;',
        ': T-REFUSED  ( entry ior -- )',
        '  VFS-IOR-REASON VFS-R-IO = SWAP 0= AND T-SAME? AND T-SHOW ;',
        ': T-FILE  S" zz" _V1 VFS-MKFILE? T-REFUSED ;',
        ': T-DIR  S" zz" _V1 VFS-MKDIR VFS-IOR-REASON VFS-R-IO = T-SAME? AND T-SHOW ;',
        ': T-HARD  S" zz" _FILE _V1 V.CWD @ _V1 VFS-LINK T-REFUSED ;',
        ': T-SOFT  S" first" S" zz" _V1 V.CWD @ _V1 VFS-SYMLINK T-REFUSED ;',
        ': T-FIRST-REFUSAL  TRUE _REFUSE !  S" zz" _V1 VFS-MKFILE? 2DROP  T-NOTE ;',
        ': T-DENTRIES-FULL  BEGIN _V1 V.IFREE @ WHILE T-MAKE REPEAT',
        '  T-FIRST-REFUSAL  _IF @ 0= IF ." FULL " THEN',
        '  T-FILE T-DIR T-HARD T-SOFT  FALSE _REFUSE ! ;',
        ': T-VNODES-FULL  BEGIN _V1 V.VFREE @ WHILE T-MAKE REPEAT',
        '  T-FIRST-REFUSAL  _VF @ 0= IF ." VFULL " THEN',
        '  T-FILE T-DIR T-SOFT  FALSE _REFUSE ! ;',
        'T-DENTRIES-FULL T-VNODES-FULL CR',
    ], "FULL SAME SAME SAME SAME VFULL SAME SAME SAME")

def test_the_cache_grows_past_its_arena():
    """A RAM volume in a 40,000-byte arena caches 500 files, whose records
    take several times the arena, and every page the cache counts goes back
    to the heap when it is released."""
    check("cache grows from the heap", [
        '40000 A-XMEM ARENA-NEW IF -1 THROW THEN CONSTANT _AR',
        '_AR VFS-RAM-BINDING 0 VFS-NEW ?DUP IF THROW THEN CONSTANT _V1',
        'CREATE _NAME 4 ALLOT  102 _NAME C!',
        ': T-NAME  ( i -- a u )  DUP 100 / 48 + _NAME 1+ C!',
        '  DUP 10 / 10 MOD 48 + _NAME 2 + C!  10 MOD 48 + _NAME 3 + C!  _NAME 4 ;',
        ': T-MAKE  ( n -- )  0 DO I T-NAME _V1 VFS-MKFILE? ?DUP IF THROW THEN DROP LOOP ;',
        ': T-FOUND  ( n -- count )  0 SWAP 0 DO I T-NAME _V1 VFS-RESOLVE 0<> - LOOP ;',
        '500 T-MAKE',
        ': T-GROWN',
        '  _V1 V.ICOUNT @ 501 = 500 T-FOUND 500 = AND IF ." CACHED " THEN',
        '  _V1 VFS-CACHE-BYTES 150000 > IF ." GREW " THEN',
        '  _V1 _VFS-CACHE-RELEASE  _V1 VFS-CACHE-BYTES 0= IF ." RELEASED" THEN ;',
        'T-GROWN CR',
    ], "CACHED GREW RELEASED")

def test_multi_slab_chain_is_traversed_by_sync():
    """A grown slab retains the older-page link used by full-cache walks."""
    check("multi-slab chain survives and sync traverses it", [
        'T-VFS-NEW CONSTANT _V1',
        'S" first" _V1 VFS-MKFILE CONSTANT _FIRST',
        'CREATE _SLAB-NAME 3 ALLOT 120 _SLAB-NAME C!',
        'VARIABLE _LAST',
        ': T-GROW-SLAB  69 0 DO  I 26 / 65 + _SLAB-NAME 1+ C!  I 26 MOD 65 + _SLAB-NAME 2 + C!  _SLAB-NAME 3 _V1 VFS-MKFILE? ?DUP IF THROW THEN _LAST !  LOOP ;',
        'T-GROW-SLAB',
        ': T-SLAB-WALK  _V1 V.ISLAB @ @ 0<> IF ." LINK " THEN  VFS-IF-DIRTY _FIRST IN.FLAGS DUP @ ROT OR SWAP !  VFS-IF-DIRTY _LAST @ IN.FLAGS DUP @ ROT OR SWAP !  _V1 VFS-SYNC 0= IF ." SYNC " THEN  _FIRST IN.FLAGS @ VFS-IF-DIRTY AND 0= IF ." OLD-CLEAN " THEN  _LAST @ IN.FLAGS @ VFS-IF-DIRTY AND 0= IF ." NEW-CLEAN" THEN ;',
        'T-SLAB-WALK CR',
    ], "LINK SYNC OLD-CLEAN NEW-CLEAN")

def test_setattr_mask_publishes_zero_and_preserves_unselected():
    """VA.MASK distinguishes selected zero values from untouched fields."""
    check("setattr mask handles zero values", [
        'VARIABLE _SETATTR-CALLS',
        ': T-SETATTR  2DROP DROP 1 _SETATTR-CALLS +! 0 ;',
        'T-BINDING-CLONE CONSTANT _BIND',
        "' T-SETATTR _BIND VB.OPS @ VFS-OP-SETATTR CELLS + !",
        '_BIND VB.CAPS DUP @ VFS-CAP-SETATTR OR SWAP !',
        '_BIND 0 T-VFS-NEW-WITH CONSTANT _V1 S" f" _V1 VFS-MKFILE CONSTANT _IN',
        '123 _IN IN.MODE ! 77 _IN D.VNODE @ VN.UID ! 88 _IN D.VNODE @ VN.GID !',
        'CREATE _ATTR VFS-ATTR-SIZE ALLOT _ATTR VFS-ATTR-SIZE 0 FILL',
        'VFS-SA-MODE VFS-SA-UID OR _ATTR VA.MASK ! 999 _ATTR VA.GID !',
        ': T-SETATTR-ZERO  _ATTR _IN _V1 VFS-SETATTR 0= IF ." OK " THEN  _SETATTR-CALLS @ 1 = IF ." CALLED " THEN  _IN IN.MODE @ 0= _IN D.VNODE @ VN.UID @ 0= AND IF ." ZERO " THEN  _IN D.VNODE @ VN.GID @ 88 = IF ." PRESERVED" THEN ;',
        'T-SETATTR-ZERO CR',
    ], "OK CALLED ZERO PRESERVED")

def test_ext4_facing_dispatch_surface():
    """Private-cap callbacks receive metadata, symlink, xattr, and statfs calls."""
    check("ext4-facing dispatch surface", [
        'VARIABLE _DISPATCH-CALLS : T-HIT  1 _DISPATCH-CALLS +! ;',
        ': T-GETATTR  2DROP T-HIT 0 ;',
        ': T-SETATTR  2DROP DROP T-HIT 0 ;',
        ': T-SYMLINK  2DROP 2DROP T-HIT 0 ;',
        ': T-READLINK  2DROP 2DROP T-HIT 4 0 ;',
        ': T-LISTXATTR  2DROP 2DROP T-HIT 2 0 ;',
        ': T-GETXATTR  2DROP 2DROP 2DROP T-HIT 3 0 ;',
        ': T-SETXATTR  2DROP 2DROP 2DROP DROP T-HIT 0 ;',
        ': T-REMOVEXATTR  2DROP 2DROP T-HIT 0 ;',
        ': T-STATFS  2DROP DROP T-HIT 0 ;',
        'T-BINDING-CLONE CONSTANT _BIND',
        "' T-GETATTR _BIND VB.OPS @ VFS-OP-GETATTR CELLS + !",
        "' T-SETATTR _BIND VB.OPS @ VFS-OP-SETATTR CELLS + !",
        "' T-SYMLINK _BIND VB.OPS @ VFS-OP-SYMLINK CELLS + !",
        "' T-READLINK _BIND VB.OPS @ VFS-OP-READLINK CELLS + !",
        "' T-LISTXATTR _BIND VB.OPS @ VFS-OP-LISTXATTR CELLS + !",
        "' T-GETXATTR _BIND VB.OPS @ VFS-OP-GETXATTR CELLS + !",
        "' T-SETXATTR _BIND VB.OPS @ VFS-OP-SETXATTR CELLS + !",
        "' T-REMOVEXATTR _BIND VB.OPS @ VFS-OP-REMOVEXATTR CELLS + !",
        "' T-STATFS _BIND VB.OPS @ VFS-OP-STATFS CELLS + !",
        'VFS-CAP-GETATTR VFS-CAP-SETATTR OR VFS-CAP-SYMLINK OR VFS-CAP-READLINK OR VFS-CAP-LISTXATTR OR VFS-CAP-GETXATTR OR VFS-CAP-SETXATTR OR VFS-CAP-REMOVEXATTR OR VFS-CAP-STATFS OR CONSTANT _META-CAPS',
        '_BIND VB.CAPS DUP @ _META-CAPS OR SWAP !',
        '_BIND 0 T-VFS-NEW-WITH CONSTANT _V1 S" f" _V1 VFS-MKFILE CONSTANT _IN',
        'CREATE _ATTR VFS-ATTR-SIZE ALLOT _ATTR VFS-ATTR-SIZE 0 FILL VFS-SA-MODE _ATTR VA.MASK !',
        'CREATE _SFS VFS-STATFS-SIZE ALLOT',
        'S" target" S" sym" _V1 V.ROOT @ _V1 VFS-SYMLINK ?DUP IF THROW THEN CONSTANT _SYM',
        ': T-META-DISPATCH  _IN _V1 VFS-GETATTR 0= IF ." GA " THEN  _ATTR _IN _V1 VFS-SETATTR 0= IF ." SA " THEN  _RB 8 _SYM _V1 VFS-READLINK 0= SWAP 4 = AND IF ." RL " THEN  _RB 8 _IN _V1 VFS-LISTXATTR 0= SWAP 2 = AND IF ." LX " THEN  S" user.t" _RB 8 _IN _V1 VFS-GETXATTR 0= SWAP 3 = AND IF ." GX " THEN  S" user.t" S" v" 0 _IN _V1 VFS-SETXATTR 0= IF ." SX " THEN  S" user.t" _IN _V1 VFS-REMOVEXATTR 0= IF ." RX " THEN  _SFS VFS-STATFS-SIZE _V1 VFS-STATFS 0= IF ." SF " THEN  _DISPATCH-CALLS @ 9 = IF ." NINE" THEN ;',
        'T-META-DISPATCH CR',
    ], "GA SA RL LX GX SX RX SF NINE")

# ── VFS-MKFILE ──

def test_mkfile():
    """VFS-MKFILE creates a file in cwd, returns non-zero inode."""
    check("VFS-MKFILE returns non-zero", [
        'T-VFS-NEW  CONSTANT _V1',
        'S" test.txt" _V1 VFS-MKFILE',
        'DUP 0<> IF ." OK" ELSE ." FAIL" THEN DROP',
    ], "OK")

def test_mkfile_type():
    """Created file has type VFS-T-FILE (1)."""
    check("MKFILE inode type = VFS-T-FILE", [
        'T-VFS-NEW  CONSTANT _V1',
        'S" test.txt" _V1 VFS-MKFILE',
        'IN.TYPE @ . CR',
    ], "1")

def test_mkfile_name():
    """Created file has correct name."""
    check_emitted("MKFILE inode name", [
        'T-VFS-NEW  CONSTANT _V1',
        'S" hello.dat" _V1 VFS-MKFILE',
        'IN.NAME @ _VFS-STR-GET TYPE CR',
    ], ["hello.dat"])

def test_mkfile_initial_size():
    """New file starts at size 0."""
    check("MKFILE initial size = 0", [
        'T-VFS-NEW  CONSTANT _V1',
        'S" empty.bin" _V1 VFS-MKFILE',
        'IN.SIZE-LO @ . CR',
    ], "0")

# ── VFS-MKDIR ──

def test_mkdir():
    """VFS-MKDIR creates a directory, returns ior=0."""
    check("VFS-MKDIR ior = 0", [
        'T-VFS-NEW  CONSTANT _V1',
        'S" subdir" _V1 VFS-MKDIR',
        '. CR',
    ], "0")

def test_mkdir_child_is_dir():
    """Created directory has type VFS-T-DIR and is findable."""
    check("MKDIR creates child dir", [
        'T-VFS-NEW  CONSTANT _V1',
        'S" docs" _V1 VFS-MKDIR',
        'S" docs" _V1 VFS-RESOLVE',
        'DUP 0<> IF IN.TYPE @ . ELSE ." -1" THEN CR',
    ], "2")

def test_reserved_and_nul_names_are_rejected():
    """Mutation names reject dot entries, separators, and embedded NUL bytes."""
    check("reserved and NUL names rejected", [
        'T-VFS-NEW CONSTANT _V1 CREATE _NUL-NAME 3 ALLOT',
        '97 _NUL-NAME C! 0 _NUL-NAME 1+ C! 98 _NUL-NAME 2 + C!',
        ': T-NAME-RULES',
        '  S" ." _V1 VFS-MKFILE? DUP VFS-IOR-REASON 1 = IF ." DOT " THEN SWAP 0= IF ." DOT-ZERO " THEN DROP',
        '  S" .." _V1 VFS-MKDIR VFS-IOR-REASON 1 = IF ." DOTDOT " THEN',
        '  S" a/b" _V1 VFS-MKFILE? DUP VFS-IOR-REASON 1 = IF ." SLASH " THEN SWAP 0= IF ." SLASH-ZERO " THEN DROP',
        '  _NUL-NAME 3 _V1 VFS-MKFILE? DUP VFS-IOR-REASON 1 = IF ." NUL " THEN SWAP 0= IF ." NUL-ZERO " THEN DROP',
        '  0 1 _V1 VFS-MKFILE? DUP VFS-IOR-REASON 1 = IF ." NULL " THEN SWAP 0= IF ." NULL-ZERO " THEN DROP',
        '  -2 4 _V1 VFS-MKFILE? DUP VFS-IOR-REASON 1 = IF ." WRAP " THEN SWAP 0= IF ." WRAP-ZERO " THEN DROP',
        '  S" .x" _V1 VFS-MKFILE? ?DUP IF THROW THEN DROP',
        '  S" x." _V1 VFS-MKFILE? ?DUP IF THROW THEN DROP',
        '  _V1 V.ICOUNT @ 3 = IF ." VALID-EDGES" THEN ;',
        'T-NAME-RULES CR',
    ], "DOT DOT-ZERO DOTDOT SLASH SLASH-ZERO NUL NUL-ZERO NULL NULL-ZERO WRAP WRAP-ZERO VALID-EDGES")

# ── VFS-OPEN / VFS-CLOSE ──

def test_open_close():
    """Open a file, get non-zero FD, close without error."""
    check("OPEN/CLOSE round-trip", [
        'T-VFS-NEW  CONSTANT _V1',
        'S" fo.txt" _V1 VFS-MKFILE DROP',
        'S" fo.txt" _V1 VFS-OPEN  DUP 0<> IF ." OPEN-OK" THEN  VFS-CLOSE ." CLOSED" CR',
    ], "OPEN-OKCLOSED")

def test_open_nonexistent():
    """Opening a file that doesn't exist returns 0."""
    check("OPEN non-existent = 0", [
        'T-VFS-NEW  CONSTANT _V1',
        'S" nope.txt" _V1 VFS-OPEN',
        '. CR',
    ], "0")

# ── VFS-WRITE / VFS-READ round-trip ──

def test_write_read_roundtrip():
    """Write bytes then read them back."""
    check("WRITE/READ round-trip", [
        'T-VFS-NEW  CONSTANT _V1',
        'S" data.bin" _V1 VFS-MKFILE DROP',
        # Write "Hello" (5 bytes)
        'S" data.bin" _V1 VFS-OPEN  CONSTANT _FD',
        'S" Hello" _FD VFS-WRITE DROP',
        # Rewind and read back
        '_FD VFS-REWIND',
        '_RB 5 _FD VFS-READ',         # actual bytes read
        '5 = IF',
        '  _RB 5 TYPE CR',            # should print "Hello"
        'ELSE ." READ-LEN-FAIL" CR THEN',
        '_FD VFS-CLOSE',
    ], "Hello")

def test_write_extends_size():
    """After writing N bytes, VFS-SIZE reports N."""
    # Diagnostic: print actual from write, cursor, inode size directly
    check_fn("WRITE extends size", [
        'T-VFS-NEW  CONSTANT _V1',
        'S" sz.bin" _V1 VFS-MKFILE DROP ',
        'S" sz.bin" _V1 VFS-OPEN  CONSTANT _FD',
        'S" ABCDEFGHIJ" _FD VFS-WRITE',
        '." W=" . ." C=" _FD FD.CUR-LO @ . ." S=" _FD FD.INODE @ IN.SIZE-LO @ . CR',
        '_FD VFS-CLOSE',
    ], lambda out: "S=10" in out or "S=10 " in out.replace(" ", ""),
    desc="expected S=10 in output")

def test_checked_write_preserves_partial_progress():
    """WRITE? reports progress and error together and advances by progress."""
    check("checked write preserves partial progress", [
        ': T-PARTIAL-WRITE  2DROP 2DROP DROP  2 0 VFS-IOR-F-PARTIAL VFS-IOR-D-BINDING 9 VFS-IOR-MAKE ;',
        'T-BINDING-CLONE CONSTANT _BIND',
        "' T-PARTIAL-WRITE _BIND VB.OPS @ VFS-OP-WRITE CELLS + !",
        '_BIND 0 T-VFS-NEW-WITH CONSTANT _V1',
        'S" p.bin" _V1 VFS-MKFILE DROP',
        'S" p.bin" _V1 VFS-OPEN CONSTANT _FD',
        ': T-PWRITE  S" hello" _FD VFS-WRITE? DUP VFS-IOR-REASON 9 = IF ." IOR " THEN  DUP VFS-IOR-FLAGS VFS-IOR-F-PARTIAL AND IF ." PARTIAL " THEN  DROP 2 = IF ." ACTUAL " THEN  _FD VFS-TELL 2 = IF ." CURSOR " THEN  _FD VFS-SIZE 2 = IF ." SIZE" THEN ;',
        'T-PWRITE CR',
    ], "IOR PARTIAL ACTUAL CURSOR SIZE")

def test_checked_read_preserves_partial_progress():
    """READ? also advances the cursor when a backend reports partial error."""
    check("checked read preserves partial progress", [
        ': T-PARTIAL-READ  2DROP 2DROP DROP  3 0 VFS-IOR-F-PARTIAL VFS-IOR-D-BINDING 9 VFS-IOR-MAKE ;',
        'T-BINDING-CLONE CONSTANT _BIND',
        "' T-PARTIAL-READ _BIND VB.OPS @ VFS-OP-READ CELLS + !",
        '_BIND 0 T-VFS-NEW-WITH CONSTANT _V1',
        'S" p.bin" _V1 VFS-MKFILE DROP',
        'S" p.bin" _V1 VFS-OPEN CONSTANT _FD',
        ': T-PREAD  _RB 5 _FD VFS-READ? DUP VFS-IOR-REASON 9 = IF ." IOR " THEN  DUP VFS-IOR-FLAGS VFS-IOR-F-PARTIAL AND IF ." PARTIAL " THEN  DROP 3 = IF ." ACTUAL " THEN  _FD VFS-TELL 3 = IF ." CURSOR" THEN ;',
        'T-PREAD CR',
    ], "IOR PARTIAL ACTUAL CURSOR")

def test_source_write_wrapper_throws_after_progress():
    """The source wrapper throws the same ior after canonical progress."""
    check("source write wrapper throws after progress", [
        ': T-PARTIAL-WRITE  2DROP 2DROP DROP  2 0 VFS-IOR-F-PARTIAL VFS-IOR-D-BINDING 9 VFS-IOR-MAKE ;',
        'T-BINDING-CLONE CONSTANT _BIND',
        "' T-PARTIAL-WRITE _BIND VB.OPS @ VFS-OP-WRITE CELLS + !",
        '_BIND 0 T-VFS-NEW-WITH CONSTANT _V1',
        'S" p.bin" _V1 VFS-MKFILE DROP',
        'S" p.bin" _V1 VFS-OPEN CONSTANT _FD',
        ': T-WRAPPER  S" hello" _FD VFS-WRITE DROP ;',
        ": T-CATCH-WRAPPER  ['] T-WRAPPER CATCH VFS-IOR-REASON 9 = IF .\" THROW \" THEN  _FD VFS-TELL 2 = IF .\" CURSOR\" THEN ;",
        'T-CATCH-WRAPPER CR',
    ], "THROW CURSOR")

def test_fd_access_modes_and_append():
    """Checked I/O enforces access modes and append writes at current EOF."""
    check_fn("fd access modes and append", [
        'T-VFS-NEW CONSTANT _V1 S" mode.bin" _V1 VFS-MKFILE DROP',
        'S" mode.bin" VFS-FF-READ _V1 VFS-OPEN? ?DUP IF THROW THEN CONSTANT _RFD',
        'S" x" _RFD VFS-WRITE? VFS-IOR-REASON 16 = SWAP 0= AND IF ." NOWRITE " THEN _RFD VFS-CLOSE',
        'S" mode.bin" VFS-FF-WRITE _V1 VFS-OPEN? ?DUP IF THROW THEN CONSTANT _WFD',
        '_RB 1 _WFD VFS-READ? VFS-IOR-REASON 16 = SWAP 0= AND IF ." NOREAD " THEN S" A" _WFD VFS-WRITE DROP _WFD VFS-CLOSE',
        'S" mode.bin" VFS-FF-WRITE VFS-FF-APPEND OR _V1 VFS-OPEN? ?DUP IF THROW THEN CONSTANT _AFD',
        '0 _AFD VFS-SEEK S" B" _AFD VFS-WRITE DROP _AFD VFS-CLOSE',
        'S" mode.bin" VFS-FF-READ _V1 VFS-OPEN? ?DUP IF THROW THEN CONSTANT _CFD',
        '_RB 2 _CFD VFS-READ DROP _RB 2 TYPE CR',
    ], lambda out: all(marker in out for marker in ("NOWRITE", "NOREAD", "AB")),
    desc="expected both access errors and appended bytes")

# ── VFS-SEEK / VFS-TELL ──

def test_seek_tell():
    """SEEK moves cursor, TELL reports it."""
    check("SEEK/TELL", [
        'T-VFS-NEW  CONSTANT _V1',
        'S" sk.bin" _V1 VFS-MKFILE DROP',
        'S" sk.bin" _V1 VFS-OPEN  CONSTANT _FD',
        'S" 0123456789" _FD VFS-WRITE DROP',
        '5 _FD VFS-SEEK',
        '_FD VFS-TELL . CR',
        '_FD VFS-CLOSE',
    ], "5")

def test_seek_read():
    """SEEK to middle, read from there."""
    check("SEEK then READ", [
        'T-VFS-NEW  CONSTANT _V1',
        'S" sk2.bin" _V1 VFS-MKFILE DROP',
        'S" sk2.bin" _V1 VFS-OPEN  CONSTANT _FD',
        'S" ABCDE" _FD VFS-WRITE DROP',
        '2 _FD VFS-SEEK',
        '_RB 3 _FD VFS-READ DROP',
        '_RB 3 TYPE CR',
        '_FD VFS-CLOSE',
    ], "CDE")

def test_rewind():
    """REWIND sets cursor to 0."""
    check("REWIND", [
        'T-VFS-NEW  CONSTANT _V1',
        'S" rw.bin" _V1 VFS-MKFILE DROP',
        'S" rw.bin" _V1 VFS-OPEN  CONSTANT _FD',
        'S" XY" _FD VFS-WRITE DROP',
        '_FD VFS-REWIND',
        '_FD VFS-TELL . CR',
        '_FD VFS-CLOSE',
    ], "0")

def test_invalid_offsets_never_reach_binding():
    """High-bit seek/cursor/truncate inputs fail without mutation or dispatch."""
    check("invalid offsets do not dispatch", [
        'VARIABLE _BAD-IO-CALLS',
        ': T-BAD-RW-CB  2DROP 2DROP DROP 1 _BAD-IO-CALLS +! 0 0 ;',
        ': T-BAD-TR-CB  2DROP 1 _BAD-IO-CALLS +! 0 ;',
        'T-BINDING-CLONE CONSTANT _BIND',
        "' T-BAD-RW-CB _BIND VB.OPS @ VFS-OP-READ CELLS + !",
        "' T-BAD-RW-CB _BIND VB.OPS @ VFS-OP-WRITE CELLS + !",
        "' T-BAD-TR-CB _BIND VB.OPS @ VFS-OP-TRUNCATE CELLS + !",
        '_BIND 0 T-VFS-NEW-WITH CONSTANT _V1 S" f" _V1 VFS-MKFILE DROP S" f" _V1 VFS-OPEN CONSTANT _FD',
        ': T-SEEK-THROW  -1 _FD VFS-SEEK ;',
        ': T-BAD-OFFSETS  -1 _FD VFS-SEEK? VFS-IOR-REASON 15 = IF ." SEEK? " THEN  _FD VFS-TELL 0= IF ." CURSOR0 " THEN  [\'] T-SEEK-THROW CATCH VFS-IOR-REASON 15 = IF ." THROW " THEN  -1 _FD FD.CUR-LO !  _RB 1 _FD VFS-READ? VFS-IOR-REASON 15 = SWAP 0= AND IF ." READ " THEN  S" x" _FD VFS-WRITE? VFS-IOR-REASON 15 = SWAP 0= AND IF ." WRITE " THEN  0x7FFFFFFFFFFFFFFF _FD FD.CUR-LO !  _RB 1 _FD VFS-READ? VFS-IOR-REASON 15 = SWAP 0= AND IF ." READ-CAP " THEN  S" x" _FD VFS-WRITE? VFS-IOR-REASON 15 = SWAP 0= AND IF ." WRITE-CAP " THEN  _FD VFS-TELL 0x7FFFFFFFFFFFFFFF = IF ." CEILING " THEN  0 _FD FD.CUR-LO !  VFS-FF-READ VFS-FF-WRITE OR VFS-FF-APPEND OR _FD FD.FLAGS !  -1 _FD FD.INODE @ IN.SIZE-LO !  S" x" _FD VFS-WRITE? VFS-IOR-REASON 15 = SWAP 0= AND IF ." APPEND " THEN  _FD VFS-TELL 0= IF ." APPEND-CURSOR " THEN  5 _FD FD.INODE @ IN.SIZE-LO !  -1 _FD VFS-TRUNCATE VFS-IOR-REASON 15 = IF ." TRUNC " THEN  _FD VFS-SIZE 5 = IF ." SIZE " THEN  _BAD-IO-CALLS @ 0= IF ." NO-CALL" THEN ;',
        'T-BAD-OFFSETS CR',
    ], "SEEK? CURSOR0 THROW READ WRITE READ-CAP WRITE-CAP CEILING APPEND APPEND-CURSOR TRUNC SIZE NO-CALL")

def test_successful_truncate_preserves_stack():
    """A successful one-ior callback leaves exactly one public result."""
    check("successful truncate preserves stack", [
        'T-VFS-NEW CONSTANT _V1 S" t.bin" _V1 VFS-MKFILE DROP',
        'S" t.bin" _V1 VFS-OPEN CONSTANT _FD S" data" _FD VFS-WRITE DROP',
        'VARIABLE _TR-DEPTH',
        ': T-TRUNC-STACK  DEPTH _TR-DEPTH !',
        '  2 _FD VFS-TRUNCATE 0= IF ." OK " THEN',
        '  DEPTH _TR-DEPTH @ = IF ." STACK " THEN',
        '  _FD VFS-SIZE 2 = IF ." SIZE" THEN ;',
        'T-TRUNC-STACK CR _FD VFS-CLOSE',
    ], "OK STACK SIZE")


def test_truncate_to_the_current_size_asks_no_binding():
    """A file already the size asked for has nothing to change: the VFS
    answers 0 without calling the binding, and marks neither the file nor
    the volume dirty, as when a store's first save truncates its new, empty
    file to zero.  A size that changes still reaches the binding."""
    check("truncate to the current size", [
        'VARIABLE _TRN-CALLS',
        ': T-COUNT-TRUNCATE  2DROP 1 _TRN-CALLS +! 0 ;',
        'T-BINDING-CLONE CONSTANT _BIND',
        "' T-COUNT-TRUNCATE _BIND VB.OPS @ VFS-OP-TRUNCATE CELLS + !",
        '_BIND 0 T-VFS-NEW-WITH CONSTANT _V1',
        'S" empty.bin" _V1 VFS-MKFILE CONSTANT _E',
        'S" empty.bin" _V1 VFS-OPEN CONSTANT _FD',
        '_E IN.FLAGS @ VFS-IF-DIRTY INVERT AND _E IN.FLAGS !',
        '_V1 V.FLAGS @ VFS-F-DIRTY INVERT AND _V1 V.FLAGS !',
        ': T-UNCHANGED',
        '  0 _FD VFS-TRUNCATE 0= IF ." OK " THEN',
        '  _TRN-CALLS @ 0= IF ." UNASKED " THEN',
        '  _E IN.FLAGS @ VFS-IF-DIRTY AND 0= _V1 V.FLAGS @ VFS-F-DIRTY AND 0= AND',
        '  IF ." CLEAN " THEN',
        '  3 _FD VFS-TRUNCATE 0= _TRN-CALLS @ 1 = AND IF ." ASKED" THEN ;',
        'T-UNCHANGED CR _FD VFS-CLOSE',
    ], "OK UNASKED CLEAN ASKED")


def test_truncate_clamps_every_open_alias_only_after_success():
    """Successful truncate clamps all same-vnode FDs; failure changes none."""
    check("truncate clamps shared-vnode descriptors", [
        'VARIABLE _TR-FAIL VARIABLE _TR-DEPTH',
        ': T-ALIAS-TRUNCATE  2DROP _TR-FAIL @ IF VFS-E-IO ELSE 0 THEN ;',
        'T-BINDING-CLONE CONSTANT _BIND',
        "' T-ALIAS-TRUNCATE _BIND VB.OPS @ VFS-OP-TRUNCATE CELLS + !",
        '_BIND 0 T-VFS-NEW-WITH CONSTANT _V1',
        'S" original" _V1 VFS-MKFILE CONSTANT _A',
        'S" alias" _A _V1 V.ROOT @ _V1 VFS-LINK ?DUP IF THROW THEN CONSTANT _B',
        'S" unrelated" _V1 VFS-MKFILE CONSTANT _U',
        'T-VFS-NEW CONSTANT _V2 S" foreign" _V2 VFS-MKFILE DROP',
        'S" original" VFS-FF-READ VFS-FF-WRITE OR _V1 VFS-OPEN? ?DUP IF THROW THEN CONSTANT _TFD',
        'S" original" VFS-FF-READ _V1 VFS-OPEN? ?DUP IF THROW THEN CONSTANT _SFD',
        'S" alias" VFS-FF-READ _V1 VFS-OPEN? ?DUP IF THROW THEN CONSTANT _AFD',
        'S" unrelated" VFS-FF-READ _V1 VFS-OPEN? ?DUP IF THROW THEN CONSTANT _UFD',
        'S" foreign" VFS-FF-READ _V2 VFS-OPEN? ?DUP IF THROW THEN CONSTANT _FFD',
        'S" abcdefghijkl" _TFD VFS-WRITE DROP',
        '10 _TFD VFS-SEEK 2 _SFD VFS-SEEK',
        '3 _AFD FD.CUR-LO ! 1 _AFD FD.CUR-HI !',
        '8 _UFD FD.CUR-LO ! 7 _UFD FD.CUR-HI !',
        '6 _FFD FD.CUR-LO ! 5 _FFD FD.CUR-HI !',
        ': T-TRUNCATE-ALIASES  DEPTH _TR-DEPTH !',
        '  0 _TR-FAIL ! 4 _TFD VFS-TRUNCATE 0= IF ." SUCCESS " THEN',
        '  _TFD FD.CUR-LO @ 4 = _TFD FD.CUR-HI @ 0= AND IF ." CALLER " THEN',
        '  _SFD FD.CUR-LO @ 2 = _SFD FD.CUR-HI @ 0= AND IF ." SAME " THEN',
        '  _AFD FD.CUR-LO @ 4 = _AFD FD.CUR-HI @ 0= AND IF ." LINK " THEN',
        '  _UFD FD.CUR-LO @ 8 = _UFD FD.CUR-HI @ 7 = AND',
        '  _FFD FD.CUR-LO @ 6 = _FFD FD.CUR-HI @ 5 = AND AND IF ." UNRELATED " THEN',
        '  _A D.VNODE @ _B D.VNODE @ = _TFD VFS-SIZE 4 = AND IF ." SHARED " THEN',
        '  3 _TFD VFS-SEEK 8 _SFD VFS-SEEK',
        '  1 _AFD FD.CUR-LO ! 1 _AFD FD.CUR-HI ! -1 _TR-FAIL !',
        '  2 _TFD VFS-TRUNCATE VFS-E-IO = IF ." FAILURE " THEN',
        '  _TFD FD.CUR-LO @ 3 = _TFD FD.CUR-HI @ 0= AND',
        '  _SFD FD.CUR-LO @ 8 = _SFD FD.CUR-HI @ 0= AND AND',
        '  _AFD FD.CUR-LO @ 1 = _AFD FD.CUR-HI @ 1 = AND AND',
        '  _TFD VFS-SIZE 4 = AND',
        '  _UFD FD.CUR-LO @ 8 = _UFD FD.CUR-HI @ 7 = AND AND',
        '  _FFD FD.CUR-LO @ 6 = _FFD FD.CUR-HI @ 5 = AND AND',
        '  IF ." ROLLBACK " THEN',
        '  DEPTH _TR-DEPTH @ = IF ." STACK" THEN ;',
        'T-TRUNCATE-ALIASES CR',
        '_TFD VFS-CLOSE _SFD VFS-CLOSE _AFD VFS-CLOSE',
        '_UFD VFS-CLOSE _FFD VFS-CLOSE',
    ], "SUCCESS CALLER SAME LINK UNRELATED SHARED FAILURE ROLLBACK STACK")


def test_successful_truncate_preserves_new_binding_diagnostic_only():
    """A committed callback may retain a checkpoint diagnostic on success."""
    check_emitted("successful truncate diagnostic", [
        "VARIABLE _TR-DIAG",
        (
            ": T-TRUNC-DIAG-CB ( inode vfs -- ior ) "
            "_TR-DIAG @ IF VFS-E-IO OVER V.LAST-IOR ! THEN 2DROP 0 ;"
        ),
        "T-BINDING-CLONE CONSTANT _BIND",
        (
            "' T-TRUNC-DIAG-CB _BIND VB.OPS @ "
            "VFS-OP-TRUNCATE CELLS + !"
        ),
        (
            '_BIND 0 T-VFS-NEW-WITH CONSTANT _V1 S" t.bin" '
            "_V1 VFS-MKFILE DROP"
        ),
        'S" t.bin" _V1 VFS-OPEN CONSTANT _FD S" data" _FD VFS-WRITE DROP',
        "-1 _TR-DIAG ! 2 _FD VFS-TRUNCATE CONSTANT _FIRST-IOR",
        (
            '_FIRST-IOR 0= _V1 V.LAST-IOR @ VFS-E-IO = AND '
            '_FD VFS-SIZE 2 = AND IF ." RETAINED" CR THEN'
        ),
        "0 _TR-DIAG ! 1 _FD VFS-TRUNCATE CONSTANT _SECOND-IOR",
        (
            '_SECOND-IOR 0= _V1 V.LAST-IOR @ 0= AND '
            '_FD VFS-SIZE 1 = AND IF ." CLEARED" CR THEN'
        ),
        "_FD VFS-CLOSE",
    ], ("RETAINED", "CLEARED"))


def test_successful_setattr_preserves_new_binding_diagnostic_only():
    """Committed SETATTR publishes fields without erasing its diagnostic."""
    check_emitted("successful setattr diagnostic", [
        "VARIABLE _SA-DIAG",
        (
            ": T-SA-DIAG-CB ( attr dentry vfs -- ior ) "
            "_SA-DIAG @ IF VFS-E-IO OVER V.LAST-IOR ! THEN "
            "2DROP DROP 0 ;"
        ),
        "T-BINDING-CLONE CONSTANT _BIND",
        (
            "' T-SA-DIAG-CB _BIND VB.OPS @ "
            "VFS-OP-SETATTR CELLS + !"
        ),
        "_BIND VB.CAPS DUP @ VFS-CAP-SETATTR OR SWAP !",
        (
            '_BIND 0 T-VFS-NEW-WITH CONSTANT _V1 S" attrs.bin" '
            "_V1 VFS-MKFILE CONSTANT _D"
        ),
        "CREATE _SA-ATTR VFS-ATTR-SIZE ALLOT",
        "_SA-ATTR VFS-ATTR-SIZE 0 FILL",
        "VFS-SA-MODE VFS-SA-UID OR _SA-ATTR VA.MASK !",
        "0x81A0 _SA-ATTR VA.MODE ! 0x12345678 _SA-ATTR VA.UID !",
        "-1 _SA-DIAG !",
        "_SA-ATTR _D _V1 VFS-SETATTR CONSTANT _FIRST-IOR",
        (
            '_FIRST-IOR 0= _V1 V.LAST-IOR @ VFS-E-IO = AND '
            '_D IN.MODE @ 0x81A0 = AND '
            '_D D.VNODE @ VN.UID @ 0x12345678 = AND '
            'IF ." RETAINED" CR THEN'
        ),
        "0x8180 _SA-ATTR VA.MODE ! 0x87654321 _SA-ATTR VA.UID !",
        "0 _SA-DIAG !",
        "_SA-ATTR _D _V1 VFS-SETATTR CONSTANT _SECOND-IOR",
        (
            '_SECOND-IOR 0= _V1 V.LAST-IOR @ 0= AND '
            '_D IN.MODE @ 0x8180 = AND '
            '_D D.VNODE @ VN.UID @ 0x87654321 = AND '
            'IF ." CLEARED" CR THEN'
        ),
    ], ("RETAINED", "CLEARED"))

# ── VFS-RESOLVE ──

def test_resolve_root():
    """Resolve '/' returns root inode."""
    check("RESOLVE /", [
        'T-VFS-NEW  CONSTANT _V1',
        'S" /" _V1 VFS-RESOLVE',
        '_V1 V.ROOT @ = IF ." OK" ELSE ." FAIL" THEN CR',
    ], "OK")

def test_resolve_absolute():
    """Resolve absolute path to a file."""
    check("RESOLVE absolute /sub/f.txt", [
        'T-VFS-NEW  CONSTANT _V1',
        'S" sub" _V1 VFS-MKDIR DROP',
        'S" sub" _V1 VFS-CD DROP',
        'S" f.txt" _V1 VFS-MKFILE DROP',
        '  S" /" _V1 VFS-CD DROP',
        'S" /sub/f.txt" _V1 VFS-RESOLVE',
        'DUP 0<> IF IN.TYPE @ . ELSE ." 0" THEN CR',
    ], "1")

def test_resolve_dot():
    """Resolve '.' returns cwd."""
    check("RESOLVE .", [
        'T-VFS-NEW  CONSTANT _V1',
        'S" ." _V1 VFS-RESOLVE',
        '_V1 V.CWD @ = IF ." OK" ELSE ." FAIL" THEN CR',
    ], "OK")

def test_resolve_dotdot():
    """Resolve '..' from subdirectory returns parent."""
    check("RESOLVE ..", [
        'T-VFS-NEW  CONSTANT _V1',
        'S" child" _V1 VFS-MKDIR DROP',
        'S" child" _V1 VFS-CD DROP',
        'S" .." _V1 VFS-RESOLVE',
        '_V1 V.ROOT @ = IF ." OK" ELSE ." FAIL" THEN CR',
    ], "OK")

def test_inode_path_walks_the_whole_chain():
    """VFS-INODE-PATH gives the whole path of an inode 20 levels down, past
    the 16 ancestors it once kept; a buffer too short for it is left
    untouched while the length it needs comes back; the root is a slash."""
    check("INODE-PATH 20 deep", [
        'T-VFS-NEW  CONSTANT _V1',
        'CREATE _NM 1 ALLOT  CREATE _PB 64 ALLOT',
        ': T-DEEP  20 0 DO 65 I + _NM C!',
        '    _NM 1 _V1 VFS-MKDIR DROP  _NM 1 _V1 VFS-CD DROP LOOP ;',
        'T-DEEP',
        ': T-PATHS  _V1 V.CWD @ _PB 64 VFS-INODE-PATH DUP . _PB SWAP TYPE SPACE',
        '    _PB 64 88 FILL  _V1 V.CWD @ _PB 39 VFS-INODE-PATH . _PB C@ .',
        '    _V1 V.ROOT @ _PB 64 VFS-INODE-PATH . _PB C@ . ;',
        'T-PATHS',
    ], "40 /A/B/C/D/E/F/G/H/I/J/K/L/M/N/O/P/Q/R/S/T 40 88 1 47")

def test_resolve_nonexistent():
    """Resolve non-existent path returns 0."""
    check("RESOLVE non-existent", [
        'T-VFS-NEW  CONSTANT _V1',
        'S" /no/such/path" _V1 VFS-RESOLVE',
        '. CR',
    ], "0")

def test_symlink_following_and_terminal_policy():
    """Resolution follows links by default while exposing terminal nofollow."""
    lines = _symlink_binding_lines() + [
        'S" real" _V1 VFS-MKDIR DROP',
        'S" real" _V1 VFS-RESOLVE? ?DUP IF THROW THEN CONSTANT _REAL',
        '_REAL _V1 V.CWD ! S" file" _V1 VFS-MKFILE CONSTANT _FILE',
        '_V1 V.ROOT @ _V1 V.CWD !',
        'S" alias" 100 _V1 V.ROOT @ _V1 T-CACHE-SYMLINK CONSTANT _ALIAS',
        'S" leaf" 101 _V1 V.ROOT @ _V1 T-CACHE-SYMLINK CONSTANT _LEAF',
        'VARIABLE _SY-DEPTH : T-SYMLINK-FOLLOW  DEPTH _SY-DEPTH !',
        '  S" /alias/file" _V1 VFS-RESOLVE? ?DUP IF THROW THEN',
        '  _FILE = IF ." INTERMEDIATE" CR THEN',
        '  S" leaf" _V1 VFS-RESOLVE? ?DUP IF THROW THEN',
        '  _FILE = IF ." FINAL" CR THEN',
        '  S" leaf" VFS-RP-NOFOLLOW-FINAL _V1 VFS-RESOLVE-POLICY?',
        '  ?DUP IF THROW THEN _LEAF = IF ." NOFOLLOW" CR THEN',
        '  S" /alias/file" VFS-RP-NOFOLLOW-FINAL _V1 VFS-RESOLVE-POLICY?',
        '  ?DUP IF THROW THEN _FILE = IF ." INTERMEDIATE-NOFOLLOW" CR THEN',
        '  _RB 32 _LEAF _V1 VFS-READLINK ?DUP IF THROW THEN',
        '  9 = IF ." DIRECT-READLINK" CR THEN',
        '  S" leaf" VFS-FF-READ _V1 VFS-OPEN? ?DUP IF THROW THEN',
        '  DUP 0<> IF ." OPEN-FOLLOWS" CR THEN VFS-CLOSE? ?DUP IF THROW THEN',
        '  S" alias" _V1 VFS-CD? ?DUP IF THROW THEN',
        '  _V1 V.CWD @ _REAL = IF ." CD-FOLLOWS" CR THEN',
        '  DEPTH _SY-DEPTH @ = IF ." STACK-CLEAN" CR THEN ;',
        'T-SYMLINK-FOLLOW',
    ]
    check_emitted("symlink following and terminal policy", lines, [
        "INTERMEDIATE", "FINAL", "NOFOLLOW", "INTERMEDIATE-NOFOLLOW",
        "DIRECT-READLINK", "OPEN-FOLLOWS", "CD-FOLLOWS", "STACK-CLEAN",
    ])

def test_symlink_relative_and_absolute_target_bases():
    """Relative links start at their parent; absolute links restart at root."""
    lines = _symlink_binding_lines() + [
        'S" dest" _V1 VFS-MKDIR DROP S" a" _V1 VFS-MKDIR DROP',
        'S" dest" _V1 VFS-RESOLVE? ?DUP IF THROW THEN CONSTANT _DEST',
        'S" a" _V1 VFS-RESOLVE? ?DUP IF THROW THEN CONSTANT _A',
        '_DEST _V1 V.CWD ! S" file" _V1 VFS-MKFILE CONSTANT _FILE',
        '_V1 V.ROOT @ _V1 V.CWD !',
        'S" rel" 102 _A _V1 T-CACHE-SYMLINK CONSTANT _REL',
        'S" abs" 103 _A _V1 T-CACHE-SYMLINK CONSTANT _ABS',
        'VARIABLE _SY-DEPTH : T-SYMLINK-BASES  DEPTH _SY-DEPTH !',
        '  S" /a/rel/file" _V1 VFS-RESOLVE? ?DUP IF THROW THEN',
        '  _FILE = IF ." RELATIVE-PARENT" CR THEN',
        '  S" /a/abs/file" _V1 VFS-RESOLVE? ?DUP IF THROW THEN',
        '  _FILE = IF ." ABSOLUTE-ROOT" CR THEN',
        '  S" /a/rel/.." _V1 VFS-RESOLVE? ?DUP IF THROW THEN',
        '  _V1 V.ROOT @ = IF ." DOTDOT-AFTER-LINK" CR THEN',
        '  DEPTH _SY-DEPTH @ = IF ." STACK-CLEAN" CR THEN ;',
        'T-SYMLINK-BASES',
    ]
    check_emitted("relative and absolute symlink bases", lines, [
        "RELATIVE-PARENT", "ABSOLUTE-ROOT", "DOTDOT-AFTER-LINK", "STACK-CLEAN",
    ])

def test_symlink_loops_and_readlink_failures_are_bounded():
    """Cycles stop at forty traversals and READLINK errors remain distinct."""
    lines = _symlink_binding_lines() + [
        'S" loop" 104 _V1 V.ROOT @ _V1 T-CACHE-SYMLINK DROP',
        'S" cycle-a" 105 _V1 V.ROOT @ _V1 T-CACHE-SYMLINK DROP',
        'S" cycle-b" 106 _V1 V.ROOT @ _V1 T-CACHE-SYMLINK DROP',
        'S" io-link" 111 _V1 V.ROOT @ _V1 T-CACHE-SYMLINK DROP',
        'S" huge-link" 112 _V1 V.ROOT @ _V1 T-CACHE-SYMLINK DROP',
        'S" empty-link" 113 _V1 V.ROOT @ _V1 T-CACHE-SYMLINK DROP',
        'CREATE _LONG-PATH VFS-PATH-MAX 1+ ALLOT',
        'VARIABLE _SY-DEPTH : T-SYMLINK-ERRORS  DEPTH _SY-DEPTH !',
        '  S" loop" _V1 VFS-RESOLVE? DUP VFS-IOR-REASON 18 =',
        '  IF ." SELF-LOOP" CR THEN 2DROP',
        '  S" cycle-a" _V1 VFS-RESOLVE? DUP VFS-IOR-REASON 18 =',
        '  IF ." TWO-LINK-LOOP" CR THEN 2DROP',
        '  S" io-link" _V1 VFS-RESOLVE? DUP VFS-IOR-REASON 9 =',
        '  IF ." READLINK-IO" CR THEN 2DROP',
        '  S" huge-link" _V1 VFS-RESOLVE? DUP VFS-IOR-REASON 17 =',
        '  IF ." TARGET-TOO-LONG" CR THEN 2DROP',
        '  S" empty-link" _V1 VFS-RESOLVE? DUP VFS-IOR-REASON 2 =',
        '  IF ." EMPTY-NOENT" CR THEN 2DROP',
        '  _LONG-PATH VFS-PATH-MAX 1+ VFS-RP-FOLLOW-FINAL _V1',
        '  VFS-RESOLVE-POLICY? DUP VFS-IOR-REASON 17 =',
        '  IF ." PATH-TOO-LONG" CR THEN 2DROP',
        '  S" /" 2 _V1 VFS-RESOLVE-POLICY? DUP VFS-IOR-REASON 1 =',
        '  IF ." BAD-POLICY" CR THEN 2DROP',
        '  _SL-BIND VB.CAPS DUP @ VFS-CAP-READLINK INVERT AND SWAP !',
        '  S" loop" _V1 VFS-RESOLVE? DUP VFS-IOR-REASON 11 =',
        '  IF ." NO-READLINK-CAP" CR THEN 2DROP',
        '  _SRL-CALLS @ 200 < IF ." BOUNDED" CR THEN',
        '  DEPTH _SY-DEPTH @ = IF ." STACK-CLEAN" CR THEN ;',
        'T-SYMLINK-ERRORS',
    ]
    check_emitted("bounded symlink loops and errors", lines, [
        "SELF-LOOP", "TWO-LINK-LOOP", "READLINK-IO", "TARGET-TOO-LONG",
        "EMPTY-NOENT", "PATH-TOO-LONG", "BAD-POLICY", "NO-READLINK-CAP",
        "BOUNDED", "STACK-CLEAN",
    ])

def test_namespace_operations_do_not_follow_terminal_symlinks():
    """Unlink and create-existence checks operate on the terminal dentry."""
    lines = _symlink_binding_lines() + [
        'S" target" _V1 VFS-MKFILE CONSTANT _TARGET',
        'S" alias" 110 _V1 V.ROOT @ _V1 T-CACHE-SYMLINK CONSTANT _ALIAS',
        'S" dangling" 108 _V1 V.ROOT @ _V1 T-CACHE-SYMLINK CONSTANT _DANGLING',
        'VARIABLE _SY-DEPTH : T-NAMESPACE-NOFOLLOW  DEPTH _SY-DEPTH !',
        '  S" alias" _V1 VFS-RM 0= IF ." UNLINK-LINK" CR THEN',
        '  S" target" _V1 VFS-RESOLVE? ?DUP IF THROW THEN',
        '  _TARGET = IF ." TARGET-REMAINS" CR THEN',
        '  S" alias" VFS-RP-NOFOLLOW-FINAL _V1 VFS-RESOLVE-POLICY?',
        '  DUP VFS-IOR-REASON 2 = IF ." LINK-GONE" CR THEN 2DROP',
        '  S" dangling" _V1 VFS-CREATE 0= IF ." CREATE-REFUSES" CR THEN',
        '  S" dangling" VFS-RP-NOFOLLOW-FINAL _V1 VFS-RESOLVE-POLICY?',
        '  ?DUP IF THROW THEN _DANGLING = IF ." DANGLING-REMAINS" CR THEN',
        '  S" dangling" _V1 VFS-STAT',
        '  DEPTH _SY-DEPTH @ = IF ." STACK-CLEAN" CR THEN ;',
        'T-NAMESPACE-NOFOLLOW',
    ]
    # VFS-STAT's type line shows that the terminal symlink remains the
    # namespace object.
    check_emitted("namespace operations nofollow terminal links", lines, [
        "UNLINK-LINK", "TARGET-REMAINS", "LINK-GONE", "CREATE-REFUSES",
        "DANGLING-REMAINS", "Type:  symlink", "STACK-CLEAN",
    ])

def test_readdir_failure_does_not_publish_completion():
    """A failed readdir remains retryable; only success marks children loaded."""
    check("readdir failure does not publish completion", [
        'VARIABLE _RD-CALLS',
        ': T-READDIR  2DROP 1 _RD-CALLS +!  _RD-CALLS @ 1 = IF VFS-E-IO ELSE 0 THEN ;',
        'T-BINDING-CLONE CONSTANT _BIND',
        "' T-READDIR _BIND VB.OPS @ VFS-OP-READDIR CELLS + !",
        '_BIND 0 T-VFS-NEW-WITH CONSTANT _V1',
        ': T-RD-RETRY  S" ghost" _V1 VFS-RESOLVE? SWAP DROP VFS-IOR-REASON 9 = IF ." ERROR " THEN  _V1 V.ROOT @ IN.FLAGS @ VFS-IF-CHILDREN AND 0= IF ." UNPUBLISHED " THEN  S" ghost" _V1 VFS-RESOLVE? SWAP DROP VFS-IOR-REASON 2 = IF ." NOENT " THEN  _RD-CALLS @ 2 = IF ." RETRIED " THEN  _V1 V.ROOT @ IN.FLAGS @ VFS-IF-CHILDREN AND IF ." PUBLISHED" THEN ;',
        'T-RD-RETRY CR',
    ], "ERROR UNPUBLISHED NOENT RETRIED PUBLISHED")

def test_checked_resolve_preserves_errors_and_lifecycle():
    """Checked resolution distinguishes NOTDIR and refuses terminal VFS states."""
    check("checked resolve errors and lifecycle", [
        'T-VFS-NEW CONSTANT _V1 S" file" _V1 VFS-MKFILE DROP',
        'T-VFS-NEW CONSTANT _V2',
        ': T-RESOLVE-CHECKS',
        '  S" file/child" _V1 VFS-RESOLVE? DUP VFS-IOR-REASON 4 = IF ." NOTDIR " THEN SWAP 0= IF ." NO-INODE " THEN DROP',
        '  0 1 _V1 VFS-RESOLVE? DUP VFS-IOR-REASON 1 = IF ." NULL " THEN SWAP 0= IF ." NULL-ZERO " THEN DROP',
        '  0 -1 _V1 VFS-RESOLVE? DUP VFS-IOR-REASON 1 = IF ." NEGATIVE " THEN SWAP 0= IF ." NEG-ZERO " THEN DROP',
        '  -2 4 _V1 VFS-RESOLVE? DUP VFS-IOR-REASON 1 = IF ." WRAP " THEN SWAP 0= IF ." WRAP-ZERO " THEN DROP',
        '  0 0 _V1 VFS-RESOLVE? ?DUP IF THROW THEN _V1 V.CWD @ = IF ." EMPTY-CWD " THEN',
        '  0 _V1 VFS-UNMOUNT DROP',
        '  S" /" _V1 VFS-RESOLVE? DUP VFS-IOR-REASON 14 = IF ." UNMOUNTED " THEN SWAP 0= IF ." NO-ROOT " THEN DROP',
        '  VFS-L-STALE _V2 V.LIFECYCLE !',
        '  S" /" _V2 VFS-RESOLVE? DUP VFS-IOR-REASON 13 = IF ." STALE " THEN SWAP 0= IF ." NO-STALE-ROOT" THEN DROP ;',
        'T-RESOLVE-CHECKS CR',
    ], "NOTDIR NO-INODE NULL NULL-ZERO NEGATIVE NEG-ZERO WRAP WRAP-ZERO EMPTY-CWD UNMOUNTED NO-ROOT STALE NO-STALE-ROOT")

def test_lookup_backed_eviction_reloads_entry():
    """Automatic eviction can reconstruct a clean dentry through LOOKUP."""
    check("lookup-backed eviction reloads entry", [
        'VARIABLE _LOOKUP-CALLS VARIABLE _LOOKUP-A VARIABLE _LOOKUP-U',
        'VARIABLE _LOOKUP-P VARIABLE _LOOKUP-V',
        ': T-LOOKUP  _LOOKUP-V ! _LOOKUP-P ! _LOOKUP-U ! _LOOKUP-A !',
        '  1 _LOOKUP-CALLS +!',
        '  _LOOKUP-A @ _LOOKUP-U @ VFS-T-FILE 99 7 _LOOKUP-P @ _LOOKUP-V @ VFS-CACHE-DENTRY ;',
        'T-BINDING-CLONE CONSTANT _BIND',
        "' T-LOOKUP _BIND VB.OPS @ VFS-OP-LOOKUP CELLS + !",
        '_BIND VB.CAPS DUP @ VFS-CAP-LOOKUP OR SWAP !',
        '_BIND 0 T-VFS-NEW-WITH CONSTANT _V1',
        ': T-EVICT-RELOAD',
        '  S" disk" _V1 VFS-RESOLVE? ?DUP IF THROW THEN DUP IN.BID @ 99 = IF ." FIRST " THEN DROP',
        '  _VFS-ENTRY-BYTES _V1 VFS-SET-CACHE-BUDGET',
        '  S" disk" _V1 VFS-RESOLVE? ?DUP IF THROW THEN DUP IN.BID @ 99 = OVER D.VNODE @ VN.GEN @ 7 = AND IF ." RELOADED " THEN DROP',
        '  _LOOKUP-CALLS @ 2 = IF ." TWICE " THEN',
        '  _V1 V.ICOUNT @ 2 = _V1 V.VCOUNT @ 2 = AND IF ." BOUNDED" THEN ;',
        'T-EVICT-RELOAD CR',
    ], "FIRST RELOADED TWICE BOUNDED")

def _lookup_binding_lines():
    """A RAM-derived binding with targeted LOOKUP and a counting READDIR.

    LOOKUP knows two names: the file disk, with BID 99, and the directory
    shelf, with BID 120; every other name answers VFS-E-NOENT.  READDIR
    publishes nothing.  Both count their calls.
    """
    return [
        'VARIABLE _LK-CALLS VARIABLE _RD-CALLS',
        'VARIABLE _LK-A VARIABLE _LK-U VARIABLE _LK-P VARIABLE _LK-V',
        ': T-LOOKUP  _LK-V ! _LK-P ! _LK-U ! _LK-A !  1 _LK-CALLS +!',
        '  _LK-A @ _LK-U @ S" disk" COMPARE 0= IF _LK-A @ _LK-U @ VFS-T-FILE 99 7 _LK-P @ _LK-V @ VFS-CACHE-DENTRY EXIT THEN',
        '  _LK-A @ _LK-U @ S" shelf" COMPARE 0= IF _LK-A @ _LK-U @ VFS-T-DIR 120 7 _LK-P @ _LK-V @ VFS-CACHE-DENTRY EXIT THEN',
        '  0 VFS-E-NOENT ;',
        ': T-READDIR  2DROP 1 _RD-CALLS +! 0 ;',
        'T-BINDING-CLONE CONSTANT _BIND',
        "' T-LOOKUP _BIND VB.OPS @ VFS-OP-LOOKUP CELLS + !",
        "' T-READDIR _BIND VB.OPS @ VFS-OP-READDIR CELLS + !",
        '_BIND VB.CAPS DUP @ VFS-CAP-LOOKUP OR SWAP !',
        '_BIND 0 T-VFS-NEW-WITH CONSTANT _V1',
    ]

def test_lookup_binding_checks_names_without_loading_the_folder():
    """CREATE, MKDIR, LINK and RENAME find a new name through LOOKUP.

    A hit, cached or looked up, refuses with EXISTS or, for RENAME, becomes
    the victim; NOENT means absent.  READDIR never runs, the root stays
    partial, and the internal lookups leave V.LAST-IOR alone.
    """
    check("lookup binding checks names without loading the folder", [
        *_lookup_binding_lines(),
        '-77 _V1 V.LAST-IOR !',
        'S" disk" _V1 VFS-MKFILE? CONSTANT _MK1-IOR CONSTANT _MK1',
        '_LK-CALLS @ CONSTANT _LK1 _V1 V.ICOUNT @ CONSTANT _IC1 _V1 V.LAST-IOR @ CONSTANT _LAST1',
        'S" fresh" _V1 VFS-MKFILE? CONSTANT _MK2-IOR CONSTANT _MK2',
        '_LK-CALLS @ CONSTANT _LK2 _V1 V.ICOUNT @ CONSTANT _IC2',
        'S" disk" _V1 VFS-MKDIR CONSTANT _MD-IOR _LK-CALLS @ CONSTANT _LK3',
        'S" alias" _MK2 _V1 V.ROOT @ _V1 VFS-LINK CONSTANT _LN-IOR CONSTANT _LN',
        'S" shelf" _MK2 _V1 V.ROOT @ 0 _V1 VFS-RENAME-AT CONSTANT _RN-IOR',
        ': T-LOOKUP-CHECKS',
        '  _MK1-IOR VFS-E-EXISTS = _MK1 0= AND IF ." EXISTS " THEN',
        '  _LK1 1 = _IC1 2 = AND IF ." ONE-NAME " THEN',
        '  _LAST1 -77 = IF ." LAST-KEPT " THEN',
        '  _MK2-IOR 0= _LK2 2 = AND _IC2 3 = AND IF ." ABSENT-BY-LOOKUP " THEN',
        '  _MD-IOR VFS-E-EXISTS = _LK3 2 = AND IF ." CACHED-HIT " THEN',
        '  _LN-IOR 0= _LN D.VNODE @ _MK2 D.VNODE @ = AND IF ." LINKED " THEN',
        '  _RN-IOR VFS-E-CONFLICT = IF ." VICTIM-FOUND " THEN',
        '  _RD-CALLS @ 0= _V1 V.ROOT @ IN.FLAGS @ VFS-IF-CHILDREN AND 0= AND IF ." NO-READDIR" THEN ;',
        'T-LOOKUP-CHECKS CR',
    ], "EXISTS ONE-NAME LAST-KEPT ABSENT-BY-LOOKUP CACHED-HIT LINKED VICTIM-FOUND NO-READDIR")

def test_readdir_binding_checks_names_against_the_complete_folder():
    """A READDIR-only binding loads the folder once for the name checks.

    The load marks the root complete, and a later check answers from the
    cache.  Dropping a child keeps the flag: this binding's READDIR builds
    its listing without consulting cached names.
    """
    check("readdir binding checks names against the complete folder", [
        'VARIABLE _RD-CALLS VARIABLE _RD-D VARIABLE _RD-V',
        ': T-READDIR  _RD-V ! _RD-D !  1 _RD-CALLS +!',
        '  S" disk" VFS-T-FILE 99 7 _RD-D @ _RD-V @ VFS-CACHE-DENTRY NIP ;',
        'T-BINDING-CLONE CONSTANT _BIND',
        "' T-READDIR _BIND VB.OPS @ VFS-OP-READDIR CELLS + !",
        '_BIND 0 T-VFS-NEW-WITH CONSTANT _V1',
        'S" disk" _V1 VFS-MKFILE? CONSTANT _MK1-IOR DROP',
        '_RD-CALLS @ CONSTANT _RD1 _V1 V.ROOT @ IN.FLAGS @ VFS-IF-CHILDREN AND CONSTANT _FLAG1',
        'S" fresh" _V1 VFS-MKFILE? CONSTANT _MK2-IOR DROP',
        'S" fresh" _V1 VFS-MKDIR CONSTANT _MD-IOR _RD-CALLS @ CONSTANT _RD2',
        'S" disk" _V1 VFS-RESOLVE _V1 VFS-CACHE-DROP CONSTANT _DROP',
        ': T-READDIR-CHECKS',
        '  _MK1-IOR VFS-E-EXISTS = IF ." EXISTS " THEN',
        '  _RD1 1 = _FLAG1 0<> AND IF ." COMPLETE " THEN',
        '  _MK2-IOR 0= IF ." CREATED " THEN',
        '  _MD-IOR VFS-E-EXISTS = _RD2 1 = AND IF ." ONE-LOAD " THEN',
        '  _DROP 0= _V1 V.ROOT @ IN.FLAGS @ VFS-IF-CHILDREN AND 0<> AND IF ." FLAG-KEPT" THEN ;',
        'T-READDIR-CHECKS CR',
    ], "EXISTS COMPLETE CREATED ONE-LOAD FLAG-KEPT")

def test_lookup_binding_emptiness_leaves_the_proof_to_the_binding():
    """RM and a directory victim refuse only a cached child.

    Without one, the VFS dispatches and leaves the proof of emptiness to
    the binding, so READDIR never runs.
    """
    check("lookup binding emptiness leaves the proof to the binding", [
        *_lookup_binding_lines(),
        'S" shelf" _V1 VFS-RESOLVE CONSTANT _SHELF',
        'S" item" VFS-T-FILE 130 7 _SHELF _V1 VFS-CACHE-DENTRY CONSTANT _ITEM-IOR CONSTANT _ITEM',
        'S" shelf" _V1 VFS-RM CONSTANT _RM1',
        'S" box" _V1 VFS-MKDIR CONSTANT _MD-IOR',
        'S" box" _V1 VFS-RESOLVE CONSTANT _BOX',
        'S" shelf" _BOX _V1 V.ROOT @ 0 _V1 VFS-RENAME-AT CONSTANT _RN1',
        '_ITEM _V1 VFS-CACHE-DROP CONSTANT _DROP',
        'S" shelf" _BOX _V1 V.ROOT @ 0 _V1 VFS-RENAME-AT CONSTANT _RN2',
        'S" shelf" _V1 VFS-RM CONSTANT _RM2',
        ': T-EMPTY-CHECKS',
        '  _ITEM-IOR 0= _RM1 VFS-E-NOTEMPTY = AND IF ." CACHED-CHILD " THEN',
        '  _MD-IOR 0= _RN1 VFS-E-NOTEMPTY = AND IF ." VICTIM-CHILD " THEN',
        '  _DROP 0= _RN2 0= AND _RM2 0= AND IF ." PROOF-LEFT " THEN',
        '  _RD-CALLS @ 0= IF ." NO-READDIR" THEN ;',
        'T-EMPTY-CHECKS CR',
    ], "CACHED-CHILD VICTIM-CHILD PROOF-LEFT NO-READDIR")

def test_lookup_binding_eviction_and_drop_reload_complete_listings():
    """An evicted or dropped child clears its parent's completeness flag.

    READDIR and LOOKUP publish a, b and c.  After a listing, eviction
    removes them and the root loses its flag, so the next listing runs
    READDIR again and finds every name; an evicted name returns through
    LOOKUP with its identity.  A manual drop does the same.
    """
    check("lookup binding eviction and drop reload complete listings", [
        'VARIABLE _LK-CALLS VARIABLE _RD-CALLS',
        'VARIABLE _LK-A VARIABLE _LK-U VARIABLE _LK-P VARIABLE _LK-V VARIABLE _RD-D VARIABLE _RD-V',
        ': T-NAME-BID  ( a u -- bid|0 )  1 <> IF DROP 0 EXIT THEN C@ DUP [CHAR] a < OVER [CHAR] c > OR IF DROP 0 EXIT THEN [CHAR] a - 101 + ;',
        ': T-LOOKUP  _LK-V ! _LK-P ! _LK-U ! _LK-A !  1 _LK-CALLS +!',
        '  _LK-A @ _LK-U @ T-NAME-BID ?DUP 0= IF 0 VFS-E-NOENT EXIT THEN',
        '  >R _LK-A @ _LK-U @ VFS-T-FILE R> 7 _LK-P @ _LK-V @ VFS-CACHE-DENTRY ;',
        'CREATE _NAMES CHAR a C, CHAR b C, CHAR c C,',
        ': T-READDIR  _RD-V ! _RD-D !  1 _RD-CALLS +!',
        '  3 0 DO _NAMES I + 1 VFS-T-FILE 101 I + 7 _RD-D @ _RD-V @ VFS-CACHE-DENTRY NIP ?DUP IF UNLOOP EXIT THEN LOOP 0 ;',
        ': T-COUNT  ( dir -- n )  0 SWAP IN.CHILD @ BEGIN ?DUP WHILE SWAP 1+ SWAP IN.SIBLING @ REPEAT ;',
        'T-BINDING-CLONE CONSTANT _BIND',
        "' T-LOOKUP _BIND VB.OPS @ VFS-OP-LOOKUP CELLS + !",
        "' T-READDIR _BIND VB.OPS @ VFS-OP-READDIR CELLS + !",
        '_BIND VB.CAPS DUP @ VFS-CAP-LOOKUP OR SWAP !',
        '_BIND 0 T-VFS-NEW-WITH CONSTANT _V1',
        '_V1 V.ROOT @ _V1 _VFS-ENSURE-CHILDREN? CONSTANT _L1 _V1 V.ROOT @ T-COUNT CONSTANT _N1',
        '_VFS-ENTRY-BYTES _V1 VFS-SET-CACHE-BUDGET',
        'S" b" _V1 VFS-RESOLVE CONSTANT _B',
        '_V1 V.ROOT @ IN.FLAGS @ VFS-IF-CHILDREN AND CONSTANT _FLAG2 _V1 V.ROOT @ T-COUNT CONSTANT _N2',
        '256 _VFS-ENTRY-BYTES * _V1 VFS-SET-CACHE-BUDGET',
        '_V1 V.ROOT @ _V1 _VFS-ENSURE-CHILDREN? CONSTANT _L2 _V1 V.ROOT @ T-COUNT CONSTANT _N3',
        'S" c" _V1 VFS-RESOLVE _V1 VFS-CACHE-DROP CONSTANT _DROP',
        '_V1 V.ROOT @ IN.FLAGS @ VFS-IF-CHILDREN AND CONSTANT _FLAG3',
        '_V1 V.ROOT @ _V1 _VFS-ENSURE-CHILDREN? CONSTANT _L3 _V1 V.ROOT @ T-COUNT CONSTANT _N4',
        ': T-RELIST',
        '  _L1 0= _N1 3 = AND IF ." LISTED " THEN',
        '  _FLAG2 0= _N2 1 = AND IF ." EVICTED " THEN',
        '  _B IN.BID @ 102 = _B D.VNODE @ VN.GEN @ 7 = AND IF ." RELOOKED " THEN',
        '  _L2 0= _N3 3 = AND IF ." RELISTED " THEN',
        '  _DROP 0= _FLAG3 0= AND _L3 0= AND _N4 3 = AND IF ." DROP-RELISTED " THEN',
        '  _RD-CALLS @ 3 = IF ." THREE-READDIRS" THEN ;',
        'T-RELIST CR',
    ], "LISTED EVICTED RELOOKED RELISTED DROP-RELISTED THREE-READDIRS")

def test_eviction_keeps_an_open_directory():
    """An open descriptor holds a directory's dentry against eviction."""
    check("eviction keeps an open directory", [
        *_lookup_binding_lines(),
        'S" shelf" VFS-FF-READ _V1 VFS-OPEN? CONSTANT _OPEN-IOR CONSTANT _FD',
        '_FD FD.INODE @ CONSTANT _SHELF',
        '_VFS-ENTRY-BYTES _V1 VFS-SET-CACHE-BUDGET',
        'S" disk" _V1 VFS-RESOLVE CONSTANT _DISK',
        ': T-OPEN-DIR',
        '  _OPEN-IOR 0= _SHELF IN.TYPE @ VFS-T-DIR = AND IF ." OPENED " THEN',
        '  _SHELF D.VNODE @ 0<> _SHELF D.OWNER @ _V1 = AND IF ." KEPT " THEN',
        '  S" shelf" _V1 V.ROOT @ _VFS-FIND-CHILD _SHELF = IF ." ATTACHED " THEN',
        '  _DISK IN.BID @ 99 = IF ." RESOLVED " THEN',
        '  _FD VFS-CLOSE? 0= IF ." CLOSED" THEN ;',
        'T-OPEN-DIR CR',
    ], "OPENED KEPT ATTACHED RESOLVED CLOSED")

def test_eviction_gives_emptied_pages_back_to_the_heap():
    """An eviction pass gives back the pages it empties, and every name it
    evicted comes back through LOOKUP.

    LOOKUP answers any name nNNN as a file with BID 1000 + NNN.  300 names
    fill five dentry pages and ten vnode pages.  A budget of 16 entries
    then evicts all but eight at the next lookup, which empties four
    dentry pages and eight vnode pages, about 70,000 bytes, and the heap
    takes them back.  With a larger budget all 300 names resolve again.
    """
    check("eviction gives pages back", [
        'VARIABLE _LK-A VARIABLE _LK-U VARIABLE _LK-P VARIABLE _LK-V',
        ': T-NUM  ( a -- n )',
        '  DUP 1+ C@ 48 - 100 *  OVER 2 + C@ 48 - 10 * +  SWAP 3 + C@ 48 - + ;',
        ': T-LOOKUP  _LK-V ! _LK-P ! _LK-U ! _LK-A !',
        '  _LK-U @ 4 <> _LK-A @ C@ 110 <> OR IF 0 VFS-E-NOENT EXIT THEN',
        '  _LK-A @ _LK-U @ VFS-T-FILE _LK-A @ T-NUM 1000 + 7',
        '  _LK-P @ _LK-V @ VFS-CACHE-DENTRY ;',
        ': T-READDIR  2DROP 0 ;',
        'T-BINDING-CLONE CONSTANT _BIND',
        "' T-LOOKUP _BIND VB.OPS @ VFS-OP-LOOKUP CELLS + !",
        "' T-READDIR _BIND VB.OPS @ VFS-OP-READDIR CELLS + !",
        '_BIND VB.CAPS DUP @ VFS-CAP-LOOKUP OR SWAP !',
        '_BIND 0 T-VFS-NEW-WITH CONSTANT _V1',
        'CREATE _NAME 4 ALLOT  110 _NAME C!',
        ': T-NAME  ( i -- a u )  DUP 100 / 48 + _NAME 1+ C!',
        '  DUP 10 / 10 MOD 48 + _NAME 2 + C!  10 MOD 48 + _NAME 3 + C!  _NAME 4 ;',
        ': T-BIDS  ( n -- count )  0 SWAP 0 DO',
        '  I T-NAME _V1 VFS-RESOLVE ?DUP IF IN.BID @ I 1000 + = - THEN LOOP ;',
        '300 T-BIDS CONSTANT _FOUND1',
        '_V1 V.ICOUNT @ CONSTANT _IC1  _V1 VFS-CACHE-BYTES CONSTANT _B1',
        '16 _VFS-ENTRY-BYTES * _V1 VFS-SET-CACHE-BUDGET',
        'S" n299" _V1 VFS-RESOLVE DROP',
        '_V1 V.ICOUNT @ CONSTANT _IC2  _V1 VFS-CACHE-BYTES CONSTANT _B2',
        '1200 _VFS-ENTRY-BYTES * _V1 VFS-SET-CACHE-BUDGET',
        '300 T-BIDS CONSTANT _FOUND2',
        ': T-GIVEN-BACK',
        '  _FOUND1 300 = _IC1 301 = AND IF ." CACHED " THEN',
        '  _IC2 10 < IF ." EVICTED " THEN',
        '  _B1 _B2 - 60000 > IF ." GIVEN-BACK " THEN',
        '  _FOUND2 300 = _V1 V.ICOUNT @ 301 = AND IF ." RETURNED" THEN ;',
        'T-GIVEN-BACK CR',
    ], "CACHED EVICTED GIVEN-BACK RETURNED")

def _eviction_walk_lines(lookup):
    """List twelve clean names past a high-water mark of 4, then resolve one.

    The binding's READDIR publishes the files a to l, with BIDs 101 to 112.
    With ``lookup`` the binding also advertises LOOKUP and finds each of
    them by name.  _VEV-V, which a pass of the eviction walk sets to its
    VFS before it reads a slot, holds 0 when the resolution starts.
    """
    lines = [
        'VARIABLE _EW-D VARIABLE _EW-V',
        'CREATE _EW-NAMES CHAR a C, CHAR b C, CHAR c C, CHAR d C, CHAR e C, CHAR f C,',
        'CHAR g C, CHAR h C, CHAR i C, CHAR j C, CHAR k C, CHAR l C,',
        ': T-EW-READDIR  _EW-V ! _EW-D !',
        '  12 0 DO _EW-NAMES I + 1 VFS-T-FILE 101 I + 7 _EW-D @ _EW-V @',
        '  VFS-CACHE-DENTRY NIP ?DUP IF UNLOOP EXIT THEN LOOP 0 ;',
        'T-BINDING-CLONE CONSTANT _BIND',
        "' T-EW-READDIR _BIND VB.OPS @ VFS-OP-READDIR CELLS + !",
    ]
    if lookup:
        lines += [
            'VARIABLE _EW-LA VARIABLE _EW-LU VARIABLE _EW-LP VARIABLE _EW-LV',
            ': T-EW-BID  ( a u -- bid|0 )  1 <> IF DROP 0 EXIT THEN',
            '  C@ DUP [CHAR] a < OVER [CHAR] l > OR IF DROP 0 EXIT THEN [CHAR] a - 101 + ;',
            ': T-EW-LOOKUP  _EW-LV ! _EW-LP ! _EW-LU ! _EW-LA !',
            '  _EW-LA @ _EW-LU @ T-EW-BID ?DUP 0= IF 0 VFS-E-NOENT EXIT THEN',
            '  >R _EW-LA @ _EW-LU @ VFS-T-FILE R> 7 _EW-LP @ _EW-LV @ VFS-CACHE-DENTRY ;',
            "' T-EW-LOOKUP _BIND VB.OPS @ VFS-OP-LOOKUP CELLS + !",
            '_BIND VB.CAPS DUP @ VFS-CAP-LOOKUP OR SWAP !',
        ]
    return lines + [
        '_BIND 0 T-VFS-NEW-WITH CONSTANT _V1',
        '_V1 V.ROOT @ _V1 _VFS-ENSURE-CHILDREN? CONSTANT _LISTED',
        '_V1 V.ICOUNT @ CONSTANT _FULL',
        '4 _VFS-ENTRY-BYTES * _V1 VFS-SET-CACHE-BUDGET',
        '0 _VEV-V !',
        'S" a" _V1 VFS-RESOLVE CONSTANT _A',
    ]

def test_resolution_walks_the_cache_for_eviction_only_on_lookup_bindings():
    """Past the high-water mark, only a LOOKUP binding runs the eviction walk.

    Both bindings cache thirteen dentries, the root and twelve clean files,
    against a mark of 4.  On the READDIR-only binding the resolution does
    not start the walk: _VEV-V keeps 0, every dentry stays cached, and the
    root stays complete.  On the LOOKUP binding the same steps start a
    pass, which sets _VEV-V and evicts, so the observation detects a walk.
    """
    check("readdir binding resolves without the eviction walk", [
        *_eviction_walk_lines(lookup=False),
        ': T-NO-WALK',
        '  _LISTED 0= _FULL 13 = AND IF ." LISTED " THEN',
        '  _VEV-V @ 0= IF ." NO-WALK " THEN',
        '  _V1 V.ICOUNT @ _FULL = IF ." KEPT " THEN',
        '  _A IN.BID @ 101 = IF ." RESOLVED " THEN',
        '  _V1 V.ROOT @ IN.FLAGS @ VFS-IF-CHILDREN AND IF ." COMPLETE" THEN ;',
        'T-NO-WALK CR',
    ], "LISTED NO-WALK KEPT RESOLVED COMPLETE")
    check("lookup binding resolves after an eviction walk", [
        *_eviction_walk_lines(lookup=True),
        ': T-WALK',
        '  _LISTED 0= _FULL 13 = AND IF ." LISTED " THEN',
        '  _VEV-V @ _V1 = IF ." WALKED " THEN',
        '  _V1 V.ICOUNT @ 4 < IF ." EVICTED " THEN',
        '  _A IN.BID @ 101 = IF ." RESOLVED" THEN ;',
        'T-WALK CR',
    ], "LISTED WALKED EVICTED RESOLVED")

# ── VFS-CD ──

def test_cd():
    """CD into a subdirectory, cwd changes."""
    check("VFS-CD", [
        'T-VFS-NEW  CONSTANT _V1',
        'S" mydir" _V1 VFS-MKDIR DROP',
        'S" mydir" _V1 VFS-CD . CR',   # should print 0 (ior)
    ], "0")

def test_cd_fail():
    """CD to non-existent directory returns -1."""
    check("VFS-CD fail", [
        'T-VFS-NEW  CONSTANT _V1',
        'S" nope" _V1 VFS-CD',
        '. CR',
    ], "-1")

def test_checked_cd_preserves_error_class():
    """CD? distinguishes a missing path from a non-directory path."""
    check("checked CD preserves error class", [
        'T-VFS-NEW CONSTANT _V1 S" file" _V1 VFS-MKFILE DROP',
        ': T-CD-ERRORS  S" missing" _V1 VFS-CD? VFS-IOR-REASON 2 = IF ." NOENT " THEN  S" file" _V1 VFS-CD? VFS-IOR-REASON 4 = IF ." NOTDIR " THEN  _V1 V.CWD @ _V1 V.ROOT @ = IF ." UNCHANGED" THEN ;',
        'T-CD-ERRORS CR',
    ], "NOENT NOTDIR UNCHANGED")

# ── VFS-DIR ──

def test_dir_listing():
    """VFS-DIR shows created files and directories."""
    check("VFS-DIR lists entries", [
        'T-VFS-NEW  CONSTANT _V1',
        'S" alpha.txt" _V1 VFS-MKFILE DROP',
        'S" beta" _V1 VFS-MKDIR DROP',
        '_V1 VFS-DIR',
    ], "alpha.txt")

def test_dir_shows_dirtype():
    """VFS-DIR marks directories with [DIR]."""
    check("VFS-DIR [DIR] marker", [
        'T-VFS-NEW CONSTANT _V1',
        'S" sub" _V1 VFS-MKDIR DROP',
        '_V1 VFS-DIR',
    ], "[DIR]")

# ── VFS-STAT ──

def test_stat_file():
    """VFS-STAT prints file metadata."""
    check("VFS-STAT file", [
        'T-VFS-NEW  CONSTANT _V1',
        'S" info.txt" _V1 VFS-MKFILE DROP',
        'S" info.txt" _V1 VFS-STAT',
    ], "Type:  file")

def test_stat_dir():
    """VFS-STAT prints directory metadata."""
    check("VFS-STAT directory", [
        'T-VFS-NEW  CONSTANT _V1',
        'S" ddd" _V1 VFS-MKDIR DROP',
        'S" ddd" _V1 VFS-STAT',
    ], "Type:  dir")

def test_stat_nonexistent():
    """VFS-STAT on non-existent path prints 'not found'."""
    check("VFS-STAT not found", [
        'T-VFS-NEW  CONSTANT _V1',
        'S" nope" _V1 VFS-STAT',
    ], "not found")

def test_rdev_helpers_pin_binding_neutral_encoding():
    """Special-device identities use stable high-major/low-minor packing."""
    check("RDEV helpers", [
        '259 513 VFS-RDEV-MAKE CONSTANT _RDEV',
        ': T-RDEV  _RDEV VFS-RDEV-MAJOR 259 = IF ." MAJOR " THEN',
        '  _RDEV VFS-RDEV-MINOR 513 = IF ." MINOR " THEN',
        '  _RDEV 259 32 LSHIFT 513 OR = IF ." PACKED" THEN ;',
        'T-RDEV CR',
    ], "MAJOR MINOR PACKED")

# ── VFS-RM ──

def test_rm_file():
    """VFS-RM removes a file, ior=0."""
    check("VFS-RM file", [
        'T-VFS-NEW  CONSTANT _V1',
        'S" gone.txt" _V1 VFS-MKFILE DROP',
        'S" gone.txt" _V1 VFS-RM',
        '. CR',
    ], "0")

def test_rm_then_resolve():
    """After VFS-RM, the file is no longer resolvable."""
    check("VFS-RM then RESOLVE = 0", [
        'T-VFS-NEW  CONSTANT _V1',
        'S" del.txt" _V1 VFS-MKFILE DROP',
        'S" del.txt" _V1 VFS-RM DROP',
        'S" del.txt" _V1 VFS-RESOLVE',
        '. CR',
    ], "0")

def test_rm_nonempty_dir():
    """VFS-RM reports NOTEMPTY for a non-empty directory."""
    check("VFS-RM non-empty dir fails", [
        'T-VFS-NEW  CONSTANT _V1',
        'S" parent" _V1 VFS-MKDIR DROP',
        'S" parent" _V1 VFS-CD DROP',
        'S" child.txt" _V1 VFS-MKFILE DROP',
        'S" /" _V1 VFS-CD DROP',
        'S" parent" _V1 VFS-RM',
        'VFS-IOR-REASON . CR',
    ], "6")

def test_rm_root_fails():
    """VFS-RM reports INVALID for the root."""
    check("VFS-RM root fails", [
        'T-VFS-NEW  CONSTANT _V1',
        'S" /" _V1 VFS-RM',
        'VFS-IOR-REASON . CR',
    ], "1")

def test_rm_current_directory_is_busy_and_remains_attached():
    """VFS-RM must not detach the dentry currently held in V.CWD."""
    check("VFS-RM cwd is busy", [
        'VARIABLE _RM-CALLS',
        ': T-RMDIR-CALLBACK  2DROP 1 _RM-CALLS +! 0 ;',
        'T-BINDING-CLONE CONSTANT _BIND',
        "' T-RMDIR-CALLBACK _BIND VB.OPS @ VFS-OP-RMDIR CELLS + !",
        '_BIND 0 T-VFS-NEW-WITH CONSTANT _V1',
        'S" active" _V1 VFS-MKDIR DROP',
        'S" active" _V1 VFS-CD DROP',
        '_V1 V.CWD @ CONSTANT _CWD',
        '_V1 V.ICOUNT @ CONSTANT _ICOUNT',
        '_V1 V.VCOUNT @ CONSTANT _VCOUNT',
        'S" /active" _V1 VFS-RM CONSTANT _IOR',
        (
            ': T-RM-CWD  _IOR VFS-E-BUSY = IF ." BUSY " THEN '
            '_V1 V.CWD @ _CWD = IF ." CWD " THEN '
            '_CWD IN.PARENT @ _V1 V.ROOT @ = IF ." PARENT " THEN '
            '_V1 V.ICOUNT @ _ICOUNT = IF ." ICOUNT " THEN '
            '_V1 V.VCOUNT @ _VCOUNT = IF ." VCOUNT " THEN '
            '_RM-CALLS @ 0= IF ." NO-CALL " THEN '
            'S" /active" _V1 VFS-RESOLVE _CWD = IF ." ATTACHED" THEN ;'
        ),
        'T-RM-CWD CR',
    ], "BUSY CWD PARENT ICOUNT VCOUNT NO-CALL ATTACHED")

def test_rm_nonexistent():
    """VFS-RM reports NOENT for a missing path."""
    check("VFS-RM non-existent", [
        'T-VFS-NEW  CONSTANT _V1',
        'S" ghost" _V1 VFS-RM',
        'VFS-IOR-REASON . CR',
    ], "2")

# ── Vnode / dentry semantics ──

def test_hard_link_callback_failure_restores_provisional_state():
    """A failed LINK callback observes, then fully rolls back, its proposal."""
    check("hard link callback rollback", [
        'VARIABLE _LINK-CALLS VARIABLE _LINK-OBSERVED',
        'VARIABLE _LINK-D VARIABLE _LINK-T VARIABLE _LINK-V',
        ': T-LINK-FAIL  _LINK-V ! _LINK-T ! _LINK-D !  1 _LINK-CALLS +!',
        '  _LINK-D @ D.OWNER @ _LINK-V @ =',
        '  _LINK-D @ D.VNODE @ _LINK-T @ D.VNODE @ = AND',
        '  _LINK-D @ IN.PARENT @ _LINK-V @ V.ROOT @ = AND',
        '  S" rejected" _LINK-D @ D.NAME @ _VFS-STR-MATCH? AND',
        '  _LINK-T @ D.VNODE @ VN.NLINK @ 2 = AND',
        '  _LINK-T @ D.VNODE @ VN.DREFS @ 2 = AND',
        '  _LINK-V @ V.ROOT @ IN.CHILD @ _LINK-T @ = AND',
        '  _LINK-V @ V.ICOUNT @ 2 = AND _LINK-OBSERVED !',
        '  VFS-E-IO ;',
        'T-BINDING-CLONE CONSTANT _BIND',
        "' T-LINK-FAIL _BIND VB.OPS @ VFS-OP-LINK CELLS + !",
        '_BIND 0 T-VFS-NEW-WITH CONSTANT _V1',
        'S" source" _V1 VFS-MKFILE CONSTANT _A',
        '_A D.VNODE @ CONSTANT _VN',
        '_V1 _VFS-STR-LIVE CONSTANT _OLD-STR',
        '_V1 V.ICOUNT @ CONSTANT _OLD-ICOUNT',
        '_V1 V.VCOUNT @ CONSTANT _OLD-VCOUNT',
        '_V1 V.FLAGS @ CONSTANT _OLD-FLAGS',
        'S" rejected" _A _V1 V.ROOT @ _V1 VFS-LINK',
        'CONSTANT _IOR CONSTANT _RESULT',
        ': T-LINK-ROLLBACK',
        '  _IOR VFS-E-IO = IF ." IOR " THEN',
        '  _RESULT 0= IF ." ZERO " THEN',
        '  _LINK-CALLS @ 1 = _LINK-OBSERVED @ AND IF ." OBSERVED " THEN',
        '  S" rejected" _V1 VFS-RESOLVE 0= IF ." ABSENT " THEN',
        '  _VN VN.NLINK @ 1 = _VN VN.DREFS @ 1 = AND IF ." REFS " THEN',
        '  _V1 V.ICOUNT @ _OLD-ICOUNT =',
        '  _V1 V.VCOUNT @ _OLD-VCOUNT = AND IF ." COUNTS " THEN',
        '  _V1 _VFS-STR-LIVE _OLD-STR = IF ." STRING " THEN',
        '  _V1 V.FLAGS @ _OLD-FLAGS = IF ." FLAGS" THEN ;',
        'T-LINK-ROLLBACK CR',
    ], "IOR ZERO OBSERVED ABSENT REFS COUNTS STRING FLAGS")

def test_hard_link_rejects_detached_target_and_parent():
    """LINK never dispatches against open-retained detached dentries."""
    check("hard link rejects detached dentries", [
        'VARIABLE _LINK-CALLS',
        ': T-LINK-CALL  2DROP DROP 1 _LINK-CALLS +! 0 ;',
        'T-BINDING-CLONE CONSTANT _BIND',
        "' T-LINK-CALL _BIND VB.OPS @ VFS-OP-LINK CELLS + !",
        '_BIND 0 T-VFS-NEW-WITH CONSTANT _V1',
        'S" live" _V1 VFS-MKFILE CONSTANT _TARGET',
        'S" parent" _V1 VFS-MKDIR DROP',
        'S" parent" _V1 VFS-RESOLVE CONSTANT _PARENT',
        'S" live" VFS-FF-READ _V1 VFS-OPEN? ?DUP IF THROW THEN CONSTANT _TFD',
        'S" parent" VFS-FF-READ _V1 VFS-OPEN? ?DUP IF THROW THEN CONSTANT _PFD',
        'S" live" _V1 VFS-RM ?DUP IF THROW THEN',
        'S" parent" _V1 VFS-RM ?DUP IF THROW THEN',
        '_V1 _VFS-STR-LIVE CONSTANT _OLD-STR',
        '_V1 V.ICOUNT @ CONSTANT _OLD-ICOUNT',
        '_V1 V.VCOUNT @ CONSTANT _OLD-VCOUNT',
        '_TARGET D.VNODE @ VN.NLINK @ CONSTANT _TARGET-NLINK',
        '_TARGET D.VNODE @ VN.DREFS @ CONSTANT _TARGET-DREFS',
        'S" target-relink" _TARGET _V1 V.ROOT @ _V1 VFS-LINK',
        'CONSTANT _TARGET-IOR CONSTANT _TARGET-RESULT',
        'S" parent-relink" _V1 V.ROOT @ _PARENT _V1 VFS-LINK',
        'CONSTANT _PARENT-IOR CONSTANT _PARENT-RESULT',
        ': T-DETACHED-LINK',
        '  _TARGET-IOR VFS-E-NOENT = _TARGET-RESULT 0= AND',
        '  IF ." TARGET " THEN',
        '  _PARENT-IOR VFS-E-NOENT = _PARENT-RESULT 0= AND',
        '  IF ." PARENT " THEN',
        '  _LINK-CALLS @ 0= IF ." NO-CALL " THEN',
        '  _TARGET D.FLAGS @ VFS-DF-UNLINKED AND',
        '  _PARENT D.FLAGS @ VFS-DF-UNLINKED AND AND IF ." DETACHED " THEN',
        '  _TARGET D.VNODE @ VN.NLINK @ _TARGET-NLINK =',
        '  _TARGET D.VNODE @ VN.DREFS @ _TARGET-DREFS = AND IF ." REFS " THEN',
        '  _V1 V.ICOUNT @ _OLD-ICOUNT =',
        '  _V1 V.VCOUNT @ _OLD-VCOUNT = AND IF ." COUNTS " THEN',
        '  _V1 _VFS-STR-LIVE _OLD-STR = IF ." STRING" THEN ;',
        'T-DETACHED-LINK CR',
        '_TFD VFS-CLOSE _PFD VFS-CLOSE',
    ], "TARGET PARENT NO-CALL DETACHED REFS COUNTS STRING")

def test_hard_link_shares_vnode_and_data():
    """Two dentries for a hard link share identity, metadata, and bytes."""
    check("hard link shares vnode and data", [
        'T-VFS-NEW CONSTANT _V1',
        'S" original" _V1 VFS-MKFILE CONSTANT _A',
        'S" alias" _A _V1 V.ROOT @ _V1 VFS-LINK ?DUP IF THROW THEN CONSTANT _B',
        'S" original" _V1 VFS-OPEN CONSTANT _FD',
        'S" shared" _FD VFS-WRITE DROP _FD VFS-CLOSE',
        ': T-LINK-META  _A D.VNODE @ _B D.VNODE @ = IF ." VNODE " THEN  _A D.VNODE @ VN.NLINK @ 2 = IF ." NLINK " THEN  _A IN.SIZE-LO @ _B IN.SIZE-LO @ = IF ." SIZE " THEN ;',
        'T-LINK-META S" alias" _V1 VFS-OPEN CONSTANT _AFD _RB 6 _AFD VFS-READ 6 = IF _RB 6 TYPE THEN CR',
    ], "VNODE NLINK SIZE shared")

def test_cached_hard_links_share_vnode_identity():
    """Reloaded aliases with one BID/generation share a vnode and evict cleanly."""
    check("cached hard links share vnode identity", [
        'T-VFS-NEW CONSTANT _V1',
        'S" first" VFS-T-FILE 55 9 _V1 V.ROOT @ _V1 VFS-CACHE-DENTRY ?DUP IF THROW THEN CONSTANT _A',
        '_A D.VNODE @ CONSTANT _VN 2 _VN VN.NLINK !',
        'S" second" VFS-T-FILE 55 9 _V1 V.ROOT @ _V1 VFS-CACHE-DENTRY ?DUP IF THROW THEN CONSTANT _B',
        ': T-CACHED-LINKS',
        '  _A D.VNODE @ _B D.VNODE @ = IF ." SHARED " THEN',
        '  _VN VN.DREFS @ 2 = _VN VN.NLINK @ 2 = AND IF ." REFS " THEN',
        '  _V1 V.ICOUNT @ 3 = _V1 V.VCOUNT @ 2 = AND IF ." COUNTS " THEN',
        '  S" first" VFS-T-DIR 55 9 _V1 V.ROOT @ _V1 VFS-CACHE-DENTRY DUP VFS-IOR-REASON 10 = IF ." TYPE-CHECK " THEN SWAP 0= IF ." TYPE-ZERO " THEN DROP',
        '  _A _V1 VFS-CACHE-DROP 0= IF ." DROP1 " THEN',
        '  _VN VN.DREFS @ 1 = _V1 V.VCOUNT @ 2 = AND IF ." RETAINED " THEN',
        '  _B _V1 VFS-CACHE-DROP 0= IF ." DROP2 " THEN',
        '  _V1 V.ICOUNT @ 1 = _V1 V.VCOUNT @ 1 = AND IF ." REAPED" THEN ;',
        'T-CACHED-LINKS CR',
    ], "SHARED REFS COUNTS TYPE-CHECK TYPE-ZERO DROP1 RETAINED DROP2 REAPED")

def test_unlink_one_hard_link_keeps_other_name():
    """Unlink removes one dentry without retiring the shared vnode."""
    check("unlink one hard link keeps other", [
        'T-VFS-NEW CONSTANT _V1',
        'S" original" _V1 VFS-MKFILE CONSTANT _A',
        'S" alias" _A _V1 V.ROOT @ _V1 VFS-LINK ?DUP IF THROW THEN CONSTANT _B',
        'S" original" _V1 VFS-RM DROP',
        ': T-LINK-UNLINK  S" original" _V1 VFS-RESOLVE 0= IF ." GONE " THEN  S" alias" _V1 VFS-RESOLVE _B = IF ." ALIAS " THEN  _B D.VNODE @ VN.NLINK @ 1 = IF ." NLINK" THEN ;',
        'T-LINK-UNLINK CR',
    ], "GONE ALIAS NLINK")

def test_rename_callback_failure_restores_tree_and_name_pool():
    """A failed callback observes the old tree and releases its name proposal."""
    check("rename callback rollback", [
        'VARIABLE _RN-CALLS VARIABLE _RN-OBSERVED VARIABLE _RN-OLD-STR',
        'VARIABLE _RN-A VARIABLE _RN-U VARIABLE _RN-S VARIABLE _RN-P',
        'VARIABLE _RN-VICTIM VARIABLE _RN-FLAGS VARIABLE _RN-V',
        ': T-RN-FAIL  _RN-V ! _RN-FLAGS ! _RN-VICTIM ! _RN-P !',
        '  _RN-S ! _RN-U ! _RN-A ! 1 _RN-CALLS +!',
        '  _RN-S @ IN.PARENT @ _RN-V @ V.ROOT @ =',
        '  S" source" _RN-S @ D.NAME @ _VFS-STR-MATCH? AND',
        '  S" rejected" _RN-V @ V.ROOT @ _VFS-FIND-CHILD 0= AND',
        '  _RN-VICTIM @ 0= AND',
        '  _RN-FLAGS @ VFS-RN-NOREPLACE = AND',
        '  _RN-V @ _VFS-STR-LIVE _RN-OLD-STR @ > AND',
        '  _RN-OBSERVED ! VFS-E-IO ;',
        'T-BINDING-CLONE CONSTANT _BIND',
        "' T-RN-FAIL _BIND VB.OPS @ VFS-OP-RENAME CELLS + !",
        '_BIND 0 T-VFS-NEW-WITH CONSTANT _V1',
        'S" source" _V1 VFS-MKFILE CONSTANT _SRC',
        '_SRC D.VNODE @ CONSTANT _VN',
        '_V1 _VFS-STR-LIVE DUP _RN-OLD-STR ! CONSTANT _OLD-STR',
        '_V1 V.ICOUNT @ CONSTANT _OLD-ICOUNT',
        '_V1 V.VCOUNT @ CONSTANT _OLD-VCOUNT',
        '_V1 V.FLAGS @ CONSTANT _OLD-FLAGS',
        'S" rejected" _SRC _V1 VFS-RENAME CONSTANT _IOR',
        ': T-RN-ROLLBACK',
        '  _IOR VFS-E-IO = IF ." IOR " THEN',
        '  _RN-CALLS @ 1 = _RN-OBSERVED @ AND IF ." OBSERVED " THEN',
        '  S" source" _V1 VFS-RESOLVE _SRC = IF ." SOURCE " THEN',
        '  S" rejected" _V1 VFS-RESOLVE 0= IF ." ABSENT " THEN',
        '  _SRC IN.PARENT @ _V1 V.ROOT @ = IF ." PARENT " THEN',
        '  _VN VN.NLINK @ 1 = _VN VN.DREFS @ 1 = AND IF ." REFS " THEN',
        '  _V1 V.ICOUNT @ _OLD-ICOUNT =',
        '  _V1 V.VCOUNT @ _OLD-VCOUNT = AND IF ." COUNTS " THEN',
        '  _V1 _VFS-STR-LIVE _OLD-STR = IF ." STRING " THEN',
        '  _V1 V.FLAGS @ _OLD-FLAGS = IF ." FLAGS " THEN',
        '  _V1 V.LAST-IOR @ _IOR = IF ." DIAG" THEN ;',
        'T-RN-ROLLBACK CR',
    ], "IOR OBSERVED SOURCE ABSENT PARENT REFS COUNTS STRING FLAGS DIAG")

def test_rename_rejects_detached_source_and_parent():
    """Open-retained removed dentries never reach a RENAME callback."""
    check("rename rejects detached dentries", [
        'VARIABLE _RN-CALLS',
        ': T-RN-CALL  2DROP 2DROP 2DROP DROP 1 _RN-CALLS +! 0 ;',
        'T-BINDING-CLONE CONSTANT _BIND',
        "' T-RN-CALL _BIND VB.OPS @ VFS-OP-RENAME CELLS + !",
        '_BIND 0 T-VFS-NEW-WITH CONSTANT _V1',
        'S" source" _V1 VFS-MKFILE CONSTANT _SRC',
        'S" other" _V1 VFS-MKFILE CONSTANT _OTHER',
        'S" parent" _V1 VFS-MKDIR DROP',
        'S" parent" _V1 VFS-RESOLVE CONSTANT _PARENT',
        'S" source" VFS-FF-READ _V1 VFS-OPEN? ?DUP IF THROW THEN CONSTANT _SFD',
        'S" parent" VFS-FF-READ _V1 VFS-OPEN? ?DUP IF THROW THEN CONSTANT _PFD',
        'S" source" _V1 VFS-RM ?DUP IF THROW THEN',
        'S" parent" _V1 VFS-RM ?DUP IF THROW THEN',
        '_V1 _VFS-STR-LIVE CONSTANT _OLD-STR',
        '_V1 V.ICOUNT @ CONSTANT _OLD-ICOUNT',
        '_V1 V.VCOUNT @ CONSTANT _OLD-VCOUNT',
        'S" source-new" _SRC _V1 V.ROOT @ VFS-RN-NOREPLACE _V1',
        'VFS-RENAME-AT CONSTANT _SOURCE-IOR',
        'S" parent-new" _OTHER _PARENT VFS-RN-NOREPLACE _V1',
        'VFS-RENAME-AT CONSTANT _PARENT-IOR',
        'S" null" 0 _V1 VFS-RENAME CONSTANT _NULL-IOR',
        ': T-DETACHED-RN',
        '  _SOURCE-IOR VFS-E-NOENT = IF ." SOURCE " THEN',
        '  _PARENT-IOR VFS-E-NOENT = IF ." PARENT " THEN',
        '  _NULL-IOR VFS-E-INVALID = IF ." NULL " THEN',
        '  _RN-CALLS @ 0= IF ." NO-CALL " THEN',
        '  _SRC D.FLAGS @ VFS-DF-UNLINKED AND',
        '  _PARENT D.FLAGS @ VFS-DF-UNLINKED AND AND IF ." DETACHED " THEN',
        '  _V1 V.ICOUNT @ _OLD-ICOUNT =',
        '  _V1 V.VCOUNT @ _OLD-VCOUNT = AND IF ." COUNTS " THEN',
        '  _V1 _VFS-STR-LIVE _OLD-STR = IF ." STRING" THEN ;',
        'T-DETACHED-RN CR _SFD VFS-CLOSE _PFD VFS-CLOSE',
    ], "SOURCE PARENT NULL NO-CALL DETACHED COUNTS STRING")

def test_rename_gates_flags_semantic_caps_and_cwd_victim():
    """Unsupported rename modes and CWD replacement refuse before dispatch."""
    check("rename semantic and cwd gates", [
        'VARIABLE _RN-CALLS',
        ': T-RN-CALL  2DROP 2DROP 2DROP DROP 1 _RN-CALLS +! 0 ;',
        'T-BINDING-CLONE CONSTANT _BIND',
        "' T-RN-CALL _BIND VB.OPS @ VFS-OP-RENAME CELLS + !",
        '_BIND VB.CAPS DUP @ VFS-CAP-CROSSDIR-RENAME INVERT AND',
        '  VFS-CAP-RENAME-REPLACE INVERT AND SWAP !',
        '_BIND 0 T-VFS-NEW-WITH CONSTANT _V1',
        'S" source" _V1 VFS-MKFILE CONSTANT _SRC',
        'S" victim" _V1 VFS-MKFILE DROP',
        'S" destination" _V1 VFS-MKDIR DROP',
        'S" destination" _V1 VFS-RESOLVE CONSTANT _DST',
        '_V1 _VFS-STR-LIVE CONSTANT _OLD-STR',
        'S" bad" _SRC _V1 V.ROOT @ 2 _V1 VFS-RENAME-AT CONSTANT _FLAG-IOR',
        'S" moved" _SRC _DST VFS-RN-NOREPLACE _V1',
        'VFS-RENAME-AT CONSTANT _CROSS-IOR',
        'S" victim" _SRC _V1 V.ROOT @ 0 _V1',
        'VFS-RENAME-AT CONSTANT _REPLACE-IOR',
        '_V1 _VFS-STR-LIVE CONSTANT _AFTER-GATES',
        '_BIND VB.CAPS DUP @ VFS-CAP-RENAME-REPLACE OR SWAP !',
        'S" source-dir" _V1 VFS-MKDIR DROP',
        'S" victim-dir" _V1 VFS-MKDIR DROP',
        'S" source-dir" _V1 VFS-RESOLVE CONSTANT _SOURCE-DIR',
        'S" victim-dir" _V1 VFS-CD ?DUP IF THROW THEN',
        'S" victim-dir" _SOURCE-DIR _V1 V.ROOT @ 0 _V1',
        'VFS-RENAME-AT CONSTANT _CWD-IOR',
        ': T-RN-GATES',
        '  _FLAG-IOR VFS-E-INVALID = IF ." FLAGS " THEN',
        '  _CROSS-IOR VFS-E-UNSUPPORTED = IF ." CROSS " THEN',
        '  _REPLACE-IOR VFS-E-UNSUPPORTED = IF ." REPLACE " THEN',
        '  _AFTER-GATES _OLD-STR = IF ." NO-ALLOC " THEN',
        '  _CWD-IOR VFS-E-BUSY = IF ." CWD " THEN',
        '  _RN-CALLS @ 0= IF ." NO-CALL " THEN',
        '  S" /source" _V1 VFS-RESOLVE _SRC = IF ." SOURCE " THEN',
        '  S" /victim" _V1 VFS-RESOLVE 0<> IF ." VICTIM " THEN',
        '  _V1 V.CWD @ IN.NAME @ _VFS-STR-GET S" victim-dir" COMPARE 0=',
        '  IF ." CWD-LIVE " THEN',
        '  _V1 _VFS-STR-LIVE _OLD-STR > IF ." LATER-STRINGS" THEN ;',
        'T-RN-GATES CR',
    ], "FLAGS CROSS REPLACE NO-ALLOC CWD NO-CALL SOURCE VICTIM CWD-LIVE LATER-STRINGS")

def test_repeated_rename_reuses_released_name_entries():
    """Successful rename churn reuses released entries instead of growing."""
    check("rename reuses name pool", [
        'T-VFS-NEW CONSTANT _V1',
        'S" a" _V1 VFS-MKFILE CONSTANT _SRC',
        'S" b" _SRC _V1 VFS-RENAME ?DUP IF THROW THEN',
        '_V1 V.STR-PTR @ CONSTANT _BASE',
        '_V1 _VFS-STR-HELD CONSTANT _HELD',
        '_V1 _VFS-STR-LIVE CONSTANT _LIVE',
        ': T-RN-A  S" a" _SRC _V1 VFS-RENAME ?DUP IF THROW THEN ;',
        ': T-RN-B  S" b" _SRC _V1 VFS-RENAME ?DUP IF THROW THEN ;',
        ': T-RN-CHURN  10 0 DO I 1 AND IF T-RN-A ELSE T-RN-B THEN LOOP ;',
        'T-RN-CHURN',
        ': T-RN-POOL',
        '  S" a" _V1 VFS-RESOLVE _SRC = IF ." NAME " THEN',
        '  _SRC IN.PARENT @ _V1 V.ROOT @ = IF ." PARENT " THEN',
        '  _V1 V.STR-PTR @ _BASE = IF ." REUSED " THEN',
        '  _V1 _VFS-STR-HELD _HELD = IF ." BOUNDED " THEN',
        '  _V1 _VFS-STR-LIVE _LIVE = IF ." LIVE" THEN ;',
        'T-RN-POOL CR',
    ], "NAME PARENT REUSED BOUNDED LIVE")

_POOL_NAME_LINES = [
    'CREATE _NM 40 ALLOT',
    ': T-NAME  ( n -- addr 40 )',
    '  _NM 40 [CHAR] x FILL',
    '  DUP 100 / 10 MOD [CHAR] 0 + _NM 37 + C!',
    '  DUP 10 / 10 MOD [CHAR] 0 + _NM 38 + C!',
    '  10 MOD [CHAR] 0 + _NM 39 + C!  _NM 40 ;',
]


def test_name_pool_grows_past_its_first_chunk():
    """Two hundred 40-byte names grow the pool from the arena.

    They stay under the cache's eviction mark of 256 dentries.
    """
    check("name pool grows", _POOL_NAME_LINES + [
        'T-VFS-NEW CONSTANT _V1',
        '_V1 _VFS-STR-LIVE CONSTANT _LIVE',
        '_V1 _VFS-STR-HELD CONSTANT _HELD',
        ': T-MAKE  200 0 DO I T-NAME _V1 VFS-MKFILE DROP LOOP ;',
        'T-MAKE',
        'VARIABLE _MISS',
        ': T-FIND  200 0 DO I T-NAME _V1 VFS-RESOLVE 0= IF 1 _MISS +! THEN LOOP ;',
        'T-FIND',
        ': T-GROWN',
        '  _MISS @ 0= IF ." FOUND " THEN',
        '  _V1 _VFS-STR-LIVE _LIVE - 200 = IF ." LIVE " THEN',
        '  _V1 _VFS-STR-HELD DUP _HELD U> SWAP 200 56 * U< 0= AND',
        '  IF ." GREW" THEN ;',
        'T-GROWN CR',
    ], "FOUND LIVE GREW")


def test_name_pool_reuses_released_entries_without_growing():
    """Names released by removal serve the next names of their capacity."""
    check("name pool reuses entries", _POOL_NAME_LINES + [
        'T-VFS-NEW CONSTANT _V1',
        ': T-MAKE  100 0 DO I T-NAME _V1 VFS-MKFILE DROP LOOP ;',
        ': T-REMOVE  100 0 DO I T-NAME _V1 VFS-RM ?DUP IF THROW THEN LOOP ;',
        ': T-REMAKE  200 100 DO I T-NAME _V1 VFS-MKFILE DROP LOOP ;',
        'T-MAKE T-REMOVE',
        '_V1 _VFS-STR-LIVE CONSTANT _LIVE',
        '_V1 _VFS-STR-HELD CONSTANT _HELD',
        '_V1 V.STR-PTR @ CONSTANT _BUMP',
        'T-REMAKE',
        ': T-REUSED',
        '  150 T-NAME _V1 VFS-RESOLVE 0<> IF ." NAME " THEN',
        '  50 T-NAME _V1 VFS-RESOLVE 0= IF ." GONE " THEN',
        '  _V1 _VFS-STR-LIVE _LIVE - 100 = IF ." LIVE " THEN',
        '  _V1 _VFS-STR-HELD _HELD = IF ." HELD " THEN',
        '  _V1 V.STR-PTR @ _BUMP = IF ." REUSED" THEN ;',
        'T-REUSED CR',
    ], "NAME GONE LIVE HELD REUSED")


def test_name_pool_refuses_when_the_heap_is_full():
    """With no chunk to be had, a name takes a larger free entry or fails."""
    check("name pool on a full heap", [
        *HEAP_HOG_LINES,
        'T-VFS-NEW CONSTANT _V1',
        'S" forty-byte-name-of-the-file-that-leaves" _V1 VFS-MKFILE DROP',
        '_V1 V.STR-PTR @ _V1 V.STR-END !',
        'HOG',
        '_V1 _VFS-STR-LIVE CONSTANT _LIVE',
        'S" another" _V1 VFS-MKFILE? CONSTANT _FULL-IOR CONSTANT _FULL',
        '_V1 _VFS-STR-LIVE CONSTANT _AFTER-FULL',
        'S" forty-byte-name-of-the-file-that-leaves" _V1 VFS-RM',
        'CONSTANT _RM-IOR',
        'S" another" _V1 VFS-MKFILE? CONSTANT _REUSE-IOR CONSTANT _REUSED',
        ': T-FULL',
        '  _FULL-IOR VFS-IOR-REASON VFS-R-NOMEM = _FULL 0= AND',
        '  IF ." NOMEM " THEN',
        '  _AFTER-FULL _LIVE = IF ." NO-LEAK " THEN',
        '  _RM-IOR 0= IF ." REMOVED " THEN',
        '  _REUSE-IOR 0= _REUSED 0<> AND IF ." LARGER " THEN',
        '  S" another" _V1 VFS-RESOLVE _REUSED = IF ." RESOLVES " THEN',
        '  _REUSED IN.NAME @ @ 32 RSHIFT 40 = IF ." CAPACITY" THEN ;',
        'T-FULL UNHOG CR',
    ], "NOMEM NO-LEAK REMOVED LARGER RESOLVES CAPACITY")


_INDEX_PUBLISH_LINES = [
    'VARIABLE _PP VARIABLE _PB VARIABLE _PV',
    ': T-PUBLISH  ( parent base count vfs -- )  _PV ! SWAP _PB ! SWAP _PP !',
    '  0 ?DO I T-NAME VFS-T-FILE _PB @ I + 1 _PP @ _PV @ VFS-CACHE-DENTRY',
    '  NIP ?DUP IF THROW THEN LOOP ;',
]


def test_cache_index_files_entries_through_growth_and_a_full_heap():
    """The index finds every filed entry as it grows and when it cannot.

    1,000 entries split the table to 1,000 buckets, into its second
    segment, within the directory's first page, and removing every other
    entry leaves the rest findable.  With the heap refusing every page
    after the first segment, the splits stop at that segment's 512 buckets,
    and 700 entries stay findable in longer chains.  A directory made to
    look full at one segment doubles when the table needs a second, as a
    table past 512 segments does, and every entry stays findable.
    """
    check_emitted("cache index growth and a full heap", [
        *HEAP_HOG_LINES,
        'CREATE _FV VFS-DESC-SIZE ALLOT  _FV VFS-DESC-SIZE 0 FILL',
        'CREATE _FX _VFS-IX-SIZE ALLOT',
        '16000 A-XMEM ARENA-NEW IF -1 THROW THEN A.BASE @ CONSTANT _FE',
        ': T-ENTRY  ( i -- entry )  16 * _FE + ;',
        ': T-FILE-ALL  ( n -- )  0 DO I T-ENTRY I _VFS-MIX _FX _FV _VFS-IX-ADD LOOP ;',
        ': T-IN-BUCKET?  ( entry hash -- flag )  _VFS-IX-FILED OR _FX _VFS-IX-BUCKET @',
        '  BEGIN DUP WHILE 2DUP = IF 2DROP TRUE EXIT THEN @ REPEAT 2DROP FALSE ;',
        ': T-FOUND?  ( i -- flag )  DUP T-ENTRY SWAP _VFS-MIX T-IN-BUCKET? ;',
        ': T-MISSING  ( n -- count )  0 SWAP 0 DO I T-FOUND? 0= IF 1+ THEN LOOP ;',
        ': T-MISMATCH  ( n -- count )',
        '  0 SWAP 0 DO I T-FOUND? I 1 AND 0<> <> IF 1+ THEN LOOP ;',
        ': T-REMOVE-EVEN  ( n -- )  0 DO I T-ENTRY _FX _VFS-IX-REMOVE 2 +LOOP ;',
        '0 8 _FX _FV _VFS-IX-INIT CONSTANT _INIT1',
        '1000 T-FILE-ALL  1000 T-MISSING CONSTANT _MISS1',
        '_FX _VIX.ENTRIES @ CONSTANT _ENT1',
        '_FX _VIX.ROUND @ _FX _VIX.SPLIT @ + CONSTANT _BUCKETS1',
        '_FX _VIX.DIR-CAP @ CONSTANT _CAP1',
        '_FX _VIX.DIR @ CELL+ @ 0<> CONSTANT _SEG1',
        '1000 T-REMOVE-EVEN  1000 T-MISMATCH CONSTANT _MISMATCH1',
        '_FX _VIX.ENTRIES @ CONSTANT _ENT2',
        '0 8 _FX _FV _VFS-IX-INIT CONSTANT _INIT2  HOG',
        '700 T-FILE-ALL  700 T-MISSING CONSTANT _MISS2  UNHOG',
        '_FX _VIX.ENTRIES @ CONSTANT _ENT3',
        '_FX _VIX.ROUND @ CONSTANT _ROUND3  _FX _VIX.SPLIT @ CONSTANT _SPLIT3',
        '0 8 _FX _FV _VFS-IX-INIT CONSTANT _INIT4  1 _FX _VIX.DIR-CAP !',
        '700 T-FILE-ALL  700 T-MISSING CONSTANT _MISS4',
        '_FX _VIX.DIR-CAP @ CONSTANT _CAP4  _FX _VIX.DIR @ CELL+ @ 0<> CONSTANT _SEG4',
        ': T-INDEX  CR',
        '  _INIT1 _MISS1 0= AND _ENT1 1000 = AND IF ." FILED" CR THEN',
        '  _BUCKETS1 1000 = _CAP1 _VFS-IX-DIR-INITIAL = AND _SEG1 AND IF ." GREW" CR THEN',
        '  _MISMATCH1 0= _ENT2 500 = AND IF ." REMOVED" CR THEN',
        '  _INIT2 _MISS2 0= AND _ENT3 700 = AND IF ." CROWDED" CR THEN',
        '  _ROUND3 _VFS-IX-SEGMENT = _SPLIT3 0= AND IF ." STOPPED" CR THEN',
        '  _INIT4 _MISS4 0= AND _CAP4 2 = AND _SEG4 AND IF ." DOUBLED" CR THEN ;',
        'T-INDEX',
    ], ["FILED", "GREW", "REMOVED", "CROWDED", "STOPPED", "DOUBLED"])


def test_name_index_finds_each_parents_children():
    """Two folders holding the same 200 names each find their own child."""
    check_emitted("name index per parent", _POOL_NAME_LINES + _INDEX_PUBLISH_LINES + [
        'T-VFS-NEW CONSTANT _V1',
        'S" sub" _V1 VFS-MKDIR DROP  S" sub" _V1 VFS-RESOLVE CONSTANT _SUB',
        '_V1 _VFS-NAME-INDEX _VIX.ENTRIES @ CONSTANT _NE0',
        '_V1 _VFS-VNODE-INDEX _VIX.ENTRIES @ CONSTANT _VE0',
        '_V1 V.ROOT @ 1000 200 _V1 T-PUBLISH  _SUB 2000 200 _V1 T-PUBLISH',
        'VARIABLE _BAD',
        ': T-CHECK  ( parent base -- )  _PB ! _PP !',
        '  200 0 DO I T-NAME _PP @ _VFS-FIND-CHILD DUP 0= IF DROP 1 _BAD +! ELSE',
        '  IN.BID @ _PB @ I + <> IF 1 _BAD +! THEN THEN LOOP ;',
        '_V1 V.ROOT @ 1000 T-CHECK  _SUB 2000 T-CHECK',
        ': T-PER-PARENT  CR',
        '  _BAD @ 0= IF ." FOUND" CR THEN',
        '  S" absent" _V1 V.ROOT @ _VFS-FIND-CHILD 0= IF ." ABSENT" CR THEN',
        '  _V1 _VFS-NAME-INDEX _VIX.ENTRIES @ _NE0 - 400 = IF ." NAMES" CR THEN',
        '  _V1 _VFS-VNODE-INDEX _VIX.ENTRIES @ _VE0 - 400 = IF ." VNODES" CR THEN',
        '  _V1 _VFS-NAME-INDEX DUP _VIX.ROUND @ SWAP _VIX.SPLIT @ +',
        '  _V1 _VFS-NAME-INDEX _VIX.ENTRIES @ _VFS-IX-SEGMENT MAX = IF ." SPLIT" CR THEN ;',
        'T-PER-PARENT',
    ], ["FOUND", "ABSENT", "NAMES", "VNODES", "SPLIT"])


def test_child_list_unlinks_children_from_any_position():
    """Dropping the first, a middle and the last child keeps both links."""
    check_emitted("child list unlinks anywhere", _POOL_NAME_LINES + _INDEX_PUBLISH_LINES + [
        'T-VFS-NEW CONSTANT _V1',
        '_V1 V.ROOT @ 1000 10 _V1 T-PUBLISH',
        '_V1 _VFS-NAME-INDEX _VIX.ENTRIES @ CONSTANT _NE0',
        '_V1 _VFS-VNODE-INDEX _VIX.ENTRIES @ CONSTANT _VE0',
        ': T-DROP  ( i -- )',
        '  T-NAME _V1 V.ROOT @ _VFS-FIND-CHILD _V1 VFS-CACHE-DROP ?DUP IF THROW THEN ;',
        '9 T-DROP  5 T-DROP  0 T-DROP',
        'VARIABLE _N VARIABLE _BADLINK',
        ': T-WALK  ( dir -- )  0 SWAP D.CHILD @ BEGIN ?DUP WHILE',
        '  DUP D.PREV @ ROT <> IF 1 _BADLINK +! THEN 1 _N +! DUP D.SIBLING @ REPEAT DROP ;',
        '_V1 V.ROOT @ T-WALK',
        'VARIABLE _GONE VARIABLE _KEPT',
        ': T-SCAN  10 0 DO I T-NAME _V1 V.ROOT @ _VFS-FIND-CHILD',
        '  IF 1 _KEPT +! ELSE 1 _GONE +! THEN LOOP ;',
        'T-SCAN',
        ': T-UNLINKED  CR',
        '  _N @ 7 = _BADLINK @ 0= AND IF ." LINKS" CR THEN',
        '  _GONE @ 3 = _KEPT @ 7 = AND IF ." FOUND" CR THEN',
        '  _NE0 _V1 _VFS-NAME-INDEX _VIX.ENTRIES @ - 3 = IF ." NAMES" CR THEN',
        '  _VE0 _V1 _VFS-VNODE-INDEX _VIX.ENTRIES @ - 3 = IF ." VNODES" CR THEN ;',
        'T-UNLINKED',
    ], ["LINKS", "FOUND", "NAMES", "VNODES"])


def test_rename_refiles_the_name_and_keeps_the_list_place():
    """A rename in place keeps the child's place; a move lists it first."""
    check_emitted("rename refiles names", [
        'T-VFS-NEW CONSTANT _V1',
        'S" a" _V1 VFS-MKFILE CONSTANT _A  S" b" _V1 VFS-MKFILE CONSTANT _B',
        'S" c" _V1 VFS-MKFILE CONSTANT _C',
        'S" sub" _V1 VFS-MKDIR DROP  S" sub" _V1 VFS-RESOLVE CONSTANT _SUB',
        '_V1 _VFS-NAME-INDEX _VIX.ENTRIES @ CONSTANT _NE0',
        'S" bee" _B _V1 VFS-RENAME CONSTANT _R1',
        'S" aa" _A _SUB 0 _V1 VFS-RENAME-AT CONSTANT _R2',
        ': T-RENAMED  CR',
        '  _R1 0= _R2 0= AND IF ." RENAMED" CR THEN',
        '  _V1 V.ROOT @ D.CHILD @ _SUB = _SUB D.SIBLING @ _C = AND _C D.SIBLING @ _B = AND',
        '  _B D.SIBLING @ 0= AND _B D.PREV @ _C = AND IF ." PLACE" CR THEN',
        '  S" b" _V1 V.ROOT @ _VFS-FIND-CHILD 0=',
        '  S" bee" _V1 V.ROOT @ _VFS-FIND-CHILD _B = AND IF ." REFILED" CR THEN',
        '  _SUB D.CHILD @ _A = _A D.PARENT @ _SUB = AND _A D.PREV @ 0= AND',
        '  S" a" _V1 V.ROOT @ _VFS-FIND-CHILD 0= AND',
        '  S" aa" _SUB _VFS-FIND-CHILD _A = AND IF ." MOVED" CR THEN',
        '  _V1 _VFS-NAME-INDEX _VIX.ENTRIES @ _NE0 = IF ." COUNTED" CR THEN ;',
        'T-RENAMED',
    ], ["RENAMED", "PLACE", "REFILED", "MOVED", "COUNTED"])


def test_identity_index_files_vnodes_until_they_are_freed():
    """Published identities share a vnode until its last dentry goes."""
    check_emitted("identity index files vnodes", [
        'T-VFS-NEW CONSTANT _V1',
        '_V1 _VFS-VNODE-INDEX _VIX.ENTRIES @ CONSTANT _VE0',
        ': T-PUB  ( a u bid gen -- dentry )  >R >R VFS-T-FILE R> R>',
        '  _V1 V.ROOT @ _V1 VFS-CACHE-DENTRY ?DUP IF THROW THEN ;',
        'S" x" 500 3 T-PUB CONSTANT _X  _X D.VNODE @ CONSTANT _XV',
        'S" y" 500 3 T-PUB CONSTANT _Y  _Y D.VNODE @ CONSTANT _YV',
        'S" z" 500 4 T-PUB CONSTANT _Z  _Z D.VNODE @ CONSTANT _ZV',
        '_V1 _VFS-VNODE-INDEX _VIX.ENTRIES @ CONSTANT _VE1',
        '_X _V1 VFS-CACHE-DROP DROP  _Y _V1 VFS-CACHE-DROP DROP',
        '_V1 _VFS-VNODE-INDEX _VIX.ENTRIES @ CONSTANT _VE2',
        '500 3 _V1 _VFS-FIND-VNODE CONSTANT _GONE',
        'S" x" 500 3 T-PUB CONSTANT _X2',
        ': T-IDENTITY  CR',
        '  _XV _YV = IF ." SHARED" CR THEN',
        '  _ZV _XV <> IF ." GENERATION" CR THEN',
        '  _VE1 _VE0 - 2 = IF ." FILED" CR THEN',
        '  _VE1 _VE2 - 1 = _GONE 0= AND IF ." UNFILED" CR THEN',
        '  500 3 _V1 _VFS-FIND-VNODE _X2 D.VNODE @ = IF ." REFILED" CR THEN',
        '  500 4 _V1 _VFS-FIND-VNODE _ZV = IF ." KEPT" CR THEN ;',
        'T-IDENTITY',
    ], ["SHARED", "GENERATION", "FILED", "UNFILED", "REFILED", "KEPT"])


def test_cache_search_cost_stays_flat_as_the_folder_grows():
    """Caching and finding a name cost the same in a folder of 200 or 400.

    With each name compared against every name cached before it, the
    second 200 names cost about three times the first 200, and finding the
    first 200 names behind 200 later ones costs about three times as much.
    The cycle counts print after the markers.
    """
    check_emitted("cache search cost stays flat", _POOL_NAME_LINES + [
        'T-VFS-NEW CONSTANT _V1',
        ': T-PUBLISH  ( from to -- )  SWAP DO I T-NAME VFS-T-FILE I 1000 + 1',
        '  _V1 V.ROOT @ _V1 VFS-CACHE-DENTRY NIP ?DUP IF THROW THEN LOOP ;',
        ': T-FIND  200 0 DO I T-NAME _V1 V.ROOT @ _VFS-FIND-CHILD 0= IF -1 THROW THEN LOOP ;',
        'PERF-CYCLES 0 200 T-PUBLISH PERF-CYCLES SWAP - CONSTANT _T1',
        'PERF-CYCLES T-FIND PERF-CYCLES SWAP - CONSTANT _T3',
        'PERF-CYCLES 200 400 T-PUBLISH PERF-CYCLES SWAP - CONSTANT _T2',
        'PERF-CYCLES T-FIND PERF-CYCLES SWAP - CONSTANT _T4',
        ': T-FLAT  CR',
        '  _T2 2 * _T1 3 * < IF ." CACHING" CR THEN',
        '  _T4 4 * _T3 5 * < IF ." FINDING" CR THEN ;',
        'T-FLAT _T1 . _T2 . _T3 . _T4 . CR',
    ], ["CACHING", "FINDING"])


def test_slab_walks_tell_free_slots_in_reused_memory():
    """Sync and eviction pass over free slots of an arena of old bytes.

    The arena is filled with 0xFF before the VFS is built in it, as reused
    memory can be.  New slab pages start zeroed, so a free slot's owner
    cell is 0 and both walks skip it.
    """
    check_emitted("slab walks skip free slots", _lookup_binding_lines() + [
        '524288 A-XMEM ARENA-NEW IF -1 THROW THEN CONSTANT _AR',
        '_AR A.BASE @ _AR A.SIZE @ 0xFF FILL',
        '_AR _BIND 0 VFS-NEW ?DUP IF THROW THEN CONSTANT _V2',
        'S" disk" _V2 VFS-RESOLVE CONSTANT _DISK',
        'S" fresh" _V2 VFS-MKFILE CONSTANT _FRESH',
        'VFS-IF-DIRTY _FRESH IN.FLAGS DUP @ ROT OR SWAP !',
        '_V2 VFS-SYNC CONSTANT _SYNC-IOR',
        '_V2 V.ICOUNT @ CONSTANT _IC0',
        '0 _V2 VFS-SET-CACHE-BUDGET  _V2 _VFS-EVICT',
        ': T-WALKS  CR',
        '  _SYNC-IOR 0= _FRESH IN.FLAGS @ VFS-IF-DIRTY AND 0= AND IF ." SYNCED" CR THEN',
        '  _DISK 0<> S" disk" _V2 V.ROOT @ _VFS-FIND-CHILD 0= AND',
        '  _V2 V.ICOUNT @ _IC0 1- = AND IF ." EVICTED" CR THEN ;',
        'T-WALKS',
    ], ["SYNCED", "EVICTED"])


def test_rename_between_same_vnode_aliases_is_noop():
    """NOREPLACE onto another alias of the same vnode remains a no-op."""
    check("rename same-vnode aliases is no-op", [
        'T-VFS-NEW CONSTANT _V1',
        'S" first" _V1 VFS-MKFILE CONSTANT _A',
        'S" second" _A _V1 V.ROOT @ _V1 VFS-LINK ?DUP IF THROW THEN CONSTANT _B',
        'S" second" _A _V1 V.ROOT @ VFS-RN-NOREPLACE _V1 VFS-RENAME-AT ?DUP IF THROW THEN',
        ': T-SAME-VNODE-RENAME  S" first" _V1 VFS-RESOLVE _A = IF ." FIRST " THEN  S" second" _V1 VFS-RESOLVE _B = IF ." SECOND " THEN  _A D.VNODE @ VN.NLINK @ 2 = IF ." NLINK " THEN  _V1 V.ICOUNT @ 3 = IF ." COUNT" THEN ;',
        'T-SAME-VNODE-RENAME CR',
    ], "FIRST SECOND NLINK COUNT")

def test_unlink_while_open_keeps_file_alive():
    """An open descriptor retains an unlinked dentry and vnode until close."""
    check("unlink while open keeps file alive", [
        'T-VFS-NEW CONSTANT _V1',
        'S" live" _V1 VFS-MKFILE DROP',
        'S" live" _V1 VFS-OPEN CONSTANT _FD S" bytes" _FD VFS-WRITE DROP _FD VFS-REWIND',
        'S" live" _V1 VFS-RM DROP',
        ': T-OPEN-UNLINK  S" live" _V1 VFS-RESOLVE 0= IF ." GONE " THEN  _V1 V.VCOUNT @ 2 = IF ." RETAINED " THEN  _RB 5 _FD VFS-READ 5 = IF _RB 5 TYPE SPACE THEN  _FD VFS-CLOSE  _V1 V.VCOUNT @ 1 = IF ." REAPED" THEN ;',
        'T-OPEN-UNLINK CR',
    ], "GONE RETAINED bytes REAPED")

def test_cross_directory_rename_is_atomic_in_cache():
    """Cross-directory rename publishes the same dentry at the new path."""
    check("cross-directory rename moves one dentry", [
        'T-VFS-NEW CONSTANT _V1',
        'S" dst" _V1 VFS-MKDIR DROP S" dst" _V1 VFS-RESOLVE CONSTANT _DST',
        'S" source" _V1 VFS-MKFILE CONSTANT _SRC',
        'S" moved" _SRC _DST VFS-RN-NOREPLACE _V1 VFS-RENAME-AT ?DUP IF THROW THEN',
        ': T-MOVED  S" source" _V1 VFS-RESOLVE 0= IF ." OLD-GONE " THEN  S" /dst/moved" _V1 VFS-RESOLVE _SRC = IF ." SAME-DENTRY " THEN  _SRC IN.PARENT @ _DST = IF ." PARENT" THEN ;',
        'T-MOVED CR',
    ], "OLD-GONE SAME-DENTRY PARENT")

def test_rename_replacement_keeps_open_victim_alive():
    """Replacement switches the namespace while an old destination FD survives."""
    check("rename replacement keeps open victim", [
        'T-VFS-NEW CONSTANT _V1',
        'S" src" _V1 VFS-MKFILE CONSTANT _SRC S" dst" _V1 VFS-MKFILE CONSTANT _OLD',
        'S" src" _V1 VFS-OPEN CONSTANT _SFD S" new" _SFD VFS-WRITE DROP _SFD VFS-CLOSE',
        'S" dst" _V1 VFS-OPEN CONSTANT _OFD S" old" _OFD VFS-WRITE DROP _OFD VFS-REWIND',
        'S" dst" _SRC _V1 V.ROOT @ 0 _V1 VFS-RENAME-AT ?DUP IF THROW THEN',
        'S" dst" _V1 VFS-OPEN CONSTANT _NFD',
        ': T-REPLACE  S" src" _V1 VFS-RESOLVE 0= IF ." SRC-GONE " THEN  S" dst" _V1 VFS-RESOLVE _SRC = IF ." DST-SRC " THEN  _RB 3 _OFD VFS-READ DROP _RB 3 TYPE SPACE  _RB 3 _NFD VFS-READ DROP _RB 3 TYPE SPACE  _V1 V.VCOUNT @ 3 = IF ." RETAINED " THEN  _OFD VFS-CLOSE _V1 V.VCOUNT @ 2 = IF ." REAPED" THEN ;',
        'T-REPLACE CR',
    ], "SRC-GONE DST-SRC old new RETAINED REAPED")

def test_directory_rename_cycle_is_rejected():
    """A directory cannot be renamed beneath one of its descendants."""
    check("directory rename cycle rejected", [
        'T-VFS-NEW CONSTANT _V1',
        'S" a" _V1 VFS-MKDIR DROP S" a" _V1 VFS-RESOLVE CONSTANT _A',
        'S" a" _V1 VFS-CD DROP S" b" _V1 VFS-MKDIR DROP S" b" _V1 VFS-RESOLVE CONSTANT _B',
        'S" loop" _A _B VFS-RN-NOREPLACE _V1 VFS-RENAME-AT VFS-IOR-REASON . CR',
    ], "1")

# ── VFS-SYNC ──

def test_sync_clean():
    """VFS-SYNC on clean VFS returns ior=0."""
    check("VFS-SYNC clean ior=0", [
        'T-VFS-NEW  CONSTANT _V1',
        '_V1 VFS-SYNC . CR',
    ], "0")

def test_sync_after_write():
    """VFS-SYNC after writing returns ior=0 (ramdisk always succeeds)."""
    check("VFS-SYNC after write", [
        'T-VFS-NEW  CONSTANT _V1',
        'S" w.bin" _V1 VFS-MKFILE DROP',
        'S" w.bin" _V1 VFS-OPEN  CONSTANT _FD',
        'S" data" _FD VFS-WRITE DROP',
        '_FD VFS-CLOSE',
        '_V1 VFS-SYNC . CR',
    ], "0")

def test_syncfs_is_binding_owned_once():
    """One syncfs callback owns ordering for the complete filesystem."""
    check("syncfs callback runs once", [
        'VARIABLE _SYNC-CALLS',
        ': T-SYNCFS  DROP 1 _SYNC-CALLS +! 0 ;',
        'T-BINDING-CLONE CONSTANT _BIND',
        "' T-SYNCFS _BIND VB.OPS @ VFS-OP-SYNCFS CELLS + !",
        '_BIND 0 T-VFS-NEW-WITH CONSTANT _V1',
        'S" a" _V1 VFS-MKFILE CONSTANT _A S" b" _V1 VFS-MKFILE CONSTANT _B',
        'S" a" _V1 VFS-OPEN CONSTANT _AFD S" x" _AFD VFS-WRITE DROP _AFD VFS-CLOSE',
        'S" b" _V1 VFS-OPEN CONSTANT _BFD S" y" _BFD VFS-WRITE DROP _BFD VFS-CLOSE',
        ': T-SYNC-ONCE  _V1 VFS-SYNC 0= IF ." OK " THEN  _SYNC-CALLS @ 1 = IF ." ONCE " THEN  _A IN.FLAGS @ VFS-IF-DIRTY AND 0= _B IN.FLAGS @ VFS-IF-DIRTY AND 0= AND IF ." CLEAN" THEN ;',
        'T-SYNC-ONCE CR',
    ], "OK ONCE CLEAN")

def test_unmount_is_binding_owned_once():
    """A successful unmount callback runs once and the lifecycle is terminal."""
    check("unmount callback runs once", [
        'VARIABLE _UNMOUNT-CALLS',
        ': T-UNMOUNT  2DROP 1 _UNMOUNT-CALLS +! 0 ;',
        'T-BINDING-CLONE CONSTANT _BIND',
        "' T-UNMOUNT _BIND VB.OPS @ VFS-OP-UNMOUNT CELLS + !",
        '_BIND 0 T-VFS-NEW-WITH CONSTANT _V1',
        ': T-UNMOUNT-ONCE  0 _V1 VFS-UNMOUNT 0= IF ." FIRST " THEN  0 _V1 VFS-UNMOUNT 0= IF ." IDEMPOTENT " THEN  _UNMOUNT-CALLS @ 1 = IF ." ONCE " THEN  _V1 V.LIFECYCLE @ VFS-L-UNMOUNTED = IF ." STATE" THEN ;',
        'T-UNMOUNT-ONCE CR',
    ], "FIRST IDEMPOTENT ONCE STATE")

def test_unmount_rejects_open_descriptors():
    """Ordinary unmount is busy while FDs are open and succeeds after close."""
    check("unmount rejects open descriptors", [
        'T-VFS-NEW CONSTANT _V1 S" f" _V1 VFS-MKFILE DROP S" f" _V1 VFS-OPEN CONSTANT _FD',
        ': T-UNMOUNT-BUSY  0 _V1 VFS-UNMOUNT VFS-IOR-REASON 14 = IF ." BUSY " THEN  _V1 V.LIFECYCLE @ VFS-L-MOUNTED = IF ." MOUNTED " THEN  _FD VFS-CLOSE  0 _V1 VFS-UNMOUNT 0= IF ." DONE" THEN ;',
        'T-UNMOUNT-BUSY CR',
    ], "BUSY MOUNTED DONE")

def test_unmount_preserves_stale_latch():
    """An unmount callback's stale transition is never overwritten to mounted."""
    check("unmount preserves stale latch", [
        ': T-STALE-UNMOUNT  DUP VFS-L-STALE SWAP V.LIFECYCLE ! 2DROP VFS-E-STALE ;',
        'T-BINDING-CLONE CONSTANT _BIND',
        "' T-STALE-UNMOUNT _BIND VB.OPS @ VFS-OP-UNMOUNT CELLS + !",
        '_BIND 0 T-VFS-NEW-WITH CONSTANT _V1',
        ': T-STALE-LATCH  0 _V1 VFS-UNMOUNT VFS-IOR-REASON 13 = IF ." STALE-IOR " THEN  _V1 V.LIFECYCLE @ VFS-L-STALE = IF ." LATCHED " THEN  0 _V1 VFS-UNMOUNT VFS-IOR-REASON 13 = IF ." STAYS-STALE" THEN ;',
        'T-STALE-LATCH CR',
    ], "STALE-IOR LATCHED STAYS-STALE")

def test_unmount_latches_attachment_drift_before_callback():
    """Unmount never dispatches through a replaced or generation-drifted volume."""
    check("unmount latches attachment drift", [
        'CREATE _BD /BLOCK-DEVICE ALLOT CREATE _VOL /VOLUME ALLOT',
        '_BD BD-OPEN ?DUP IF THROW THEN _BD _VOL VOL-RAW ?DUP IF THROW THEN',
        'VARIABLE _UNMOUNT-CALLS : T-UNMOUNT  2DROP 1 _UNMOUNT-CALLS +! 0 ;',
        'T-BINDING-CLONE CONSTANT _BIND',
        '_BIND VB.FLAGS DUP @ VFS-BF-NEEDS-VOLUME OR SWAP !',
        "' T-UNMOUNT _BIND VB.OPS @ VFS-OP-UNMOUNT CELLS + !",
        '_BIND _VOL T-VFS-NEW-WITH CONSTANT _V1',
        '_VOL 40 + DUP @ 1+ SWAP !',
        ': T-DRIFT-UNMOUNT  0 _V1 VFS-UNMOUNT VFS-IOR-REASON 13 = IF ." STALE " THEN  _V1 V.LIFECYCLE @ VFS-L-STALE = IF ." LATCHED " THEN  _UNMOUNT-CALLS @ 0= IF ." NO-CALL" THEN ;',
        'T-DRIFT-UNMOUNT CR',
    ], "STALE LATCHED NO-CALL")

def test_post_unmount_checked_open_is_busy():
    """Checked operations do not use a filesystem after unmount."""
    check("post-unmount checked open is busy", [
        'T-VFS-NEW CONSTANT _V1 S" f" _V1 VFS-MKFILE DROP 0 _V1 VFS-UNMOUNT DROP',
        'S" f" VFS-FF-READ _V1 VFS-OPEN? SWAP 0= IF VFS-IOR-REASON . ELSE DROP ." BAD" THEN CR',
    ], "14")

# ── Read-only enforcement ──

def test_read_only_rejects_tree_mutations():
    """Read-only VFS rejects every tree mutation without changing the tree."""
    check("read-only rejects tree mutations", [
        'T-VFS-NEW  CONSTANT _V1',
        'S" parent" _V1 VFS-MKDIR DROP',
        'S" keep.txt" _V1 VFS-MKFILE CONSTANT _KEEP',
        '_V1 V.ICOUNT @ CONSTANT _COUNT',
        'VFS-F-RO _V1 V.FLAGS DUP @ ROT OR SWAP !',
        ': T-RO-TREE-A  S" new.txt" _V1 VFS-MKFILE 0= IF ." MF " THEN  S" parent/new.txt" _V1 VFS-CREATE 0= IF ." CR " THEN  S" newdir" _V1 VFS-MKDIR VFS-IOR-REASON 7 = IF ." MD " THEN ;',
        ': T-RO-TREE-B  S" changed.txt" _KEEP _V1 VFS-RENAME VFS-IOR-REASON 7 = IF ." RN " THEN  S" keep.txt" _V1 VFS-RM VFS-IOR-REASON 7 = IF ." RM " THEN  _V1 V.ICOUNT @ _COUNT = IF ." COUNT " THEN ;',
        ': T-RO-TREE-C  S" keep.txt" _V1 VFS-RESOLVE _KEEP = IF ." KEEP " THEN  S" changed.txt" _V1 VFS-RESOLVE 0= IF ." NO-RENAME " THEN  S" new.txt" _V1 VFS-RESOLVE 0= IF ." NO-FILE " THEN ;',
        ': T-RO-TREE-D  S" parent/new.txt" _V1 VFS-RESOLVE 0= IF ." NO-CREATE " THEN  S" newdir" _V1 VFS-RESOLVE 0= IF ." NO-DIR" THEN ;',
        ': T-RO-TREE  T-RO-TREE-A T-RO-TREE-B T-RO-TREE-C T-RO-TREE-D ;',
        'T-RO-TREE CR',
    ], "MF CR MD RN RM COUNT KEEP NO-RENAME NO-FILE NO-CREATE NO-DIR")

def test_read_only_rejects_data_mutations():
    """Read-only writes/truncates leave file bytes, size, and cursor unchanged."""
    check("read-only preserves file data", [
        'T-VFS-NEW  CONSTANT _V1',
        'S" keep.bin" _V1 VFS-MKFILE DROP',
        'S" keep.bin" _V1 VFS-OPEN CONSTANT _FD',
        'S" stable" _FD VFS-WRITE DROP',
        '_FD VFS-REWIND',
        'VFS-F-RO _V1 V.FLAGS DUP @ ROT OR SWAP !',
        ': T-RO-DATA  S" damage" _FD VFS-WRITE? VFS-IOR-REASON 7 = SWAP 0= AND IF ." WRITE " THEN  _FD VFS-TELL 0= IF ." CURSOR " THEN  2 _FD VFS-TRUNCATE VFS-IOR-REASON 7 = IF ." TRUNC " THEN  _FD VFS-SIZE 6 = IF ." SIZE " THEN  _RB 6 _FD VFS-READ 6 = IF _RB 6 TYPE THEN ;',
        'T-RO-DATA CR',
        '_FD VFS-CLOSE',
    ], "WRITE CURSOR TRUNC SIZE stable")

def test_read_only_allows_sync():
    """Read-only policy blocks mutation, not durability of prior dirty state."""
    check("read-only allows sync", [
        'T-VFS-NEW  CONSTANT _V1',
        'S" dirty.bin" _V1 VFS-MKFILE CONSTANT _IN',
        'S" dirty.bin" _V1 VFS-OPEN CONSTANT _FD',
        'S" data" _FD VFS-WRITE DROP _FD VFS-CLOSE',
        'VFS-F-RO _V1 V.FLAGS DUP @ ROT OR SWAP !',
        ': T-RO-SYNC  _V1 VFS-SYNC 0= IF ." SYNC " THEN  _IN IN.FLAGS @ VFS-IF-DIRTY AND 0= IF ." CLEAN " THEN  S" dirty.bin" _V1 VFS-RESOLVE _IN = IF ." TREE" THEN ;',
        'T-RO-SYNC CR',
    ], "SYNC CLEAN TREE")

def test_read_only_legacy_open_is_readable():
    """Legacy VFS-OPEN requests read-only access on a read-only VFS."""
    check_fn("read-only legacy open remains readable", [
        'T-VFS-NEW CONSTANT _V1',
        'S" readable" _V1 VFS-MKFILE DROP S" readable" _V1 VFS-OPEN CONSTANT _WFD',
        'S" ok" _WFD VFS-WRITE DROP _WFD VFS-CLOSE',
        'VFS-F-RO _V1 V.FLAGS DUP @ ROT OR SWAP !',
        'S" readable" VFS-FF-WRITE _V1 VFS-OPEN? VFS-IOR-REASON 7 = SWAP 0= AND IF ." WRITE-BLOCKED " THEN',
        'S" readable" _V1 VFS-OPEN CONSTANT _RFD',
        ': T-RO-LEGACY  _RFD 0<> IF ." OPEN " THEN  _RFD FD.FLAGS @ VFS-FF-READ = IF ." READ-ONLY " THEN  _RB 2 _RFD VFS-READ 2 = _RB C@ [CHAR] o = AND _RB 1+ C@ [CHAR] k = AND IF ." DATA" THEN ;',
        'T-RO-LEGACY CR',
    ], lambda out: all(marker in out for marker in
                       ("WRITE-BLOCKED", "OPEN", "READ-ONLY", "DATA")),
    desc="expected explicit write refusal and successful legacy read")

# ── VFS-SET-CACHE-BUDGET ──

def test_set_cache_budget():
    """VFS-SET-CACHE-BUDGET sets the budget, and the eviction mark is the
    budget in entries of _VFS-ENTRY-BYTES."""
    check("VFS-SET-CACHE-BUDGET", [
        'T-VFS-NEW  CONSTANT _V1',
        '512 _VFS-ENTRY-BYTES * _V1 VFS-SET-CACHE-BUDGET',
        '_V1 V.IHWM @ . _V1 VFS-CACHE-BUDGET . CR',
    ], "512 163840")

# ── VFS-DESTROY ──

def test_destroy():
    """VFS-DESTROY completes."""
    check("VFS-DESTROY", [
        'T-VFS-NEW  CONSTANT _V1',
        '_V1 VFS-DESTROY',
        '." OK" CR',
    ], "OK")

def test_cross_vfs_dentries_are_rejected():
    """Namespace and metadata operations cannot pass a foreign dentry to a binding."""
    check("cross-VFS dentries rejected", [
        'T-VFS-NEW CONSTANT _V1 T-VFS-NEW CONSTANT _V2',
        'S" source" _V1 VFS-MKFILE CONSTANT _A',
        ': T-XDEV',
        '  _A D.OWNER @ _V1 = IF ." OWNER " THEN',
        '  S" foreign" _A _V2 V.ROOT @ _V2 VFS-LINK DUP VFS-IOR-REASON 19 = IF ." LINK " THEN SWAP 0= IF ." LINK-ZERO " THEN DROP',
        '  S" moved" _A _V2 V.ROOT @ 0 _V2 VFS-RENAME-AT VFS-IOR-REASON 19 = IF ." RENAME " THEN',
        '  _A _V2 VFS-GETATTR VFS-IOR-REASON 19 = IF ." GETATTR " THEN',
        '  _A _V2 VFS-CACHE-DROP VFS-IOR-REASON 19 = IF ." DROP " THEN',
        '  S" cached" VFS-T-FILE 88 1 _V1 V.ROOT @ _V2 VFS-CACHE-DENTRY DUP VFS-IOR-REASON 19 = IF ." CACHE " THEN SWAP 0= IF ." CACHE-ZERO" THEN DROP ;',
        'T-XDEV CR',
    ], "OWNER LINK LINK-ZERO RENAME GETATTR DROP CACHE CACHE-ZERO")

# ── Multiple VFS instances ──

def test_two_instances():
    """Two VFS instances coexist with separate roots."""
    # Use a colon definition to emit all markers on one line.
    check("two VFS instances", [
        'VARIABLE _V1  VARIABLE _V2',
        '131072 A-XMEM ARENA-NEW  IF -1 THROW THEN  VFS-RAM-BINDING 0 VFS-NEW ?DUP IF THROW THEN _V1 !',
        '131072 A-XMEM ARENA-NEW  IF -1 THROW THEN  VFS-RAM-BINDING 0 VFS-NEW ?DUP IF THROW THEN _V2 !',
        'S" a.txt" _V1 @ VFS-MKFILE DROP',
        'S" b.txt" _V2 @ VFS-MKFILE DROP',
        ': T-2V  S" a.txt" _V1 @ VFS-RESOLVE 0<> IF ." V1-A " THEN  S" a.txt" _V2 @ VFS-RESOLVE 0= IF ." V2-NO-A " THEN  S" b.txt" _V2 @ VFS-RESOLVE 0<> IF ." V2-B " THEN  S" b.txt" _V1 @ VFS-RESOLVE 0= IF ." V1-NO-B" THEN ;',
        'T-2V',
    ], "V1-A V2-NO-A V2-B V1-NO-B")

# ── Larger write/read ──

def test_large_write_read():
    """Write and read back 256 bytes."""
    check("256-byte write/read", [
        'T-VFS-NEW  CONSTANT _V1',
        '  S" big.bin" _V1 VFS-MKFILE DROP',
        '  S" big.bin" _V1 VFS-OPEN  CONSTANT _FD',
        # 256 bytes of 0x41 ('A'), read back whole and the same.
        '  _TB 256 65 FILL',
        '  _TB 256 _FD VFS-WRITE DROP',
        '  _FD VFS-REWIND',
        '  _RB 256 _FD VFS-READ .  _RB 256 _TB 256 COMPARE 0= . CR',
        '  _FD VFS-CLOSE',
    ], "256 -1")

# ── Nested directory navigation ──

def test_nested_dirs():
    """Create nested directories and navigate."""
    check("nested dir creation & navigation", [
        'T-VFS-NEW  CONSTANT _V1',
        'S" a" _V1 VFS-MKDIR DROP',
        'S" a" _V1 VFS-CD DROP',
        'S" b" _V1 VFS-MKDIR DROP',
        'S" b" _V1 VFS-CD DROP',
        'S" c" _V1 VFS-MKDIR DROP',
        'S" /a/b/c" _V1 VFS-RESOLVE',
        'DUP 0<> IF IN.TYPE @ . ELSE ." 0" THEN CR',
    ], "2")

# ── Inode count tracking ──

def test_inode_count():
    """Inode count increments on MKFILE/MKDIR."""
    check("inode count tracking", [
        'T-VFS-NEW  CONSTANT _V1  _V1 V.ICOUNT @ .  S" f1" _V1 VFS-MKFILE DROP  _V1 V.ICOUNT @ .  S" d1" _V1 VFS-MKDIR DROP  _V1 V.ICOUNT @ . CR',
    ], "1 2 3")

def test_inode_count_after_rm():
    """Inode count decrements on VFS-RM."""
    check("inode count after RM", [
        'T-VFS-NEW  CONSTANT _V1  S" tmp" _V1 VFS-MKFILE DROP  _V1 V.ICOUNT @ .  S" tmp" _V1 VFS-RM DROP  _V1 V.ICOUNT @ . CR',
    ], "2 1")

if __name__ == "__main__":
    run_file_tests(__file__)

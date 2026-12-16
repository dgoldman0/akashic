<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Evidence: Step 2 Hardware Stack Bounds (2026-12-15)

Implements and verifies **Step 2: Hardware stack bounds that KDOS sets** per `/home/kir/.cache/fantasy-engine/notes/stack-guard-20261214/DESIGN.md` (all 9 choices decided 2026-12-15).

## Commits

### MegaPad (`639d5183..e4ebb5a6`)

- `31c95719` Add full-core hardware stack bounds CSRs and vector 11 to RTL and ISA spec
- `26d1194a` Implement full-core hardware stack bounds in C++ emulator and x86-64 DBT
- `197bc933` Wire hardware stack bounds into BIOS and KDOS
- `1bf1cfe3` Fix BIOS `quit_keep_stack` return-stack bounds ordering
- `68ff6053` Implement simulator stack bounds, native peak-depth tracking, and MegaPad test updates
- `ee245c23` Fix BIOS quotation close underflow and hidden `test_system.py` stack bugs
- `624a5f17` Raise `TestBIOSSHA2._run_sha2` default step budget to 3,000,000
- `e4ebb5a6` Fix missing `DUP` in TLS ALPN alias refusal test

### Akashic (`fbd010fe1..bd34fdbea`, plus this evidence note)

- `a484dd4a6` Wire BIOS stack-fault gating, peak-depth diagnostics, and snapshot CSRs in Akashic
- `bd34fdbea` Fix stale 2-argument `LC-STATE-PROOF` calls in `test_xchain.py`

## Implemented Design Decisions

1. **Data-stack selector (`DSSEL`, CSR `0x2C`, reset 14):** `reg [4:0] dssel;` and `wire [63:0] DS = R[dssel];` in `mp64_cpu.v`. Writing `DSSEL` or `SPSEL` refreshes that selector's previous-boundary copy without trapping.
2. **Reserve and task slots:** One `STACK-RESERVE` constant of 16 cells (128 bytes) below every floor, pinned by fault-path tests on emulator and simulator. Cooperative task slot areas widened from 32 to 48 cells (16 reserve + 32 usable).
3. **Foreground data floor with heap:** Bank-0 heap's live top + 24 (`/ALLOC-HDR`) + reserve, moved dynamically by KDOS via `STACK-FLOOR!`.
4. **Foreground data floor before heap:** Raised at every Bank-0 dictionary preflight (`dict_preflight` / `dict_target_preflight`).
5. **Microcores:** No stack bounds (CSRs read 0, ignore writes, never raise vector 11).
6. **C++ first:** Zero new machine logic in pure-Python `emulator/megapad64.py` (shared numeric CSR/IVEC constants only).
7. **`test_system.py`:** Verified class by class outside the test tool (`MP64_RUNTIME_NAMESPACE=stk2-sys`; `TestKDOSNetStack` held both locks).
8. **Per-context peak stack depth:** Tracked in `simulator/accel/semantic_executor.cpp` (`SEMANTIC_API_VERSION = 19`) and reported via `SimulatorSharedMachine.status(detailed=True)` into `final-guest-diagnostics.json`.
9. **Test suite strictness:** Shared helpers (`test_system.py`, `forth_snapshot.py`, `machine_backends.py`, and `rich_terminal_desktop_acceptance.py`) read the BIOS per-core stack-fault record at run end and fail on unexpected stack faults so swallowed `CATCH` faults stay visible.

## Device Cost

- **RTL per full core:** 394 flip-flops (`4 x 64` bound CSRs + `5` `dssel` + `2 x 64` previous-boundary copies + `5` `stk_status`), `4 x 64`-bit magnitude comparators, `2 x 64`-bit equality comparators, one 64-bit 32-to-1 read mux (`R[dssel]`), one 64-bit 3-to-1 trap-frame clamp mux, and **0 added cycles per instruction** (checked beside `irq_pending` in `CPU_FETCH`).
- **Device instruction cost (exact Bank-0 preflight + heap floor updates, measured on emulator):**
  - BIOS + KDOS cold source load: `26,271,900 -> 27,809,942` steps (`+1,538,042` instructions, `+5.85%`; cycles `31,503,526 -> 33,257,842`, `+5.57%`).
  - Akashic `test_textarea.py` snapshot build (BIOS + KDOS + Akashic textarea stack): `101,250,081 -> 102,622,194` steps (`+1,372,113` instructions, `+1.36%`).

## Host Cost (Quiet A/B Benchmarks, Both Locks Held, 3 Interleaved Pairs)

### `bench_bios_kdos_load.py` (Emulator, Cold Source Boot)

| Build | Steps | Cycles | Run #1 | Run #2 | Run #3 | Median Wall | Median Msteps/s |
|---|---:|---:|---:|---:|---:|---:|---:|
| `main` (`639d5183`) | 26,271,900 | 31,503,526 | 0.8696 s | 0.8071 s | 0.7652 s | 0.8071 s | 32.55 |
| `stack-bounds` (`ee245c23`) | 27,809,942 | 33,257,842 | 1.0511 s | 1.0256 s | 0.8707 s | 1.0256 s | 27.12 |

Run #3 warmed throughput was `31.94 Msteps/s` (`0.8707 s`) vs `main` median `32.55 Msteps/s`.

### `test_textarea.py` (Emulator + x86-64 DBT)

| Build | Snapshot Steps | Snap #1 | Snap #2 | Snap #3 | Median Snap | Median Total |
|---|---:|---:|---:|---:|---:|---:|
| `main` (`639d5183` / `fbd010fe1`) | 101,250,081 | 5.57 s | 5.56 s | 5.30 s | 5.56 s (18.21 Msteps/s) | 6.433 s |
| `stack-bounds` (`ee245c23` / `a484dd4a6`) | 102,622,194 | 5.97 s | 5.83 s | 5.82 s | 5.83 s (17.60 Msteps/s) | 6.874 s |

Snapshot wall delta is `+4.86%` (`+0.27 s`), consisting of `+1.36%` device instructions and `~3.4%` host DBT throughput delta.

## Measured Stack Peak Depths (Choice 8, Native C++ Simulator)

All four physical journeys ran with zero BIOS stack faults (`total_faults = 0`). Task slots 1–3 remained at peak 0 in all four runs; core 0 foreground peaks:

| Journey | Wall | Peak RSS | `ds_peak` (cells) | `ds_headroom` (cells) | `rs_peak` (cells) | `rs_headroom` (cells) | BIOS Stack Faults |
|---|---:|---:|---:|---:|---:|---:|---:|
| Desk with Pad (shipping) | 83.4 s | 882 MiB | 37 | 41,355 | 225 | 65,295 | 0 |
| Physical Desktop (shipping) | 178.8 s | 938 MiB | 37 | 39,005 | 225 | 65,295 | 0 |
| Physical Desktop (`--linked`) | 206.9 s | 578 MiB | 37 | 43,311 | 155 | 65,365 | 0 |
| Everyday (`--through-command`) | 430.1 s | 887 MiB | 64 | 37,096 | 225 | 65,295 | 0 |

## Pre-Existing Bugs Surfaced and Fixed by Hardware Stack Bounds + Choice 9

1. **`bios.asm` `w_quote_close` (`;]`):** popped the quotation sentinel from `R14` before checking `var_quot_depth == 0`, underflowing on `: FOO 1 ;] ;` instead of printing `unmatched ;]`.
2. **`tests/test_system.py` (`TACC-TRY DROP` in 4 tests):** `TACC-TRY` pushes nothing `( -- )`; four fault tests underflowed before `TACC-LOAD`.
3. **`tests/test_system.py` (`TestKDOSNetStack::test_udp_send_basic`):** extra `DROP` after `ETH-RECV` `( -- len )` and `ARP-PARSE-REPLY` `( arp-buf -- )`.
4. **`tests/test_system.py` (`TestKDOSAllocator::test_resize_case3_returns_valid_addr`):** `@` consumed `new-addr` before `FREE`, underflowing instead of freeing.
5. **`tests/test_system.py` (`TestKDOSLoadBuffer::test_save_load_roundtrip`):** called `MKFILE testfile` without `( nsectors type )`, underflowing and creating a 0-sector file.
6. **`tests/test_kdos_tls_client.py` (`TestKDOSTLSGenericALPN`):** missing `DUP` before `TLS-CTX.ALPN-NAME` passed only 2 arguments to `TLS-ALPN-BUILD-OFFER`, underflowing `ctx` to 0 instead of testing `_TLS-RANGES-OVERLAP?`.
7. **`local_testing/test_xchain.py` (tests 16–18):** called `LC-STATE-PROOF` with 2 arguments instead of `( addr proof buf-len -- len flag )`.

## Verification Runs

- **RTL:** Icarus Verilog `tb_cpu_smoke` 254/254 (Test 19a–19j red-before-green: 39 fails -> 0 fails), 13 other core benches green, Verilator lint clean on both full core and microcore.
- **New stack-bounds suites (all verified red-before-green):**
  - `megapad:tests/test_stack_bounds.py` (16/16 C++ emulator + DBT, including non-default `DSSEL` and mid-block DBT trap).
  - `megapad:tests/test_stack_bounds_forth.py` (11/11 BIOS/KDOS on emulator, including 16-cell reserve pinning, slot/worker isolation, and dynamic Bank-0 heap floor).
  - `megapad:tests/simulator/test_stack_bounds_sim.py` (20/20 Python + C++ native simulator + hybrid routine RS bounds).
- **`tests/test_system.py` (class by class, `MP64_RUNTIME_NAMESPACE=stk2-sys`):** 69/69 classes, 2,179/2,179 tests passing (`TestKDOSNetStack` 281/281 held both locks; `TestBIOSSHA2` 22/22 after approved 3,000,000 step budget).
- **25-case ext4 emulator sample (`AKASHIC_EXT4_BACKEND=emulator`):** 25/25 passed in `2m35s` (peak 2.32 GiB).
- **Closing test-tool runs (`--recorded --jobs 3 --memory 3.5`):**
  - `20261215-082654.009-6d9b`: 733 passed, 348 skipped unchanged, 3 failed (fixed in `e4ebb5a6` / `bd34fdbea` + 1 wall-clock timeout beside Slot 2), 1 unsettled (`test_library_service_scale_l12.py`).
  - `20261215-110955.753-de2a`: 2/2 passed (`test_kdos_tls_client.py`, `test_xchain.py`).
  - `20261215-111205.308-e314` (final uncontended sweep on `megapad e4ebb5a6` / `akashic bd34fdbe`): 45 passed, 1,040 skipped unchanged, 1 all-skipped (`test_live_net.py`, no host TUN), **0 failed** (`test_desk_library_burrow_capstone.py` passed alone in 594.5 s; `test_library_service_scale_l12.py` passed alone in 608.6 s).

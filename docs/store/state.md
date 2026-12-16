<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# akashic-state — Blockchain World State

Account-based world state with Sparse Merkle Tree commitment.
Accounts are stored in paged XMEM tables sorted by address for
O(log n) binary-search lookup.

```forth
REQUIRE state.f
```

`PROVIDED akashic-state` — depends on `akashic-sha3`, `akashic-smt`,
`akashic-tx`, `akashic-fmt`.

---

## Table of Contents

- [Design Principles](#design-principles)
- [Account Entry Layout](#account-entry-layout)
- [Initialization](#initialization)
- [Account Lookup](#account-lookup)
- [Account Creation](#account-creation)
- [Accessors](#accessors)
- [Transaction Application](#transaction-application)
- [Staking Extension](#staking-extension)
- [Merkle Root](#merkle-root)
- [Snapshot / Restore](#snapshot--restore)
- [Constants](#constants)
- [Usage Example](#usage-example)
- [Quick Reference](#quick-reference)

---

## Design Principles

| Principle | Realisation |
|---|---|
| **Sorted table** | Accounts sorted by 32-byte address (SHA3-256 of public key) for binary search |
| **Paged XMEM storage** | 256 pages × 256 entries = 65,536 max accounts; pages allocated on demand |
| **Fixed-size entries** | 72 bytes per account — includes staking fields from day one |
| **SMT commitment** | Compact Patricia Sparse Merkle Tree rebuilt per block for state root |
| **Dirty-flag optimization** | State root only rebuilds SMT when state has actually changed |
| **Extension dispatch** | Pluggable `_ST-TX-EXT-XT` callback for staking tx types (3=stake, 4=unstake) |
| **Concurrency-safe** | Public API wrapped with `WITH-GUARD` |
| **Not reentrant** | Module-level VARIABLEs for scratch state |

---

## Account Entry Layout

Each account is a 72-byte record:

```
Offset  Size    Field         Description
------  ------  -----------   -----------
  0     32      address       SHA3-256 of Ed25519 public key
 32      8      balance       Available balance (u64)
 40      8      nonce         Transaction sequence number (u64)
 48      8      staked-amt    Staked amount for PoS (u64)
 56      8      unstake-ht    Height when unstaking initiated (u64)
 64      8      last-blk      Height of last staking operation (u64)
------
 72 total (8-byte aligned)
```

Staking fields (offsets 48–71) are zeroed until `consensus.f` activates
PoS logic.  The 72-byte layout is fixed from genesis to avoid migration.

---

## Initialization

### ST-INIT

```forth
ST-INIT  ( -- )
```

Zero all accounts, reset count to 0, rebuild the Merkle tree.

---

## Account Lookup

### ST-LOOKUP

```forth
ST-LOOKUP  ( addr -- entry | 0 )
```

Find an account by 32-byte address.  Returns the entry base address,
or 0 if not found.  Uses binary search over the sorted table.

### ST-ADDR-FROM-KEY

```forth
ST-ADDR-FROM-KEY  ( pubkey addr -- )
```

Convenience helper: `SHA3-256(pubkey)` → 32-byte account address.
Use before `ST-LOOKUP`, `ST-CREATE`, `ST-BALANCE@`, `ST-NONCE@`.

---

## Account Creation

### ST-CREATE

```forth
ST-CREATE  ( addr balance -- flag )
```

Create a new account with the given address and initial balance.
Returns TRUE on success, FALSE if the table is full (65,536 max accounts)
or the address already exists.  Maintains sorted order via shift-right
insertion.

---

## Accessors

### ST-BALANCE@

```forth
ST-BALANCE@  ( addr -- balance )
```

Read account balance.  Returns 0 if the account does not exist.

### ST-NONCE@

```forth
ST-NONCE@  ( addr -- nonce )
```

Read account nonce.  Returns 0 if the account does not exist.

### ST-STAKED@

```forth
ST-STAKED@  ( addr -- amount )
```

Read staked amount.  Returns 0 if the account does not exist.

### ST-UNSTAKE-H@

```forth
ST-UNSTAKE-H@  ( addr -- height )
```

Read unstake-initiation height.  Returns 0 if the account does not
exist or has not begun unstaking.

### ST-COUNT

```forth
ST-COUNT  ( -- n )
```

Number of active accounts.

### ST-ENTRY

```forth
ST-ENTRY  ( idx -- addr )
```

Raw entry base address by table index (0-based).

---

## Transaction Application

### ST-APPLY-TX

```forth
ST-APPLY-TX  ( tx -- flag )
```

Validate and apply a transaction to the world state:

1. Verify Ed25519/SPHINCS+ signature
2. Hash sender public key → address; sender must exist
3. Nonce must match
4. **Extension dispatch:** If `data_len ≥ 1` and `data[0] ≥ 3`, call
   the extension handler (`_ST-TX-EXT-XT`).  If the handler returns
   TRUE, nonce is bumped and the function returns.
5. Balance ≥ amount
6. Hash recipient public key → address
7. If self-transfer, just bump nonce
8. Credit recipient (create if new), debit sender, bump nonce

Returns TRUE on success, FALSE on any validation failure (no state change).

Steps 2 to 8 form the internal word `_ST-APPLY-VERIFIED ( tx -- flag )`,
which `ST-APPLY-TX` calls after the signature check.  block.f calls it
directly for a block's transactions, whose signatures `BLK-VERIFY` has
verified, so appending a block verifies each signature once.  It takes
the state guard as `ST-APPLY-TX` does.

### ST-VERIFY-TX

```forth
ST-VERIFY-TX  ( tx -- flag )
```

Validate a transaction against current state without mutating.
Same checks as `ST-APPLY-TX` steps 1–5.

### ST-SET-HEIGHT

```forth
ST-SET-HEIGHT  ( h -- )
```

Set the current block height.  Must be called before applying staking
transactions so that lock-period logic has the correct height.

---

## Staking Extension

The staking extension hook (`_ST-TX-EXT-XT`) is fully implemented.
It handles two transaction types:

| Type | `data[0]` | Effect |
|---|---|---|
| Stake | 3 | Move `amount` from balance → staked-amt; record unstake height = current + lock period; record last-blk |
| Unstake | 4 | Move all staked-amt back to balance if lock period has elapsed (current height ≥ unstake height); zero staking fields |

The lock period defaults to 64 blocks (`_ST-LOCK-PERIOD`), overridden
by `consensus.f` to `CON-POS-LOCK-PERIOD` (also 64) at load time.

---

## Merkle Root

### ST-ROOT

```forth
ST-ROOT  ( -- addr flag )
```

Rebuild the SMT from current state (if dirty) and return the
32-byte root address and a success flag.  Returns `0 0` if the
SMT rebuild fails.  Call once per block finalization, not per
transaction.  The dirty-flag optimization skips rebuild when
no mutations have occurred since the last call.

---

## Prove / Verify

### ST-PROVE

```forth
ST-PROVE  ( addr proof buf-len -- proof-len flag )
```

Generate an SMT inclusion proof for the account at `addr`.  Writes the
proof into `proof` (up to `buf-len` bytes).  Returns the proof length
and a success flag.  Returns `0 0` if the account is not found, the
SMT rebuild fails, or the buffer is too small.
Concurrency-safe (wrapped with `WITH-GUARD`).

### ST-VERIFY-PROOF

```forth
ST-VERIFY-PROOF  ( key leaf proof len root -- flag )
```

Verify an SMT inclusion proof.  `key` is the 32-byte account address,
`leaf` is the expected leaf hash, `proof` / `len` are the proof bytes,
and `root` is the 32-byte expected root.  Returns `TRUE` if the proof
is valid.  Delegates to `SMT-VERIFY`.
Concurrency-safe (wrapped with `WITH-GUARD`).

---

## Snapshot / Restore

### ST-SNAPSHOT

```forth
ST-SNAPSHOT  ( dst -- )
```

Copy the accounts to a buffer: an 8-byte account count, an 8-byte
count *n* of the pages they fill (the count divided by 256, rounded
up), then pages 0 to *n*−1 in order, 18,432 bytes each.  The snapshot
names pages by position and holds no memory address, so it restores
into the state that took it or into another session's, as
`PST-LOAD-STATE` restores one from disk.  `ST-SNAPSHOT-BYTES` gives its
size.

### ST-RESTORE

```forth
ST-RESTORE  ( src -- )
```

Make the accounts and count the snapshot's.  Each page the snapshot
fills is copied into the state's page at the same position, which is
allocated when the state has never had it.  A page stays with the
state until `ST-DESTROY`: a restore to fewer accounts keeps the pages
past them, which no reader reaches past the count, for the state to
grow into again.  Undoing a block that added a page therefore loses
no memory, and a restore in the session that took the snapshot
allocates nothing.

`BLK-VERIFY` and `BLK-FINALIZE` restore after applying a block's
transactions tentatively and reading the state root, the witness
builder restores around its proofs, and `PST-LOAD-STATE` restores a
snapshot read from disk once `ST-SNAPSHOT-LEN` accepts its header.

### ST-SNAPSHOT-SIZE

```forth
ST-SNAPSHOT-SIZE  ( -- n )
```

The largest snapshot, every page full: 16 + 256 × 18,432 = 4,718,608
bytes.  A buffer of this size holds any state's snapshot.

### ST-SNAPSHOT-BYTES

```forth
ST-SNAPSHOT-BYTES  ( -- n )
```

The bytes `ST-SNAPSHOT` writes for the present state: 16 + 18,432 per
page its accounts fill.

### ST-SNAPSHOT-LEN

```forth
ST-SNAPSHOT-LEN  ( src -- n )
```

The bytes the snapshot at *src* holds, read from its header, or 0 when
the header is no snapshot's: an account count above
`ST-MAX-ACCOUNTS`, or a page count other than the one its account
count fills.

---

## Constants

| Constant | Value | Description |
|---|---|---|
| `ST-MAX-ACCOUNTS` | 65,536 | Maximum accounts (256 pages × 256) |
| `_ST-MAX-PAGES` | 256 | Page count (production minimum) |
| `ST-PAGE-ENTRIES` | 256 | Accounts per page (STARK trace aligned) |
| `ST-ENTRY-SIZE` | 72 | Bytes per account entry |
| `ST-ADDR-LEN` | 32 | Account address length (SHA3-256 hash) |
| `ST-SNAPSHOT-SIZE` | 4,718,608 | Largest snapshot (at 256 pages) |

---

## Usage Example

```forth
\ Initialize state
ST-INIT

\ Create an account
CREATE alice-key 32 ALLOT   \ Ed25519 public key
CREATE alice-addr 32 ALLOT
alice-key alice-addr ST-ADDR-FROM-KEY
alice-addr 1000 ST-CREATE   \ -> TRUE

\ Query
alice-addr ST-BALANCE@      \ -> 1000
alice-addr ST-NONCE@        \ -> 0

\ Merkle commitment
ST-ROOT DROP                \ -> 32-byte root address (drop flag)
```

---

## Quick Reference

| Word | Stack Effect | Description |
|---|---|---|
| `ST-INIT` | `( -- )` | Zero state, rebuild tree |
| `ST-LOOKUP` | `( addr -- entry \| 0 )` | Find account by address |
| `ST-CREATE` | `( addr balance -- flag )` | Create new account |
| `ST-BALANCE@` | `( addr -- balance )` | Read balance |
| `ST-NONCE@` | `( addr -- nonce )` | Read nonce |
| `ST-STAKED@` | `( addr -- amount )` | Read staked amount |
| `ST-UNSTAKE-H@` | `( addr -- height )` | Read unstake height |
| `ST-APPLY-TX` | `( tx -- flag )` | Validate + apply transaction |
| `ST-VERIFY-TX` | `( tx -- flag )` | Validate without applying |
| `ST-ROOT` | `( -- addr flag )` | Compute SMT root |
| `ST-ADDR-FROM-KEY` | `( pubkey addr -- )` | Hash pubkey → address |
| `ST-COUNT` | `( -- n )` | Number of active accounts |
| `ST-ENTRY` | `( idx -- addr )` | Raw entry by index |
| `ST-SET-HEIGHT` | `( h -- )` | Set current block height |
| `ST-PROVE` | `( addr proof buf-len -- proof-len flag )` | Generate SMT inclusion proof |
| `ST-VERIFY-PROOF` | `( key leaf proof len root -- flag )` | Verify inclusion proof |
| `ST-SNAPSHOT` | `( dst -- )` | Save state to buffer |
| `ST-RESTORE` | `( src -- )` | Restore state from buffer |
| `ST-SNAPSHOT-BYTES` | `( -- n )` | Size of the present state's snapshot |
| `ST-SNAPSHOT-LEN` | `( src -- n )` | Size a snapshot's header gives, 0 if invalid |

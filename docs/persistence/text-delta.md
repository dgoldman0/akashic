<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Text deltas

`persistence/text-delta.f` rebuilds a target byte string from a base. A
delta is a run of instructions, each a copy of bytes the base holds or an
insert of bytes the delta carries:

| Instruction | Bytes |
| --- | --- |
| copy | `0`, the base offset, the length |
| insert | `1`, the length, then that many bytes |

Numbers are unsigned varints, seven bits a byte, low first, nine bytes at
most. The object store keeps a delta as the payload of a delta record
([object-store.md](object-store.md)).

```forth
( base-a base-u target-a target-u out-a out-cap work -- out-u status )
TDELTA-ENCODE
( base-a base-u delta-a delta-u out-a out-u work -- status )
TDELTA-APPLY
```

`TDELTA-ENCODE` hashes each 16-byte block of the base into a table sized by
the base, which it allocates for the call, keeping the first block of each
hash so that a match can run furthest forward and a text that repeats
itself costs one copy of the same text. It rolls the same hash along the
target and grows each match forward and back over the bytes it would
otherwise insert. A delta that would not fit `out-cap` bytes, or a table it
cannot allocate, answers `PERSIST-S-CAPACITY`, so a caller that offers no
more than the target's own length learns when a delta saves nothing and
keeps the text whole. `TDELTA-APPLY` checks each copy against the base, each
insert against the delta, and both against the output, and answers
`PERSIST-S-CORRUPT` for any that falls outside them or for a result of any
other length than `out-u`.

Each call borrows a `TDELTA-WORK-SIZE` workspace; there is no module state.
The object store's contract (`local_testing/persist-objs-test.f`) tests
both words.

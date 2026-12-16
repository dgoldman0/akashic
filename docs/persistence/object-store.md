<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Object store

`persistence/object-store.f` keeps texts as files on a VFS volume, each one
named by its SHA3-256 digest. A long text gets a file of its own in an
objects folder; a short one becomes a record in a pack, a file in a packs
folder that holds many records back to back. The store has no index of its
own. The caller's index records which texts exist, where each record lies,
how far each pack is written and which sequence numbers name packs and
temporary files, and it commits those facts after the store has made the
bytes durable. The Library keeps its revision texts here.

## Records

Every text, loose or packed, is one record: a 64-byte header, the text, and
a CRC-32C for each 32 KiB chunk of the text, four bytes each.

| Offset | Field |
| --- | --- |
| 0 | magic |
| 8 | text length |
| 16 | SHA3-256 digest of the text |
| 48 | chunk count |
| 56 | CRC-32C of the header's first 56 bytes |

`OBJS-RECORD-BYTES ( text-u -- record-u )` gives a record's length. A
location, `OBJS-LOC-SIZE` bytes, says where a record lies: its kind
(`OBJS-LOOSE` or `OBJS-PACKED`), the pack's sequence number and the
record's offset for a packed one, and the record's length. The caller keeps
locations in its index.

A pack may also hold delta records. A delta record rebuilds its text from
another record of the same pack, its base, which always lies before it.
After the record header, which names the rebuilt text's length and digest
and counts the payload's chunks, a second 64-byte header names the base:

| Offset | Field |
| --- | --- |
| 0 | the base record's offset in the pack |
| 8 | payload length |
| 16 | the base's text length |
| 24 | the base's SHA3-256 digest |
| 56 | CRC-32C of this header's first 56 bytes |

The payload follows, a delta of copy and insert instructions
([text-delta.md](text-delta.md)), with a CRC-32C for each of its 32 KiB
chunks after it. `OBJS-DELTA-RECORD-BYTES ( payload-u -- record-u )` gives
such a record's length, and a location names it as it names any packed
record.

## Policy from the volume

The caller decides which texts go loose and how large a pack is.
`OBJS-VOLUME-POLICY ( vfs statfs -- loose-min status )` derives the first
from the volume's STATFS facts, read into the caller's `VFS-STATFS-SIZE`
buffer. A loose file costs an inode, and a volume runs out of inodes before
blocks when its files are shorter than its bytes per inode, `VSF.BLOCKS` ×
`VSF.FRSIZE` ÷ `VSF.FILES`. So a text gets a file of its own once it is at
least that long: 16 KiB on the default 64 MiB ext4 user volume. A loose name
is 64 hex digits, so a volume whose `VSF.NAMEMAX` is below 64, as MP64FS's
23 is, keeps every text in packs (`loose-min` is -1). A volume without
STATFS, such as the RAM binding, reports no inode table, and every text
there goes loose (`loose-min` 0, no packs).

The size a pack is cut at follows what the caller holds: the Library cuts
its packs at a 64th of its texts' bytes, with a floor from the volume's
room ([the Library's domain](../tui/applets/library/domain.md#the-size-packs-are-cut-at)).
`OBJS-VOLUME-ROOM ( store work -- free-bytes free-files status )` gives that
room, the volume's free bytes and free file entries from its STATFS, or the
largest counts where the volume answers no STATFS.

`OBJS-INIT ( objects-a objects-u packs-a packs-u loose-min pack-size vfs store
-- status )` binds a descriptor to the volume, the two folders and a policy.
Folders are absolute paths without a trailing separator, short enough to
leave room for a 64-byte name. `OBJS-POLICY! ( loose-min pack-size store --
status )` gives a bound store a new policy, as an owner does that learns
its pack size only once its index is open; packs written before keep their
sizes. Both refuse a pack size below one byte while any text goes to a
pack. `OBJS-PREPARE ( store work -- status )` makes the folders the policy
uses, the objects folder only when some text goes loose and the packs folder
only when some text is packed.

## Writes

`OBJS-PUT-LOOSE ( text-u digest source-xt context tmp-seq loc store work --
status )` streams the text into `tmp-<16 hex>` in the objects folder,
computing each chunk's CRC and the text's SHA3-256 as it goes, writes the
CRC table, syncs the file, renames it to the digest's 64 hex digits and
syncs the volume (`VFS-BARRIER`). A name of 64 hex digits therefore always
holds a whole record. A file the digest name already holds has the same
text, so the rename replaces it. The text's SHA3-256 must be the digest the
caller names; a mismatch answers `PERSIST-S-INVALID` and leaves nothing.

`OBJS-PACK-CREATE ( seq size store work -- status )` creates
`pack-<16 hex>` with `size` bytes claimed and syncs it and the volume. On a
volume without sparse files (`VFS-CAP-SPARSE` clear), truncate growth
claims the space: MP64FS allocates and zeroes the sectors there. On a
sparse volume the store writes zeros, so the blocks exist. A size of zero
makes an empty pack.

`OBJS-PACK-GROW ( seq size store work -- status )` claims pack `seq`'s space
up to `size` bytes past what it holds, as its creation claims it, and syncs
it and the volume; a pack already that large stays as it is. An owner grows
its spare pack this way, which holds no record yet, when the size it cuts
packs at grows.

`OBJS-PUT-PACKED ( text-u digest source-xt context seq offset loc store work
-- status )` writes the record at `offset` of pack `seq`, which must be at
most the pack's size, and syncs it. On a volume without sparse files the
record must also end inside the pack: an MP64FS file has at most two
extents, and growing it can move the whole file into a larger free run, so
a pack there is allocated whole and never grows. A sparse volume's pack
grows as records are appended. Bytes past the length the caller's index
records are free; the next append overwrites them.

`OBJS-COPY ( from-loc digest text-u seq offset loc store work source-work --
status )` copies a text from any location into a pack, checking each source
chunk's CRC as it reads and the whole text's digest as it writes. It takes
a second workspace for the source record. A reclaim uses it to move the
texts an old pack still holds into a spare pack.

A source callback has the contract

```forth
( logical-offset destination-a exact-u context -- actual-u status )
```

and is called once per chunk for the exact span. A write holds the SHA3
engine between chunks, so a source must not use SHA3. Returned errors stop
the write, and a throw is contained as `PERSIST-S-FAULT`.

## Reads

`OBJS-READ-RANGE ( loc digest text-u offset u sink-xt context store work --
status )` checks the record's header, that it names the digest and length
the caller expects, then delivers the requested bytes chunk by chunk, each
chunk checked against its CRC. The sink has the contract

```forth
( logical-offset payload-a payload-u context -- status )
```

with the logical offset of the delivered bytes in the text. A missing file,
a file too short for the record and any failed check answer
`PERSIST-S-CORRUPT`. The chunk CRCs give a read the protection the segment
file's checked records give, and a sink is free to use SHA3.
`OBJS-VERIFY ( loc digest text-u store work -- status )` reads the whole
text and also checks its SHA3-256.

A read of a delta record rebuilds its text first. It follows the bases
back, each a record before the one that names it, to a whole record, then
applies the deltas forward. Each step checks the base's length and digest
against what the delta names and holds the base, the payload and the
result; the rebuilt text's SHA3-256 must be the digest the caller expects,
and the read then serves it from memory. The memory is allocated for the
read and sized by the texts it rebuilds, never a fixed buffer, and
`OBJS-REBUILD-PEAK@ ( work -- bytes )` gives the most the last rebuild held
at once. A copy of a delta record, as a reclaim makes, writes the rebuilt
text as a whole record.

`OBJS-FILE-BYTES ( kind id store work -- bytes status )` and
`OBJS-FILE-READ ( kind id offset a u store work -- status )` give a file
as it lies on the volume, for a caller that inspects or exports the files
whole: a loose text's, kind `OBJS-LOOSE` with the address of its digest, or
a pack's, kind `OBJS-PACKED` with its sequence number. `OBJS-LOOSE-NAME$`
and `OBJS-PACK-NAME$` build their names in a workspace.
`OBJS-PACK-RECORD@ ( seq offset digest store work -- text-u record-u
status )` reads the header of the record at an offset of a pack, checked
by its own CRC, and gives its digest and lengths without reading the
text. A caller that walks a pack from offset zero by record lengths, up
to the length its index records, visits each record, as a reclaim does
that copies the texts it still names out of a pack before the pack goes.

## Temporary packs

A packing run writes a new pack under the name `tmp-<seq>` in the packs
folder and publishes it once every record is in place:

```forth
( seq size store work -- status )                     OBJS-PACK-TMP-CREATE
( text-u digest source-xt context seq offset loc store work -- status )
                                                      OBJS-PUT-PACKED-TMP
( desc text-u digest seq offset loc store work -- status ) OBJS-PUT-DELTA
( tmp-seq seq bytes store work -- status )            OBJS-PACK-PUBLISH
```

`OBJS-PACK-TMP-CREATE` claims space as `OBJS-PACK-CREATE` does, and
`OBJS-PUT-PACKED-TMP` writes a whole record into the temporary pack.
`OBJS-PUT-DELTA` writes a delta record that an `OBJS-DELTA-DESC-SIZE`
descriptor describes: the base record's offset, text length and digest
(`OBJS-DD.BASE-OFFSET`, `OBJS-DD.BASE-U`, `OBJS-DD.BASE-DIGEST`) and the
payload in memory (`OBJS-DD.PAYLOAD-A`, `OBJS-DD.PAYLOAD-U`). The base must
lie before the record; the caller has checked that the payload rebuilds the
text, which every read checks again by its digest. `OBJS-PACK-PUBLISH` cuts
the temporary pack `tmp-<tmp-seq>` to the bytes written, syncs it, renames
it to `pack-<seq>` and syncs the volume; the records' locations then name
pack `seq`. A caller takes `seq` when it publishes and commits it at once,
so the name cannot be one its index already holds, while the temporary name
can stay the same from run to run. The open sweep removes a temporary pack
a crash leaves, and a published one no committed index names.

A packing run starts only with a pack's size free, by the free bytes
`OBJS-VOLUME-ROOM` gives.

## Removal and listing

`OBJS-UNLINK-LOOSE`, `OBJS-UNLINK-PACK` and `OBJS-UNLINK-TMP` remove a
file; one that is already gone counts as removed, so a removal interrupted
anywhere can simply run again. `OBJS-BARRIER` makes the volume's completed
changes durable.

`OBJS-LIST ( folder position entries capacity store work -- count status )`
fills a caller's array of `OBJS-ENTRY-SIZE` entries with at most `capacity`
names of one folder, from the `position`-th on. Each entry names its kind,
`OBJS-E-LOOSE` with its digest, `OBJS-E-PACK` or `OBJS-E-TMP` with its
sequence number, or `OBJS-E-FOREIGN` for any other name or anything that is
not a plain file. A count below the capacity ends the listing. A caller's
open sweep lists in batches, removes the leftovers its index does not hold,
and takes the next batch from the position past the batch less the entries
it removed; a foreign name fails its open.

## Faults, failures and space

A write that fails removes the temporary file or the new pack it began, and
a failed append gives back the bytes it added to a pack. A volume without
room answers `PERSIST-S-NO-SPACE`, which tells the caller that freeing
space may let a retry succeed; a CRC table the heap refuses answers
`PERSIST-S-CAPACITY`.
`OBJS-FAULT-HOOK! ( xt context store -- status )` installs a hook with
PSTORE's fault contract, `( point ordinal context -- status )`, which runs
after a record is written (`OBJS-FAULT-TEXT-WRITTEN`), after it is synced
(`OBJS-FAULT-TEXT-SYNCED`), after a loose file is renamed
(`OBJS-FAULT-RENAMED`), after a pack is created (`OBJS-FAULT-PACK-CREATED`)
and after a file is removed (`OBJS-FAULT-REMOVED`). A failing hook stops
the operation there and leaves the volume as a crash at that step would,
which is how the callers' recovery tests reproduce each crash point.

## Workspaces

The descriptor (`OBJS-SIZE`) holds the volume, the two folder paths, the
policy and the fault hook. Each operation borrows one `OBJS-WORK-SIZE`
workspace, initialized once with `OBJS-WORK-INIT`, which holds a 32 KiB
transfer buffer, the paths and names it composes and the open file. There
is no module state, so stores and workspaces interleave freely; a busy
workspace refuses a second operation.

## Tests

`local_testing/test_persistence_object_store.py` runs
`local_testing/persist-objs-test.f` in a linked guest. On a RAM volume it
writes, reads, copies and removes loose and packed texts, reads ranges
across chunk boundaries, refuses a wrong digest, a failing source and a
record that does not fit its pack, reads a pack's records in order by
their headers, finds a changed byte in the text, a
chunk CRC and the header, reads a missing text as corrupt, stops at each
injected crash point with the expected leftovers, and lists both folders
whole and in batches, and gives a bound store a new policy while refusing
a zero pack size for packed texts. On the MP64FS boot volume it checks the
policy (no loose texts), the room its STATFS gives, that only the packs
folder is made, that a pack has its whole size from its creation and grows
to a larger one, and that a text longer than the cut size fits a pack sized
to it.

Delta records have their own phase. A delta of a changed 80 KB text costs
under 2,000 bytes and rebuilds it exactly, and fails at any other length;
the same text costs a copy, an unrelated one more than itself, and a copy
past the base, an insert past the delta and an unknown instruction each
fail. A temporary pack takes a whole text and two deltas in a chain,
refuses a base that does not lie before its delta, and once published reads
each version back whole and by range, verifies it, refuses another digest,
walks the delta records by their headers, and copies one as a whole
record. A 2 KB version rebuilds in memory under three times its size and
under a twentieth of what the 80 KB one held, and a changed payload byte
fails its version and the one built on it.

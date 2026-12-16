<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Immutable family emission

`akashic/tui/rich-terminal/shell-family-emit.f` provides
`RTE-FAMILY-BATCH-EMIT ( admitted-immutable-batch shell -- status )`.

The caller first obtains successful `RTE-FAMILY-BATCH-PREFLIGHT` for the same
immutable, caller-owned batch and begins a complete retained replacement.
The batch, its catalog, every family plan, item bank, text/sample bank and
glyph reference bank must remain unchanged throughout capture. The helper
does not allocate storage or open, begin, seal, cancel or publish a transaction.

Before writing private scratch, it proves the complete source graph is
disjoint from its module, the neutral family validators, both facades and the
provider's storage. It repeats bounded catalog membership validation before
the first provider call. This check is not a substitute for aggregate semantic
and quota admission.

Every catalog region is defined exactly once. Families then emit in their
supplied admitted order: the CONTROL prefix keeps its hierarchy and IDs,
SERIES precedes instruments that reference it, and ordinary object IDs remain
monotone. The helper never invents or reorders geometry. PANE uses the shell
facade; CONTROL, INSTRUMENT, STATIC and SERIES use their ordinary base-facade
writers. GLYPH-RUN creates a temporary descriptor from the catalog owner,
plan region, exact item fields and dense text reference. The provider owns
the copied representation before the call returns.

On success the caller still owns an open capture. On any non-OK result it
must cancel the whole candidate, even when a prefix was already captured.
There is no implicit retry, and no fallback to the base projection, after emission begins. Emission
callback throws become `RTE-S-INVALID`; ordinary non-OK statuses are preserved. Temporary
borrowed pointers and the glyph descriptor are cleared on success and failure.
Early authority refusal changes neither borrowed data nor private scratch.

The companion `RTE-FAMILY-EMIT-STORAGE-DISJOINT? ( address bytes -- flag )`
allows composition to exclude the emitter's private storage from its own
banks before construction.

## DELTA between two batches

`RTE-FAMILY-BATCH-DELTA-EMIT ( pending-batch active-batch shell -- status )`
sends a retained DELTA between two batches of the same shape. The caller has
given every pending item the identity of the active item in the same place
and begun a retained DELTA. Both batches carry the same families in order,
kind and region, and catalogs that name the same surface, in which a region
both hold is the same row. A region only the catalog on screen holds is
dropped, and one only the pending catalog holds is defined, as described
below. A changed control, status field, pane or
glyph run is replaced; a glyph family may end with new runs, which are
defined. Instruments, series and taskbar controls have no DELTA replacement,
so they must be unchanged. Records compare exactly except where their text,
units or samples live, which compare by content. When nothing changed, the
first pane or glyph run is replaced with itself so the commit still carries
one operation. As with complete emission, any non-OK result requires
cancelling the whole capture.

`RTE-FAMILY-ITEM-SAME? ( pending active kind -- flag )` is that record
comparison for one item.

Both batches are checked with `RTE-FAMILY-BATCH-VALID?` first. The internal
peer `_RTE-FAMILY-BATCH-DELTA-EMIT-PROVED ( pending-batch active-batch shell
known-xt -- status )` leaves out only those two checks, for a caller that
proved both batches and has not written them since; the shell sidecar uses
it for its parts, each checked once when built.

Its `known-xt ( entry -- list-a n known? )`, or 0, says what the caller's
own comparison already found. The emitter calls it once for each family of
the pending batch, in order. For a family it knows, it gives the items that
changed, each an index doubled with the low bit set for an item to define,
in ascending order, and the emitter replaces or defines those items without
comparing any; only a keyed family, below, defines items. For an instrument
or series family, which has no DELTA replacement, it gives none. A glyph family is never known, an index
out of order or past the family refuses the DELTA, and `known-xt` may throw,
which refuses it too. `known? = false` leaves the family to be compared.
With the shadow check on (`frame-shadow.f`), a known family is compared as
well, and each item counts as a comparison of the shell-delta stage, an item
whose comparison disagrees with the list as a difference named by its
identity.

A caller whose comparison paired controls by identity names the leading
families of controls it paired as keyed, and the controls on screen that
went, by identity, with `_RTE-FAMILY-DELTA-KEYED! ( keyed-pending
keyed-active drops-a drops-n -- )` before the proved emission, which clears
them. Controls may come and go among the keyed families, so the two batches
may hold different numbers of them, and only the families after them pair
in place. Before it sends anything, the emitter proves that each of those
pairs has the same kind and region, so a region only one catalog holds can
belong only to a keyed family. It drops the controls that went first, so
the room they held is free for the controls defined after them, then the
regions only the catalog on screen holds, then defines the regions only the
pending catalog holds, and then defines and replaces each keyed family's
known controls. Desk's shell defines and drops the modal regions of the
applications' prompts and dialogs this way. With the shadow check on, each control
of a keyed family is found by its identity among the keyed families on
screen and must be replaced exactly when it differs, or defined when none
is found; each keyed control on screen must be among the pending ones or
among the drops, not both. Desk's shell keys the applications' controls,
which its screen producer's comparison paired
([SHELL-SCREEN-PRODUCER](SHELL-SCREEN-PRODUCER.md)).

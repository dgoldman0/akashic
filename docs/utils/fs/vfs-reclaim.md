<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Freeing space for a save

`utils/fs/vfs-reclaim.f` lets the owners of a volume's files give space
back when a save on the volume fails for want of room. The Library is such
an owner: it can delete its oldest kept revisions. A save that failed runs
again once an owner has freed something, and fails as before once none
can.

## Hooks

An owner keeps a record of `VFS-RECLAIM-HOOK-SIZE` bytes for each volume it
serves and registers it:

```forth
VFS-RECLAIM-REGISTER    ( hook xt context vfs -- )
VFS-RECLAIM-UNREGISTER  ( hook -- )
```

The record stays the owner's and must stay in place until it unregisters
it, which it does before it lets the record or the context go. A hook
registered again moves to the end of the list. The hook runs as

```forth
( context -- freed status )
```

where `freed` counts the bytes it gave back and `status` is zero when it
ran. A hook that is busy with work of its own, or that would itself need
the volume to reclaim, answers zero bytes.

## Reclaiming

```forth
VFS-RECLAIM         ( vfs -- freed? )
VFS-RECLAIM-NOSPC?  ( count vfs -- flag )
```

`VFS-RECLAIM` runs the volume's hooks in turn until one frees bytes, and
answers whether one did. A hook that throws or fails frees nothing. Hooks
do not nest: while a reclaim runs, a save a hook makes that fails for want
of room is offered no reclaim of its own.

A save that fails with `VFS-E-NOSPC` can ask for a reclaim directly. A save
whose status does not say why it failed reads `VFS-NOSPC-COUNT@` before it
starts and asks `VFS-RECLAIM-NOSPC?`, which answers whether the volume
refused a write since. The saves that retry this way are the checked
replacement (`VREPL-REPLACE`), `VFS-COPY` when its failure left nothing at
the destination, the Agent's conversation store, and Streams' repository
calls through its owner boundary. The Library runs its own saves again
after freeing its own space, and offers that space to the other owners
through its hook.

<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# akashic-later-root — Modules a component loads after the boot

`akashic/utils/later-root.f` lets a component keep part of its code out of
the boot and load it the first time it is used. Such a module is a later
root: Desk's Bluesky account part
([desk.md](../tui/applets/desk/desk.md#the-bluesky-account)) is one, and
Streams' Bluesky destination
([post-destination.md](../tui/applets/streams/post-destination.md)) another.
A system where nobody signs in or posts then never compiles either.

```forth
REQUIRE utils/later-root.f
```

`PROVIDED akashic-later-root`

## Declaring one

A component declares each of its later roots in its own module, by the
module's path from the module source's root:

```forth
LATER-ROOT _DESK-ACCOUNT-ROOT /tui/applets/desk/desk-account.f
```

`LATER-ROOT ( "name" "path" -- )` defines `NAME ( -- later )`, which the
component hands to the words below. The path begins with `/`, since the
component loads the module long after any load of its own has ended, from
whatever directory the module source then has.

The image tool reads the same line (`toolchain/image/closure.py`'s
`later_roots`). An image whose boot loads the declaring module carries the
later root and every module it needs beyond the boot's on its system
volume, beside the boot's modules and in their form, token forms included,
since the boot that records token forms loads the later roots last; the
boot itself loads none of them. A later root's own closure may declare
later roots of its own, which the image carries the same way. A boot volume
holds only what its boot loads, so an image without the system volume
carries no later root, and the module source then does not find it. No
image tool code names a component's later root.

## Loading one

```forth
LATER-PATH$     ( later -- a u )   \ the path, from the root
LATER-CARRIED?  ( later -- flag )  \ whether the module source finds it
LATER-LOAD      ( later -- ior )   \ load it as a boot's REQUIRE does
```

`LATER-CARRIED?` asks the selected module source for the module as KDOS's
loader would (MegaPad's `docs/module-source-contract.md`): while
`MODULE-TOKENS` is set, its token form first, the path with a `t` added,
then the path itself. The source's current directory is left as it was. A
component asks before it loads, so that it can say the part is not in this
system instead of trying.

`LATER-LOAD` loads the module through KDOS's module loader, which reads its
token form when the system has one. It answers 0 once the loader returned,
nonzero for what the load threw, which the loader has rolled back, and -1
when no memory is left to ask. A module the source does not find is
reported by the loader and loads nothing, and a module already loaded loads
nothing again, so a component tells whether its part is there by what the
part does as it loads, such as registering a record of its entries, rather
than by the answer.

Module loading is core-0 work, as `REQUIRE` is. A component that loads a
part in answer to a person usually gives a notice first and loads on its
next tick, once the notice is painted, as Desk does for its account part.

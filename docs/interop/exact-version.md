<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Exact versions in operation values

```forth
REQUIRE interop/exact-version.f
```

An operation's value names one exact version of a resource by three
fields: `resource`, a semantic reference ([resource.f](../../akashic/interop/resource.f));
`domain_revision`, a positive integer; and `content_digest`, the SHA3-256
digest of the version's content as 64 lowercase hexadecimal digits. Owners
and their consumers name these fields through one module, so the form is
defined once:

| Word | Key |
|---|---|
| `XVER-RESOURCE$` | `resource` |
| `XVER-REVISION$` | `domain_revision` |
| `XVER-DIGEST$` | `content_digest` |
| `XVER-CONTENT$` | `content` |
| `XVER-TITLE$` | `title` |
| `XVER-LINEAGE$` | `lineage` |

`XVER-DIGEST-HEX? ( a u -- flag )` says whether a text is such a digest, and
`XVER-DIGEST@ ( a u digest -- flag )` reads one into its 32 bytes at DIGEST,
leaving DIGEST as it was and answering false for any other text. Library
reads the digests its operations take with it, and Streams the digest of a
version a person sends ([streams.md](../tui/applets/streams/streams.md#posting)).

Two capability flags ([capability.f](../../akashic/interop/capability.f))
declare the form. `CAP-F-EXACT-READ` marks an operation whose result names
the exact version it read and gives that version's text under `content`,
and its title under `title` when it has one: a read an Agent's run can
cite. `CAP-F-LINEAGE` marks one whose map input takes, under `lineage`, a
list of the exact versions its `content` derives from, which an Agent's
run fills from the reads its content cites
([citations.md](../tui/applets/agent/citations.md)). Library's
`library.document.read` carries the first and `library.document.create`
the second ([library.md](../tui/applets/library/library.md#public-capability-surface)).
A flag grants nothing: the Practice's policy still decides who may call
the operation.

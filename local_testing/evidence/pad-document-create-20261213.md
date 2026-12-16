<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Pad's create (2026-12-13)

Release plan Part 6's slice P6.14 adds `pad.document.create`, the reviewed
Pad operation of decision C2 (b) of the sample configurations' design: it
writes a new file into a bound writable place, never over one, and opens
it, and any Practice may grant it.

## What it does

Pad publishes `pad.document.create`, a command whose effects are mutate
and persist, over `{ resource, content }`, answering the file's locator. Pad
binds the locator for writing in its place (`PLACE-BIND-WRITE`), which a
place Pad may only read refuses, and publishes the text through
`VFS-PUBLISH-NEW`: a stage beside the file, written, synced, and renamed into
place by a rename that refuses to replace, so the file is either absent or
whole, and never written over another. It then opens the file as Pad's
active document. A file already there answers `STALE-REVISION`, since the
request expects none; a folder that does not exist and a place of no set
of Pad's answer `NOT-FOUND`; a place Pad may only read answers `DENIED`; text
that is not UTF-8 answers `INVALID`. The Agent's run asks the person to
review the exact name and text before anything is written, as it does for
every operation that changes what a person keeps.

No shipped configuration grants the operation: Everyday, Study and
Publishing withhold it, and the Workshop's file, when it is written, is to
grant it. A test description grants it instead
(`local_testing/test_pad_document_create.py`): a Desk over a Practice that
binds two writable folders of the boot volume, workspace and notes, lets
Pad write them, opens Pad as its entry lens, and grants the operation
under Practice assist narrowed by its resource to workspace, with the
result bound "locator". Desk's authority service compiles the run's facet;
it binds the operation to Pad's live instance, with its effects and its
scope, which allows a new file in workspace and refuses one in notes, one
in the documents place and one whose path climbs out of workspace. A
request the scope allows then goes to Pad's handler, which writes the
file, opens it and answers its locator; the same request again is refused
as stale, and the file keeps its text. The suite calls the handler itself,
after the facet's scope, so it uses neither the Agent's gateway nor its
review, which another slice was moving while this one was built.

## Checks while the slice was built

Slot 1 held another session's closing run, so the narrow suites ran under
plain pytest in slot 2.

| Check | Result |
|---|---|
| The Pad contracts profile, with the create's answers and its descriptor | 332 checks, passed |
| The new suite, a Desk over the test description | passed; with one expectation changed, it fails at that check alone |
| Seven suites: the Agent's applet capabilities, the Pad contracts, the new suite, the functional ledger, the refactor inventory, the checker ratchet and packaging | 189 passed in 376.1 s |
| The new suite, the Pad contracts and the Agent's applet capabilities again on the shared call path's tree, whose facets carry an approved-commit flag | passed |

The functional ledger lists `pad.document.create` among Pad's capabilities,
and the Agent's applet capability profile counts four. The language
checker's definitions grow by six, every one inferred, and no count of its
findings moves. The refactor inventory gains Pad's require of the new-file
publication: 2,984 edges on the shared call path's tree.

## Closing checks

The slice shared P6.11's closing runs, recorded in
[library-pdf-captures-20261213.md](library-pdf-captures-20261213.md): the
new Pad suite passed in the first, 20261213-171016.483-0f6a, in 39.4 s,
alone, as a unit with no peak on record; the second,
20261213-190649.229-bbfd, ran every unit whose inputs had changed since a
pass, 211 units, all passing but test_live_net, which skipped.


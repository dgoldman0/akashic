<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# The Agent's citations

An Agent's run cites what its tools read, and nothing else. The runtime
keeps a ledger of the exact reads each run received, numbers them as they
arrive, and resolves every citation in the model's text against that
ledger alone, so a citation's resource, revision and page come from a read
the run made, never from the words the model wrote. The same ledger fills
the lineage of a document the run saves, so a summary records exactly the
versions it cites. `akashic/tui/applets/agent/citations.f` (`ACITE-`)
holds the ledger and the rules; the runtime (`runtime.f`) and the tool
gateway (`tool-gateway.f`) apply them.

## A run's sources

A source is a read whose result names one exact version of a resource and
gives that version's text. A capability makes its reads sources by
carrying the flag `CAP-F-EXACT-READ` and observing alone, with no other
effect; its result is a map in the form
[exact-version.md](../../../interop/exact-version.md) defines: `resource`,
`domain_revision`, `content_digest`, `content` and, when the version has
one, `title`. Library's `library.document.read` is such a read, of a
managed document or of a capture, a PDF's text included
([library.md](../library/library.md#public-capability-surface)). A read
that names no exact version, such as File Explorer's
`fexplorer.file.text`, whose files have no revisions, is no source.

When a source's call completes, the runtime records it as the run's next
source, numbered from 1 in the order results come back, and hands the
model the result inside a wrapper that names the number:

```json
{"source":1,"result":{"collection":"...","resource":"akashic:resource:...","domain_revision":1,"title":"moons.md", ...}}
```

The wrapper reaches the provider and the run's model context alike, so
every provider shows the model the same number, and the transcript's tool
card shows it to the person. The owner's result stays whole inside it. The
delegated call measured the result's compact JSON and charged it to the
run's disclosure ([delegated-call.md](../../../interop/delegated-call.md));
the runtime charges the wrapper's own bytes, `{"source":N,"result":` and
the closing brace, 21 bytes and the number's digits, so the run discloses
exactly what the model receives. A run without room for those bytes, or
without memory to record the source, delivers the result as it is, and it
is no source. A refused read records nothing.

The ledger keeps what a citation names and none of the text: the
resource, its domain revision and content digest, its title, the text's
length, and the label of each page the text marks with a page line,
`[page LABEL]` ([page-line.md](../../../media/page-line.md)). Each run
starts with an empty ledger: a later run's model does not see an earlier
run's tool results, so their numbers would name nothing it read.
`ARUNTIME-CITATIONS ( runtime -- ledger )` gives the ledger of the current
or last run.

## How the model cites

The standing instructions ([instructions.f](../../../../akashic/tui/applets/agent/instructions.f))
tell the model that a tool result with a source number is a document it
read, to be cited where its answer draws on it as `[N]`, or as
`[N, p. LABEL]` for the page its text marks with the line `[page LABEL]`.
A citation is `[`, one to nine digits and `]`, or `[`, the digits, `, p.`,
an optional space, a label and `]`; the label holds at least one byte and
no `]` or line end, so a page whose label holds `]` cannot be cited. Other
bracketed text is not a citation.

A citation resolves to the source with its number, and for a page, only
when that source's text marks a page with its label. It names nothing the
run read when no source has its number, or when its source marks no such
page.

## The SOURCES card

When a reply completes, the runtime scans its text and, when it cites
anything, appends a card after the run's other messages: a system message
flagged `AMSG-F-CITATIONS`, which the Agent's transcript heads SOURCES. It
holds a line for each distinct citation, in the order it first appears:

```text
[1] moons.md, revision 1: akashic:resource:6f0c...
[2, p. 2] sample.pdf, revision 1, page 2: akashic:resource:a41b...
[3] names no source this run read
[2, p. 9] sample.pdf, revision 1, marks no page 9
```

A resolved citation names its source's title, its domain revision, the
page, and the resource's identity, the resource text before its query,
since the query of an Akashic resource reference asks for a revision the
line already states. The card is an ordinary message of the conversation:
the transcript's canonical card list shows it, in CELL and on a rich
terminal alike, and the conversation store keeps it with the transcript.
A reply that cites nothing gets no card, and a card that memory cannot
hold fails the run.

## A summary saved with its lineage

An operation whose capability carries `CAP-F-LINEAGE` takes, under
`lineage`, the exact versions its `content` derives from; Library's
`library.document.create` is one. The tool gateway shows such a tool
without its lineage operand, in a copy of its schema less that field, made
as a scope's reduced schema is made (`CS-WITHOUT`,
[capability-facet.md](../../../interop/capability-facet.md)), and adds to
its description that the run fills the lineage with the exact sources the
content cites. A model that names a lineage itself is refused
as its input is read, since the schema it is shown has no such field.

When the model calls the tool, the gateway resolves the content's
citations against the run's ledger and fills `lineage` with each cited
version once, in the order first cited, each a map of `resource`,
`domain_revision` and `content_digest` copied from the source
(`ACITE-LINEAGE`). The filled arguments then go the shared path's way
([delegated-call.md](../../../interop/delegated-call.md)): the scope fills
its operands, the arguments are sealed, and the person's review shows the
lineage among them before the one commit. Library checks that it holds
each cited version and records each as a derived-from fact. Content that
cites nothing goes without a lineage.

Content that cites anything the run did not read is refused before the
request is made: no review opens, nothing is written, the model reads the
invalid status, and the transcript says which citation failed, as in "The
content cites [3], which names no source this run read." A saved summary
therefore never cites a source its lineage does not name.

## Words

| Word | Stack | Description |
|---|---|---|
| `ACITE-NEW` / `ACITE-FREE` | `( -- ledger ior )` / `( ledger -- )` | Make or free a ledger |
| `ACITE-CLEAR` | `( ledger -- )` | Forget every source |
| `ACITE-N` | `( ledger -- n )` | The sources recorded |
| `ACITE-SOURCE` | `( n ledger -- source \| 0 )` | Source N, from 1 |
| `ACITE-READ?` | `( value cap -- flag )` | Whether a completed call's result is a source |
| `ACITE-RECORD` | `( value ledger -- n \| 0 )` | Record a source; its number, or 0 |
| `ACITE-WRAP` / `ACITE-WRAP-BYTES` | `( n result wrapper -- ior )` / `( n -- u )` | The wrapper, borrowing the result, and the bytes it adds |
| `ACITE-SCAN` | `( a u -- a' u' found? )` | The next citation in a text |
| `ACITE-RESOLVE` | `( number label-a label-u ledger -- source reason )` | The source a citation names, or why none |
| `ACITE-CARD` | `( text-a text-u ledger -- a u ior )` | The SOURCES card's lines, a block the caller frees |
| `ACITE-LINEAGE` | `( text-a text-u list ledger -- status )` | The exact versions a text cites, as a lineage |
| `ACITE-REFUSAL$` | `( ledger -- a u )` | Why the last lineage was refused |

A source's facts read with `ACITES-REVISION`, `ACITES-BYTES`,
`ACITES-DIGEST$`, `ACITES-RESOURCE$`, `ACITES-TITLE$`, `ACITES-PAGES$` and
`ACITES-PAGE?`. Only memory bounds a ledger: its table doubles as it
fills, and each source is one allocation of its own size.

## What is not cited yet

A scheduled run's document reaches its model as a turn's reference, not as
a tool result, so it carries no source number and a scheduled run's reply
cites nothing it can resolve. File Explorer's file reads name a path and
no revision, so they are no sources.

## Qualification

`local_testing/test_agent_citations.py` runs the runtime over the scripted
provider, Library's resident and a real store on a RAM volume, with a
run's authority compiled as Study's policy compiles it: query and read
within the corpus and summaries collections, and create within summaries
after review. It checks a cited reply over two real reads, a PDF capture's
page among them, with the source numbers the model received and the
disclosure they cost; the corpus listing its captures, a listing being no
source; citations of a source and of a page the run never read; a read naming another collection refused by the scope, which leaves
nothing to cite; a reply with no citations; a summary whose review shows
its lineage filled with the exact versions its content cites, which
commits once and records two derived-from facts; content citing an unread
source refused before review; the create shown without its lineage, which
a model cannot supply; and a run's sources being its own.
`test_agent_transcript_follows.py` checks the SOURCES card in the
transcript's card list.

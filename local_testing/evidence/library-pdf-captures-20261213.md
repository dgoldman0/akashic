<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# A PDF's text in Library (2026-12-13)

Release plan Part 6's slice P6.11 lets Library hold a PDF's text as a
capture whose origin is the PDF file, as decision C4 (a) of the sample
configurations' design gives it, so a Practice's corpus over a folder of
sources holds its PDFs and a citation can name an exact capture revision
and a page.

## What a text capture is

Library's model had one kind of capture of a file: a snapshot of its bytes,
whose receipt requires the content's digest to equal the origin's and the
origin's size to equal the content's. A PDF's text is neither, so the model
gains a second kind. A VFS origin may now carry one flag, `LIB-VFS-F-TEXT`:
the capture holds the text of the file the locator names, read by Akashic's
document reader, while the locator's size and digest stay the file's bytes.
Its receipt names the method `LIB-IMPORT-VFS-TEXT` and the contract
`org.akashic.library.vfs-document-text.v1`, the text as
`media/document-text.f` gives it, and only a snapshot's receipt keeps the
rule that the content's digest is the file's. `LIB-VFS-METHOD` and
`LIB-VFS-CONTRACT$` derive the method and contract from the origin, so the
receipt's builder and its check read them from one place.

## The realize word

Library's realize word reads each file of a seed whole, as before. When the
file's first bytes say PDF (`media/kind.f`, the rule File Explorer uses),
it reads the text with `DOC-TEXT-EACH` over the PDF reader, each page's start
a line `[page LABEL]`, into a block that doubles as it fills, and imports
that text as plain text titled with the file's name, its origin the PDF
flagged as its text. A PDF that needs a password, one the reader cannot
read and one that gives no text are refused, each with why. Every other
file is imported as before, so a text file beside a PDF is still a snapshot
of its bytes.

`DOC-TEXT-EACH` now runs its reading under `CATCH`: a throw from the
caller's word closes the document and gives its memory back before it goes
on to the caller. Library is its second caller after File Explorer.

## What it costs

The realize suite's machine, MegaPad's native simulator over a RAM volume,
measured one realize call over a seed naming a PDF, and one over a text
file holding the same text, each on a fresh store (Library's whole store
check each call grows with the store). The PDFs repeat the PDF layout
suite's page of every block kind, about 523 bytes of text a page:

| Pages | PDF bytes | Text bytes | Realize over the PDF, steps | Over its text, steps | Reading the PDF, steps |
|---:|---:|---:|---:|---:|---:|
| 1 | 3,338 | 520 | 124,665,598 | 122,761,290 | 1,904,308 |
| 4 | 5,303 | 2,086 | 137,055,793 | 132,042,733 | 5,013,060 |
| 16 | 13,165 | 8,357 | 185,193,474 | 167,636,318 | 17,557,156 |
| 64 | 44,605 | 33,461 | 384,403,192 | 315,331,641 | 69,071,551 |
| sample.pdf, 3 | 13,295 | 822 | 128,671,525 | 125,530,965 | 3,140,560 |

So a page costs about 4.1 million guest steps to import as a capture, of
which about 1.1 million read the PDF and about 3.1 million import the
page's text into Library; a realize call costs some 120 million steps
whatever it imports, for the store and the collection. On the host a page
took about 0.04 s beside other work.

Enrolling the development Practice with a collection, corpus, seeded from a
folder of the documents place, on a fresh 64 MiB user volume, with
Daybook's, Streams' and Library's realize modules:

| The seed folder | Guest steps | Wall time |
|---|---:|---:|
| welcome.txt alone | 447,354,016 | 9.8 s |
| sample.pdf alone | 464,209,912 | 10.1 s |
| sample.pdf and welcome.txt | 584,656,233 | 10.3 s |
| the three sample PDFs, 9 pages | 741,815,457 | 10.8 s |

The PDF's own reading is small beside each capture's import, some 120 to
140 million steps a file, so a corpus costs its enrollment by its number of
files more than by their pages. The wall times were taken beside other
work on the machine and are not timing figures.

The enrollment boot now loads Akashic's PDF reader with Library's realize
word: 177 modules where Everyday's enrollment image held 143. Everyday's
enrollment, which imports no PDF, took 446,740,672 steps against
446,052,193 before, 0.15 percent more. The 34 modules did not fit the
enrollment image's fixed 4 MiB, so the enrollment boot's volume is now
sized from what it holds (`toolchain/image/enroll.py`): KDOS, the autoexec
and the closure's sources, which bound what the linked chunks take once
comments go, each file rounded up to whole sectors, with MP64FS's own
sectors; and, when the home lies on that volume, 1 MiB for it, four times
the 253 KB a Practice that binds a Library collection writes there. With
the user volume, Everyday's enrollment boot gets 12,441 sectors, 6.1 MiB,
of which its files take about 8,230. The step counts above were measured
with a fixed 8 MiB volume, which they do not depend on.

The PDF reader's working memory comes from the heap through a memory
source. Library's realize word, the media widget and Desk's rich path had
each adapted ALLOCATE and FREE to one in the same two lines;
`MSRC-HEAP-INIT` now does it once, and each of the three keeps its own
record, so what one holds counts apart, as the rich path's own accounting
of Desk's source needs. The word has a module of its own,
`utils/memory-source-heap.f`: `memory-source.f` names no allocator, since
the rich engine's static checks load it where KDOS's heap is not, and a
first try that put the word there failed 25 rich-terminal units on the
unknown ALLOCATE (closing run 20261213-171016.483-0f6a).

## Checks while the slice was built

Slot 1 held another session's closing run, so the narrow suites ran under
plain pytest in slot 2.

| Check | Result |
|---|---|
| The realize suite, with a PDF beside a text file, a PDF that cannot be read and a locked one; and the document values suite, with a text capture's receipt, the same origin unflagged refused, and an unknown flag | 11 passed |
| The document text suite, with a caller's word that throws partway, and the realize suite again | 15 passed; the throwing case fails with the reading run outside `CATCH`, as it was |
| Ten suites: Library's model, metadata, document values and query L12 suites, the realize suite, the document text suite, the store checks, the refactor inventory, the checker ratchet and the image configuration suite | 72 passed in 504.9 s |
| On the shared call path's tree, with the enrollment volume sized from its contents and the one heap memory source, and P6.14 beside them: the realize, document text, image configuration and retained UIDL architecture suites, the Pad suites, the Agent's applet capabilities, both ratchets and the functional ledger | 105 passed; the architecture suite's two pins of Desk's memory source now name `MSRC-HEAP-INIT` |
| With the heap source moved into its own module: four of the 25 rich-terminal units the first closing run failed, the retained UIDL architecture, realize, document text and media widget suites, and both ratchets | 236 passed |

The language checker's definitions grow by seven, ten new and three fewer
heap adapters, every one inferred, and no count of its findings moves. The
refactor inventory gains the heap source's module, the realize word's five
requires, the heap source's own and Desk's of it: 796 modules and 2,983
edges on the shared call path's tree.

## Closing checks

P6.11 and P6.14 shared their closing runs, on the shared call path's tree
(Akashic 1791d1a8e) with fantasy-engine af14894, each `run --recorded
--jobs 3 --memory 3.5` with the new Pad suite named. The first,
20261213-171016.483-0f6a, took 401 units in 254 minutes of unit work: 375
passed, test_live_net skipped all its tests as it does without the
network, and 25 rich-terminal units failed on the unknown ALLOCATE above.
With the heap source in its own module, the second,
20261213-190649.229-bbfd, took the 211 units whose inputs had changed
since a pass, in 44.2 minutes, 5,466 s of unit work: all passed but
test_live_net, which skipped. The burrow journey took 504.6 s and its
capstone 677.1 s, each alone, inside their 900 s guards; the L12 scale
suite had passed in the first run in 515.0 s, alone, its inputs unchanged
since.


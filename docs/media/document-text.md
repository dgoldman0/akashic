# akashic-media-document-text — a document's text, a piece at a time

```forth
REQUIRE media/document-text.f
```

`DOC-TEXT-EACH` reads a document ([document.md](document.md)) whole, in
reading order, and gives its text to a word of the caller's a piece at a
time. Each block gives its text, with a blank line between two blocks; the
start of a page, which a PDF's reader puts before each page's blocks, gives
a line of its own, `[page LABEL]`, holding the label the file gives the page
([pdf/labels.f](../pdf/labels.md)), such as `iv`, or its number from 1. A
block's text is the document's words as its reader gives them, a heading's
and a list item's alike, and a block with no text, such as a rule, gives
nothing. So a three-page PDF whose second page holds one paragraph reads:

```
[page 1]

...the first page's blocks...

[page 2]

The paragraph's text.

[page 3]

...
```

The caller decides what the text becomes and how much of it to keep. File
Explorer's `fexplorer.file.text` gathers a PDF's text for the Agent
([fexplorer.md](../tui/applets/fexplorer/fexplorer.md)); Library's import of
a PDF as a capture, with its page labels, is to use the same definition, so
the markers a citation names read the same everywhere.

A document in parts, a PDF a part for each page, is read a part at a time,
and each part's contents are given back once its text is given, so the text
the caller keeps is the only memory that grows with the document. The
document is opened and closed here, its memory from the memory source the
caller passes; the caller owns the media source.

| Word | Stack | Meaning |
|---|---|---|
| `DOC-TEXT-EACH` | `( source reader msrc xt context -- status )` | Read the document READER finds in SOURCE and give its text to XT `( a u context -- ior )`. |

A nonzero ior from XT stops the reading at once and is the answer, so a
caller that keeps a bounded text stops it when the bound is reached.
Otherwise the answer is `DOC-S-OK`, or the document's status: `DOC-S-LOCKED`
for a file that needs a password, `DOC-S-READ` for one that cannot be read,
`DOC-S-MEMORY` when the memory source refuses. Either way the document is
closed and every byte it took is given back. One call runs at a time.

`local_testing/test_document_text.py` checks the text against the document's
own blocks, numbered and labelled pages, a caller's answer that stops the
reading, a locked file and one that is no PDF, and that nothing stays held.

<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# akashic-media-page-line — the line that marks a page's start

```forth
REQUIRE media/page-line.f
```

A document's text, as [document-text.md](document-text.md) gives it,
marks the start of each page with a line of its own, `[page LABEL]`,
holding the label the file gives the page, such as `iv`, or its number
from 1. Library keeps that text as a PDF's capture, and the Agent's
citations name a page by its label
([citations.md](../tui/applets/agent/citations.md)), so the line's form is
defined here once: `document-text.f` writes it, and the Agent reads it.

| Word | Stack | Meaning |
|---|---|---|
| `PAGE-LINE-OPEN$` | `( -- a u )` | `[page ` |
| `PAGE-LINE-CLOSE$` | `( -- a u )` | `]` |
| `PAGE-LINE-LABEL` | `( a u -- label-a label-u flag )` | Whether a line is a page line, and its label |
| `PAGE-LINE-EACH` | `( text-a text-u xt context -- )` | Give XT `( label-a label-u context -- )` each page line's label, in order |
| `PAGE-LINE-HAS?` | `( label-a label-u text-a text-u -- flag )` | Whether a text holds a page line with that label |

A page line begins with `[page `, ends with `]` and holds a label of at
least one byte between them; the label is everything between the two.
Lines end at LF, as `document-text.f` writes them. One call of
`PAGE-LINE-EACH` or `PAGE-LINE-HAS?` runs at a time.

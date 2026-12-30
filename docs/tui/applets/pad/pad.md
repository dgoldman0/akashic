<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Akashic Pad

Akashic Pad is the UIDL-based text editor applet for KDOS and MegaPad-64.
Its implementation lives in `akashic/tui/applets/pad/`; it can run by itself
through `PAD-RUN` or inside Desk through `PAD-ENTRY`.

## Ownership and exact targeting

Pad owns untitled buffers and edit-session state: cursor, selection, scroll,
dirty state, undo/redo, open-buffer search, and editor presentation. It owns
user-directed ordinary VFS open/save/save-as behavior where no semantic owner
exists. When it displays a semantic resource, Pad is a lens: the Daybook,
Library, Streams, or other domain owner retains identity, content/provenance,
revision, and mutation policy. Opening text never transfers that ownership to
Pad or authorizes a private copy to masquerade as the resource.

The active tab and current selection are local UI conveniences. They may be
observed through bounded Pad operations, but no general or Agent-visible
mutation may mean “replace whatever tab is active.” A semantic mutation names
the exact owner/resource and expected domain revision and is dispatched to
that owner; ordinary-file mutation names the exact VFS locator and its sealed
precondition. Pad then reflects or explicitly reloads the result.

Two semantic paths have landed. Daybook's shared document reaches Pad
through a named service (below), at most one tab at a time. Any other
document another component keeps, such as a Library document, reaches Pad by
its qualified locator through Desk's owner directory, one tab each (section
"A document another owner keeps").

## Run And Test

From the Akashic repository:

```bash
python3 local_testing/akashic_tui.py smoke --profile pad
python3 local_testing/akashic_tui.py smoke --profile pad-contracts
python3 local_testing/akashic_tui.py smoke --profile pad-resource-contracts
python3 local_testing/akashic_tui.py smoke --profile desktop-resource
```

The smoke profile builds a bootable MP64FS image from Pad's transitive
`REQUIRE` closure, boots it in the sibling MegaPad checkout, drives real key
events through the guest, and captures terminal text, cells, and PNG output in
`local_testing/out/`.

`local_testing/test_pad_contracts.py` runs the `pad-contracts` profile as a
test with the same limits, so the test selection tool runs it whenever Pad or
a module it loads changes. It writes its captures into the test's temporary
folder instead.

For a shared live machine that a person can watch while another process drives
it, see [`local_testing/README.md`](../../../../local_testing/README.md).

## Features

- Up to 16 open buffers with a dynamic tab strip and per-buffer cursor,
  selection, scroll, dirty, undo, and redo state.
- Gap-buffer text on the heap, bounded only by memory: each open buffer
  takes 4 KiB at first and doubles as its text grows, with a packed line
  index that grows the same way, and gives its text back, wiped, when it
  closes. A file, a shared document or an edit memory cannot hold is
  refused with a warning and the buffer left as it was. A compact
  four-column line-number gutter.
- A cell-accurate software caret that remains visible when Pad is hosted by
  Desk or observed through the shared-session viewer.
- VFS-backed new, open, save, Save As, and Save All operations.
- A semantic shared-Daybook buffer inside Desk, with exact-revision snapshot,
  replace, stale-write refusal, and ordinary-file export.
- Crash-recoverable staged replacement with exact readback, including files
  that shrink and files that grow into fragmented MP64FS extents.
- The sidebar opens on the configured documents place, which is Workspace
  in Workshop. The editor uses the rest of the width until a command shows
  output or you press Ctrl+J. The output pane holds as much as memory allows.
- Clipboard copy, cut, and paste.
- Current-buffer find with wraparound, Find in Open Buffers with dirty and
  untitled-buffer coverage, F3 result navigation, single replacement, go to
  line, and go to file.
- Trusted-local Build & Install from a project manifest, with retained
  evaluator diagnostics and F4 source navigation after a compile failure.
- Word, line, and full-document selection.
- Highlighting by file name: Forth (`.f`, `.fs`, `.fth`, `.4th`) marks
  keywords, comments, strings, and numbers, and Markdown (`.md`,
  `.markdown`) marks headings, inline code, strong and emphasised text, and
  links. Other files are plain text. The editor publishes the same meanings
  as style runs, so a rich terminal shows them through its own theme, and
  CELL draws them in colours from `[pad.theme]`: `keyword-fg`, `comment-fg`,
  `string-fg`, `number-fg`, `heading-fg`, `emphasis-fg`, `strong-fg`,
  `code-fg`, `link-fg`, and `error-fg`.
- Ctrl and a click on a Markdown link opens the file it names, taken from
  the folder of the file that holds the link as
  [link-path.f](../../../utils/fs/link-path.md) resolves it; a plain click
  still places the caret. A link with a scheme, such as `https:`, is not
  followed.
- Dirty-buffer confirmation for close tab, close all, and quit.
- TOML-configurable colors and responsive terminal layout.

## Keyboard

The textarea also supports ordinary cursor movement, Home/End, Page Up/Page
Down, Ctrl+Left/Ctrl+Right word movement, and Shift-modified movement for
selection.

| Key | Action |
|---|---|
| Ctrl+N | New buffer |
| Ctrl+O | Open path |
| Ctrl+S | Save |
| Ctrl+Shift+S | Save As |
| Ctrl+Shift+P | Post a document opened for a destination, after Desk's review |
| Ctrl+W | Close active tab |
| Ctrl+Q | Quit |
| Ctrl+Z / Ctrl+Y | Undo / redo |
| Ctrl+C / Ctrl+X / Ctrl+V | Copy / cut / paste |
| Ctrl+A | Select all |
| Ctrl+D | Select current word |
| Ctrl+L | Select current line, including its line break |
| Ctrl+Shift+K | Delete current line |
| Ctrl+F | Find |
| Ctrl+Shift+F | Find in all open buffers and show a bounded result summary |
| F3 | Move to the next match in the active search scope |
| Ctrl+H | Find and replace |
| Ctrl+G | Go to line |
| Ctrl+P | Go to file |
| Ctrl+E | Ask Desk to inspect the saved file in a compatible applet such as [Control](../control/control.md) |
| Ctrl+Shift+B | Build and install the active saved project manifest |
| F4 | Open the source location from the most recent build failure |
| Ctrl+B | Toggle sidebar |
| Ctrl+J | Toggle output pane |
| Ctrl+PageDown / Ctrl+PageUp | Next / previous tab |
| Tab | Insert spaces to the next four-column tab stop |

## Architecture

```text
pad.f / pad.uidl
  |
  +-- app-shell.f + app-desc.f       lifecycle and host integration
  +-- uidl-tui.f                     menus, splits, status, shortcuts
  +-- explorer.f                     VFS sidebar
  +-- tabs.f                         canonical tab state, paint, input, capture
  +-- textarea.f                     editing, cursor, selection, redraw
  |     +-- gap-buf.f                text storage and line index
  |     +-- undo.f                   per-buffer edit history
  +-- prompt.f                       non-blocking status-row command bar
  +-- app-builder.f                  checked trusted-local build and install
  +-- vfs.f + vfs-mp64fs.f           file I/O and persistence
  |     +-- vfs-replace.f            staged replace and recovery
  +-- resource-registry.f            exact semantic resource references
  +-- lens-binding.f + request-bus.f revision binding and owner dispatch
  +-- clipboard.f + search.f         app-level editing operations
```

Pad's editor is two canonical widgets inside the UIDL `editor-area` region,
each mounted on its own region: the ordinary `TAB` widget on `editor-tabs`, its
header and underline rows, and one shared textarea on `editor-text` below it,
both placed by absolute positioning. UIDL lays them out, gives the textarea
focus and its keys and pointer events, and paints each widget as its revision
moves, so a typed character redraws its row alone and Pad keeps no paint-time
check or key routing of its own. Only Tab is Pad's: while the textarea has
focus it indents rather than moving focus. The tab strip is authored
`focusable=false`, so a click on a tab switches the buffer and leaves the keys
with the textarea. Pad chooses the tab widget's allocation capacity from its
own open-buffer capacity; the widget does not impose a separate terminal or
capture limit. A buffer switch saves the current textarea state, rebinds that
textarea to the new buffer's gap buffer and undo object, and restores cursor
and selection state; each of those changes counts in the textarea's own
revision. The textarea draws its own caret, so its position is part of the
captured cell grid rather than host-terminal state, and it tells Pad when an
event moves the caret, so the status row's line and column change in the same
frame.

The canonical tab widget also exposes a read-only, renderer-neutral
`TABSET`/`TAB` snapshot from the same labels, selection, geometry, and stable
entry identities used by ordinary CELL drawing and input. UIDL-TUI observes
that source at the normal mounted-widget draw boundary. Pad neither publishes
a private terminal scene nor owns retained-renderer storage.

The UIDL-authored output `<textarea>` remains a separate canonical
`TEXT_AREA`; it is not folded into the mounted editor root. A generic observer
therefore sees both ordinary text-area identities, while editor interactions
remain bound to the identity that actually receives and reports the edit.

The status row doubles as a command bar, whose input grows with what is
typed in it. `prompt.f` receives normal shell key
events, so open, Save As, find, replace, and go-to operations remain inside the
main event loop. This is important when Pad is hosted by Desk: no nested
blocking input loop steals terminal ownership from the desktop.

## Search And Build Diagnostics

Ctrl+F searches the active buffer and retains the query, whole, for F3; a
query memory cannot keep is refused with a warning and the last one kept.
Ctrl+Shift+F searches every currently open buffer, including unsaved text and
untitled buffers. It writes every match to the output pane with its buffer
label, one-based line and byte-column, and the whole source line, which the
pane scrolls across when it is long. The pane's text lies in a gap buffer of
Pad's own that grows with what Pad says; an append memory cannot hold is
refused, with every one after it until the next report, and the pane then says
"Not enough memory for all of the output". F3 then
cycles through exact matches across those buffers and wraps to the beginning.
This is deliberately named Find in Open Buffers: it does not imply a recursive
VFS or project-directory search.

Build & Install treats the active saved file as a project manifest and saves
dirty named buffers, then asks the checked trusted-local builder to allow the
install. Desk shows that question with what installing native code means,
Cancel first; the output pane says Pad is waiting for the answer. Once the
answer allows it, Pad's tick builds and installs the project it asked about,
from its own copy of the path; a refusal leaves the output pane saying the
install was cancelled, and closing Pad withdraws a question still waiting. A
compile failure retains the validated manifest source path together with the
evaluator's line, column, token, and throw diagnostics after dictionary
rollback. The output pane shows that location, and F4 opens or focuses its
source buffer and moves the cursor there. A later non-busy build replaces the
retained diagnostic; failures before source validation provide no jump target.

An applet image is MP64 machine code. On a system whose Forth is not compiled
to machine code, as in MegaPad's simulator and its hybrid mode, the builder
refuses before it reads the project, and the output pane says "Nothing was
built: applets are machine code, and this system compiles none."

## File I/O

Pad works in the place set it is given (`CINST-PLACES`,
`docs/utils/fs/places.md`). Its descriptor asks for the documents place to
write and every other place to read (`PLACES-NEED-DOCUMENTS`,
`PLACES-NEED-LIST`), so under Desk the records place, where the applets
keep their own files, is read-only to Pad. A document is a place and a
path in it, and a tab keeps both. A path a person types into the command
bar, to open or to save as, is in the set's documents place, where a
person's documents go; the full form `vfs://<place>/<path>` names another
place of the set. A path Pad holds or derives, a tab's own path for its
saves, a link in a document or a build's diagnostic, stays in the active
document's place. A new untitled document belongs to the documents place
too. When the set declares no documents place, Pad refuses a path with no
place of its own and says "No documents place: name one,
vfs://<place>/<path>", rather than choosing another place. The sidebar
lists the set's places, and `pad.toml` is read whole from the set's origin. For
each read and write Pad binds the document to its volume (`PLACE-BIND`,
`PLACE-BIND-WRITE`) and points its one replacement descriptor there, so a
read-only place refuses a save with "This place is read-only". An open
binds for writing when the place is writable, as each store binds its
file, so recovery can settle a save a crash interrupted before the
document is read.

Pad uses the abstract VFS API rather than KDOS directory internals. It
canonicalizes every path, rejects traversal and reserved replacement names,
and publishes the document through `VREPL-REPLACE` from its gap buffer in
place: the gap moves to the end, which takes no memory, so the text before it
is the whole document and a save needs no second copy of it; the gap returns
to the caret afterwards. A save memory cannot complete says "Not enough memory
to save this document". Recovery runs before an open or save. A save clears dirty state
only when publication succeeded (including the committed-cleanup status); a
failure retains both the editor model and its dirty state.

Opening reads the whole file, at its size, into a new buffer. A file memory
cannot hold, short reads, recovery failures, and unexpected VFS throws are
reported instead of silently truncating the document. A failed open closes the candidate
tab and restores the original active buffer. MP64FS can extend files through a
primary and secondary extent, and staged replacement verifies the exact bytes
before publication.

## A new file, for a Practice

`pad.document.create` is the one Pad operation that writes a file for a
caller other than the person at the keyboard. It takes `{ resource, content
}`: the exact locator of a file that does not exist yet, in a writable place
of Pad's set, and its text, valid UTF-8 and no longer than a string value
holds. Pad writes the text to a stage beside the file and renames the stage
into place with a rename that refuses to replace (`vfs-publish-new.f`), so
the operation never writes over a file, not even one that appears while it
writes, and then opens the file as its active document. The answer is the
file's locator, also when Pad could not open it, since the file is written.
A file already there answers `STALE-REVISION`, the state the request expects
being no file; a folder that does not exist, or a place of no set of Pad's,
answers `NOT-FOUND`; a place Pad may only read answers `DENIED`; text that is
not UTF-8 answers `INVALID`. Each refusal says why and writes nothing.

The operation changes and keeps what it makes (`mutate`, `persist`), so it
reaches a caller only through a Practice's policy, scoped to the places the
Practice binds, and the person reviews the exact name and text before
anything is written. Of the sample configurations, Everyday, Study and
Publishing withhold it, and the Workshop's, when it is written, is to grant
it for the learner's workspace.
`local_testing/test_pad_document_create.py` runs a Desk over a Practice that
grants it, and the Pad contracts profile checks each answer.

## Shared Daybook Resource

Standalone Pad remains the ordinary-file control: an instance with no runtime
endpoint reads and writes VFS paths directly. Inside Desk, Pad discovers the
active Context, resource registry, reentrant request bus, and the
`org.akashic.resource.daybook` service that Daybook's resident exports. That
named service lends the Daybook
owner's neutral `ROFFER`; the session validates and copies its exact RID and
owning pool rather than discovering a global pool service. Daybook remains the
semantic owner. An attached endpoint with a missing or invalid shared service
is treated as broken runtime wiring and blocks the shared resource; it never
silently falls back to writing the owner's file.

Daybook's `Edit Source in Pad` action sends an exact semantic `RREF`. Pad uses
the common `resource-session.f` client to retain the owner, attach the exact
candidate, request `resource.snapshot` through the same bus, and commit the
candidate only when the new shared tab is ready. It retains the copied
reference and binding for the lifetime of the shared tab. At most one such tab
exists. Its active-resource capability returns that semantic reference rather
than exposing the owner's backing path.

Saving the shared tab requests `resource.replace` at the binding's exact
revision and advances the binding only after the owner commits. If another
session commits first, Pad leaves its text dirty and reports exactly
`changed elsewhere; reload before saving`; the rejected write cannot clobber
the newer owner bytes. A successful owner commit remains authoritative even if
Pad cannot advance its local binding afterward: Pad clears the unusable session
and requires a reload instead of claiming that an already-durable write failed.

Pad names no other applet's file. Desk lends, under `org.akashic.fs.held`,
the table of the files that keep the documents it hosts
(`utils/fs/held-files.f`), filled from what each owner says of its own file,
and Pad asks it before it opens or saves a file by its path. Within the
shared Desk runtime, opening the file that keeps the shared document resolves
the current semantic owner snapshot, and the shared tab is named by that file
in its place of Pad's set, so the tab's saves reach the document again. An
ordinary buffer cannot Save As over that file, and a file that keeps a
document Pad has no session for is refused to open or save, since only its
owner writes it. Save As from the shared tab to any other path is an explicit
export and converts that tab back to an ordinary VFS buffer. Other Pad tabs and
their Save All behavior remain independent of a stale shared tab.

`pad-resource-contracts` exercises the retained session, nested bus dispatch,
successful and stale replaces, post-commit local failure, canonical-path
protection, export, cleanup, and direct/blocked mode boundaries. The
`desktop-resource` journey drives the real Daybook Ctrl+O route, closes Daybook
while Pad retains an old session, proves the later Pad save is stale and
non-clobbering, saves an unrelated ordinary file, and relaunches Daybook against
the current Daybook owner, which Daybook's resident keeps while Desk runs. This is a same-activation integration
test; it does not claim a separate two-cold-boot durability result.

## A document another owner keeps

`pad.document.edit`, which Pad declares under the intent `resource.edit`,
opens a document another component keeps, named by its qualified locator,
`{ resource, profile }`. Pad finds the document's owner in Desk's owner
directory, which the Practice lends it with a lending row as it lends the
directory to Library, asks the owner's describe word for the current exact
version, attaches that version, reads its title and whole text through the
owner's `resource.describe` and `resource.snapshot`, and lets the attachment
go. The tab keeps the exact version its text was read at: the document's
domain revision and its content digest. Each later read or save attaches
that version again and lets it go after, so the tab holds nothing of the
owner's between calls, and other work on the owner, which moves its
instance's revision, never leaves the tab behind. No owner lets an
attachment go while Desk's request bus dispatches, which is when the bus
runs Pad's handler for an edit another applet asks for; that release is
left due, and Pad makes it once the dispatch has ended, at its next tick or
its service (below), also for a tab closed meanwhile, whose block waits for
it. A second edit of the same
document brings its tab forward; a tab whose text changed elsewhere and has
no unsaved changes is read again. The tab reads as plain text, is named by
the document's title, and answers `pad.document.active` with the document's
semantic reference. Save As does not apply to it.

A save replaces the document through its owner's `resource.replace`, naming
the tab's version, after asking the owner for the current one. When only the
document's facts moved, as when a delivery or a tag was recorded, its text is
still the tab's: the tab takes the newer version and saves. When its text
changed, the save is refused with `changed elsewhere; reload before saving`
and nothing is written.

A profile, when the request gives one, names the destination the document is
written for: its label, its qualified locator, and the characters and bytes
it takes (`0` for either means unbounded, as for website posts). Its owner states those figures, and Pad applies them as data. The
tab counts the text's characters as UAX #29 segments text (`GR-F-TEXT`, so a
CR LF is one character) and its bytes, shows the destination's label and the
count against what it takes in the status row (the bytes too once they pass
the limit), and marks the text from the first character past either limit
with the error meaning through the text area's mark, so CELL and the rich
path draw it alike. The count walks the text once per edit, a byte at a time
for ASCII and by grapheme cluster otherwise.

Post (Ctrl+Shift+P) is offered on such a tab whose text is within the
destination's limits. It saves first, then asks for `resource.send` with the
destination's locator and the tab's exact version, by its resource, domain
revision and content digest, with its text, as the person's own request.
Desk reviews a request for an operation that reaches outside the machine
with the person before the destination's owner takes it (Desk's design
document). When the owner takes the post, it names its delivery, and the tab
follows it through `delivery.read` until it is delivered, uncertain or
failed, and says which in the status row: "posted", "sent; whether it
arrived is not known", or "not posted" with the reason the owner gives, as
in "not posted: @bob.example.com names no account". On the way, a state other
than queued or sending the tab says in the owner's words, such as "looking
up mentions" while Streams looks a post's handles up, keeping its own copy
of them. When the person refuses the post, or the owner holds no delivery by
the name it gave, as for a post dropped before it went out, the tab says it
was not sent. Closing a tab with a request still in flight cancels the
request, which frees itself when its holder completes it.

A host ticks a child only while it has something to draw, and a reply or a
second's wait gives Pad nothing to draw by itself. So while a tab has work
pending, a request in flight, a delivery it follows or a release left due,
Pad's instance asks its host for service (`CINST-SERVICE!`), and the host
runs Pad's service, `PAD-SERVICE-CB`, on each pass. The service runs the
document step Pad's tick runs: it makes the releases left due, reads a
reply, asks after a delivery when its second is up, and shows in the status
row what a reply said. Pad stops asking once nothing is pending, so the
service costs nothing otherwise; while a post is on its way it checks the
tabs once a pass, and Desk's passes come with its ticks and with input.

A widget mode is noted for later: an applet could offer a mode another
applet embeds, so that Pad's editor shows inside Streams beside the drafts it
lists. Designing it must keep the rich path's rule that shared UI comes from
an ordinary UIDL type or a canonical widget below the applet layer, never from
an applet provider.

`test_pad_owned_documents.py` runs these tabs headless over a stand-in owner
in the native simulator: the open, the counts and marks, saves current,
after the facts moved, and after the text changed, Post and the delivery it
follows, a refusal, a close with a request in flight, and the pending work
Pad's service does with no tick: a release left due, of an open tab and a
closed one, and a post's answers until it is posted.

## Selection And Editing

Textarea selections are half-open byte ranges represented by an anchor and the
cursor. Selecting a word or line moves the gap to the range endpoint but leaves
the anchor at its start. The first inserted character deletes the selected
range, moves the cursor to the start, and then inserts normally; later
characters append at the updated gap.

All gap-buffer mutators have strict stack contracts. `GB-INS`, `GB-DEL`, and
`GB-BS` update the affected line-index range incrementally; `GB-SET` performs a
bounded whole-document rebuild after sizing the packed index once. This is
covered by focused gap-buffer tests and the Pad contract journey.

## Current Boundaries

- Highlighting is line by line, so a construct never spans lines: a
  Markdown code fence or a multi-line Forth comment is not recognized across
  its lines. There is no language-server layer.
- The output pane reports open-buffer search and the specialized Build &
  Install workflow; there is no configurable general-purpose task runner yet.
- Pad keeps 16 open documents at most, each as large as memory allows.
- Find-and-replace replaces one wrapped match per invocation rather than all
  matches.
- Search does not yet walk a project directory or the general VFS. That needs
  an explicit search root and a public traversal API whose inode lifetimes stay
  valid while files are opened.

These are product-level extensions; the core multi-buffer editing, navigation,
selection, persistence, and Desk-hosted workflows are functional.

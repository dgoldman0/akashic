<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Control

## Try Control

With Control focused, type `:components` in the field beside **Run** and
press Enter. Each result names a running component. Select one and choose
**Operations** to see what it offers. Select an operation and choose
**Inspect** to read its purpose and arguments. **Call** sends the request.
When a call needs input, the field asks for it. Press Escape to go back
to the line you were writing.

The **System browser** follows the running apps and the places Control
can access. Double-click an app under **Running** to see its operations
or a place under **Places** to check a path. When Pad offers its active
file, **Get file from Pad** asks for it.
A saved file gives you **Open** and **Reveal**. Workshop also offers
**Build** and **Load** when the file and its permissions allow them.

| Focus | Keys |
| --- | --- |
| Command line | Up and Down recall typed commands. Down past the newest command restores your draft. Tab completes a command or an operation name after `:call `. |
| System browser | Ctrl+G moves here. Use the arrows and Enter to open an item. F5 refreshes the browser. |
| Terminal results | Escape from the command line or F6 selects results. Use the arrows and Enter to open one. Ctrl+R inspects it. |
| From either list | Type to start editing or press Ctrl+E to return to the command line. |

## Address a result

A result you can use again carries a reference such as `#12`. Commands
that take a reference use the selection when you omit it. A prompt
keeps the selection it opened on, even if another reply arrives.
References belong to one Control instance and expire on clear or close.
The next result after a clear receives a fresh number.

| Command | Effect |
| --- | --- |
| `:list` | List live components, tasks held by the session and available services. |
| `:components`, `:tasks`, `:services` | List components, refresh the session’s tasks or list services. Open a place to check a path in it. |
| `:inspect #12` | Read the subject again. Open a map or list to expand one level. |
| `:watch #12`, `:unwatch #12` | Follow a component or pending task in place, or stop following it. |
| `:cancel #12` | Ask to cancel a pending task or request. The owner reports the outcome. |
| `:file vfs://workspace/example.f` | Check the path under Control's current grants and select the returned resource. |
| `:open #12`, `:reveal #12` | Ask Desk to open the file or show it in its folder. |
| `:help`, `:clear` | List commands or clear history. Finish pending requests before clearing. |

Control checks a watched component's generation, revision and state and
a task's issue number and state every half second. **Watching** marks a watch.
A watch ends when the component disappears or the task finishes or gets
replaced. A task inspection leaves its answer for the program to collect.

## Call a component

Use `:call pad.document.active` to request the active file. An operation
name must have one live owner. When several instances offer it, inspect
the intended component and call its operation row, for example
`:call #17`. That row carries the instance ID, generation and operation
name. A later instance cannot take the call.

Inspect an operation to see its input type and its required and optional
fields. A file result can supply a resource directly, as in
`:call pad.document.open #12`, or fill a single resource field, as in
`:call fexplorer.file.text #12`. Each line of the returned text gets
its own result. You can also give the arguments in JSON. File Explorer accepts
`:call fexplorer.file.text {"resource":"vfs://workspace/example.f"}`.
Control checks file access, then posts the request as a component.
Desk applies policy. A request needing approval reports that status.
Control cannot grant approval.

The request shows its current status. The reply appears in the history.
A returned file becomes a new selection if Control can resolve it. If you moved to another row while waiting, the reply leaves that
selection in place.

## Receive a file

Control declares two capabilities. The `resource.inspect` intent for
files maps to `control.resource.inspect`, a navigation request taking
and returning a resource value. Pad's **Build → Inspect Saved File**
posts this intent for a clean, saved file. Desk focuses the inspector.
Control resolves the locator in its own places, reports the size and
selects the file. The observation `control.resource.selected` returns
the selected file locator or null. Revoked access produces a refusal.
Neither operation runs code.

## Workshop languages

The [optional provider](../../../image/configuration.md) accepts Forth
and Uroko in the same dictionary. Type code directly, including a Forth
definition beginning with a colon and a space, or prefix one line with
`:forth` or `:uroko`. Use `:build` and `:load` on the selected source
file. `Ctrl+B` and `Ctrl+O` perform the same actions and ask for a path
when the selection is not a file.

A path such as `:load /example.f` searches the Practice's module places.
A selected file always uses the place that supplied it. Building needs
write access there. Loading checks the token file against its source and
uses the source when the token file is stale. File grants govern these
module operations. The live language interpreter runs trusted code.

For a first calculation, type `6 7 * .` and press Enter. The output is
`42`. For a task, load `hello-uroko.f` from Workspace, then enter
`7 W' SQUARE TASK AWAIT . .`. The two numbers in `0 49` are the exit
status and the answer. Choose **Inspect task** to see the task number,
issue and status in place. Ctrl+T selects a task again after further work.

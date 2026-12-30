<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Control

## Try Control

In Workshop, press Alt+2 to focus Control. Type `6 7 * .` in the field
between **Command** and **Run** and press Enter or click **Run**. The terminal keeps
the command and its answer, `42`, in separate cards. Press Up to recall
the command. Click **Command** or press Ctrl+E to return to the command line.

Click an app under **Running** in the **System browser**. The toolbar above
the transcript shows the app's name and how many operations it offers.
Choose **Show operations** or press Enter to list them in the terminal.
For an app with no operations, choose **Show details**.

Select an operation in the terminal. The buttons now apply to that
result. **Inspect** shows its purpose and arguments. **Call** sends the
request. If Control asks for an argument, type it and press Enter.
Press Escape to cancel the prompt and restore your draft.

Click a place to see whether you can write to it. Choose **Check path**
to look up a file there. You can also double-click a browser item to
open it directly. Browsing preserves your draft and the selected
terminal result. Press Ctrl+E to resume typing or F6 to work with
the result again.

To start with a command, type `:components` beside **Run** and press
Enter. Select a running component and choose **Operations**. When Pad
offers its active file, **Get file from Pad** in the browser lets you
request it. A saved file gives you **Open** and **Reveal**. Workshop
also offers **Build** and **Load** when the file and its permissions
allow them.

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

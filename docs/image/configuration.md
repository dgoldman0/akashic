<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Configurations

A configuration says what a machine runs: the Practice the machine starts
with, and with it the applets Desk opens and offers, the Agent's providers,
the machine's memory and cores, its volumes, the viewer's size, its network,
and values for Desk's system settings. It is one TOML file. The image tool reads it and
builds the machine's volumes and the session manifest a server runs them
from:

```
python3 -m toolchain.image check CONFIGURATION
python3 -m toolchain.image build CONFIGURATION IMAGE [--fresh-user-volume] [--built-from FILE] [--journey]
python3 -m toolchain.image settings CONFIGURATION IMAGE [--host-port PORT]
python3 -m toolchain.image host
```

Run it from Akashic's root, with `MEGAPAD_ROOT` naming MegaPad when it is not
beside Akashic. `check` prints what the file says as JSON, or what is wrong
with it. `build` writes the boot image at `IMAGE` and, beside it, the
settings, system and user volumes (`-settings`, `-system` and `-user` added
to the image's name) and the session manifest (`-session.json`). The volumes
are the shipping form: the modules as token forms on the ext4 system volume,
and the user volume with Desk's places. Every file is readable by the user's
own account alone. A user volume that is already there is kept, documents
and all, unless `--fresh-user-volume` asks for a new one. A new user volume
gets the configuration's Practice when the build makes it, and a kept one is
brought to it ([practice-enroll.md](../runtime/practice-enroll.md)).
`--built-from` names a JSON object, such as the components' commits, that
the manifest records beside the configuration's own digests. `--journey`
builds the image a configuration's journey drives, which needs neither a
network nor an API key: the Agent runs the `scripted` provider in place of
the configuration's, and Streams' feed sources and Desk's Bluesky account
reach recorded networks (`toolchain/image/journey.py`); the manifest's
`built_from` then says `"journey": true`. The fantasy-engine command asks
for it with `build --journey` and `run --journey`, which the journey
through the command (`local_testing/physical_desktop_acceptance.py
--through-command --journey-build`) runs: the canonical journey on the
Desktop, and Everyday's journey on Everyday (`--configuration everyday`,
`local_testing/rich_terminal_everyday_journey.py`).

`settings` writes the settings volume beside `IMAGE` again, as `build` writes
it. A configuration that forwards its web listener's port is reached from
this computer at a port of `127.0.0.1` that only a run knows, so its build
opens no listener, and the run, which takes the port, writes the volume
again with `--host-port PORT` before the machine starts: Desk's web
listener then opens on the forwarded port for requests naming
`127.0.0.1:PORT` (`[network]` below). The fantasy-engine command does that at
every `run`.

`host` says whether this computer has what a build needs from it: the
e2fsprogs tools that make the ext4 volumes, from 1.47.0 on, each linked to
its own library. It prints the tools a build would use, with their paths and
versions, as JSON, or what is missing or too old. A build takes the tools
from the folder `AKASHIC_E2FSPROGS_TOOL_DIR` names, which must hold the
tests' pinned 1.47.4, and otherwise from the first folder on the `PATH`, or
`/usr/sbin` or `/sbin`, that holds them all.

The Desktop that fantasy-engine ships, `configurations/desktop/configuration.toml`
there, reads:

```toml
[configuration]
format = 1
title = "Desktop"
description = "Desk with Pad, File Explorer, Daybook, Grid and the Agent, and Streams on the launcher."

[practice]
agent = "org.akashic.agent"

[[practice.entry]]
component = "org.akashic.pad"

[[practice.entry]]
component = "org.akashic.fexplorer"

[[practice.entry]]
component = "org.akashic.daybook"

[[practice.entry]]
component = "org.akashic.grid"

[[practice.entry]]
component = "org.akashic.agent"

[[practice.offer]]
component = "org.akashic.streams"

# ...then the rest of the Desktop's Practice: its residents, presets,
# operations, lending, publishers and scheduled dispatch
# (practice-enroll.md).

[agent]
providers = ["anthropic", "openai"]

[machine]
memory-mib = 384
cores = 1

[volumes.user]
size-mib = 64

[[volumes.user.folder]]
path = "/documents"
from = "akashic:assets/samples/desktop"

[volumes.system]
keep-source = false

[viewer]
cols = 160
rows = 48
font-size = 16

[network]
enabled = false

[desk.rich-terminal]
safe-mode = false
full-refresh-quiet-ms = 1000
full-refresh-interval-ms = 5000
```

It builds the same boot, settings, system and user volumes as the harness's
`desktop-apt1` profile.

## The tables

The reader refuses a table or key it does not know, and names it, since a
misspelt key would otherwise be ignored without a word. It also refuses a
value of the wrong kind: a whole number where a boolean belongs, or the
reverse. The `[practice]` tables are the exception: the guest reads and
checks them, as below.

`[configuration]` names the format, `format = 1`, which every file states,
and its `title`. A `description` may follow. The manifest carries both, for
whoever lists configurations.

`[practice]` describes the machine's Practice: what Desk opens, and the
rules for what may act. Each `[[practice.entry]]` names, by its
`component`, an applet Desk opens in a tile when the Practice activates, in
order, and offers on its launcher; each `[[practice.offer]]` one Desk offers
on its launcher without opening it. At least one entry is needed, and no
component is named twice. The components are `org.akashic.pad`,
`org.akashic.fexplorer` (File Explorer), `org.akashic.daybook`,
`org.akashic.grid`, `org.akashic.agent`, `org.akashic.streams`,
`org.akashic.soundlab`, `org.akashic.observatory`, `org.akashic.worlds`,
`org.akashic.folio-watch` and `org.akashic.library.applet` (Library). The
image holds the applets the entries and
offers name, entries first; its boot installs each as one of Desk's
built-ins and opens none, and the enrolled Practice's manifest says which
open and which Desk offers ([practice-manifest.md](../runtime/practice-manifest.md)).
The rest of the tables, the agent principal, the residents, the Agent's
presets and operations, lending, owner publishers, scheduled dispatch, and
the places the Practice binds with the components that read and write them,
are listed in [practice-enroll.md](../runtime/practice-enroll.md); a bound
place names a folder of one of the machine's volumes, `user` for the user
volume's or `system` for the system volume's
([practice-binding.md](../runtime/practice-binding.md)), and a bound
resource is realized by its owner's code when the build enrolls the
Practice, which may import a file or a folder of a bound place, such as one
of the volume's folders below, or take a URL the binding names, as a feed
source does ([practice-realize.md](../runtime/practice-realize.md)).
The enrollment boot loads the realize module of each package whose main
module, the one named after its folder, the image holds, without reading
the tables to choose them. A Practice may add scripts, each a
`[[practice.script]]` row whose `code` names a script the image tool ships
([practice-script.md](../runtime/practice-script.md)): the reader takes
each script's code id, refuses one the tool's catalog
(`toolchain/image/scripts.py`) lacks, and the image holds the module of
each script the Practice names, which its boot loads before Desk runs and
its enrollment boot loads as well, so the guest finds each code id
registered, with the [script runner](../runtime/script-runner.md), whose
component the boot installs in Desk. The reader takes the components of the entries and offers, to
choose the applets the image holds, and the scripts' code ids, to choose
their modules, and hands the `[practice]` tables' text as the file holds
them to the build's enrollment boot, where the guest reads and checks
them; a refusal fails the build with the guest's reason, which names the
table, row and key. The build's summary says what the enrollment did, and
which of the Practice's scripts it made new, changed or dropped, as in
`Practice: updated on the user volume; scripts: notes changed`; a changed
script asks for the person's approval again. The tables must stand on
their own, each headed `[practice...]` or `[[practice...]]`.

`org.akashic.control` can be an entry or an offer. Its [command line
and interactive results](../tui/applets/control/control.md) work with
the live registry, Desk's request endpoint and the places lent to the
instance. Add the following table to enable Workshop's Forth and Uroko
provider in that session.

```toml
[control]
session = "forth-uroko"
```

This selects `tui/applets/control/forth.f` and loads MegaPad's `uroko.f`
at boot. Give Control read access to places with the `modules` role for
loading code and write access to the workspace for building token files.
The session uses only those module bindings in a Practice. The image
reader rejects an unknown session or a session without a Control lens.

`[agent]` lists the Agent's `providers`, which a configuration that opens or
offers the Agent needs, each named once: `anthropic`, Anthropic's Messages
API; `openai`, OpenAI's Responses API; and `scripted`, which answers without
a network, as the Desktop's journey needs. With one provider the Agent runs
it alone. With several it offers them in the order listed, as the first
field of its run settings, Provider, under the labels Anthropic, OpenAI and
Scripted, and each keeps its own key, model and settings
(`docs/tui/applets/agent/provider.md`). Anthropic and OpenAI take an API key
the user gives in the Agent, held in memory only, and reach their APIs only
on a machine whose `[network]` is enabled. A configuration without the Agent
has no `[agent]` table.

`[machine]` gives MegaPad's external memory, `memory-mib` (384 when left
out), and its full cores, `cores`, one to four (one when left out).

`[volumes.user]` sizes the user volume, `size-mib` (64 when left out, at
least 16). `[volumes.system]` `keep-source` writes each module's source
beside its token form on the system volume, as the Workshop needs.

Each volume may list the folders it starts with, `[[volumes.user.folder]]`
and `[[volumes.system.folder]]`: a folder of the volume, `path`, from its
root, such as `/study/sources`, and `from`, the folder of this computer
whose files it holds, at the same paths below it, subfolders included. A
plain `from` is relative to the configuration file; `akashic:` and
`megapad:` paths resolve inside that component. The user volume's documents
place starts with the files of its folder, `/documents`, as the Desktop's
does. The tool copies the user volume's folders when it makes the volume,
and never again, and the system volume's on every build, since that volume
is made anew each time. No folder is listed twice, a path holds no white
space, and none lies in the user volume's records place, which is the
Practice's own. The tool reads only `[volumes]` to copy them: whether a
folder is bound, and as what, is the Practice's to say.

`[viewer]` sets the viewer's terminal size, `cols` and `rows`, and its
`font-size`: 160, 48 and 16 when left out. The images do not depend on them;
the manifest carries them for whoever opens the viewer.

`[network]` turns on the machine's network with `enabled`. `local-access`,
which needs `enabled`, lets the machine reach the host computer and its local
network, which the network refuses otherwise. The manifest carries both for
the server, and local access also reaches Desk's system settings as
`[desk.network] local-access`, so that Desk warns at every start that any
program on the machine can then reach services that expect only local
callers.

A `[[network.forward]]` table, which also needs `enabled`, opens the
machine's web listener to this computer. Its one key, `guest-port`, from 1 to
65535, is the port the listener takes on the machine:

```toml
[network]
enabled = true

[[network.forward]]
guest-port = 80
```

The machine has one web listener, Desk's, so a configuration forwards one
port. The file names no port of this computer: each run takes one of
`127.0.0.1`, the only address a forward listens on, so that two machines
never ask for the same one, and the fantasy-engine command keeps the one a
configuration took for its later runs while nothing else holds it. The
manifest carries the guest port for the server as `forward_port`, and the
run writes Desk's `[desk.web]` from it: `listen-port`, the guest port, and
`authority`, `127.0.0.1:PORT` with the port it took, which a browser on this
computer names (`settings` above). Any program on this computer, another
account's included, can then reach the listener, and the server and Desk
both warn so at every start.

`[desk.*]` tables set Desk's system settings, which the settings volume
carries as `system.toml`. Each table and key must be one that Akashic's
`tui/applets/desk/system.toml` holds, with a value of the same kind; the tool
writes the file with these values in place of its own and keeps its comments.
`[desk.network]` is set through `[network]` alone, and `[desk.web]`, the web
listener's port and authority, through `[[network.forward]]`.
`[desk.rich-terminal]` holds safe mode and the full refresh's times,
`[desk.library] pack-size-bytes` the size in bytes the Library cuts its packs
at, 0 for the size the Library picks itself, and `[desk.clock] time-zone`
the machine's local time zone as a POSIX TZ rule string (such as
`EST5EDT,M3.2.0,M11.1.0` or `UTC0`). Unless a configuration pins
`[desk.clock] time-zone` to a non-empty string, each run of the
fantasy-engine command seeds it from the host computer's local time zone
(`settings --time-zone`)
([Desk's system settings](../rich-terminal/AKASHIC-RICH-TERMINAL.md#91-desks-system-settings)).

## The session manifest

The manifest beside the boot image holds what a server needs: each storage
unit's image by file name, the machine's memory and cores, the backend
(`simulator`), the rich terminal's policies, the title and description, the
viewer's size, the network's two switches and its forwarded port, and
`built_from`: the caller's
facts with the configuration's path, the SHA-256 of its file, and a digest of
its folders' files, their volumes, paths and contents (`folders_sha256`).

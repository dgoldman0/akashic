# Akashic TUI Development

`akashic_tui.py` is the supported test harness between this repository and the
sibling MegaPad checkout. It builds only the transitive `REQUIRE` closure for
the selected app profile, preserving the source paths inside MP64FS. It does
not use or create `local_testing/emu`.

By default the repositories are expected to be siblings:

```text
fantasy-computing/
  akashic/
  megapad/
```

Set `MEGAPAD_ROOT` when using a different layout.

## Refactor architecture ratchet

Landing L0's host-only architecture inventory is independent of MegaPad images
and filesystem drivers:

```bash
python3 local_testing/refactor_inventory.py --check
python3 -m pytest -q local_testing/test_refactor_inventory.py
```

Use `--format json` for the complete machine-readable dependency, ownership,
capacity, and mutable-state report. The reviewed policy lives in
`local_testing/refactor_architecture.json`; its rationale, current debt, units,
and update rule are documented in `docs/refactor/l0-architecture-baseline.md`.
Unknown source packages and any unreviewed widening of dependency, placement,
unresolved-import, or global-state debt fail the ratchet. Ext4 is not a
prerequisite for these checks or the planned storage refactor.

Landing L1's functional-preservation ledger is also host-only:

```bash
python3 local_testing/refactor_functional_baseline.py --check
python3 -m pytest -q local_testing/test_refactor_functional_baseline.py
```

It pins the current UIDL, direct-input, capability and Desk service surfaces and
maps each preserved behavior group to exact profiles, tests or drivers.
Partially characterized groups name the test prerequisite and trigger that must
be satisfied before a later landing touches the uncovered edge. See
`docs/refactor/l1-functional-preservation-baseline.md` for scope and update
rules.

The L5 neutral-construction profile qualifies the caller-owned transactional
schema, value, and capability builders independently of any applet or resource
owner:

```bash
python3 local_testing/akashic_tui.py smoke \
  --profile interop-construction-contracts \
  --max-steps 350000000 --timeout 60
```

Its 120 guest assertions cover malformed contracts, sticky failure, same- and
independent-workspace behavior, destination nonmutation, zero-copy value
publication, deterministic root/key/nested allocation denial, recursive abort,
and exact available-memory restoration. The API and borrowed/owned lifetime
rules are documented in `docs/interop/construction.md`.

L6 independently qualifies the caller-owned owner pool and retained resource
session before their applet integrations:

```bash
python3 -m pytest -q -s \
  local_testing/test_resource_owner_pool.py \
  local_testing/test_resource_session.py
```

The pool fixture covers 282 assertions across publication rollback,
generation/refcount/inflight/close, exact token ledgers, retryable release,
callback containment, output aliasing, per-resource offers, and independent
pools. The session fixture covers 231 assertions across two named offers and
distinct pools, raw nested-span alias nonmutation, exact one-call service
discovery with the named offer last, copied-offer lifetime, compact and
canonical protocols, candidate switching (including same-address input), stale
recovery, committed-stale behavior, rollback, and retryable finalization. The
applet qualification additionally runs `daybook-contracts`,
`pad-resource-contracts`, `desk-service-table-contracts`, `desktop-resource`,
and `desktop-agent-hardening`, plus the focused shared-document pytests and
Library's linked projection-owner gate. None of these checks requires ext4. See
`docs/refactor/l6-resource-owner-pool-and-session.md` for the exact boundary
and final evidence.

L7 re-homes Agent and Daybook product code without changing their applet
surfaces. Its new prerequisite-closing profile drives the real Agent Clear,
Reconnect, and Refresh Models actions through parsed UIDL state and also
qualifies atomic Desk access-policy injection and tamper rejection:

```bash
python3 local_testing/akashic_tui.py smoke \
  --profile agent-provider-ui-commands \
  --max-steps 5000000000 --timeout 180
```

The landing additionally runs `agent`, `agent-access`, `agent-security`,
`agent-persistence`, `agent-widgets`, `daybook-contracts`,
`desk-service-table-contracts`, `desktop-agent-hardening`, and
`desktop-resource`, plus the focused L7/Daybook pytests and both refactor
ratchets. These are MP64FS/generic-VFS qualifications; ext4 remains unrelated.
See `docs/refactor/l7-daybook-agent-rehoming.md` for the ownership boundary and
final evidence.

L8 re-homed Library beneath `tui/applets/library/`; its landing document remains
historical evidence. L12 replaces the temporary fixed backend with the current
Library model/document-value/index-key/persistence-adapter/repository/query/
service split over neutral persistence. Documents, collections, membership,
history, and postings are indexed populations; content and metadata are
chunked blobs. The current prototype has one layout with no legacy reader or
migration stack. The final acceptance boundary and measured current-tree
matrix are recorded in
[`evidence/library-l12-close-20260724.md`](evidence/library-l12-close-20260724.md).

The linked projection and executable-lens profiles are:

```bash
python3 local_testing/akashic_tui.py smoke \
  --profile library-projection-owner-contracts \
  --max-steps 70000000000 --timeout 3600
python3 local_testing/akashic_tui.py smoke \
  --profile library-applet-functional-contracts \
  --max-steps 55000000000 --timeout 3600
```

The functional applet fixture exercises the real shell/controller lifecycle,
including reopening an existing corpus and visibly blocking corrupt and future
authority without writes. Renderer-free profiles are a testability boundary,
not a standalone Library product. The current L12 wrapper matrix is documented
under “Library L12 qualification” below. None of it requires ext4.

## Build And Smoke Test

```bash
python3 local_testing/akashic_tui.py build --profile desktop
python3 local_testing/akashic_tui.py smoke --profile desktop
```

The rich Desktop also has an explicitly selected semantic backend:

```bash
python3 local_testing/akashic_tui.py build \
  --profile desktop-apt1 --backend simulator
python3 local_testing/akashic_tui.py serve \
  --profile desktop-apt1 --backend simulator \
  --socket /tmp/akashic-tui.sock
```

Emulator remains the default.  `desktop-apt1` is currently the only profile
with a named semantic session entry, so selecting the simulator for another
profile fails instead of synthesizing an alternate boot.  Its simulator image
has the distinct default name `akashic-desktop-apt1-simulator.img`; the image
contains the same modules, resources, descriptors, and construction path as
the emulator image.  Only the final call to the guarded Desktop session entry
is replaced by the simulator's preinstalled deferred binding.

The cycle-budget `smoke` loop remains emulator-only. The backend-neutral
shared-session viewer journey is reached through `serve`, or through `accept`
with `--backend simulator`. Sibling `akashic/` and `megapad/` checkouts are the
normal defaults; set `MEGAPAD_ROOT` explicitly to select a different checkout.
The simulator launcher does not accept `--audio`.

`smoke` and `serve` take `--nic SPEC` and `--local-access`, which reach
MegaPad's server as given: `--nic slirp` attaches the user-mode network,
which needs no administrator rights and refuses the guest's packets to this
computer and its local network unless `--local-access` is given, and `--nic
tap:IFNAME` attaches a TAP device set up beforehand. The hybrid backend
attaches no network card.

`serve --debug-access` lets clients such as MegaPad's `session_ctl.py` read
the guest's memory and dictionary, control its execution and write captures
over the socket. Without it the server refuses those requests, since the
guest's memory can hold keys and tokens, and serves the viewer as usual.
`accept` starts its server with debugging access, since its journey reads
the guest's state. `accept --attach` drives the session another program
already serves on `--socket` instead, started with `--debug-access` under
this account; the form and safe-mode options then say how that session was
built, and the build's and the server's own options are refused.

`smoke`, `serve` and `accept` take `--cores N` for full cores and
`--clusters N` for micro-core clusters. Each profile names its default, which
is one full core and no cluster unless the profile needs more. The semantic
backends are one full core, so they refuse any other shape.

The simulator's Python executor remains the code default. Every current
physical acceptance and typing measurement selects the native executor with
`--backend simulator`. Build and select it explicitly from the sibling mains:

```bash
make -C ../megapad simulator-accel
MEGAFORTH_EXECUTOR=native python3 local_testing/akashic_tui.py serve \
  --profile desktop-apt1 --backend simulator \
  --socket /tmp/akashic-tui.sock
```

The same environment selection applies to `accept`. Since September 12 the
native simulator has passed the complete physical Desktop journey, including
Sound Lab: MegaPad exposes AudioOut to the simulator through its shared PCM
model. The latest integration and performance records are
[`evidence/rich-main-integration-20260913.md`](evidence/rich-main-integration-20260913.md)
and
[`../docs/rich-terminal/SIMULATOR-CALLS-PERFORMANCE-20260917.md`](../docs/rich-terminal/SIMULATOR-CALLS-PERFORMANCE-20260917.md).
The September 8 limitations are preserved in
[`evidence/rich-desktop-native-simulator-checkpoint-20260908.md`](evidence/rich-desktop-native-simulator-checkpoint-20260908.md).

A live networking qualification needs a network card: `--nic slirp` needs no
setup, while `--nic tap:IFNAME` needs its TAP device set up first ("Opt-In
Live Network" below).

Most smoke and served sessions use 128 MiB of emulated external memory by
default.  The `desktop-apt1` rich profile uses an actual 320 MiB machine.  At
the current source revision its caller-owned rich banks pin 99,714,304 bytes
(95.095 MiB), while networking consumes a capacity-derived table set from the
same general-XMEM partition.  On a 256 MiB machine those live allocations and
the checked-source transfer block leave the final 62,396,864-byte screen-arena
allocation short of contiguous space and leave effectively no runtime margin.
The 320 MiB qualification machine restores roughly 24 MiB of post-load
headroom without reducing any renderer-neutral capacity.  This machine size
is not a content cap; pass `--ext-mem-mib N` to select another real
emulated-memory budget.

The 95.095 MiB figure is a conservative qualification envelope, not a
measured live-Desk footprint or a closed production sizing result.  Shipping
this exact static composition would pin that memory, so production closure
still needs a generic right-sizing/allocation pass after the end-to-end rich
vertical is live; applet-specific reductions are not an acceptable
substitute.
Focused smoke profiles retain the general 9-billion-step/120-second watchdog.
The checked-cold-source complete Desktop has its own measured
15-billion-step/420-second gate so it can compile canonical networking and
scoped VFS-access modules and finish the supported interaction journey. These
ceilings are emulator qualification headroom, not product capacity or
scalability parameters. At the 2026-08-23 paired integration tree, the exact
no-override Desktop workload composed 187 modules in 22 linked chunks,
compressed 2,693,092 raw source bytes to 721,606 LZSS container bytes,
occupied 51 MP64FS entries with 5,240 free sectors, and passed at
13,288,000,000 guest steps in 332.51 seconds. The complete Desktop family now
stores its linked source verbatim (see the MP64FS note below), so those
container and sector figures are historical. `--max-steps` and `--timeout` remain available for
explicit qualification budgets and override the profile defaults exactly.

### The shipping form and the linked form

The rich Desktop, `desktop-apt1`, and Desk with one applet, the
`desktop-apt1-<name>` profiles that `accept` and
`physical_desktop_acceptance.py` run, build the shipping form unless they are
asked for the linked one. The shipping form is three options that the
sections below describe: the modules in their token form (`--token-modules`)
on the ext4 system volume (`--system-volume`), and the user volume with the
shipping form's places (`--user-volume`). Its build takes the pinned
e2fsprogs that `AKASHIC_E2FSPROGS_TOOL_DIR` names, as the tests do, or else
this computer's own from 1.47.0 on, and it boots the image once in the
simulator to record the token forms. `--linked` builds the linked form
instead: the modules in linked chunks on the boot volume, with one place over
it, as these profiles built before the canonical journey passed in the
shipping form (places slice 9, [`docs/utils/fs/places.md`](../docs/utils/fs/places.md)).
With `--linked` each of the three options adds its part, so
`--linked --user-volume` builds the linked form with the user volume. Every
other profile builds as it did, linked or from plain source, and takes the
three options when they are given.

Desk with Daybook and Desk with the Agent start from records that their boot
writes before Desk starts (`RecordsSeed` in `akashic_tui.py`): Daybook's two
reminders, and the Agent's long conversation. Desk keeps an
applet's records in the home that the Practice's activation gives the stores
of the applet's component (`PACT-STORE-PLACES`): in the shipping form a folder
named by the component's id under Records, such as `/records/org.akashic.agent`,
and in the linked form the one place. The boot asks for that home as Desk
does: it activates the Practice over the default place set, runs each seed in
the home that activation gives through the applet's own store, and ends the
activation before Desk makes its own, so the seeds name no place or folder and
their records lie where Desk reads them in either form. Daybook's sample day
comes from its Practice instead: the profile binds Daybook's document as the
calendar (`daybook_calendar_binding`), and in the shipping form the binding's
seed imports the sample `daybook.md` from Documents, where that form puts
every sample, so Daybook's realize word writes it as Daybook's document when
the build enrolls the Practice (`docs/runtime/practice-realize.md`). The
copy in Documents stays a document like the others there. In the linked form
Daybook's home is the one place, which holds the sample `daybook.md`
already, so the binding imports nothing. `test_desk_records_seed.py` runs
the enrollment and the boot's seeding over places laid out in each form.
Desk with Library's Practice names Library's resident, which holds Library's
store while Desk runs and lends it to the lens, and binds a collection
(`library_collection_binding`) whose seed in the shipping form imports the
Documents folder, so Library's realize word makes a capture of each sample
there when the build enrolls the Practice; in the linked form the
collection starts empty.

```bash
export AKASHIC_E2FSPROGS_TOOL_DIR=~/.cache/fantasy-engine/e2fsprogs-1.47.4/sbin
python3 local_testing/akashic_tui.py build --profile desktop-apt1 --backend simulator
python3 local_testing/akashic_tui.py build --profile desktop-apt1 --backend simulator --linked
```

### Modules from the system volume

`build`, `smoke`, `serve` and `accept` take `--system-volume`. The profile's
Akashic modules then go onto an ext4 image written beside the boot image,
`<image>-system.img`, each a plain file at its module path with the
repository's text. The boot image keeps KDOS, its system modules, the
profile's resources and its samples, and in place of the profile's modules it
holds the closure of `utils/fs/system-volume.f`, deployed as the profile
deploys source: the Desktop's checked cold-source chunks, or plain files for
a profile that is not linked. `autoexec.f` loads that closure, mounts the
volume read-only, selects it as KDOS's module source, and then runs the
profile's own `REQUIRE` lines, which KDOS resolves as paths on the volume. A
launch attaches the volume as the third storage unit, whose medium is
write-protected. A build without the option removes the volume's image
again. [`docs/utils/fs/system-volume.md`](../docs/utils/fs/system-volume.md)
describes the module, the volume's geometry and the rule for its size.

The option alone, without the rest of the shipping form, takes `--linked`
on the Desktop's profiles:

```bash
export AKASHIC_E2FSPROGS_TOOL_DIR=~/.cache/fantasy-engine/e2fsprogs-1.47.4/sbin
python3 local_testing/akashic_tui.py build \
  --profile desktop-apt1 --backend simulator --linked --system-volume
python3 local_testing/physical_desktop_acceptance.py --linked --system-volume \
  --akashic-root . --megapad-root ../megapad \
  --font assets/fonts/DejaVuSansMono.ttf --output-parent /dev/shm/journey
```

The build takes the pinned e2fsprogs of the ext4 fixtures that
`AKASHIC_E2FSPROGS_TOOL_DIR` names, or else this computer's own from 1.47.0
on; it stops before writing anything when it finds neither. The
option is part of the shipping form, which the Desktop's profiles build by
default; any other profile, or one given `--linked`, has it only when it is
given. With the user volume as well, the boot image's resources and samples
move off it too (see "The user volume" below).

The canonical journey passes with the option. Its wheel step in File
Explorer needs a listing at least three rows longer than the 35 its table
shows there. A linked Desktop's 53 source chunks supply those rows in its
root without the step naming them; with the modules on the system volume the
boot volume's root lists nine chunks. A Desktop built with the option, or with
the user volume, therefore carries the sample documents, thirty short notes
and lists in text and Markdown (`sample_documents.py`), in the list File
Explorer opens on: with the option alone the boot volume's root, and with
the user volume its documents place. Nothing else makes either list long,
and the documents stand for what a person keeps there. The
documents place sets their number. It holds the samples and the documents,
41 files, which is the table's 35 rows, a detent and a detent to spare, with
the journey's pointer file in the first view and rows to spare above and
below it; the boot volume's root holds those files, five boot and system
files and the folder of the profile's resources. A linked Desktop without the
user volume holds the files it held before: its chunks make its root long,
and the documents would take 30 of the 41 entries its boot volume's directory
has free. Desk with one applet carries none in any form.
`test_system_volume.py` boots a small profile built with the option on the
emulator.

Measured for `desktop-apt1` at MegaPad `00074ef7`, from reset to the line
that says the guest is entering Desk. On the emulator, in instructions:

| Phase | Linked chunks | System volume |
|---|---|---|
| BIOS and KDOS | 26 M | 26 M |
| networking, rich terminal and the cold-source loader | 86 M | 86 M |
| the volume's driver, 24 modules in 8 chunks | | 136 M |
| the mount | | 12 M |
| the profile's 310 modules | 906 M | 1,170 M |
| the rest | 2 M | 2 M |
| total | 1,020 M | 1,432 M |

In system cycles the totals are 1,324 M and 1,852 M. The modules are 52
chunks of 6.32 MB compacted source in the first column and 309 files of
9.53 MB in the second, read through 1,259 `REQUIRE` lines; eight of the
files are read only to find that the driver's chunks had loaded them. A
blank or comment line returns from the evaluator at once, so the plain
files' 53,000 such lines cost little. Before MegaPad's loader was made
cheaper for each line the totals were 2,992 M and 4,324 M;
[`evidence/system-volume-boot-20261110.md`](evidence/system-volume-boot-20261110.md)
has both measurements, and MegaPad's
`docs/performance/loader-line-cost-2026-11-11.md` where the cost went.

These figures were taken at MegaPad `c723d121` and the loader's change does
not touch what they measure. Resolving all 310 paths and then reading every
file, without evaluating them, costs 148 M and 202 M. The system disk serves
11,986 single-block reads, 46.8 MiB for those files, because the driver
reads the same group descriptor, inode-table and bitmap blocks again for
each inode and each data block. With 1 KiB blocks the volume is 16 MiB where
the default's is 131 MiB, and it asks the disk for 26,289 blocks.

In the native simulator the same boot takes about 10 s where the linked one
takes about 2.7 s; that is host time, and there the driver's own code is the
larger part. After it the mount has used 190,640 bytes of its 524,288-byte
arena, the dictionary is 212 KB larger for the driver, and 1.26 MB less
extended memory is free.

### Modules from their token form

`build`, `smoke`, `serve` and `accept` take `--token-modules`. A module's
token form is a record of what the interpreter did with its source, which
KDOS loads without splitting text and with one dictionary search for each
name; MegaPad's `docs/token-modules-proposal-2026-11-11.md` describes it.
The option is part of the shipping form, which the Desktop's profiles build by
default; any other profile, or one given `--linked`, has it only when it is
given.

The build then runs twice. It first builds the image from source for the
simulator, in a scratch directory, and boots it there once with MegaPad's
token recorder attached to the runtime, which gives every source file the
boot loaded its token form. It then writes the image asked for with each
file in that form, in the source's place:

- a linked chunk keeps its cold-source container and holds the token form;
- `networking.f`, `rich-terminal.f` and the cold-source loader hold theirs
  under their own names;
- with `--system-volume` each module's form stands on the volume at the
  module's path with a `t` added (`utils/string.ft` for `utils/string.f`),
  where KDOS looks once `autoexec.f` has set `MODULE-TOKENS`, and the volume
  holds no source. A module that the boot loads before it mounts the volume
  has a file there that only names it, so that a `REQUIRE` of its path
  finds it loaded.

`autoexec.f` itself stays source. A file the recorded boot did not load as a
file, or whose load cannot be replayed, has no token form: it stays source
on the boot volume and is absent from a system volume without source, and
the build's report lists it.

Every token file states the system its image boots, by the BIOS's
`BOOT-ID`: the BIOS's code and the image's KDOS. KDOS uses the file on that
system only and ends the boot at a file built for another, naming it: the
volume was built for another system. An image is therefore built again
when the BIOS or KDOS changes. An edit to the boot script changes nothing.

`--keep-module-source`, with `--token-modules` and `--system-volume`, writes
every module's source on the system volume as well, beside its token file.
That is the volume of a system that edits its own modules. KDOS there
checks each token file against its source too, by length and CRC-32, and
loads the source of a module that was edited, naming it. No other module is
affected.

The token forms on the system volume, without the user volume:

```bash
python3 local_testing/akashic_tui.py build \
  --profile desktop-apt1 --backend emulator --linked --system-volume --token-modules
```

`physical_desktop_acceptance.py` takes both options, which its default form
holds already. Three test files hold
this to its rules: `test_token_modules_build.py` (what a build writes and
that it boots, with a changed KDOS, an edited boot script and an edited
module planted),
`test_cold_source_tokens.py` (chunks that hold token forms) and
`test_token_equivalence.py`, which boots the Desktop from source and from
token forms on the emulator and accounts for every byte of the two
dictionaries that differs. That last one is four emulator boots and runs
alone.

### The user volume

`build`, `smoke`, `serve` and `accept` take `--user-volume`, and
`physical_desktop_acceptance.py` takes it as well; it is part of the shipping
form the Desktop's profiles build by default. The build then writes a fresh
ext4 user volume beside the boot image, `<image>-user.img`, which a launch
attaches as the fourth storage unit, unit 3. `--user-volume-mib N` sets its
size, 64 MiB by default and a whole number of at least 16. The volume is in
the format ext4's staged writer takes, 1 KiB blocks and 256-byte inodes with
the pinned profile's features, and holds two folders, `/documents` and
`/records`. `/documents` holds every sample the image carries, which the
boot volume then holds none of: the text samples, `large.txt` among them,
with File Explorer the sample picture, document and PDFs, a check's own
picture such as the photograph of `--applet photo`, and on a Desktop the
sample documents. Every sample comes from `assets/samples/desktop`, which
`generate_desktop_samples.py` writes and `test_desktop_samples.py` keeps
current; a configuration names the same folder as its user volume's first
documents. The build checks the volume with `e2fsck` and takes the same
e2fsprogs as `--system-volume`. A build keeps a user volume that is already
there, unless asked for a fresh one, as the harness asks on every build.

The profile then loads `utils/fs/user-volume.f` with the ext4 driver, in its
linked chunks or from the system volume, and its `autoexec.f` mounts the
volume and declares the shipping form's places in place of the one place over
the boot volume: a read-only origin over the root of the volume that holds
the profile's shipped files, and documents and records on the user volume,
records being the home. With `--system-volume` as well, that origin is the
system volume, and the profile's resources and the files it ships for its own
code, such as the feed the Streams check reads through its origin, move onto
it from the boot volume.
The boot says `USER VOLUME ATTACHED`, or `USER VOLUME UNAVAILABLE` with the
reason, and goes on either way; without its home Desk starts in recovery. A
build without the option removes the user volume's image again and builds
what it built before. [`docs/utils/fs/user-volume.md`](../docs/utils/fs/user-volume.md)
describes the module, the volume and the places.

The driver tells each journey the form it runs in, and the canonical
journey and those of Desk with File Explorer and Desk with Pad follow the
user volume's places. File Explorer opens in Documents, and its status bar
names a file there after the place's label, as `Documents/large.txt`. The
canonical journey does its work with files in Documents: it scrolls the
listing one detent, renames `large.txt` to `notes.txt` there and opens it in
Pad, previews the sample document and picture, and Pad opens `notes.md` from
it; Daybook keeps its file in Records, its home.
File Explorer's and Pad's own journeys also work across the places, whose
rows their sidebars list as Documents, Records and System, in that order.
File Explorer makes a folder in Documents and moves a sample document into
it, copies its own `fexplorer.toml` from System into Documents, and sees a
paste into System and a cut from Records refused, each with its notice. Pad
opens its `pad.toml` from System by its full locator, sees a save there
refused with "This place is read-only", and saves the file as a typed name,
which Save As puts in Documents. The driver builds the shipping form unless
it is given `--linked`, so these run on the user volume as they stand:

```bash
python3 local_testing/physical_desktop_acceptance.py --applet fexp \
  --akashic-root . --megapad-root ../megapad \
  --font assets/fonts/DejaVuSansMono.ttf --output-parent /dev/shm/journey
```

Once a run with the user volume ends, the driver checks the user volume's
image with the pinned tools: `e2fsck -f -n` passes it and its journal is
empty, and after a journey that passed, each file the journey leaves there
holds the bytes it should as `debugfs` reads them: for the canonical
journey, `notes.txt` holds the large sample's bytes, since no stage saves
it, and nothing is left at `large.txt`
(`rich_terminal_desktop_acceptance.DESKTOP_USER_VOLUME_FILES`); for the
applets', the files `rich_terminal_applet_journeys.USER_VOLUME_FILES` names.
`user-volume-check.json` beside the evidence records each check.

`test_user_volume.py` mounts, refuses and misses the volume, boots Desk with
Pad in the three outcomes of the boot policy, and saves a document that the
host's `e2fsck` passes and a second boot reads back.

`test_user_volume_killed.py` is the killed run. Each writer's operation runs
once on the simulator under a storage observer, and each flush in turn
becomes a cut: the medium as the first request after that flush finds it.
A fresh machine mounts each cut and runs the operation's own recovery, and
the host's `e2fsck` recovers a copy in preen mode; both must find the state
from before the operation or the one after it, whole, and a forced check
then passes. `AKASHIC_KILLED_RUN_STRIDE=N` cuts at every Nth flush only, for
a quicker look; the full run cuts at every flush.

## Integrated Library Rabbit/Burrow qualification

The integrated executable closure was qualified at Akashic
`4b8680568a229b1bd114d3a05fa4e73f745157ab` against exact MegaPad code
`ca02a40c04840791c731dbb7c77ecd7e85eb4909`. Later comment-only and
documentation commits record the result; they are not replacements for the
tested executable checkpoint. The current compact host/static integration
matrix completed with 87 passed in 61.84 seconds.

Rerun commands use the sibling MegaPad `main` checkout; at the 2026-08-24
landing that was documentation head `b399bd0`. Executable evidence remains
anchored at its qualified `ca02a40` code ancestor.

Immediately before the documentation-only landing record that contains this
disposition, local Akashic `main` had been fast-forwarded to A* closure head
`c69fbe57cb6169c80560033e94d3d9a640ad9def` and local MegaPad `main` to M*
closure head `a8cb7995363ebd5177e7e94375abd068e322329f`. Their cached
`origin/main` refs remained respectively
`d2e9551ffc37e324bb83acf51108f506599edfd5` and
`f4b8144786001e423291b9458f24e0efa7ab70ce`; neither landing had been pushed.
This disposition record descends from those closure heads but is documentation
only, not a newly tested code checkpoint. The executable qualification remains
the Akashic/MegaPad pair named above.

Run the provider's static contract and its real public lifecycle gate with:

```bash
MEGAPAD_ROOT=/path/to/megapad \
  python3 local_testing/test_streams_library_rabbit_provider_load.py \
  --static-only
MEGAPAD_ROOT=/path/to/megapad \
  python3 local_testing/test_streams_library_rabbit_provider_load.py \
  --timeout 300
```

The runtime gate source-builds the provider and exercises its public
acquire/open, bounded cancellation, finalization, release, and lower-owner
teardown path through the live registry, capability bus, and production
capabilities. It passed at 8,085,169,445 guest steps in 209.61 seconds.

Run the complete Checkpoint-5 static contract and product journey with:

```bash
MEGAPAD_ROOT=/path/to/megapad \
  python3 local_testing/test_desk_library_burrow_capstone.py --static-only
MEGAPAD_ROOT=/path/to/megapad \
  python3 local_testing/test_desk_library_burrow_capstone.py \
  --product --timeout 1200
```

The exact product run passed at 27.1 billion guest steps in 811.14 seconds on
one core with 128 MiB external memory. Its 8,192-sector source-built image
contains 205 modules in 32 linked chunks; the free-space ledger was 4,731
sectors after build, 4,292 at its minimum, and 4,452 after final teardown. The
30-billion-step whole-journey ceiling is a checked Checkpoint-5-only bound;
Checkpoint 4 retains its separate 24-billion-step contract. This product run
is heavyweight: run it sequentially, never concurrently with the provider
runtime gate or another smoke, integration, or persistence test. The exact
call/replay/data-plane/teardown assertion and space ledger is recorded in
[`docs/tui/desk-library-burrow-checkpoint5.md`](../docs/tui/desk-library-burrow-checkpoint5.md).

## Ext4 compatibility profile

The writable ext4 qualification described here targets the explicitly staged
**controlled/trusted-local preview**. It does not qualify a general-purpose,
multi-user, or drop-in production filesystem. References below to a production
path or production-closed operation mean the real driver path and its exact
per-operation envelope; the ordinary ext4 binding remains read-only and the
profile's general release gates remain open.

The ext4 format contract is pinned in
`docs/utils/fs/ext4-compatibility-profile.md` and mirrored by the
machine-readable `toolchain/image/ext4-profile/manifest.json`.  It requires one
source-built e2fsprogs v1.47.4 prefix; ambient `PATH` tools are deliberately
rejected.  Generate the four geometry images plus the supplemental
`read-side-1k-i256` image and run the profile gates with:

```bash
python3 local_testing/generate_ext4_profile_fixtures.py \
  --tool-dir /absolute/e2fsprogs-1.47.4-prefix/sbin \
  --output-dir local_testing/out/ext4-profile

AKASHIC_E2FSPROGS_TOOL_DIR=/absolute/e2fsprogs-1.47.4-prefix/sbin \
  python3 -m pytest -q local_testing/test_ext4_profile.py

AKASHIC_E2FSPROGS_TOOL_DIR=/absolute/e2fsprogs-1.47.4-prefix/sbin \
  python3 -m pytest -q local_testing/test_vfs_ext4.py

AKASHIC_E2FSPROGS_TOOL_DIR=/absolute/e2fsprogs-1.47.4-prefix/sbin \
  python3 -m pytest -q local_testing/test_vfs_replace_ext4.py

AKASHIC_E2FSPROGS_TOOL_DIR=/absolute/e2fsprogs-1.47.4-prefix/sbin \
  python3 -m pytest -q local_testing/test_vfs_copy_ext4.py
```

`test_vfs_replace_ext4.py` is a unit of its own that imports the ext4
harness. It runs checked replacement (`vfs-replace.f`) on the 64 MiB image
through the staged-write binding, where a save publishes by one rename. Its
power-cut tests rebuild the medium as it stood after a write of one save,
mount it, recover, and require the old file or the new one whole. An
ordinary run cuts on either side of every commit block and after every
eighth write, and the unit takes seven minutes; `AKASHIC_SAVE_CUT_STRIDE=1`
cuts after every write, which takes seventeen minutes for those tests alone.

`test_vfs_copy_ext4.py` is a unit of its own that imports the same harness.
It copies and moves files (`vfs-copy.f`) between the 64 MiB image and a
RAM volume in the same machine, and within the image, runs one copy out of
space on a volume a filler file leaves with 39 free blocks, and checks the
medium with the pinned `e2fsck` and `debugfs`. It takes about seven
seconds on the simulator.

### On the emulator or the simulator

The ext4 tests run their journeys on MegaPad's simulator unless
`AKASHIC_EXT4_BACKEND=emulator` chooses MegaPad's emulator.  The five
files that use the ext4 harness, `test_vfs_ext4.py`,
`test_vfs_ext4_user_volume.py`, `test_vfs_ext4_retained_orphan.py`,
`test_vfs_replace_ext4.py` and `test_vfs_copy_ext4.py`, take their machines
from the harness in `test_vfs_ext4.py` and from `machine_backends.py`.  The
simulator needs its native extension built in the MegaPad that
`MEGAPAD_ROOT` names (`make build` there).

The emulator runs the BIOS, KDOS and the driver instruction by instruction
and moves every storage request one byte at a time; it is the
device-faithful reference.  The simulator evaluates the same source
semantically, loaded in the emulator snapshot's order: KDOS, the FAT
harness's closure and test words, CRC, bitset and the ext4 driver, and for
the save tests `vfs-replace.f` and their words, and for the copy tests
`vfs-copy.f`'s closure and theirs.  Both machines' storage controllers take
the same planted faults and record the same admitted
requests, from one definition in MegaPad (`docs/storage-faults.md`), so a
test plants a fault for the Nth write, flush or read and reads the request
trace the same way on either.

A journey reports what each of its lines printed, without the BIOS's echo
of the line or its prompt, and a marker counts as emitted when a line
printed it as the whole of its output, as the old check of the emulator's
transcript required.  The BIOS reads its terminal a line at a time and
carries an open definition or interpreted `IF` from one line to the next;
the simulator evaluates complete source, so lines that leave one open are
evaluated together with the lines that close it.  An error on the simulator
ends the journey, and the test fails with the error's message.

Step budgets are written in emulator instructions.  The simulator counts
semantic steps and takes a quarter of each budget, since its journeys took
0.19 to 0.21 of the emulator's steps for the same work on the standing
sample; a budget therefore keeps the same margin on both.

The simulator's machine is loaded once per test process and each journey
runs on a clone of it: the process forks, and the clone, which shares
every page with its parent until one of them writes it, attaches the
medium, runs the lines and sends back what they printed, the request
record and the final medium's hash.  Loading the machine took 0.84 to
0.90 s on 2026-11-16 and an empty clone 3 ms, so a test file pays the load
once rather than once a journey.  The save tests' `Machine` keeps its
clone for the whole test and reaches it through a pipe; its medium is
then a shared mapping, so the test reads the guest's writes as before.

A recovery journey's backing file starts as its patched medium, and each
successful flush writes into it the sectors changed since the last flush,
on both machines; a write-protected medium is never saved.

Two tests read the emulator processor's CRC registers through `configure`,
and two print the device's cycle count for a listing.  These run on the
emulator whichever backend is chosen.  The simulator cannot hold a storage
request stalled, and no ext4 test plants a stall.  The four files take
about a fifteenth of the emulator's time on the simulator
([`evidence/ext4-on-simulator-20261116.md`](evidence/ext4-on-simulator-20261116.md)),
which is why it is the default.

The emulator stays the reference.  An ext4 slice ends with the standing
sample run on it by node id, and the four files run whole on it at the end
of each step of the release plan and in the release's final run.
fantasy-engine's test tool keeps those whole runs as units of their own,
`akashic:local_testing/test_vfs_ext4.py@emulator` and the like, in its
`final` set, so their record stands apart from the simulator's.

The shared FAT/ext4 emulator snapshot uses 64 MiB of external memory: KDOS
owns its established 32 MiB userland dictionary zone and the remainder holds
the VFS test arena and loader allocations. Snapshot construction requires an
exact userland-ready marker, so a capacity refusal cannot silently fall back
to compiling drivers into Bank 0.

`test_vfs_ext4.py` then mounts those same images through the clean read-only
ABI-1 binding.  It covers checksummed linear and HTree directories, depth-1
real external extents and bounded traversal through the profile depth limit,
legacy direct/single/double/triple maps, allocation-bitmap cross-checks,
special-inode metadata and unsupported opens, namespaced/raw-ACL xattrs, and
bounded generic symlink traversal including a live block-backed target.  Its
corruption cases include HTree and extent-node checksums, allocation
disagreement, and duplicate/overlapping xattr records. The suite also authors
a private checksum-v3/64-bit JBD2 log with the pinned `debugfs`, and generates
a second 8 MiB journal with pinned `mke2fs` to cross the canonical 4 MiB
fixture size. Checksummed transactions are relocated above logical block 4095
and across the ring end. Standard 64-bit revoke records are exercised in a
three-pass committed-prefix/revoke/replay flow: later committed revokes
suppress same-or-earlier home images, a still-later descriptor remains
replayable, and an incomplete revoke grants no authority. Revoke lookup is
arena-derived and transaction-ID-wrap aware; the 8 MiB case also crosses the
ring end between descriptor data, commit, revoke, and the following commit.
Multi-record collisions, malformed counts and block addresses, and a
same-transaction revoke of a proposed primary-super repair are all refused or
resolved before the first media write. A shared inode-table replay may update
a neighboring inode but must preserve journal inode 8 exactly. The suite exercises
arena-derived map/revoke geometry, committed replay, valid incomplete-tail
discard, pre-write corruption and physical-read-only refusal, ordered flushes,
idempotence, and both repairable and explicitly fail-closed tears in the
journal/ext4 landing sequence. The repairable matrix includes exact
sequential-prefix tears of primary witness removal for both clean landing and
write-active dirty-empty turnover; damaged locators that cannot prove that
transition remain refused. Focused private orphan recovery is qualified later
in this suite. Its external-xattr cases distinguish unique-block release from
shared-block reference decrement, count the complete allocated-inode owner set,
bind the decrement after-image and checksum into checkpoint authority, and
require the retained allocation to survive a clean remount. A two-orphan case
then proves that the next transaction reclassifies the remaining singleton as
a release, restores canonical allocation accounting, and leaves the freed
xattr payload unchanged. The complete
crash/interoperability matrix, checksum-torn tail classification, ACL
enforcement, and every user-visible mutation remain outside this replay gate.
This remains an explicit-volume emulator suite rather than a default boot-image
or automount profile.

Bounded synthetic cases also qualify the private writer workspace without
issuing storage writes or flushes. They cover exact one-allocation sizing and
reuse, mount-owned `WRITER-CURRENT` admission, clean head/sequence rebasing,
1 KiB and 4 KiB descriptor/revoke geometry, checked arithmetic, guard-inclusive
journal-ring reservation with guard-exclusive `s_max_transaction` accounting,
full-block after-image ownership and CRCs, hash collisions and forged-index
rejection, metadata/revoke cancellation, ordered-data/revoke conflicts, atomic
capacity failures, abort zeroization, and malformed persistent-layout guards.

The 1 KiB writer fixture separately qualifies private clean-to-`RECOVER`
activation. An independently derived `AKW1` guard/primary pair checks the exact
write/flush order, durable dirty-super and empty checksum-v3 result,
write-active publication, and continued staging/abort behavior without any
descriptor or commit emission. Injected sequential-prefix failures cover guard
preseed, guard publication, primary publication, ext4-super update, witness
clear, and guard retirement. Each row must latch the original fault and phase,
force the VFS read-only/dirty, and remount through the forward-only `AKW1`
resolver and existing `AKR1` clean landing with no home write. Follow-on rows
tear the resolver's own dirty-super and standard-primary completions and require
a third mount to converge; fresh-primary UUID and sequence drift must also fail
before any activation write or flush.

The same 1 KiB fixture now qualifies one private durable transaction after
activation. It stages one escaped metadata after-image, one ordered-data home
image, and one 64-bit revoke, then checks the exact serial trace: ordered data,
descriptor, payload, revoke, invalid-byte commit preseed, zero sentinel, body
flush, invalid and valid active-guard publication, identical active-primary
publication, exact reread proof, and final commit/flush. The host independently
reconstructs and verifies descriptor/tag, payload, revoke, commit, and
superblock CRC32C; checks that the primary and guard are standard active
checksum-v3 images; proves the metadata home block is still unchanged while
ordered data is durable; and requires `COMMITTED` to retain all after-images
and refuse retry, abort, or another transaction.

A bounded multi-batch case stages 63 metadata after-images, one ordered-data
image, and 126 revokes. This is the smallest 1 KiB transaction that requires
two descriptor blocks and two revoke blocks. It starts the reservation three
blocks before the journal-ring end so the first descriptor's payload run
crosses from logical block 4095 to logical block 1, then independently verifies
every descriptor tag, journal UUID slot, escaped payload, revoke entry,
checksum, commit, and sentinel. A same-session remount must replay all 63
metadata payloads, parse all 126 revokes with zero matching tag hits, leave
every revoke-named home unchanged, reset the clean journal, and rebase the
existing workspace without arena growth.

A persistent write-active case stages one metadata after-image, one ordered
data image, and one revoke with the guard derived at `s_maxlen-3`. Its exact
same-session lifecycle is `A + E1 + C + E2 + U[C + D]`: one initial `AKW1`
activation, two independent emission/commit cycles, one explicit checkpoint,
then public unmount entered while the second transaction remains `COMMITTED`.
Unmount performs its required checkpoint `C` before clean deactivation `D`.
Each checkpoint performs an ordinary complete log scan followed by a lockstep
retained-authority scan before an exact six-write trace: metadata home, invalid
`AKG1` reset guard, valid reset guard, witnessed empty primary, standard
witness-free primary, and guard retirement. The binder compares every
descriptor home and unescaped payload and every revoke identity in emitter
order, requires exact retained stream exhaustion, and admits only the all-zero
emitted sentinel. The existing 63-metadata/126-revoke ring-wrap case also runs
this binder across both descriptor batches and both revoke batches.
Independently checksummed descriptor-home, payload, revoke-home,
revoke-high-word, and nonzero-sentinel mutations prove that generic JBD2
scanning can accept coherent media which checkpoint must still reject before
its first write or flush.

Checkpoint flush boundaries separate home durability from release and each
reset/authority transition. Checkpoint does not write the ext4 superblock:
`RECOVER`, `WRITE-ACTIVE`, and VFS dirty remain set, so `E2` begins without a
second activation or arena growth. The lifecycle starts the journal sequence
at `0xfffffffa`, crosses the wrapping 32-bit transaction/reset sequence
boundary, checks the first checkpoint's persisted empty-journal head and
sequence directly, and derives and verifies the final sequence across the
unmount checkpoint and deactivation. It also checks full free space, every
entry/hash slot, every byte of the retained metadata and data image regions,
and the final `IDLE` workspace after the first checkpoint and clean
deactivation. Corrupting a retained image must fail checkpoint preflight
before any checkpoint write or flush.

Deactivation `D` begins with an initial flush/reload/root proof and then writes
the invalid reset preseed, valid reset anchor, witnessed primary, clean ext4
superblock, standard primary, and retired anchor, with a flush after each
authority transition. Public unmount clears readiness/current ownership, the
VFS dirty bit, and `V.BCTX` only after final reload/root/attachment proof. The
final clean image remounts without recovery I/O.

Six checkpoint fault rows apply a sequential prefix at each of those six
writes. Failures remain quarantined in the same mount and remount must converge
through the surviving authority. The home, invalid-guard, and valid-guard rows
retain the active committed log and therefore replay one metadata home image;
the reset-primary, standard-primary, and guard-retirement rows have already
crossed the durable home flush and replay zero. No row may release space or
permit another same-session transaction after a checkpoint fault.
Representative home and final-guard flush failures plus post-home and final
strict-reread failures exercise the same quarantine rule at non-write
boundaries. The first three retain the current writer publication; the final
reread occurs after publication withdrawal and proves that the invalidated
workspace cannot be reused.

Clean-deactivation qualification covers all six partial writes,
representative flush barriers (initial, reset-primary, clean-super,
standard-primary, and final-anchor), both fresh primary/anchor witness-proof
reads, and the final strict reread. Every failure returns the exact first ior
through public unmount, records the deactivation phase, forces
read-only/dirty state, retains `V.BCTX`, and makes that VFS terminal stale; a
forced retry returns `VFS-E-STALE` without more I/O. Each captured sparse image
is then mounted through a fresh VFS, converged from its surviving endpoint or
admitted sequential prefix, and cleanly unmounted. A staged transaction
separately proves that both ordinary and forced public unmount return
`VFS-E-BUSY` without waiving transaction authority.

Emission fault injection keeps the first failing ior and phase quarantined in
the same mount and requires a later mount to classify the durable endpoint and
converge forward. Primary-prefix rows exercise old-versus-active selection from
the exact standard guard. Commit-prefix rows require an invalid preseed or the
exact valid commit, never a mixed authoritative commit. Active-to-reset retry
rows exercise the `AKG1` marker/complement, sequence, and full-block CRC proof
before ordinary `AKR1` landing. A failed remount leaves the preserved writer
non-current and unscrubbed; only the authenticated clean remount may scrub its
staged/faulted state and rebase it to `IDLE`. The lifecycle matrix also forces
an attachment failure after current-writer withdrawal, proving that the
preserved workspace is structurally inspectable but unusable, and verifies
that successful clean unmount clears both binding readiness and current-writer
ownership with the block context detached.

The lifecycle rows described above are private durability qualifications, not
standalone writable-VFS claims. The suite covers activation, emission,
same-session metadata checkpoint, journal-space reuse, `COMMITTED`
public-unmount checkpointing, and clean write-active deactivation. It also
covers production-path cleanup for a substantial bounded subset of legacy and
modern orphan shapes, with staged or refusal coverage for additional shapes.
The separate public journeys now qualify the explicitly staged ext4 binding for
initialized overwrite, strict append inside an initialized partial EOF block,
allocation-backed fill of complete in-size holes, and allocation-backed growth
from exact aligned EOF. The last operation is current production capability
inside its authenticated 1 KiB/256-byte-inode envelope: a linked regular file,
no gap, exact block-aligned EOF, a nonempty request of at most one block, an
unmapped target in a depth-zero resident extent root, and a spare-slot insertion
or exact initialized coalescing edit. It is not a fixture-specific or
provisional model of growth.

The aligned-growth journey binds a `4/1/0` profile and verifies one ordered
zero-backed candidate plus the block-bitmap, primary-GDT, primary-super, and
inode-table transaction. It pins the extent map, `i_size`, `i_blocks`, inode
checksum and times, shared-vnode size/block/time publication, filesystem
free-block publication, zero suffix, hard-link readback, clean write-free
remount, and external `debugfs`/read-only `e2fsck` acceptance. Signed credit
`-4` withholds progress until journal commit. W7 tears the ordered candidate and
must leave it free, unmapped, unreachable, and report zero with no replayed
metadata; W22 tears the committed inode checkpoint home and must report full
progress, publish size/blocks/free/time before quarantine, replay all four
metadata homes without rewriting the candidate, and converge to a byte-stable
write-free remount. Gap, mixed-growth, over-block, mapped-target, depth-positive,
unmergeable-full-root, and insufficient-profile cases retain their documented
pre-I/O or dry-stage refusal boundaries.

The ordinary ext4 binding remains read-only. Linked aligned growth creates no
orphan state, so recovery breadth grows when enabled writes, external fixtures,
crashes, checkers, or field evidence make a case reachable rather than through
speculative orphan enumeration. Each later operation ratchets in under its own
reachable-state, external-tool, crash, and ABI gate; the full production goal
and complete-profile recovery and release closure remain unchanged.

The aligned-growth internal capstone passes success, policy refusal, W7, and
W22 together in 265.57 seconds with shared session fixtures. The explicitly
configured pinned e2fsprogs `debugfs`/`e2fsck` case passes separately in 105.60
seconds.

When a resolved profile closure binds directly to MegaPad networking, the
harness injects the one canonical packed `networking.f` and loads it with
KDOS `REQUIRE` immediately after `ENTER-USERLAND`. This avoids re-entering the
BIOS loader while its KDOS autoboot buffer is still live. Parser-only and
abstract-I/O profiles omit networking. The system module is neither renamed
nor linked into an Akashic deployment chunk. `networking.f` alone sets no
gateway, so a public host would be sought on the local link and every
request would wait out its time. A machine built with a network card,
`serve --nic` or a configuration with its network on, therefore configures
the link on the next line, as MegaPad's own `autoexec.f` does: a card whose
link is up, as under `--nic slirp`, takes its address, gateway and name
server from DHCP, and without one nothing is sent. Other images leave the
link alone, since the emulator's card reports its link up with nothing
attached and DHCP would wait out its retries at every boot; the smoke
profiles that reach a network set their own addresses.

The authoritative profile registry and each journey's assertions live in
`akashic_tui.py`; `--help` lists the accepted profile names. Profiles are
organized around focused library/runtime contracts, direct applet journeys,
and linked Desk journeys. Run the narrow profile for the behavior being changed
and the linked profile that owns its production lifecycle. Generated images,
terminal text, cell JSON, and PNG captures go under `local_testing/out/`.

`vfs-access-contracts` qualifies the neutral caller-owned access layer over two
independent RAM VFS instances. It covers exact range geometry, complete versus
prefix reads, streamed chunk offsets and early stop, callback and backend
failures, nested/interleaved scopes, selector and CWD restoration, exact-once
cleanup under after-effect faults, separate primary and cleanup results, busy
re-entry, idempotent close, and descriptor-leak checks. It deliberately does
not import an applet, a replacement protocol, a record envelope, or a durable
publication policy. Run it with:

```bash
python3 local_testing/akashic_tui.py smoke --profile vfs-access-contracts
```

`checked-record-contracts` qualifies the allocation-free fixed/framed record
envelope independently of VFS and every applet schema. It covers sealed
caller-owned specifications and workspaces, checked geometry, exact and future
format classification, header and payload checksums, canonical fixed tails and
framed padding, semantic callbacks, callback containment, nonmutation, hostile
aliases, same-workspace re-entry refusal, and independent nested workspaces.

`generation-pair-contracts` qualifies the path- and format-neutral A/B
selection/publication primitive. It covers absent/corrupt/fallback/newest
classification, byte-equal and divergent equal-generation candidates,
authority revocation, candidate/pair aliases, overflow, re-entry, callback
faults, inactive-slot choice, and the no-effect/maybe/durable publication
milestones. Run either focused contract with:

```bash
python3 local_testing/akashic_tui.py smoke --profile checked-record-contracts
python3 local_testing/akashic_tui.py smoke --profile generation-pair-contracts
```

The proving consumers retain their own meanings: VFSNAP owns replacement and
recovery, Library owns record schemas, Agent owns transcript paths and status
mapping, and Practice owns its head schema and readonly recovery policy. The
neutral modules do not create a generic applet, repository, or compatibility
format stack.

`gate2a-contracts` isolates the policy-neutral unsigned-start range algebra,
checked caller-bounded LSB0 bitsets, memory-span compatibility predicates and
inline caller-owned span sets, checked buffer writer, and caller-owned
scalar/locator schema initializers. It covers the range primitive's separate
validity result, signed-length and unsigned-wrap boundaries, bitset byte-span
sizing, null and logical-padding policy, prevalidated range mutation, exact
logical popcount, unambiguous clear-bit search and byte-stepping clear-run
search, empty/null policy separation,
half-open overlap and adjacency, borrowed span geometry, independent bounded
sets and writers, sticky
all-or-nothing capacity failure, decimal cell extrema, exact schema bytes,
UTF-8/type/length rejection, and the distinct 110-byte semantic RREF and
516-byte VFS-locator text bounds.
It also qualifies complete owned-value graph geometry across nested maps,
lists, blobs, and resource identifiers: root/allocation overlap, independent
graphs, malformed shared and partial ownership, fail-closed re-entry, and
dynamic scratch growth beyond the inline work and span areas.

### Library L12 qualification

The L12 gates target the current implementation directly. The pure/value/key
layer is:

```bash
python3 local_testing/test_library_model_l12.py
python3 local_testing/test_library_metadata_l12.py
python3 local_testing/test_library_document_values_l12.py
python3 local_testing/test_library_index_keys.py
```

These wrappers cover canonical entries and transitions, streamed metadata
facts, value preparation, and every ordered key family. They contain no
Library VFS path or UI.

The persistence, repository, query, and semantic-service layer is:

```bash
python3 local_testing/test_library_persistence_l12.py
python3 local_testing/test_library_repository_l12.py
python3 local_testing/test_library_repository_paths_l12.py
python3 local_testing/test_library_query_l12.py
python3 local_testing/test_library_service_l12.py
python3 local_testing/test_library_service_scale_l12.py
python3 local_testing/test_library_collection_l12.py
python3 local_testing/test_library_restore_l12.py
```

This matrix exercises current checked records/application roots, growing
ordered indexes, chunked content and metadata, exact identity/operation
directories, semantic keyset paging, streamed body verification, exact
mutations and retries, retained history, captures, tombstones, and collection
membership beyond the former fixed catalog shape. The scale fixture is
disposable synthetic setup around the unchanged public collection/service
surface; ordinary semantic and index parity remain covered by the focused
gates.

Maintenance and cold authority are:

```bash
python3 local_testing/test_library_compaction_l12.py
python3 local_testing/test_library_maintenance_l12.py
python3 local_testing/library_managed_two_boot.py --timeout 180
```

Compaction is a budgeted semantic rebuild into the other physical bank, with
explicit finalize/publish/mirror/cleanup and recovery states. Maintenance
inspection and raw export seal all eight current physical roles; repair is
limited to a fully recognized root mirror. The two-boot driver crosses a real
spawn boundary with only serialized MP64FS bytes and the printed RID, then
reopens query/read/content/receipt authority and proves an exact stale-
generation operation replay does not duplicate the document.

The Library projection and applet gates remain linked production closures:

```bash
python3 local_testing/akashic_tui.py smoke \
  --profile library-projection-owner-contracts \
  --max-steps 70000000000 --timeout 3600
python3 local_testing/akashic_tui.py smoke \
  --profile library-applet-functional-contracts \
  --max-steps 55000000000 --timeout 3600
```

The projection profile covers service-backed describe/snapshot/replace,
qualified exact reads, capture read-only behavior, lease lifecycle, quiescence,
and the eight-owner/64-lease activation bounds. The applet profile drives the
real shell, UIDL, controller, and service through create/retry, search,
preview, rename, lifecycle, history, collection filtering, bidirectional
keyset paging, reload, existing-corpus activation, and corrupt/future
nonwritable presentation.

Run the remaining persistence contracts, then the host-side storage scale and
packaging ratchets, with:

```bash
python3 local_testing/test_persistence_storage.py
python3 local_testing/test_persistence_atomic_root.py
python3 local_testing/test_persistence_btree.py
python3 local_testing/test_persistence_blob.py
python3 local_testing/test_persistence_reclaim.py
python3 local_testing/test_persistence_compaction.py
python3 -m pytest -q \
  local_testing/test_persistence_boundaries.py \
  local_testing/test_persistence_scale_model.py \
  local_testing/test_vfs_mp64fs.py \
  local_testing/test_akashic_tui_packaging.py \
  local_testing/test_refactor_inventory.py \
  local_testing/test_refactor_functional_baseline.py
python3 local_testing/refactor_inventory.py --check
python3 local_testing/refactor_functional_baseline.py --check
```

The scale model distinguishes corpus size from bounded RAM work and checks
tree height, point/range work, streamed content, page reclamation, and
compaction budgets. Emulator cycle counts remain model measurements rather
than FPGA or storage-device latency. No current Library qualification requires
ext4.

The Streams qualification path is intentionally split by boundary:

- `streams-contracts` covers the owned feed model and typed capabilities.
- `streams-draft-contracts` covers the draft record and replacement primitive.
- `streams-persistence-contracts` covers normal applet load/save/recovery.
- `streams-source-registry-contracts` covers the pointer-free bounded source
  model, exact revisions, validation, and canonical unused records.
- `streams-source-store-contracts` covers the versioned source record, CRC,
  staged replacement, recovery, fail-closed states, and buffer isolation.
- `streams-source-owner-contracts` covers lifecycle loading, optimistic durable
  mutations, sanitized capabilities, and actual Agent-principal authority,
  operand-seal, reviewed-commit, and replay behavior.
- `syndication-contracts` covers the reusable JSON Feed 1/1.1, RSS 2.0, and
  Atom 1.0 codecs and the chunk arena they decode into: format-specific models
  sized to the document, feeds past eight entries, long fields and documents
  past 128 KiB, the caller's budget and its capacity status, the XML
  validator's growing tables, the narrow shared item projection, and the
  fixture generations. `test_streams_recorded_feeds.py` runs it.
- `media-type-contracts` covers the reusable bounded, caller-owned media-type
  syntax model, decoded parameters, bounds, and transactional failure behavior.
- `readable-text-contracts` covers reusable inert plain-text and strict-HTML
  projection, UTF-8/entity behavior, overlap rejection, bounds, and failures.
- `local_testing/fixtures/syndication/` is the library-owned JSON Feed, RSS,
  and Atom qualification corpus exercised by `syndication-contracts`.
- `local_testing/fixtures/streams/` holds `desk-timeline.json`, the Bluesky
  author feed that Desk with Streams alone shows on its Bluesky page.
- `streams-xio-contracts` covers the explicitly composed Streams/XIO contract
  using injected port callbacks: submission, completion, actor rollback, stale
  results, and cleanup. It is offline integration evidence, not live-network or
  Desk-responsiveness evidence.
- `public-author-feed` covers bounded request/admission behavior and cooperative
  buffered HTTP lifecycle with deterministic partial-I/O callbacks.
- `tls-port` covers the native connector's deterministic phase progression,
  post-DNS public-address admission, policy override/mutation hardening,
  cancellation, graceful close, and bounded abort fallback without external
  network access.
- `test_kdos_tls_inbound_vertical.py` is the unprivileged source-mode inbound
  capstone. Two independent Python `ssl.MemoryBIO` TLS 1.3 clients traverse
  the real KDOS listener, the persistent Akashic accept owner, the shared NIO
  TLS port, and HCONN. It proves HTTP bytes, certificate and ALPN identity,
  bidirectional close-notify/FIN, listener reuse, and exact final resource
  cleanup without TAP or host networking.
- `test_kdos_tls_inbound_failures.py` is the companion real-wire recovery
  capstone. It proves immediate and post-claim cancellation, cleanup blocked
  for one operation by foreign KDOS network ownership, a real handshake
  deadline, deterministic malformed-ClientHello rejection, exact reset and
  lower-authority retirement, then a fresh authenticated NIO byte exchange
  and graceful close on the same listener.
- `streams` covers the standalone timeline, context, search, and draft UI.
- `desktop-streams` covers real launcher-driven source create/toggle/removal,
  exact source/draft persistence, close, relaunch, and recovery through Desk.
  Its launcher now uses the production online composition; no fixture, source,
  actor, or startup tile is preseeded.
- `streams-multiprotocol-composition` is the focused no-network composition
  gate for the reviewed vertical. It configures the authorized production
  syndication provider and the production public Bluesky provider. It
  registers no trust: the vertical verifies against the machine's global root
  set, which Desk registers from its origin.
- `desktop-streams-vertical` is the opt-in TAP-facing product journey. In one
  Desk-hosted Streams instance it fetches and visibly retains the reviewed RSS
  source, fetches a public Bluesky author feed through AT Protocol XRPC, then
  returns to Sources and proves the RSS result remains visible before clean
  close. This is a real public-XRPC-plus-syndication vertical, not evidence of
  authenticated PDS participation, repository writes, raw sync, subscriptions,
  or a general arbitrary-host feed policy.
- `desktop-agent-hardening` keeps Streams live while proving Desk exposes only
  its two sanitized Observe operations in ordinary read/assist facets.
- `streams-live-public` is the opt-in TAP-facing component journey; it directly
  ticks the XIO service, Streams component, and network loop.

The deterministic `tls-port`, `public-author-feed`, and
`streams-xio-contracts` gates pass in the current tree. The exact
`streams-live-public` command below also passes over the real TAP path through
DNS, TCP, authenticated TLS 1.3, HTTP, provider admission, feed decoding, and
owner commit. It remains a focused component journey rather than a
Desk-hosted responsiveness journey. The connector records cycles per poll,
but the complete live certificate-chain and signature phases do not yet have a
measured per-poll CPU ceiling. Context cleanup also does not prove that every
machine-global KDOS TLS/cryptographic scratch buffer has been sanitized.

Run the inbound secure-server capstone against the landed MegaPad `main`
checkout:

```text
MEGAPAD_ROOT=/path/to/megapad \
  python3 -m unittest local_testing.test_kdos_tls_inbound_vertical
MEGAPAD_ROOT=/path/to/megapad \
  python3 -m unittest local_testing.test_kdos_tls_inbound_failures
```

The no-network construction/configuration gate is:

```text
python3 local_testing/akashic_tui.py smoke \
  --profile streams-multiprotocol-composition \
  --max-steps 9000000000 --timeout 300
```

Its linked image builds, but the current checkpoint has not recorded a PASS:
the latest bounded run stopped before autoexec at 355,500,000 guest steps and
180 seconds with no guest output. The combined Desk-hosted live witness is
also intentionally opt-in and not yet recorded as passing:

```text
python3 local_testing/akashic_tui.py smoke \
  --profile desktop-streams-vertical --nic tap:mp64tap0 \
  --max-steps 9000000000 --timeout 300
```

The profile authorizes only
`https://foo-dogsquared.github.io/hugo-theme-more-contentful/feed.rss`;
the public actor used by the journey is
`did:plc:z72i7hdynmk6r22z27h6tvur`. The ordinary configured provider remains
fail-closed without a host-supplied authorization policy.

The synthetic Streams page lives at
`local_testing/fixtures/atproto/timeline.json`. The harness copies it into the
guest test namespace as `/testing/streams/timeline.json`; it is qualification
input, not an `akashic/atproto` runtime resource or an applet fallback feed.

Closures that exceed MP64FS's entry or byte limits are linked into
dependency-ordered native Forth chunks under `/.akashic/`, each held to a
stable 120 KiB evaluation budget. This includes the full Desktop and several
large focused Agent/provider profiles; smaller profiles keep ordinary
per-module `REQUIRE` loading. MegaPad's larger `networking.f` remains a
separate system module and KDOS reads its validated extents in guarded
255-sector batches before the Akashic chunks. Linking and deployment-only
comment stripping change only generated images, not source organization,
executable tokens, or runtime ABI. The copied KDOS source receives the
narrower safe transform: only blank
and full-line backslash-comment lines are omitted.

Smoke journeys assert semantic application behavior in the guest, not only boot
markers or screenshots. Focused contract profiles cover bounds, ownership,
failure cleanup, and stack balance; applet profiles cover user interaction; Desk
profiles cover the linked lifecycle and Practice boundary. Keep detailed
assertion inventories beside the corresponding profile implementation so they
cannot drift from this README.

The audio qualification path has no host audio-device dependency and does not
claim that numerical checks establish aesthetic quality. Run it with:

```bash
python3 local_testing/akashic_tui.py smoke \
  --profile audio-contracts --max-steps 2500000000 --timeout 180
```

The guest leaves bounded mono FP16 buffers and one encoded WAV alive for the
duration of the smoke session, while the headless machine records exact raw
S16 and converted FP16 AudioOut submissions without requiring an audible host
sink. The host reads those exact mapped-memory spans and capture bytes,
recomputes its own time- and frequency-domain results, and writes the FP16
vectors, `audio-output-{raw,fp16}.s16le`, `tone.wav`, and a JSON report under
`local_testing/out/audio-contracts/`. This is deliberately separate from
subjective audition; `aplay local_testing/out/audio-contracts/tone.wav` is an
optional human check after the deterministic contracts pass.

Run the focused profile plus `desktop-agent` before changing shared TUI, VFS,
agent, or app-shell behavior. The normal suite is fully native and offline.
The OpenAI profiles use deterministic in-guest fixture credentials and
transports; they never contact OpenAI or require a developer API key.

The substrate and lifecycle regressions also have focused production-emulator
drivers:

```bash
python3 local_testing/test_guard.py
python3 local_testing/test_vfs_replace.py
python3 local_testing/test_applet_close.py
```

The applet-close driver deliberately isolates the guarded APP-SHELL contract;
run the `desktop` and `desktop-agent` profiles for the full linked Desk
lifecycle.

The default Desk Practice validator is structural. CRC and record validation
detect corruption and torn envelopes, but do not authenticate a hostile
replacement or validate a manifest/schema object graph. A development image
names the development Practice's description
(`toolchain/image/development-practice.toml`), which the build enrolls into
the image's home through the guest's own Practice code
(`docs/runtime/practice-enroll.md`); its boot writes no Practice. The
recovery profiles name none, so their homes hold no valid head, and they
prove fail-closed startup, not an inspection or repair console.

`CBR-SIZE` is 512 bytes and includes the semantic resource ID plus the typed
operand seal's canonical length, SHA3-256 digest, and seal state. A zero
resource ID is the legacy/non-lens default. Precompiled code that allocates an
older request-record size must be rebuilt.

MP64FS test images support 15 through 65,536 sectors (32 MiB). The guest derives
a one- through sixteen-sector allocation bitmap from media capacity, and the
directory and data starts follow that bitmap uniformly. Profiles declare their
required media capacity; the complete Desktop family uses the full 65,536
sectors while smaller focused profiles retain only the capacity they need. The
complete Desktop family stores its linked Akashic source verbatim in checked
`AKSRC001` containers. The stored codec removes decompression from cold boot
without weakening source integrity or evaluation. This remains a cold build:
`coldsrc.f` validates, checksums, and compiles every source chunk through
`SOURCE-EVALUATE-CHECKED`.
It is not a compiled dictionary cache. Focused profiles may omit unrelated
large-file fixtures, but they must not omit production modules or resources in
their declared scope. Generated images also omit non-executable blank/comment
lines; production source and the declared component set remain unchanged.

The revision-bound
[2026-08-29 rich Desktop cold-source ledger](evidence/rich-desktop-cold-source-20260829.md)
records the stored/LZSS comparison through the exact Desk-entry boot marker.
Stored source saved 22.12 seconds and 1.236 billion guest instructions, while
the same run also exposed sharply increasing normalized source-load cost in
later equal-sized chunks. The ledger preserves that dictionary-growth lead and
the distinction between guest instructions, emulator wall time, and projected
hardware cycles; it is diagnostic evidence, not rich-terminal acceptance.

The revision-bound
[2026-09-02 full rich Desktop acceptance ledger](evidence/rich-desktop-full-vertical-acceptance-20260902.md)
records the current selected software/reference-view vertical at Akashic
`4b6a475` and MegaPad `29bdfd6`. It covers the ordinary Desk, Pad, Daybook,
launcher-overlay, and Sound Lab journey with exactly `RET_CORE |
RET_INSTRUMENT | RET_CONTROLS | RET_CONTROL_COLLECTIONS`, post-flip offer
acknowledgement, and input bound to exact acknowledged offers. The earlier
[semantic-collections ledger](evidence/rich-desktop-collections-acceptance-20260902.md)
remains historical evidence for its narrower executable head. Neither run
qualifies physical UART or panel completion, reset/resize, persistence, or
sustained cadence. The physical `accept` journey is a heavyweight sequential
gate and remains subject to the repository resource-approval rules.

The canonical `accept` journey has 68 stages. Stages 1-11 drive Desk, Pad's
File menu, an edit, a Daybook task and Pad's tabs. Stages 16-21 focus File
Explorer, open its ordinary View menu and close it, then do the same with
Daybook's Go menu; each menu is opened through its exact acknowledged hit
target and closed with Escape against its complete acknowledged popup.
Stages 28-68 are the pointer journey through File Explorer, Pad and Daybook,
text that mixes scripts in Pad and Daybook, File Explorer's document and
picture previews, and Pad's Markdown link. Stages 12-15 and 22-27 belong to
Sound Lab and run only when the Desktop composes it: Desk's launcher opens
it, its instruments go live, and its exact-value prompt sets and renders a
new frequency. The first release's Desktop does not compose Sound Lab
(decision 35 of fantasy-engine's release plan), so its journey goes from
stage 11 to the menus and from the menus to stage 28. The menu stages were
first run through an untracked wrapper, `physical_menu_acceptance.py`; the
September 12–17 evidence ledgers cite that wrapper as provenance. The
journey is now built into the tracked harness, so no wrapper is needed.

Run the regression gate through the guarded launcher. It selects the native
simulator, stops the process group at the 900-second watchdog or 3.5 GiB
aggregate RSS, and requires both source trees to stay clean for the whole run:

```bash
python3 local_testing/physical_desktop_acceptance.py \
  --akashic-root . --megapad-root ../megapad \
  --font assets/fonts/DejaVuSansMono.ttf \
  --output-parent local_testing/out/physical-desktop
```

The launcher builds the Desktop's shipping form, with its modules as token
forms on the system volume and the user volume's places, and runs the
journey there; `--linked` runs it on the linked form, the modules in linked
chunks on the boot volume ("The shipping form and the linked form" above).
Plain `akashic_tui.py accept --backend simulator` runs the same journey, on
the same default form, with only its own 900-second timeout.

The same journey also runs on the Desktop fantasy-engine ships, which the
`fantasy-engine` command builds and serves:

```bash
python3 local_testing/physical_desktop_acceptance.py \
  --through-command ../fantasy-engine --cache-dir /dev/shm/fe-cache \
  --font assets/fonts/DejaVuSansMono.ttf \
  --output-parent local_testing/out/physical-desktop
```

The launcher copies the shipped configuration under a name of its own with
the journey's 280 by 84 terminal, runs it with `fantasy-engine run
--no-viewer --debug-access`, and drives the journey with `accept --attach` on
the socket the command names. In release mode, the default, the command
builds the components at the commits its lock file records, and the journey
runs from the assembled Akashic, so the evidence names the lock file's digest
and the commits the session manifest records, with no git involved.
`--workspace DIR` runs development mode instead, over that workspace's
checkouts, which must be committed. The configuration settles the form and
the server, so the build and server options do not apply.

`--configuration everyday --journey-build` runs Everyday's journey
(`rich_terminal_everyday_journey.py`) on the Everyday configuration
fantasy-engine ships instead: Pad saves a line in a sample note, File
Explorer previews `sample.pdf`, Daybook shows the realized calendar at the
sample day, the Agent under Practice assist names the tools it is offered,
reads the agenda and a PDF by name and makes a reminder and a draft, each
after the person's review, Streams refreshes a bound feed through the
recorded network, and Library, opened from Desk's launcher, shows the draft
in the drafts collection. The harness builds no image of its profile,
`desktop-apt1-everyday`; only the command builds Everyday.

For testing, `--terminal-link-pace BYTES_PER_SECOND:FRAME_US` on the launcher,
or on `akashic_tui.py serve` and `accept`, makes the hosted terminal take the
guest's bytes no faster than that rate, as a real serial link would, and ask
for picture chunks the link carries in one FRAME_US frame time. Every frame
crosses the paced link, so a slow pace slows the whole run. With `--applet
fexp` the journey then also checks that the screen keeps answering input while
the sample picture uploads: once the terminal has taken some of its chunks, an
EXPAND on the folder tree must come back in a frame the terminal commits while
the upload is still open, and more chunks must follow before the picture
shows. `100000:1000`, chunks of 100 bytes, gives the sample about 640 chunks.
The pace is a test setting, not a model of any particular link.

`--applet photo` runs Desk with File Explorer holding a real photograph,
`assets/pictures/spice-market.qoi`, 2160 by 1620 pixels. Its journey selects
the photo, shows its Preview, and requires the copy the terminal shows to be
made for the area: fitted inside the picture's rectangle in the viewer's
pixels, it fills one side exactly and keeps the photo's shape, so the
renderer never enlarges it. The photo takes about 6.6 billion guest steps to
show the first time, near four minutes on the simulator, so this check has a
600-second timeout.

## Opt-In Live Network

The live profiles require a network card: `--nic slirp`, or `--nic
tap:mp64tap0` on a user-owned TAP interface, which the runs recorded below
used. From the workspace root, the setup script creates or reuses `mp64tap0`,
enables forwarding and masquerading, and then exits:

```bash
sudo local_testing/setup_codex_live.sh
```

The Streams live-public profile uses the native cooperative open, close, and
cancellation callbacks. It is a focused component journey, not by itself a
full Desk responsiveness journey, and it accepts no app password or other
credential. Its loop yields between adjacent connector phases so an admitted
ARP or DNS response can advance into the next outbound phase without putting
the CPU to sleep prematurely. On 2026-07-16 the exact command below passed with
`STREAMS LIVE PUBLIC PASS checks=23` after 2,309,503,523 emulator steps in
30.72 seconds. This is the final-tree revalidation after general ticket
extension-uniqueness and loader exception-cleanup hardening:

```bash
python3 akashic/local_testing/akashic_tui.py smoke \
  --profile streams-live-public --nic tap:mp64tap0 \
  --max-steps 5000000000 --timeout 300
```

The chronological failure analysis and final bounded report are retained in
`local_testing/evidence/streams-live-public-20260716.md`. The successful run
keeps certificate and hostname verification enabled. It accepts bounded,
authenticated TLS 1.3 `NewSessionTicket` messages without implementing or
claiming session resumption; unsupported post-handshake messages still fail
closed.

The separate Codex TLS gate authenticates both hosts with the native KDOS TLS
stack but sends no application request:

```bash
python3 akashic/local_testing/akashic_tui.py smoke \
  --profile codex-live-tls --nic tap:mp64tap0 \
  --max-steps 5000000000 --timeout 300
```

Both hosts, `auth.openai.com` and `chatgpt.com`, verify against the machine's
global root set (`docs/net/web-roots.md`). The gate declares a place over the
boot volume and registers the set before it freezes the trust registry, as
Desk does from its origin. Roots change only through the set's reviewed
refresh, never through a network download.

The live gate uses MegaPad's standards-only public ClientHello. Private
MegaPad hybrid suites and groups are not offered to OpenAI endpoints. On
failure, the report includes both Akashic's broad transport error and KDOS's
native handshake-phase status, plus a bounded TAP frame trace.

After that keyless gate, the focused device-flow probe can be kept alive for a
browser authorization run:

```bash
python3 akashic/local_testing/akashic_tui.py serve \
  --profile codex-live-auth --nic tap:mp64tap0 \
  --socket /tmp/akashic-tui.sock
```

The `desktop-codex-live` smoke journey automatically focuses Agent, opens F9,
starts login, and verifies that the guest reaches the displayed-code state.
Use `serve` for a watched login that must continue through browser completion,
catalog discovery, and conversation.

The Anthropic live check runs one tool turn and a follow-up against
`api.anthropic.com` through the Agent's Anthropic provider, its source and the
Agent's runtime (`docs/tui/applets/agent/anthropic.md`). It spends money on the
account whose API key it uses, so it runs only when a person starts it. It
runs over the user-mode network, slirp, which needs no TAP device. The
smoke command reads the key from `ANTHROPIC_API_KEY` when it runs, refuses
before it builds anything when the variable is unset, and writes the key
into the buffer the guest names on its screen; the image, the screen and the
log never hold it, and the guest zeroes the credential before it passes:

```bash
read -rsp 'Anthropic key: ' ANTHROPIC_API_KEY && echo && export ANTHROPIC_API_KEY
python3 akashic/local_testing/akashic_tui.py smoke --profile anthropic-live \
  --nic slirp --max-steps 30000000000 --timeout 900
unset ANTHROPIC_API_KEY
```

`read -rsp` asks for the key and takes it without echoing it or leaving it
in the shell's history.

It prints each run's size, its thinking blocks and its longest signature, and
ends with `ANTHROPIC LIVE PASS`. It passed on 2026-11-29 with 11 checks in 28
seconds: the tool turn's run took 1,634 bytes, with one thinking block whose
signature is 984 bytes, and the follow-up's 209 bytes, without thinking.

## Shared Live Environment

Start the machine owner:

```bash
python3 local_testing/akashic_tui.py serve \
  --profile desktop --socket /tmp/akashic-tui.sock
```

For native Codex account access after the credential-free gate passes:

```bash
python3 local_testing/akashic_tui.py serve \
  --profile desktop-codex-live --nic tap:mp64tap0 \
  --socket /tmp/akashic-tui.sock
```

Attach the viewer from the workspace root in another terminal:

```bash
python3 megapad/session_viewer.py \
  --socket /tmp/akashic-tui.sock \
  --font akashic/assets/fonts/DejaVuSansMono.ttf \
  --title "Akashic TUI"
```

The viewer and automation clients share the same guest. `session_ctl.py`'s
commands other than `send`, `key`, `resize` and `shutdown` need a server
started with `serve --debug-access`. Control it with:

```bash
python3 megapad/session_ctl.py --socket /tmp/akashic-tui.sock status
python3 megapad/session_ctl.py --socket /tmp/akashic-tui.sock network
python3 megapad/session_ctl.py --socket /tmp/akashic-tui.sock forth \
  _ASHELL-LAST-TICK DESK-DESC
python3 megapad/session_ctl.py --socket /tmp/akashic-tui.sock peek 0x1000 4
python3 megapad/session_ctl.py --socket /tmp/akashic-tui.sock key alt+1
python3 megapad/session_ctl.py --socket /tmp/akashic-tui.sock send "hello"
python3 megapad/session_ctl.py --socket /tmp/akashic-tui.sock resize 120 36
python3 megapad/session_ctl.py --socket /tmp/akashic-tui.sock capture \
  --text akashic/local_testing/out/live.txt \
  --json akashic/local_testing/out/live.cells.json \
  --png akashic/local_testing/out/live.png
```

In the agent desktop profiles, `Alt+1` focuses Pad, `Alt+2` File Explorer,
`Alt+3` Daybook, `Alt+4` Grid, and `Alt+5` Agent. `Ctrl+Space` or `Alt+A` opens
Desk's global agent prompt. Desk's other shortcuts remain documented in
`docs/tui/applets/desk/desk.md`.
In Agent, F8 opens provider-neutral model/run settings and F9 opens account
access. With a choice of providers, as in the `agent-providers-ui` profile, the
settings' first field picks the provider. For the direct API providers,
`Ctrl+K` opens masked credential entry and `Ctrl+Shift+K` clears the active
credential. Codex device login shows an
external verification URL and one-time code; it does not require a guest
browser or an API key.
Bare F1-F12 keys are forwarded to the guest. Viewer controls use `Ctrl+F5` to
pause/resume, `Ctrl+F10` to pause and step one instruction, `Ctrl+R` to reset,
and `Ctrl+Q` to close only the viewer. Combined guest shortcuts such as
`Ctrl+Shift+S` are encoded with CSI-u and work from both the viewer and
`session_ctl.py`.

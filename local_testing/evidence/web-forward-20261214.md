<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# The forwarded web listener (2026-12-14)

Release plan Part 4's forwarded port, decision D4 of the Part 6 design, lets
a browser on the computer that runs a machine reach the machine's web
listener. Desk's listener and Streams' route over the site (P6.8) could
serve a page, but under the user-mode network nothing outside the machine
reached the guest's port, and the listener's address was a setting each
configuration would have had to guess. A configuration now names the guest
port alone, and each run of the fantasy-engine command takes a port of the
host's 127.0.0.1, forwards it, writes the address into Desk's settings and
prints it. The work spans MegaPad, Akashic and Fantasy Engine.

## What it does

MegaPad's slirp module, `_mp64_slirp`, takes forwards when its network is
made: pairs of a port of this computer's 127.0.0.1 and a port of the guest.
libslirp listens on 127.0.0.1 alone and joins each connection to the guest's
port at the address DHCP hands the guest, which sees the connection come
from the gateway, 10.64.0.1. The forward is set before libslirp's thread
starts, a port the host already uses stops the network with an error naming
both ports, and the guest's own packets to the host and local addresses meet
the same refusal as before. Both servers take
`--forward HOST_PORT:GUEST_PORT` with `--nic slirp`, name each forward in
their network line, and warn at every start that any program on this
computer, another account's included, can connect to that port of the
machine.

Akashic's configuration reader takes `[[network.forward]]` with one key,
`guest-port`, which needs `[network] enabled`. A configuration forwards one
port, since the machine has one web listener, and may no longer set
`[desk.web]`, so the forward is the one key that states the listener's
port. A build opens no listener, because only a run knows the host port.
The image tool's new `settings CONFIGURATION IMAGE --host-port PORT` writes
the settings volume again through the same `settings_values` that writes
local access, with `[desk.web] listen-port` the guest port and `authority`
`127.0.0.1:PORT`. While the settings open the listener, Desk's first frame
warns at every start that it is reachable from outside the machine at that
authority; `DSET-START-WARNING` joins that sentence and the local access
warning in one notice when both apply, since Desk shows one notice at a
time. The HTTP connection owner treats 127.0.0.1 and localhost as one
authority with the same port.

Fantasy Engine's `run`, for a configuration that forwards, takes the port
its last run took while nothing else listens there, or else a free one the
system gives, keeps it in `forward.json` in the configuration's folder, has
the image tool write the settings, starts the simulator with `--forward`,
and prints `NAME's web listener is at http://127.0.0.1:PORT/` once the
server serves. No shipped configuration forwards a port.

## Choices

- **The address stays the same.** Pages and feeds name the site's address,
  so a port that changed at every run would change them. The first run
  takes a free port from the system and keeps it. Each later run takes the
  same port again while nothing listens there; its probe binds as libslirp
  does, with `SO_REUSEADDR`, so the closed connections of a run that just
  ended, which wait out a minute in TIME-WAIT on the port, do not count as a
  listener. When another program has taken the port, the run takes a new
  one, keeps it, and says the old address no longer reaches the machine. A
  port derived from the configuration's name could collide with another
  program or machine, and a host port in the file would contradict D4.
- **Both spellings of the loopback.** A browser on the same computer reaches
  the forward as 127.0.0.1 or as localhost, and the second would otherwise
  meet 421 for a request that reaches the right listener. No page from
  elsewhere can make either name its own (RFC 6761 section 6.3), so the rule
  opens nothing to DNS rebinding. It sits in the connection owner, one rule
  for any authority naming the IPv4 loopback, and the settings keep one
  authority, `127.0.0.1:PORT`, the origin the command prints.
- **One forward.** The design sketch's array spelling stays, and a second
  row is refused with its reason.
- **Each warning's text lives once.** The command's warning at every start
  is the server's, as the local access warning already is, so every
  launcher that forwards warns alike; the command adds the address line.

## Measurements

The figures come from runs that held both slots. The machine is the
end-to-end test's: Streams, lent the listener, serves a one-page site from
the user volume's `/site`, built and run through the command over the
workspace. It ran four times with the forward and four times without it,
alternating; the first run of each built its configuration, so the boot
times are the other three runs', while the requests count all four runs'.

| What | With the forward | Without |
|---|---|---|
| The command's start to the server serving | 2.96 to 3.06 s | 2.91 s each time |
| The command's start to Desk's first frame showing Streams | 3.70 to 4.08 s | 3.64 to 3.90 s |
| The command's start to the first page through the forward | 4.04 to 4.27 s | none |
| The image tool's settings write, alone | 0.127 to 0.136 s, median 0.134 s | none |
| Making the slirp network, alone | 0.021 ms median | 0.016 ms median |
| A request for the page, one after another | 255 ms median, 196 to 350 ms over 80 | none |
| A connection's SYN reaching the guest's side of the forward | 19 µs median, 22 µs at the 90th percentile, over 200 | none |

The forward adds to a boot the settings write that comes before it, about
0.13 s of the 0.15 s between the two serving times, and Desk's first frame
comes no later than run-to-run variation allows. A request takes about a
quarter of a second, and the forward's part of that is microseconds:
libslirp hands the guest a connection's first frame 19 µs after the host's
connect. The rest is the guest's TCP and Desk's listener, which Desk steps
from its 50 ms tick; 255 ms is about five ticks, as many as a connection's
handshake, request, answer and close would take if each waited for one,
which these runs did not trace. The first measured connection's SYN waited
0.5 s while libslirp learned the guest's link address. The trial's
processes held at most 564 MiB together.

## Checks

The narrow checks ran through the test selection tool in slot 1 while the
work was built, and the journeys in slot 2 on the four commits that made
it.

| Check | Run | Result |
|---|---|---|
| MegaPad's slirp suite with the forward's tests | 20261214-052530.625-f75d | passed in 21.3 s |
| The configuration reader, Desk's settings and the listener's suite | 20261214-052847.821-0084 | 3 passed |
| Fantasy Engine's machine tests, without and then with the end-to-end forward | 20261214-053132.675-0880, then 20261214-053654.074-1789 | passed in 17.7 s and 48.3 s |
| The narrow set across the three repositories, three units at once | 20261214-053654.074-1789 | 11 passed and 3 unchanged ones skipped; the refactor inventory failed on its state digest, which the start warning's two new variables move |
| The inventory with its new digest | 20261214-053924.183-200a | passed |
| Desk with Streams, shipping form | journey | PASS, 48.6 s, peak aggregate RSS 950,575,104 bytes |
| Everyday through the command over the workspace, built for a journey | journey | PASS, 170.7 s, 903,086,080 bytes |
| The physical Desktop journey, shipping form | journey | PASS, 132.6 s, 976,543,744 bytes |
| The machine tests with the reader's refusal of `[desk.web]` added | 20261214-054959.267-459e | failed: the check's configuration named a folder that did not exist, which the reader refuses first |
| The same with a configuration that names no folder | 20261214-055034.236-47e8 | passed in 49.6 s |

Every journey's user volume passes e2fsck once its journal is replayed. No
shipped configuration forwards a port, so the journeys show Desk, Streams
and Everyday running as before. The forward itself runs in Fantasy Engine's
end-to-end test, which finds a configuration that sets `[desk.web]`
refused, builds a site configuration through the command, reads Desk's
first frame over the server's socket for the warning, fetches the page
through the forward for both names of the loopback, finds another host
answered 421 and 127.0.0.1 the only address listening on the port, and runs
the machine again to find the same address. That test is also the first
check of Desk's open path with a port set and a lending row naming a
component, which the listener's note left to Publishing's journey.

The journeys ran with the worktree's own build of MegaPad's
`_megaforth_native`. Its code is main's: the two files differ only in the
compiler's version string and the build-id, because the compiler package
was updated between the two builds. That file was the first changed input
the dry run found for 320 units, so the dry run on the four commits would
have run 577 units, holding 15,992 s of recorded work. At landing, main's
`make build` rebuilds only `_mp64_slirp`: setuptools skips an extension
whose file is newer than its sources, and `_megaforth_native`'s sources are
unchanged, so main keeps its file. That file was therefore copied over the
worktree's build before the closing run, which tests the file main will
run, and the dry run fell to 278 units holding 11,627 s: 41 that always
run, `test_live_net`, 217 that read what these commits change, and 19 whose
newest passes on record were made with files other than this workspace now
holds.

## Closing checks

The closing run went through the test selection tool in slot 1, three
units at once within 3.5 GiB, over the recorded set, on akashic 2f8bc267d,
megapad 639d5183 and fantasy-engine edb0e6f, with main's
`_megaforth_native` in place.

| Check | Run | Result |
|---|---|---|
| The closing run | 20261214-055252.627-527b | 278 units ran, 11,552 s of work in 4,872 s of wall time: 277 passed, and `test_live_net` skipped all its tests, as it does with no TAP device; none failed; 793 unchanged units skipped; the units running together held at most 2.2 GiB, and 8 ran alone |
| The dry run after it | 20261214-071404.686-3e51 | would run 42 units, the 41 that always run and `test_live_net` |

## What P6.7 and P6.9 take from it

The site's origin, which P6.7's feeds need, is `http://` and the listener's
authority, `127.0.0.1:PORT`. A component the Practice lends the listener
reads the authority from the listener's own copy, and it stays the same
while the kept port stays free. A port another program takes moves the
address at the next run, so feed ids that do not embed the origin, such as
`tag:` or `urn:uuid:` names, would keep every id through such a move while
only the links change. Publishing's file (P6.9) makes the design sketch's
forward live, and its journey's driver finds the address in the command's
line `NAME's web listener is at http://127.0.0.1:PORT/`. A request through
the forward takes about a quarter of a second, and the TIME-WAIT bound of
about 256 requests a minute that the listener's note gives still applies.

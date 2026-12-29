# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Desk's composition: the applets an image holds, the boot script that
installs them, and the lenses of a development image's Practice.

The image tool composes Desk's boot from a list of applets: Desk's and each
applet's module, the records an applet starts with, each applet installed as
one of Desk's built-ins, the sandbox's policy, and the run of Desk itself.
The boot opens no applet.  The Practice an image starts with says which of
them open and which Desk offers (its manifest's entry and offered lenses);
the build enrolls it when it makes the home (ImageSpec.practice, enroll.py).
A configuration's description names its lenses itself; a development image's
is the development Practice's rules with the lenses of its own applets
(desktop_practice).
"""

from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path

from .forth import _forth_byte_buffer


@dataclass(frozen=True)
class RecordsSeed:
    """Records a Desk applet starts with, written at boot before Desk starts,
    in the home where Desk keeps that applet's records (_DESK_RECORDS_SEED).
    FORTH defines WORD, ( home -- ), which writes them in HOME through the
    applet's own stores."""

    forth: str
    word: str


# The Desktop profile composes Desk with these applets.  The same table gives
# Desk with a single applet, for checking one applet's work on the optional
# rich terminal before the full Desktop journey runs as regression.
@dataclass(frozen=True)
class DeskApplet:
    """One applet the Desktop profile composes, and the lens its Practice
    makes of it."""

    name: str  # the boot descriptor is _boot-<name>-desc
    module: str
    resources: tuple[str, ...]
    entry: str  # the applet's descriptor word
    component: str  # its descriptor's component id, which a Practice names
    ready: tuple[str, ...] = ()  # visible once it has started
    stable: tuple[str, ...] = ()  # visible while it runs
    # An entry lens of the composition's Practice, which opens in a tile when
    # the Practice activates; otherwise an offered one, on Desk's launcher.
    tile: bool = True
    setup: str = ""  # Forth run once its descriptor is filled, before Desk takes it
    seeds: tuple[RecordsSeed, ...] = ()  # records it starts with, in its home


DESK_APPLETS = (
    DeskApplet(
        "pad",
        "tui/applets/pad/pad.f",
        ("tui/applets/pad/pad.uidl", "tui/applets/pad/pad.toml"),
        "PAD-ENTRY",
        component="org.akashic.pad",
        ready=("Selection", "Untitled"),
        stable=("Selection", "UTF-8"),
    ),
    DeskApplet(
        "fexp",
        "tui/applets/fexplorer/fexplorer.f",
        ("tui/applets/fexplorer/fexplorer.uidl", "tui/applets/fexplorer/fexplorer.toml"),
        "FEXP-ENTRY",
        component="org.akashic.fexplorer",
        ready=("Details", "Tools"),
        stable=("Details", "Tools"),
    ),
    DeskApplet(
        "daybook",
        "tui/applets/daybook/daybook.f",
        ("tui/applets/daybook/daybook.uidl",),
        "DAYBOOK-ENTRY",
        component="org.akashic.daybook",
        ready=("Entry",),
        stable=("Entry",),
    ),
    DeskApplet(
        "grid",
        "tui/applets/grid/grid.f",
        ("tui/applets/grid/grid.uidl",),
        "GRID-ENTRY",
        component="org.akashic.grid",
        ready=("Data", "Grid"),
        stable=("Data", "Grid"),
    ),
    DeskApplet(
        "agent",
        "tui/applets/agent/agent.f",
        ("tui/applets/agent/agent.uidl",),
        "AGENT-ENTRY",
        component="org.akashic.agent",
        ready=("Agent",),
        stable=("Agent",),
    ),
    DeskApplet(
        "streams",
        "tui/applets/streams/streams.f",
        ("tui/applets/streams/streams.uidl",),
        "STREAMS-ENTRY",
        component="org.akashic.streams",
        tile=False,
    ),
)
# Applets Desk runs that the Desktop profile does not compose.  Desk with
# one of them checks its work on the optional rich terminal.  Sound Lab,
# Observatory and Worlds stay out of the first release.
ADJACENT_DESK_APPLETS = (
    DeskApplet(
        "soundlab",
        "tui/applets/soundlab/soundlab.f",
        ("tui/applets/soundlab/soundlab.uidl",),
        "SOUNDLAB-ENTRY",
        component="org.akashic.soundlab",
        tile=False,
    ),
    DeskApplet(
        "observatory",
        "tui/applets/observatory/observatory.f",
        ("tui/applets/observatory/observatory.uidl",),
        "OBSERVATORY-ENTRY",
        component="org.akashic.observatory",
        ready=("OBSERVATORY / SERIES PROFILE",),
        stable=("OBSERVATORY / SERIES PROFILE",),
    ),
    DeskApplet(
        "worlds",
        "tui/applets/worlds/worlds.f",
        ("tui/applets/worlds/worlds.uidl",),
        "WORLDS-ENTRY",
        component="org.akashic.worlds",
        ready=("WORLDS / RESERVOIR FACILITY",),
        stable=("WORLDS / RESERVOIR FACILITY",),
    ),
    # Folio Watch, the game library's first game, ships its room as a text
    # map in its origin; no configuration composes it yet.
    DeskApplet(
        "folio",
        "tui/applets/folio/folio.f",
        ("tui/applets/folio/folio.uidl", "tui/applets/folio/reading-room.map"),
        "FOLIO-ENTRY",
        component="org.akashic.folio-watch",
        ready=("Night", "Help"),
        stable=("Night",),
    ),
    # Library, whose resident holds its store and publishes its documents'
    # owner while no lens of it is open, when a Practice names the resident.
    DeskApplet(
        "library",
        "tui/applets/library/library.f",
        ("tui/applets/library/library.uidl",),
        "LIBRARY-APPLET-ENTRY",
        component="org.akashic.library.applet",
        ready=("Browse",),
        stable=("Browse",),
    ),
    # Study's Concept Map: managed-data knowledge graph with score-guided link
    # suggestions over LM-1 (Parts 9d & 9f).
    DeskApplet(
        "conceptmap",
        "tui/applets/conceptmap/conceptmap.f",
        ("tui/applets/conceptmap/conceptmap.uidl",),
        "CONCEPTMAP-ENTRY",
        component="org.akashic.conceptmap",
        ready=("Concept Map",),
        stable=("Concept Map",),
    ),
    # Workshop's Forth/Uroko Console: interactive evaluator, on-machine
    # MFTOKEN1 token builder, and live LM-1 Uroko task runner (Part 7).
    DeskApplet(
        "console",
        "tui/applets/console/console.f",
        ("tui/applets/console/console.uidl",),
        "CONSOLE-ENTRY",
        component="org.akashic.console",
        ready=("Console",),
        stable=("Console",),
    ),
)


@dataclass(frozen=True)
class AgentProvider:
    """A provider the Agent can run: the module that makes its source, the
    word that makes the source, and the label the run settings show when
    the Agent offers several."""

    module: str
    source: str
    label: str


# The Agent's providers by the name a configuration gives them.  The
# scripted one answers without a network, as the Desktop's journey needs;
# the others reach their APIs with a key the user gives in the Agent.
AGENT_PROVIDERS = {
    "anthropic": AgentProvider(
        "tui/applets/agent/providers/anthropic/source.f",
        "ANTHROPIC-SOURCE-NEW",
        "Anthropic",
    ),
    "openai": AgentProvider(
        "tui/applets/agent/providers/openai/source.f",
        "OPENAI-SOURCE-NEW",
        "OpenAI",
    ),
    "scripted": AgentProvider(
        "tui/applets/agent/providers/devtools/scripted.f",
        "SCRIPTED-SOURCE-NEW",
        "Scripted",
    ),
}
# The harness profiles' Desktop runs the scripted provider, from this
# module.
DEFAULT_AGENT_PROVIDERS = ("scripted",)
_DESK_AGENT_PROVIDER = AGENT_PROVIDERS["scripted"].module

# Records an applet starts with (RecordsSeed), seeded at boot where Desk will
# keep them.  Desk activates the Practice over the default set when it starts,
# and its stores keep each component's records in the home the activation
# gives that component's stores (PACT-STORE-PLACES): a folder named by the
# component's id under the records place in the shipping form, and the one
# place of the linked form, which is the documents place too.  Desk binds the
# Agent's conversation store, which loads the conversation at once, before
# any applet or boot code runs again, so a seed writes before Desk starts.
# The boot then activates the Practice the build enrolled over the same
# default set, asks the activation for the set of the stores of the component
# an applet's descriptor names, runs the seed in that set's home, and frees
# the set and the activation.  A seed names no place and no folder: the
# activation decides both, as it does for Desk.
_DESK_RECORDS_SEED = r"""\ Records an applet starts with, seeded where Desk keeps them.
CREATE _boot-records-pact-raw PACT-SIZE 7 + ALLOT
: _boot-records-pact  ( -- pact ) _boot-records-pact-raw 7 + -8 AND ;
VARIABLE _boot-records-set
\ Runs XT ( home -- ) in the home of the stores that keep the records of
\ the component APP-DESC names, the home the activation gives Desk for them.
: _boot-records-in  ( xt app-desc -- )
    _boot-records-pact PACT-INIT
    PLACES-DEFAULT _boot-records-pact PACT-ACTIVATE
        PACT-S-OK <> ABORT" records: Practice activation failed"
    APP.COMP-DESC @ DUP COMP.ID-A @ SWAP COMP.ID-U @
        _boot-records-pact PACT-STORE-PLACES
    DUP 0= ABORT" records: no places for the applet's records"
    DUP _boot-records-set !
    PLSET-HOME DUP 0= ABORT" records: no home for the applet's records"
    SWAP EXECUTE
    _boot-records-set @ PLSET-FREE  0 _boot-records-set !
    _boot-records-pact PACT-DEACTIVATE ;
"""


def _records_seed_lines(applet: DeskApplet) -> str:
    """Forth that seeds APPLET's records (DeskApplet.seeds), each seed's word
    run in the home of its records, once the applet's descriptor is filled."""

    descriptor = f"_boot-{applet.name}-desc"
    return "".join(
        f"{seed.forth}' {seed.word} {descriptor} _boot-records-in\n"
        for seed in applet.seeds
    )


_DESK_SANDBOX_POLICY = r"""\ The product Desktop offers the shared sandbox under this policy.  A run
\ gets ten seconds and twenty milliseconds of each fifty-millisecond tick.
CREATE _boot-sandbox-policy-raw SBOX-LIMITS-SIZE 7 + ALLOT
: _boot-sandbox-policy  ( -- limits ) _boot-sandbox-policy-raw 7 + -8 AND ;
: _boot-sandbox-limit  ( value field -- )
    _boot-sandbox-policy SBOX-LIMIT-CAP
    SBOX-LIMITS-S-OK <> ABORT" sandbox policy refused a limit" ;
: _boot-sandbox  ( -- )
    _boot-sandbox-policy SBOX-LIMITS-BEGIN
        SBOX-LIMITS-S-OK <> ABORT" sandbox policy could not begin"
    1000000 SBOX-LIMIT-INSTRUCTION-BUDGET _boot-sandbox-limit
      16384 SBOX-LIMIT-VALUE-OP-BUDGET _boot-sandbox-limit
    1048576 SBOX-LIMIT-COPY-BUDGET _boot-sandbox-limit
      10000 SBOX-LIMIT-WALL-MS _boot-sandbox-limit
         16 SBOX-LIMIT-DEPTH _boot-sandbox-limit
      65536 SBOX-LIMIT-BLOB-BYTES _boot-sandbox-limit
       1024 SBOX-LIMIT-LIST-COUNT _boot-sandbox-limit
       1024 SBOX-LIMIT-MAP-COUNT _boot-sandbox-limit
       4096 SBOX-LIMIT-INPUT-NODES _boot-sandbox-limit
      65536 SBOX-LIMIT-INPUT-BYTES _boot-sandbox-limit
      16384 SBOX-LIMIT-OUTPUT-ARENA-NODES _boot-sandbox-limit
     262144 SBOX-LIMIT-OUTPUT-ARENA-BYTES _boot-sandbox-limit
       4096 SBOX-LIMIT-OUTPUT-RESULT-NODES _boot-sandbox-limit
      65536 SBOX-LIMIT-OUTPUT-RESULT-BYTES _boot-sandbox-limit
       1024 SBOX-LIMIT-DATA-STACK _boot-sandbox-limit
        256 SBOX-LIMIT-CALL-FRAMES _boot-sandbox-limit
        256 SBOX-LIMIT-LOOP-FRAMES _boot-sandbox-limit
    1048576 SBOX-LIMIT-MEMORY-BYTES _boot-sandbox-limit
    _boot-sandbox-policy SBOX-LIMITS-SEAL
        SBOX-LIMITS-S-OK <> ABORT" sandbox policy could not seal"
    _boot-sandbox-policy 4 1024 20 SBOX-JOB-OTHER-CORES DESK-SANDBOX-CONFIGURE
        SBOX-JOB-S-OK <> ABORT" Desk refused the sandbox policy" ;
_boot-sandbox
"""

_DESK_ANSI_RUN = """." [akashic] starting desktop" CR
: _boot-run-desktop  ( -- ) DESK-RUN ;
' _boot-run-desktop CATCH ?DUP IF
    ." [akashic] desktop exception " . CR
THEN
." [akashic] desktop exited" CR
"""

_DESK_APT1_RUN = """." [akashic boot] entering Desk" CR TX-FLUSH
: _boot-rich-quarantine  ( -- ) BEGIN IDLE AGAIN ;
: _boot-run-desktop  ( -- ) APT1-DESK-RUN ;
: _boot-report-desktop-apt1-error  ( ior -- )
    PT-STREAM-OWNED? IF DROP _boot-rich-quarantine THEN
    ." [akashic] desktop exception " . CR ;
: _boot-desktop-session-entry  ( -- )
    ['] _boot-run-desktop CATCH ?DUP IF
        _boot-report-desktop-apt1-error
    THEN
    PT-STREAM-OWNED? IF _boot-rich-quarantine THEN
    ." [akashic] desktop exited" CR ;
_boot-desktop-session-entry
"""


def desktop_roots(
    applets, *, rich: bool = False, providers=DEFAULT_AGENT_PROVIDERS, scripts=()
) -> tuple[str, ...]:
    """Desk, APPLETS and, with the Agent among them, each of PROVIDERS'
    source modules, then, when the Practice names scripts, the runner of
    its scripts and the modules of the scripts SCRIPTS names (scripts.py's
    modules()), each of which registers its step word as it loads."""

    from .scripts import RUNNER_MODULE

    desk = "tui/desk-apt1.f" if rich else "tui/applets/desk/desk.f"
    agent = any(applet.name == "agent" for applet in applets)
    return (
        desk,
        *(applet.module for applet in applets),
        *((AGENT_PROVIDERS[name].module for name in providers) if agent else ()),
        *((RUNNER_MODULE,) if scripts else ()),
        *scripts,
    )


# Desk's system settings, which the settings disk holds.  Desk with a rich
# terminal reads them as it starts (tui/desk-system-settings.f).
DESK_SYSTEM_SETTINGS = "tui/applets/desk/system.toml"
# The settings disk's sectors: the RTL settings slot's default window.
SETTINGS_DISK_SECTORS = 2048


def desktop_resources(applets) -> tuple[str, ...]:
    return (
        "tui/applets/desk/desk.toml",
        *(resource for applet in applets for resource in applet.resources),
    )


def agent_source_boot(providers=DEFAULT_AGENT_PROVIDERS) -> str:
    """How the Desktop hands the Agent's package its source: one provider's own,
    or for several a choice (provider-choice.f) of their sources, in the
    order given, which the run settings' Provider field switches between."""

    if len(providers) == 1:
        name = providers[0]
        return (
            ": _boot-agent-source  ( -- )\n"
            f'    {AGENT_PROVIDERS[name].source} 0<> ABORT" {name} source allocation failed"\n'
            "    AGENT-SOURCE! ;"
        )
    adds = "".join(
        f'    S" {AGENT_PROVIDERS[name].label}" {AGENT_PROVIDERS[name].source}'
        " R@ _boot-agent-provider\n"
        for name in providers
    )
    return (
        ": _boot-agent-provider  ( label-a label-u source status choice -- )\n"
        '    SWAP 0<> ABORT" Agent provider source allocation failed"\n'
        '    APCH-ADD 0<> ABORT" Agent provider choice failed" ;\n'
        ": _boot-agent-source  ( -- )\n"
        '    APCH-SOURCE-NEW 0<> ABORT" Agent provider choice allocation failed" >R\n'
        f"{adds}"
        "    R> AGENT-SOURCE! ;"
    )


# The rules of the Practice development images start with: its description,
# as a configuration's [practice] tables are written, without lenses, which
# each development composition adds for its own applets (desktop_practice).
# Their spec names the result (ImageSpec.practice), and the build enrolls it
# when it makes the home.
DEVELOPMENT_PRACTICE_PATH = Path(__file__).with_name("development-practice.toml")
DEVELOPMENT_PRACTICE = DEVELOPMENT_PRACTICE_PATH.read_bytes()


def practice_description(lenses, rules: bytes = DEVELOPMENT_PRACTICE) -> bytes:
    """RULES, a Practice's description, followed by the lenses LENSES names,
    in order: (component, entry) pairs, each an entry lens, which opens in a
    tile when the Practice activates and is offered on Desk's launcher, or
    for a false ENTRY an offered one only.  The guest's enrollment reads
    them into the Practice's manifest."""

    tables = []
    for component, entry in lenses:
        if not component or any(ch in component for ch in '"\\\n'):
            raise ValueError(f"not a component id: {component!r}")
        table = "practice.entry" if entry else "practice.offer"
        tables.append(f'\n[[{table}]]\ncomponent = "{component}"\n')
    text = rules.decode("utf-8")
    if text and not text.endswith("\n"):
        text += "\n"
    return (text + "".join(tables)).encode("utf-8")


def desktop_practice(applets, rules: bytes = DEVELOPMENT_PRACTICE) -> bytes:
    """The description of the Practice of a development image that composes
    Desk with APPLETS: RULES with a lens for each applet, in their order, an
    entry lens for one with a tile and an offered one otherwise."""

    return practice_description(
        ((applet.component, applet.tile) for applet in applets), rules
    )
# The development Practice's policy, for a check that needs the record
# itself: the description's bytes, and _dev-policy ( -- record status ),
# which reads them through the guest's own reader
# (runtime/practice-enroll.f), keeps the policy and frees the manifest and
# the binding record.
DEVELOPMENT_POLICY_FORTH = (
    _forth_byte_buffer("_dev-practice", DEVELOPMENT_PRACTICE.decode("utf-8"))
    + "\n: _dev-policy  ( -- record status )\n"
    "    _dev-practice _dev-practice-u PENROLL-READ >R PBND-FREE PMAN-FREE R> ;\n"
)

# The scripted provider's boot, which focused profiles replace with their
# own.
_DESK_AGENT_SOURCE_BOOT = agent_source_boot()


# The catalog's flags for a built-in new to it: enabled, as an installed
# applet is.  The Practice's manifest decides whether it opens or is offered.
_DESK_BUILTIN_FLAGS = "ACAT-F-ENABLED ACAT-F-BUILTIN OR"


def desktop_autoexec(
    applets, *, rich: bool = False, providers=DEFAULT_AGENT_PROVIDERS, scripts=()
) -> str:
    """Desk's autoexec: load Desk, APPLETS and, for a Practice that names
    scripts, their runner and the modules of the scripts SCRIPTS names, hand
    the Agent PROVIDERS, seed the records an applet starts with in its home,
    install each applet as one of Desk's built-ins, in order, and the runner
    as a component with no lens, then run Desk, either in the ANSI terminal
    or as the optional rich terminal's session.  It opens no applet: the
    Practice's manifest names the lenses Desk opens and offers."""

    agent = any(applet.name == "agent" for applet in applets)
    parts = [
        "\\ autoexec.f - Akashic desktop profile\nENTER-USERLAND\n",
        (
            '." [akashic boot] configuring Desk" CR TX-FLUSH\n'
            if rich
            else '." [akashic] loading desktop" CR\n'
        ),
    ]
    parts.extend(
        f"REQUIRE {root}\n"
        for root in desktop_roots(applets, rich=rich, providers=providers, scripts=scripts)
    )
    if agent:
        parts.append(agent_source_boot(providers) + "\n_boot-agent-source\n")
    if any(applet.seeds for applet in applets):
        parts.append("\n" + _DESK_RECORDS_SEED)
    blocks = []
    for applet in applets:
        descriptor = f"_boot-{applet.name}-desc"
        blocks.append(
            f"CREATE {descriptor} APP-DESC ALLOT\n"
            f"{descriptor} {applet.entry}\n"
            f"{applet.setup}"
            f"{_records_seed_lines(applet)}"
            f"{descriptor} {_DESK_BUILTIN_FLAGS} DESK-QUEUE-BUILTIN\n"
        )
    parts.append("\n" + "\n".join(blocks))
    if scripts:
        from .scripts import RUNNER_COMPONENT

        parts.append(f"{RUNNER_COMPONENT} DESK-QUEUE-COMPONENT\n")
    if rich:
        parts.append('." [akashic boot] app descriptors ready" CR TX-FLUSH\n')
    parts.append("\n" + _DESK_SANDBOX_POLICY)
    parts.append("\n" + (_DESK_APT1_RUN if rich else _DESK_ANSI_RUN))
    return "".join(parts)


def desktop_ready_markers(applets) -> tuple[str, ...]:
    return tuple(marker for applet in applets for marker in applet.ready)


def desktop_stable_markers(applets) -> tuple[str, ...]:
    return tuple(marker for applet in applets for marker in applet.stable)


def desktop_composes(name: str) -> bool:
    """Whether the Desktop profile composes the Desk applet NAME."""

    return any(applet.name == name for applet in DESK_APPLETS)


def desk_applet(name: str) -> DeskApplet:
    """The Desk applet NAME, from the Desktop's or the adjacent ones."""

    for applet in (*DESK_APPLETS, *ADJACENT_DESK_APPLETS):
        if applet.name == name:
            return applet
    raise ValueError(f"no Desk applet {name!r}")

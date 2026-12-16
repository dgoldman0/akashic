# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Journey builds: a configuration's image as a journey drives it.

A configuration's journey builds the configuration as a person would,
through the fantasy-engine command, and drives it with no network and no
API key (local_testing/physical_desktop_acceptance.py --through-command
--journey-build).  The command asks the image tool for that build with
--journey, which changes two things in the image and nothing else:

- the Agent runs the scripted provider, which answers without a network,
  in place of the providers the configuration names;
- Streams and Desk's Bluesky account reach recorded networks in place of
  the machine's.  Each fetch of a Streams feed source leases a port that
  answers with a recorded feed (local_testing/streams-recorded.f), lent
  before Streams' init opens its sources, and the account's sign-in and
  sign-out requests are answered from recorded documents
  (local_testing/account-recorded.f), lent before the account is first
  used.

The harness's own profiles lend the same networks from the definitions
here, so a journey through the command and a harness profile compose them
alike.
"""

from __future__ import annotations

from dataclasses import replace

from .desk import DeskApplet
from .forth import _minify_forth
from .megapad import AKASHIC_ROOT

# The providers a journey's Agent runs, whatever the configuration names.
JOURNEY_PROVIDERS = ("scripted",)

# Streams' recorded feed binding, and the feed it answers every fetch with,
# a file of the applet's origin.
STREAMS_RECORDED_MODULE = "local_testing/streams-recorded.f"
STREAMS_RECORDED_FEED = "testing/streams/feed.xml"
STREAMS_RECORDED_FEED_SOURCE = (
    AKASHIC_ROOT / "local_testing" / "fixtures" / "syndication" / "rss-base.xml"
)
# Forth run once Streams' descriptor is filled: the descriptor's init, the
# one the applet's entry gave it or one a composition put before this,
# runs after the recorded binding is lent to the instance it starts.
STREAMS_RECORDED_INIT = rf"""REQUIRE {STREAMS_RECORDED_MODULE}
VARIABLE _boot-sr-prior
_boot-streams-desc APP.INIT-XT @ _boot-sr-prior !
: _boot-sr-init  ( instance -- )
    S" /{STREAMS_RECORDED_FEED}" 2 PICK STREAMS-RECORDED-BIND
    _boot-sr-prior @ EXECUTE ;
' _boot-sr-init _boot-streams-desc APP.INIT-XT !
"""

# Desk's Bluesky account's recorded network, which Desk lends the account
# through DESK-ACCOUNT-NET! before the account is first used.
ACCOUNT_RECORDED_MODULE = "local_testing/account-recorded.f"
ACCOUNT_RECORDED_INIT = f"REQUIRE {ACCOUNT_RECORDED_MODULE}\nACCOUNT-RECORDED-NET\n"


def recorded_module(path: str) -> tuple[str, bytes]:
    """The initial file of the recorded network module at PATH, a path of
    Akashic's checkout, compacted as an image's linked source is."""

    text = (AKASHIC_ROOT / path).read_text(encoding="utf-8")
    return path, _minify_forth(text).encode("utf-8")


def streams_recorded_files() -> tuple[tuple[str, bytes], ...]:
    """The files Streams' recorded feed binding reads: its module and the
    recorded feed."""

    return (
        (STREAMS_RECORDED_FEED, STREAMS_RECORDED_FEED_SOURCE.read_bytes()),
        recorded_module(STREAMS_RECORDED_MODULE),
    )


def journey_applets(
    applets: tuple[DeskApplet, ...],
) -> tuple[tuple[DeskApplet, ...], tuple[tuple[str, bytes], ...]]:
    """APPLETS as a journey build composes them, and the initial files the
    composition reads: Streams, when it is among them, starts with the
    recorded feed binding lent, and Desk's account the recorded network,
    which only Streams reaches."""

    if not any(applet.name == "streams" for applet in applets):
        return applets, ()
    composed = tuple(
        replace(applet, setup=applet.setup + STREAMS_RECORDED_INIT + ACCOUNT_RECORDED_INIT)
        if applet.name == "streams"
        else applet
        for applet in applets
    )
    return composed, (*streams_recorded_files(), recorded_module(ACCOUNT_RECORDED_MODULE))

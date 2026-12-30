# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Publishing's journey, through the physical viewer.

Publishing is the configuration fantasy-engine ships for writing posts,
serving a static website with Atom and JSON feeds, and posting to Bluesky
(fantasy-engine configurations/publishing/configuration.toml).  The
fantasy-engine command builds it for a journey, with the Agent's scripted
provider and Bluesky's recorded network in place of the real ones while
keeping Desk's forwarded web listener live on 127.0.0.1:PORT, and serves
it; physical_desktop_acceptance.py --through-command --configuration
publishing --journey-build drives this journey on the socket the command
names and verifies the published website and feeds over HTTP from the host.

Desk opens Publishing's five entry lenses in tiles: Pad, Streams and File
Explorer above; Library (on Drafts) and the Agent below.
"""

from __future__ import annotations

from dataclasses import replace
import json
import re
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen
import xml.etree.ElementTree as ET

from rich_terminal.retained_scene import ControlKind, ControlState
from rich_terminal.semantic_items import ItemState, ItemViewRole

from rich_terminal_applet_journeys import (
    ACCOUNT_SIGNED_IN,
    ACCOUNT_SIGNIN_HANDLE,
    ACCOUNT_TITLE,
    AGENT_PROMPT_MARKER,
    AGENT_REVIEW_BUTTONS,
    DIALOG_MORE,
    AccountSignInSteps,
    AgentAloneJourney,
    _overlay,
    _overlay_text,
    _status_shows,
)
from rich_terminal_desktop_acceptance import (
    ORDINARY_MENU_CAPTURES,
    FrameBoundJourney,
    JourneyProgress,
    PhysicalDesktopAcceptanceError,
    _desktop_tile_bounds,
    _desktop_tile_contains,
    _ordinary_menu_in_tile,
    _prompt_claim,
    _require_ordinary_menu_state,
    _residual_contains,
    _taskbar_has_focus,
)

_WHERE = "the Publishing configuration's Desk"

# Desk's five entry tiles for Publishing, in order of [[practice.entry]]:
# Pad and Streams side by side above, with File Explorer; Library (Drafts)
# and the Agent below.
PAD_TILE, STREAMS_TILE, FEXP_TILE, LIBRARY_TILE, AGENT_TILE = range(5)
PUBLISHING_TASKS = (
    "[1:Akashic Pad", "[2:Streams", "[3:File Explorer", "[4:Library", "[5:Agent",
)
FOCUS = {
    PAD_TILE: "[1:Akashic Pad*]",
    STREAMS_TILE: "[2:Streams*]",
    FEXP_TILE: "[3:File Explorer*]",
    LIBRARY_TILE: "[4:Library*]",
    AGENT_TILE: "[5:Agent*]",
}
FOCUS_KEY = {tile: f"alt+{tile + 1}" for tile in range(5)}

# Ready markers that stay outside Desk's centered script-approval overlay in
# both CELL fallback and retained projection text.
PUBLISHING_READY_MARKERS = (
    "Selection", "Untitled", "LIBRARY",
)
PUBLISHING_TILE_MARKERS = (
    "Selection", "Untitled", "Details", "Tools", "LIBRARY", "Agent",
)
PUBLISHING_SCRIPT_APPROVE_TITLE = "Approve a Practice script"
PUBLISHING_SCRIPT_LABEL = "Bluesky drafts for published posts"
PUBLISHING_SCRIPT_READ_MORE = "Read it to the end to allow it"
PUBLISHING_SCRIPT_ALLOW = "A allows it to run on its triggers"

# Library opens on the Drafts collection seeded with the three sample drafts
# (list rows clip titles to _LAPP-LIST-W - 7 = 21 cells in a 160-col split).
LIBRARY_FILTERED = "Filtered by selected collection"
PUBLISHING_SAMPLE_DRAFTS = (
    "a-computer-design",
    "drafts-that-keep-",
    "hello-from-fantas",
)

# The Agent's Access menu in its tile (tile 4, identical index to Everyday).
PUBLISHING_ACCESS = replace(
    ORDINARY_MENU_CAPTURES["agent-access"],
    key="publishing-agent-access", tile=AGENT_TILE, focus_marker=FOCUS[AGENT_TILE],
)
PUBLISHING_ACCESS_ASSIST = replace(
    PUBLISHING_ACCESS, key="publishing-agent-access-assist",
    checked=frozenset({"Assist"}),
)
for _capture in (PUBLISHING_ACCESS, PUBLISHING_ACCESS_ASSIST):
    ORDINARY_MENU_CAPTURES.setdefault(_capture.key, _capture)
del _capture

# Agent prompts and expected tool surface.
PUBLISHING_TOOLS_PROMPT = "tools"
PUBLISHING_TEMPLATE_PROMPT = (
    'call fexplorer.file.text {"resource":"vfs://templates/post.html"}'
)
PUBLISHING_SITE_READ_PROMPT = (
    'call fexplorer.file.text {"resource":"vfs://site/about.html"}'
)
PUBLISHING_STATUS_PROMPT = "call library.status"

PUBLISHING_ASSIST_TOOLS = frozenset({
    "pad.document.active", "pad.document.text", "pad.document.open",
    "fexplorer.resource.selected", "fexplorer.preview.text",
    "fexplorer.file.text", "fexplorer.resource.reveal",
    "library.status", "library.document.query", "library.document.read",
    "library.document.create", "org.akashic.sandbox/test",
})
PUBLISHING_REFUSED_WORDS = (
    "post", "refresh", "send", "publish", "outbox", "configure", "enable",
    "delete", "burrow",
)

# Website draft created by the Agent (Markdown, destination = site.publish).
PUBLISHING_SITE_TITLE = "Hello from Publishing"
PUBLISHING_SITE_BODY = "Written by the Agent and published from Pad."
PUBLISHING_SITE_CONTENT = f"# {PUBLISHING_SITE_TITLE}\n\n{PUBLISHING_SITE_BODY}"
PUBLISHING_SITE_DESTINATION = "org.akashic.streams/site.publish"
PUBLISHING_SITE_SLUG = "hello-from-publishing"
PUBLISHING_TEMPLATE_FOOTER = "Served by Fantasy Engine."

# Bluesky announcement draft created automatically by the announce Practice
# script (org.akashic.script.delivery-draft) after Website publishes the post:
# leading Markdown "# " H1 is stripped and title + "\n\n" + body becomes the
# plain-text Bluesky draft in Drafts.
PUBLISHING_BSKY_TITLE = f"Bluesky: {PUBLISHING_SITE_TITLE}"
PUBLISHING_BSKY_TEXT = f"{PUBLISHING_SITE_TITLE}\n\n{PUBLISHING_SITE_BODY}"

PUBLISHING_DRAFT_WAITING = "Website - not published"
PUBLISHING_BSKY_WAITING = "not posted"
PUBLISHING_SITE_COUNTER = "Website"
PUBLISHING_SITE_POSTED = "Website: posted"
PUBLISHING_BSKY_COUNTER = f"Bluesky {len(PUBLISHING_BSKY_TEXT)}/300"
PUBLISHING_BSKY_POSTED = f"{PUBLISHING_BSKY_COUNTER}: posted"
PUBLISHING_REVIEW_TITLE = "Send to destination"
PUBLISHING_BSKY_ACTION = f"Post to Bluesky as @{ACCOUNT_SIGNIN_HANDLE}"
PUBLISHING_NO_DRAFTS = "No drafts waiting to be posted."

_GENERATION = re.compile(r'"logical_generation"\s*:\s*(\d+)')
_ATOM_NS = {"a": "http://www.w3.org/2005/Atom"}


def publishing_draft_prompt(generation: int) -> str:
    payload = json.dumps({
        "expected_logical_generation": generation,
        "title": PUBLISHING_SITE_TITLE,
        "media_type": "text/markdown",
        "content": PUBLISHING_SITE_CONTENT,
        "destination": PUBLISHING_SITE_DESTINATION,
    }, separators=(",", ":"))
    return (
        f"call library.document.create {payload}"
        ' then call library.document.query {"after":null,"limit":8}'
    )


def _task_labels(projection) -> tuple[str, ...]:
    return tuple(
        task.label
        for bar in projection.semantic_taskbar_claims
        for task in bar.tasks
        if task.kind is ControlKind.TASK
    )


def _http_get(url: str, *, timeout: float = 15.0) -> tuple[int, str, bytes]:
    request = Request(url, method="GET")
    try:
        with urlopen(request, timeout=timeout) as response:
            content_type = response.headers.get("Content-Type", "")
            return response.status, content_type, response.read()
    except HTTPError as error:
        content_type = error.headers.get("Content-Type", "") if error.headers else ""
        return error.code, content_type, error.read()


class PublishingJourney(AccountSignInSteps, FrameBoundJourney):
    """Publishing's journey: Desk opens the five tiles (Pad, Streams,
    File Explorer, Library on Drafts, Agent) with the forwarded web
    listener serving /site on 127.0.0.1:PORT and the announce Practice
    script waiting for approval.  The person reads and approves the script
    ("Bluesky drafts for published posts"), checks that /about.html and
    /style.css answer over HTTP from the host, and confirms Library's
    Drafts tile holds the three seeded sample drafts.  Under Practice
    assist, the Agent proves it holds no publish/post tool (and no
    delivery feed), reads /templates/post.html and /site/about.html, and
    writes a Markdown website draft into Drafts after the person's review.
    Streams' Drafts lists the Website draft and opens it in Pad with the
    unbounded Website profile; Post opens Desk's review naming the live
    listener URL, and Send lazy-loads site-publish.f and writes the post
    page, index, Atom feed and JSON Feed atomically.  The host fetches /,
    /posts/<slug>.html, /feed.xml, /feed.json (all 200 and valid, carrying
    the custom template footer and live host port) and confirms
    /site-posts.json is 404.  Streams' finished delivery wakes the
    announce script over streams.delivery.query, which writes a plain-text
    Bluesky announcement draft into Drafts.  Finally, the person signs in
    to Bluesky over the recorded network, finds announce's draft in
    Streams' Drafts, opens it in Pad, sends it through Desk's review, and
    confirms Streams' Drafts has no drafts waiting."""

    requires_menu_bar = False
    (
        READY, SCRIPT_APPROVE, SCRIPT_APPROVED,
        AGENT, ACCESS_OPEN, ACCESS_SECOND, ACCESS_THIRD, ACCESS_CHOSEN,
        ACCESS_CHECK, ACCESS_CHECKED,
        TOOLS_PROMPT, TOOLS_TYPED, TOOLS_LISTED,
        TPL_PROMPT, TPL_TYPED, TPL_READ,
        ABOUT_PROMPT, ABOUT_TYPED, ABOUT_READ,
        STATUS_PROMPT, STATUS_TYPED, STATUS_READ,
        DRAFT_PROMPT, DRAFT_TYPED, DRAFT_REVIEW, DRAFT_APPROVED,
        STREAMS_DRAFTS, DRAFT_LISTED, DRAFT_SELECTED, DRAFT_OPENED,
        PAD_PUBLISH, SITE_REVIEW, SITE_SEND, SITE_PUBLISHED,
        SIGN_IN,
    ) = range(35)
    # The sign-in's steps occupy SIGN_IN .. SIGN_IN + SIGN_IN_STEPS - 1;
    # SIGNED_IN starts right after AccountSignInSteps completes.
    (
        SIGNED_IN, SHEET_SHUT,
        BSKY_DRAFTS_FOCUS, BSKY_DRAFT_LISTED, BSKY_DRAFT_SELECTED,
        BSKY_DRAFT_OPENED, BSKY_PAD_FOCUS,
        BSKY_REVIEW, BSKY_SEND, BSKY_POSTED,
        DRAFTS_AGAIN, DRAFTS_READ, DRAFTS_EMPTY,
    ) = range(SIGN_IN + AccountSignInSteps.SIGN_IN_STEPS,
              SIGN_IN + AccountSignInSteps.SIGN_IN_STEPS + 13)
    final_stage = DRAFTS_EMPTY
    final_cell_markers = (FOCUS[STREAMS_TILE], PUBLISHING_NO_DRAFTS)

    def __init__(self, ready_markers: tuple[str, ...], *, web_url: str | None = None):
        super().__init__(ready_markers)
        self._web_url = None if web_url is None else web_url.rstrip("/")
        self._cards_before = 0
        self._generation = 0
        self._seen: str | None = None
        self._pre_http_checked = False
        self._post_http_checked = False
        self._announce_refreshes = 0
        self.evidence = {}

    def _site_action(self) -> str:
        if self._web_url:
            return f"Publish to Website ({self._web_url})"
        return "Publish to Website"

    def _tile(self) -> int | None:
        if self.stage == self.AGENT:
            return AGENT_TILE
        if self.stage in (self.STREAMS_DRAFTS, self.BSKY_DRAFTS_FOCUS, self.DRAFTS_AGAIN):
            return STREAMS_TILE
        if self.stage in (self.PAD_PUBLISH, self.BSKY_PAD_FOCUS):
            return PAD_TILE
        return None

    def _admit(self, offer, generation, projection, sender) -> bool:
        """Whether the journey may act on this frame: one newer than its last
        input's frame, in the session's lineage, once any pointer gesture the
        guest owes is complete."""

        lineage = self._offer_lineage(offer, generation)
        if self._lineage is not None and lineage != self._lineage:
            raise PhysicalDesktopAcceptanceError(
                "physical acceptance frame left its original session lineage"
            )
        if offer.offer_id <= self.frame_barrier:
            return False
        self._pending = None
        if not self._deliver_owed_pointer(offer, generation, sender):
            self.waiting = "the rest of a pointer gesture"
            return False
        if self.stage == self.READY:
            if not all(marker in projection.text for marker in self.ready_markers):
                self.waiting = f"the ready markers {self.ready_markers!r}"
                return False
            self._lineage = lineage
        return True

    def _focused(self, projection, tile: int) -> bool:
        return _taskbar_has_focus(projection, FOCUS[tile])

    def _step(self, milestone, method, value, target, offer, generation, sender):
        self._send(method, value, target, offer, generation, sender)
        return JourneyProgress(milestone)

    def _focus(self, tile: int, milestone: str, target: int, offer, generation, sender):
        return self._step(milestone, "send_key", FOCUS_KEY[tile], target, offer,
                          generation, sender)

    @staticmethod
    def _transcript(projection):
        bounds = _desktop_tile_bounds(projection, AGENT_TILE)
        left, top, right, bottom = bounds
        views = [
            claim
            for claim in projection.semantic_item_view_claims
            if left <= claim.left < claim.right <= right
            and top <= claim.top < claim.bottom <= bottom
            and claim.content.role is ItemViewRole.CARDS
        ]
        return views[0] if len(views) == 1 else None

    def _new_cards(self, transcript) -> tuple[tuple[str, str], ...]:
        return tuple(
            (item.fields[0].text, " ".join(field.text for field in item.fields[1:]))
            for item in transcript.content.items
            if item.ordinal >= self._cards_before
        )

    def _ask(self, prompt_text, milestone, typed_stage, offer, generation, projection,
             sender, prompt):
        if prompt is None:
            return self._wait("the Agent's Ask prompt")
        transcript = self._transcript(projection)
        self._cards_before = 0 if transcript is None else transcript.content.item_total
        return self._step(milestone, "send_text", prompt_text, typed_stage, offer,
                          generation, sender)

    def _enter(self, prompt_text, milestone, target, offer, generation, sender, prompt):
        if prompt is None:
            raise PhysicalDesktopAcceptanceError("the Agent's Ask prompt closed early")
        if prompt.content.text != prompt_text:
            return self._wait("the typed request")
        return self._step(milestone, "send_key", "enter", target, offer, generation, sender)

    def _answered(self, transcript, marker: str) -> str | None:
        if transcript is None:
            return None
        cards = self._new_cards(transcript)
        text = "\n".join(f"{head}: {body}" for head, body in cards)
        if marker in text:
            return text
        self._seen = text[-240:]
        return None

    def _wait(self, reason: str) -> JourneyProgress:
        seen, self._seen = self._seen, None
        return super()._wait(
            reason if seen is None else f"{reason}; the newest cards end {seen!r}"
        )

    def _review(self, offer, generation, projection, sender, operation, target, milestone):
        bounds = _desktop_tile_bounds(projection, AGENT_TILE)
        review = AgentAloneJourney._review(projection, bounds)
        if review is None:
            return self._wait(f"the Agent's review of {operation}")
        message = " ".join(review.content.lines)
        self.evidence.setdefault("reviews", {})[operation] = list(review.content.lines)
        offered = tuple((button.label, button.shortcut) for button in review.buttons)
        if offered != AGENT_REVIEW_BUTTONS:
            raise PhysicalDesktopAcceptanceError(f"the Agent's review offers {offered!r}")
        if not review.modal:
            raise PhysicalDesktopAcceptanceError("the Agent's review is not modal")
        approve = review.buttons[0]
        chosen = bool(approve.state & ControlState.ENABLED)
        if review.content.lines[-1:] == (DIALOG_MORE,):
            return self._step(f"{milestone}-paged", "send_key", "pagedown",
                              self.stage, offer, generation, sender)
        if operation not in message:
            raise PhysicalDesktopAcceptanceError(
                f"the Agent's review does not name {operation}: {message!r}"
            )
        if not chosen:
            return self._wait("Approve once after the review's last line")
        identity = approve.identity
        value = f"{identity.owner_id},{identity.owner_generation},{identity.control_id}"
        return self._step(milestone, "activate_button", value, target, offer,
                          generation, sender)

    @staticmethod
    def _cards(projection, bounds, *, checkable: bool):
        left, top, right, bottom = bounds
        views = [
            claim
            for claim in projection.semantic_item_view_claims
            if left <= claim.left < claim.right <= right
            and top <= claim.top < claim.bottom <= bottom
            and claim.content.role is ItemViewRole.CARDS
            and any(item.state & ItemState.CHECKABLE for item in claim.content.items)
            == checkable
        ]
        return views[0] if len(views) == 1 else None

    def _drafts(self, projection):
        return self._cards(projection, _desktop_tile_bounds(projection, STREAMS_TILE),
                           checkable=False)

    @staticmethod
    def _send_review(projection):
        review = _overlay(projection, PUBLISHING_REVIEW_TITLE)
        if review is None:
            return None
        for view in projection.semantic_item_view_claims:
            if (review.left <= view.left and view.right <= review.right
                    and review.top <= view.top and view.bottom <= review.bottom):
                return view
        return None

    def _check_initial_http(self) -> bool:
        """Confirm Desk's forwarded web listener serves the pre-seeded static
        site (/about.html and /style.css) before any post is published."""
        if self._pre_http_checked:
            return True
        if not self._web_url:
            raise PhysicalDesktopAcceptanceError(
                "Publishing journey requires --web-url for the forwarded web listener"
            )
        try:
            code, ctype, raw = _http_get(f"{self._web_url}/about.html", timeout=15.0)
        except (URLError, TimeoutError, OSError):
            return False
        if code != 200:
            return False
        text = raw.decode("utf-8", errors="replace")
        if "About this site" not in text or "text/html" not in ctype:
            raise PhysicalDesktopAcceptanceError(
                f"GET /about.html returned {code} {ctype!r}: {text[:200]!r}"
            )
        css_code, css_type, css_raw = _http_get(f"{self._web_url}/style.css", timeout=15.0)
        if css_code != 200 or "text/css" not in css_type or b"max-width" not in css_raw:
            raise PhysicalDesktopAcceptanceError(
                f"GET /style.css returned {css_code} {css_type!r}"
            )
        self.evidence["initial_http"] = {
            "about_status": code,
            "about_content_type": ctype,
            "style_status": css_code,
            "style_content_type": css_type,
        }
        self._pre_http_checked = True
        return True

    def _check_published_http(self) -> None:
        """Fetch /, /posts/<slug>.html, /feed.xml, /feed.json, and /site-posts.json
        over the forwarded 127.0.0.1:PORT TCP listener and verify all outputs."""
        if self._post_http_checked:
            return
        assert self._web_url is not None
        post_path = f"/posts/{PUBLISHING_SITE_SLUG}.html"
        post_url = f"{self._web_url}{post_path}"

        idx_code, idx_type, idx_raw = _http_get(f"{self._web_url}/")
        idx_html = idx_raw.decode("utf-8")
        if idx_code != 200 or "text/html" not in idx_type:
            raise PhysicalDesktopAcceptanceError(
                f"GET / returned {idx_code} {idx_type!r}"
            )
        if f'posts/{PUBLISHING_SITE_SLUG}.html' not in idx_html or 'feed.xml' not in idx_html or 'feed.json' not in idx_html:
            raise PhysicalDesktopAcceptanceError(
                f"GET / index missing post or feed links: {idx_html[:400]!r}"
            )

        p_code, p_type, p_raw = _http_get(post_url)
        p_html = p_raw.decode("utf-8")
        if p_code != 200 or "text/html" not in p_type:
            raise PhysicalDesktopAcceptanceError(
                f"GET {post_path} returned {p_code} {p_type!r}"
            )
        for expected in (
            f"<h1>{PUBLISHING_SITE_TITLE}</h1>",
            f"<p>{PUBLISHING_SITE_BODY}</p>",
            PUBLISHING_TEMPLATE_FOOTER,
        ):
            if expected not in p_html:
                raise PhysicalDesktopAcceptanceError(
                    f"GET {post_path} missing {expected!r}: {p_html[:400]!r}"
                )

        xml_code, xml_type, xml_raw = _http_get(f"{self._web_url}/feed.xml")
        if xml_code != 200:
            raise PhysicalDesktopAcceptanceError(
                f"GET /feed.xml returned {xml_code} {xml_type!r}"
            )
        root = ET.fromstring(xml_raw.decode("utf-8"))
        feed_id = root.findtext("a:id", namespaces=_ATOM_NS) or ""
        entries = root.findall("a:entry", namespaces=_ATOM_NS)
        if not feed_id.startswith("urn:akashic:site:") or len(entries) != 1:
            raise PhysicalDesktopAcceptanceError(
                f"GET /feed.xml unexpected feed id={feed_id!r} entries={len(entries)}"
            )
        e0 = entries[0]
        e0_id = e0.findtext("a:id", namespaces=_ATOM_NS) or ""
        e0_link = e0.find("a:link", namespaces=_ATOM_NS)
        if (
            not e0_id.startswith("urn:akashic:post:")
            or e0.findtext("a:title", namespaces=_ATOM_NS) != PUBLISHING_SITE_TITLE
            or e0_link is None
            or e0_link.attrib.get("href") != post_url
        ):
            raise PhysicalDesktopAcceptanceError(
                f"GET /feed.xml entry mismatch: id={e0_id!r} link={e0_link}"
            )

        jf_code, jf_type, jf_raw = _http_get(f"{self._web_url}/feed.json")
        if jf_code != 200 or "json" not in jf_type:
            raise PhysicalDesktopAcceptanceError(
                f"GET /feed.json returned {jf_code} {jf_type!r}"
            )
        jfeed = json.loads(jf_raw.decode("utf-8"))
        if (
            jfeed.get("version") != "https://jsonfeed.org/version/1.1"
            or jfeed.get("home_page_url") != f"{self._web_url}/"
            or jfeed.get("feed_url") != f"{self._web_url}/feed.json"
            or len(jfeed.get("items", [])) != 1
            or jfeed["items"][0].get("url") != post_url
            or not str(jfeed["items"][0].get("id", "")).startswith("urn:akashic:post:")
        ):
            raise PhysicalDesktopAcceptanceError(f"GET /feed.json unexpected: {jfeed!r}")

        man_code, _, _ = _http_get(f"{self._web_url}/site-posts.json")
        if man_code != 404:
            raise PhysicalDesktopAcceptanceError(
                f"GET /site-posts.json returned {man_code}, expected 404"
            )

        self.evidence["published_http"] = {
            "index_status": idx_code,
            "post_url": post_url,
            "post_status": p_code,
            "atom_id": feed_id,
            "atom_entry_id": e0_id,
            "json_feed_url": jfeed["feed_url"],
            "manifest_status": man_code,
        }
        self._post_http_checked = True

    def after_present(self, offer, generation, projection, sender) -> JourneyProgress:
        if not self._admit(offer, generation, projection, sender):
            return JourneyProgress()
        tile = self._tile()
        if tile is not None and not self._focused(projection, tile):
            return self._wait(f"{FOCUS[tile]} focused")
        if self.stage in (self.READY, self.SCRIPT_APPROVE):
            sheet = _overlay(projection, PUBLISHING_SCRIPT_APPROVE_TITLE)
            if sheet is None:
                return self._wait(f"Desk's {PUBLISHING_SCRIPT_APPROVE_TITLE!r} screen")
            text = _overlay_text(projection, sheet)
            if PUBLISHING_SCRIPT_LABEL not in text:
                return self._wait(
                    f"script label {PUBLISHING_SCRIPT_LABEL!r} in approval; sees {text[-160:]!r}"
                )
            self.evidence["script_approval"] = text
            if PUBLISHING_SCRIPT_READ_MORE in text:
                return self._step("script-approval-paged", "send_key", "pagedown",
                                  self.SCRIPT_APPROVE, offer, generation, sender)
            if PUBLISHING_SCRIPT_ALLOW not in text:
                return self._wait(f"approval ready ({PUBLISHING_SCRIPT_ALLOW!r})")
            return self._step("script-approved", "send_key", "a",
                              self.SCRIPT_APPROVED, offer, generation, sender)
        if self.stage == self.SCRIPT_APPROVED:
            if _overlay(projection, PUBLISHING_SCRIPT_APPROVE_TITLE) is not None:
                return self._wait("the script approval overlay closed")
            missing_markers = [m for m in PUBLISHING_TILE_MARKERS
                               if m not in projection.text]
            if missing_markers:
                return self._wait(f"Publishing's tile markers {missing_markers!r}")
            labels = _task_labels(projection)
            missing = [task for task in PUBLISHING_TASKS
                       if not any(label.startswith(task) for label in labels)]
            if missing:
                return self._wait(f"Desk's tasks {missing!r}")
            lib_bounds = _desktop_tile_bounds(projection, LIBRARY_TILE)
            if not _residual_contains(projection, LIBRARY_FILTERED, lib_bounds):
                return self._wait("Library opened on the Drafts collection")
            for sample in PUBLISHING_SAMPLE_DRAFTS:
                if not _residual_contains(projection, sample, lib_bounds):
                    return self._wait(f"seeded sample draft {sample!r} in Library")
            if not self._check_initial_http():
                return self._wait(f"forwarded web listener serving {self._web_url}/about.html")
            return self._focus(AGENT_TILE, "publishing-tiles-and-site-ready",
                               self.AGENT, offer, generation, sender)
        if self.stage <= self.DRAFT_APPROVED:
            return self._agent(offer, generation, projection, sender)
        if self.stage <= self.SITE_PUBLISHED:
            return self._publish_website(offer, generation, projection, sender)
        if self.stage < self.SIGNED_IN:
            return self._sign_in(self.SIGN_IN, offer, generation, projection, sender)
        return self._post_bluesky(offer, generation, projection, sender)

    def _agent(self, offer, generation, projection, sender) -> JourneyProgress:
        bounds = _desktop_tile_bounds(projection, AGENT_TILE)
        prompt = _prompt_claim(projection, AGENT_PROMPT_MARKER, bounds)
        transcript = self._transcript(projection)
        if self.stage == self.AGENT:
            _require_ordinary_menu_state(offer, PUBLISHING_ACCESS, False)
            return self._step("agent-focused", "activate_ordinary_menu",
                              PUBLISHING_ACCESS.key, self.ACCESS_OPEN, offer,
                              generation, sender)
        if self.stage == self.ACCESS_OPEN:
            _region, _bar, menu = _ordinary_menu_in_tile(offer, PUBLISHING_ACCESS)
            if not menu.state & ControlState.OPEN:
                return self._wait("the Agent's Access menu opened")
            _require_ordinary_menu_state(offer, PUBLISHING_ACCESS, True)
            return self._step("agent-access-open", "send_key", "down",
                              self.ACCESS_SECOND, offer, generation, sender)
        if self.stage == self.ACCESS_SECOND:
            return self._step("agent-access-second", "send_key", "down",
                              self.ACCESS_THIRD, offer, generation, sender)
        if self.stage == self.ACCESS_THIRD:
            return self._step("agent-access-third", "send_key", "enter",
                              self.ACCESS_CHOSEN, offer, generation, sender)
        if self.stage == self.ACCESS_CHOSEN:
            _region, _bar, menu = _ordinary_menu_in_tile(offer, PUBLISHING_ACCESS)
            if menu.state & ControlState.OPEN:
                return self._wait("the Access menu closed by its choice")
            return self._step("agent-assist-chosen", "activate_ordinary_menu",
                              PUBLISHING_ACCESS_ASSIST.key, self.ACCESS_CHECK, offer,
                              generation, sender)
        if self.stage == self.ACCESS_CHECK:
            _region, _bar, menu = _ordinary_menu_in_tile(offer, PUBLISHING_ACCESS)
            if not menu.state & ControlState.OPEN:
                return self._wait("the Agent's Access menu opened again")
            _require_ordinary_menu_state(offer, PUBLISHING_ACCESS_ASSIST, True)
            return self._step("agent-assist-checked", "close_ordinary_menu",
                              PUBLISHING_ACCESS_ASSIST.key, self.ACCESS_CHECKED, offer,
                              generation, sender)
        if self.stage == self.ACCESS_CHECKED:
            _region, _bar, menu = _ordinary_menu_in_tile(offer, PUBLISHING_ACCESS)
            if menu.state & ControlState.OPEN:
                return self._wait("the Access menu closed by Escape")
            return self._step("agent-access-closed", "send_key", "ctrl+l",
                              self.TOOLS_PROMPT, offer, generation, sender)
        if self.stage == self.TOOLS_PROMPT:
            return self._ask(PUBLISHING_TOOLS_PROMPT, "agent-tools-asked",
                             self.TOOLS_TYPED, offer, generation, projection, sender, prompt)
        if self.stage == self.TOOLS_TYPED:
            return self._enter(PUBLISHING_TOOLS_PROMPT, "agent-tools-typed",
                               self.TOOLS_LISTED, offer, generation, sender, prompt)
        if self.stage == self.TOOLS_LISTED:
            text = self._answered(transcript, "Tools offered:")
            if text is None or not text.rstrip().endswith("."):
                return self._wait("the tools the Agent's turn offers")
            listed = text.split("Tools offered:", 1)[1].strip().rstrip(".")
            tools = frozenset(name.strip() for name in listed.split(","))
            self.evidence["tools"] = sorted(tools)
            refused = sorted(name for name in tools
                             if any(word in name for word in PUBLISHING_REFUSED_WORDS))
            if refused:
                raise PhysicalDesktopAcceptanceError(
                    f"the Agent was offered tools that leave the machine: {refused!r}"
                )
            if tools != PUBLISHING_ASSIST_TOOLS:
                raise PhysicalDesktopAcceptanceError(
                    "Practice assist offers "
                    f"{sorted(tools - PUBLISHING_ASSIST_TOOLS)!r} beyond and lacks "
                    f"{sorted(PUBLISHING_ASSIST_TOOLS - tools)!r} of Publishing's tools"
                )
            return self._step("agent-tools-listed", "send_key", "ctrl+l",
                              self.TPL_PROMPT, offer, generation, sender)
        if self.stage == self.TPL_PROMPT:
            return self._ask(PUBLISHING_TEMPLATE_PROMPT, "agent-tpl-asked",
                             self.TPL_TYPED, offer, generation, projection, sender, prompt)
        if self.stage == self.TPL_TYPED:
            return self._enter(PUBLISHING_TEMPLATE_PROMPT, "agent-tpl-typed",
                               self.TPL_READ, offer, generation, sender, prompt)
        if self.stage == self.TPL_READ:
            if self._answered(transcript, PUBLISHING_TEMPLATE_FOOTER) is None:
                return self._wait("the post template the Agent read")
            return self._step("agent-tpl-read", "send_key", "ctrl+l",
                              self.ABOUT_PROMPT, offer, generation, sender)
        if self.stage == self.ABOUT_PROMPT:
            return self._ask(PUBLISHING_SITE_READ_PROMPT, "agent-about-asked",
                             self.ABOUT_TYPED, offer, generation, projection, sender, prompt)
        if self.stage == self.ABOUT_TYPED:
            return self._enter(PUBLISHING_SITE_READ_PROMPT, "agent-about-typed",
                               self.ABOUT_READ, offer, generation, sender, prompt)
        if self.stage == self.ABOUT_READ:
            if self._answered(transcript, "About this site") is None:
                return self._wait("about.html the Agent read from the site place")
            return self._step("agent-about-read", "send_key", "ctrl+l",
                              self.STATUS_PROMPT, offer, generation, sender)
        if self.stage == self.STATUS_PROMPT:
            return self._ask(PUBLISHING_STATUS_PROMPT, "agent-status-asked",
                             self.STATUS_TYPED, offer, generation, projection, sender, prompt)
        if self.stage == self.STATUS_TYPED:
            return self._enter(PUBLISHING_STATUS_PROMPT, "agent-status-typed",
                               self.STATUS_READ, offer, generation, sender, prompt)
        if self.stage == self.STATUS_READ:
            text = self._answered(transcript, '"logical_generation"')
            found = None if text is None else _GENERATION.search(text)
            if found is None:
                return self._wait("Library's status the Agent read")
            self._generation = int(found.group(1))
            self.evidence["library_generation"] = self._generation
            return self._step("agent-status-read", "send_key", "ctrl+l",
                              self.DRAFT_PROMPT, offer, generation, sender)
        draft = publishing_draft_prompt(self._generation)
        if self.stage == self.DRAFT_PROMPT:
            return self._ask(draft, "agent-draft-asked", self.DRAFT_TYPED, offer,
                             generation, projection, sender, prompt)
        if self.stage == self.DRAFT_TYPED:
            return self._enter(draft, "agent-draft-typed", self.DRAFT_REVIEW, offer,
                               generation, sender, prompt)
        if self.stage == self.DRAFT_REVIEW:
            return self._review(offer, generation, projection, sender,
                                "library.document.create", self.DRAFT_APPROVED,
                                "agent-draft-reviewed")
        if AgentAloneJourney._review(projection, bounds) is not None:
            return self._wait("the website draft's review closed")
        if self._answered(transcript, '"resource"') is None:
            return self._wait("the website draft the Agent wrote")
        listed = self._answered(transcript, '"documents"')
        if listed is None:
            return self._wait("the drafts the same run listed after its create")
        if PUBLISHING_SITE_TITLE not in listed.rsplit('"documents"', 1)[1]:
            raise PhysicalDesktopAcceptanceError(
                f"draft listing missing {PUBLISHING_SITE_TITLE!r}: {listed[-240:]!r}"
            )
        return self._focus(STREAMS_TILE, "agent-site-draft-written",
                           self.STREAMS_DRAFTS, offer, generation, sender)

    def _publish_website(self, offer, generation, projection, sender) -> JourneyProgress:
        if self.stage == self.STREAMS_DRAFTS:
            return self._step("streams-focused-for-drafts", "send_key", "d",
                              self.DRAFT_LISTED, offer, generation, sender)
        if self.stage in (self.DRAFT_LISTED, self.DRAFT_SELECTED):
            drafts = self._drafts(projection)
            items = [] if drafts is None else list(drafts.content.items)
            mine = [item for item in items if item.fields[0].text == PUBLISHING_SITE_TITLE]
            if len(mine) != 1:
                shown = [tuple(field.text for field in item.fields) for item in items]
                return self._wait(
                    f"the Website draft in Streams' Drafts; they show {shown!r}"
                )
            fields = tuple(field.text for field in mine[0].fields)
            if fields[1:2] != (PUBLISHING_DRAFT_WAITING,):
                raise PhysicalDesktopAcceptanceError(f"draft card reads {fields!r}")
            if self.stage == self.DRAFT_LISTED:
                return self._step("streams-site-draft-listed", "item_select",
                                  drafts.value(mine[0].item_key), self.DRAFT_SELECTED,
                                  offer, generation, sender)
            selected = drafts.selected
            if selected is None or selected.item_key != mine[0].item_key:
                return self._wait("the Website draft selected in Streams' Drafts")
            return self._step("streams-site-draft-selected", "item_open",
                              drafts.value(mine[0].item_key), self.DRAFT_OPENED,
                              offer, generation, sender)
        if self.stage == self.DRAFT_OPENED:
            if not (
                _desktop_tile_contains(projection, PUBLISHING_SITE_BODY, PAD_TILE)
                and _status_shows(projection, PUBLISHING_SITE_COUNTER,
                                  _desktop_tile_bounds(projection, PAD_TILE))
            ):
                return self._wait(
                    f"the Website draft in Pad with status {PUBLISHING_SITE_COUNTER!r}"
                )
            return self._focus(PAD_TILE, "pad-site-draft-opened", self.PAD_PUBLISH,
                               offer, generation, sender)
        if self.stage == self.PAD_PUBLISH:
            return self._step("pad-site-post", "send_key", "ctrl+shift+p",
                              self.SITE_REVIEW, offer, generation, sender)
        if self.stage in (self.SITE_REVIEW, self.SITE_SEND):
            view = self._send_review(projection)
            if view is None:
                return self._wait(f"Desk's review titled {PUBLISHING_REVIEW_TITLE!r}")
            items = list(view.content.items)
            rows = [tuple(field.text for field in item.fields) for item in items]
            self.evidence["site_review"] = rows
            if len(items) != 3 or rows[1][:1] != ("Refuse",) or rows[2][:1] != ("Send",):
                raise PhysicalDesktopAcceptanceError(
                    f"Desk's review of website publish shows {rows!r}"
                )
            action, text = rows[0][0], " ".join(rows[0][1:])
            expected_action = self._site_action()
            if action != expected_action or PUBLISHING_SITE_BODY not in text:
                raise PhysicalDesktopAcceptanceError(
                    f"Desk's review says {action!r} (expected {expected_action!r}) and {text!r}"
                )
            send = items[2]
            if self.stage == self.SITE_REVIEW:
                return self._step("desk-site-reviewed", "item_select",
                                  view.value(send.item_key), self.SITE_SEND,
                                  offer, generation, sender)
            if view.selected is None or view.selected.item_key != send.item_key:
                return self._wait("Send selected in Desk's website review")
            return self._step("desk-site-sent", "item_open", view.value(send.item_key),
                              self.SITE_PUBLISHED, offer, generation, sender)
        if self._send_review(projection) is not None:
            return self._wait("Desk's website review closed")
        if not _status_shows(projection, PUBLISHING_SITE_POSTED,
                             _desktop_tile_bounds(projection, PAD_TILE)):
            return self._wait(f"Pad's status saying {PUBLISHING_SITE_POSTED!r}")
        self._check_published_http()
        # Alt+B opens Desk's Bluesky account sheet for the Bluesky posting check.
        return self._step("website-published-and-served", "send_key", "alt+b",
                          self.SIGN_IN + 1, offer, generation, sender)

    def _post_bluesky(self, offer, generation, projection, sender) -> JourneyProgress:
        if self.stage == self.SIGNED_IN:
            sheet = _overlay(projection, ACCOUNT_TITLE)
            text = "" if sheet is None else _overlay_text(projection, sheet)
            if ACCOUNT_SIGNED_IN not in text:
                return self._wait(f"the sheet saying {ACCOUNT_SIGNED_IN!r}")
            return self._step("account-signed-in", "send_key", "escape",
                              self.SHEET_SHUT, offer, generation, sender)
        if self.stage == self.SHEET_SHUT:
            if _overlay(projection, ACCOUNT_TITLE) is not None:
                return self._wait("the account's sheet closed")
            return self._focus(STREAMS_TILE, "account-sheet-closed",
                               self.BSKY_DRAFTS_FOCUS, offer, generation, sender)
        if self.stage == self.BSKY_DRAFTS_FOCUS:
            return self._step("streams-drafts-refresh-for-announce", "send_key", "r",
                              self.BSKY_DRAFT_LISTED, offer, generation, sender)
        if self.stage in (self.BSKY_DRAFT_LISTED, self.BSKY_DRAFT_SELECTED):
            drafts = self._drafts(projection)
            items = [] if drafts is None else list(drafts.content.items)
            mine = [item for item in items if item.fields[0].text == PUBLISHING_BSKY_TITLE]
            if len(mine) != 1:
                if (
                    self.stage == self.BSKY_DRAFT_LISTED
                    and self._announce_refreshes < 10
                    and _desktop_tile_contains(projection, PUBLISHING_NO_DRAFTS, STREAMS_TILE)
                ):
                    self._announce_refreshes += 1
                    return self._step(
                        f"streams-drafts-refresh-retry-{self._announce_refreshes}",
                        "send_key", "r", self.BSKY_DRAFT_LISTED, offer, generation, sender,
                    )
                shown = [tuple(field.text for field in item.fields) for item in items]
                return self._wait(
                    f"announce's Bluesky draft {PUBLISHING_BSKY_TITLE!r} in Streams' Drafts; "
                    f"they show {shown!r}"
                )
            fields = tuple(field.text for field in mine[0].fields)
            if fields[1:2] != (PUBLISHING_BSKY_WAITING,):
                raise PhysicalDesktopAcceptanceError(f"announce draft card reads {fields!r}")
            self.evidence["announce_draft_card"] = list(fields)
            if self.stage == self.BSKY_DRAFT_LISTED:
                return self._step("streams-announce-draft-listed", "item_select",
                                  drafts.value(mine[0].item_key), self.BSKY_DRAFT_SELECTED,
                                  offer, generation, sender)
            selected = drafts.selected
            if selected is None or selected.item_key != mine[0].item_key:
                return self._wait("announce's Bluesky draft selected in Streams' Drafts")
            return self._step("streams-announce-draft-selected", "item_open",
                              drafts.value(mine[0].item_key), self.BSKY_DRAFT_OPENED,
                              offer, generation, sender)
        if self.stage == self.BSKY_DRAFT_OPENED:
            if not (
                _desktop_tile_contains(projection, PUBLISHING_SITE_TITLE, PAD_TILE)
                and _desktop_tile_contains(projection, PUBLISHING_SITE_BODY, PAD_TILE)
                and _status_shows(projection, PUBLISHING_BSKY_COUNTER,
                                  _desktop_tile_bounds(projection, PAD_TILE))
            ):
                return self._wait(
                    f"announce's Bluesky draft in Pad with status {PUBLISHING_BSKY_COUNTER!r}"
                )
            return self._focus(PAD_TILE, "pad-announce-draft-opened",
                               self.BSKY_PAD_FOCUS, offer, generation, sender)
        if self.stage == self.BSKY_PAD_FOCUS:
            return self._step("pad-bluesky-post", "send_key", "ctrl+shift+p",
                              self.BSKY_REVIEW, offer, generation, sender)
        if self.stage in (self.BSKY_REVIEW, self.BSKY_SEND):
            view = self._send_review(projection)
            if view is None:
                return self._wait(f"Desk's review titled {PUBLISHING_REVIEW_TITLE!r}")
            items = list(view.content.items)
            rows = [tuple(field.text for field in item.fields) for item in items]
            self.evidence["bluesky_review"] = rows
            if len(items) != 3 or rows[1][:1] != ("Refuse",) or rows[2][:1] != ("Send",):
                raise PhysicalDesktopAcceptanceError(
                    f"Desk's review of Bluesky post shows {rows!r}"
                )
            action, text = rows[0][0], " ".join(rows[0][1:])
            if (
                action != PUBLISHING_BSKY_ACTION
                or PUBLISHING_SITE_TITLE not in text
                or PUBLISHING_SITE_BODY not in text
            ):
                raise PhysicalDesktopAcceptanceError(
                    f"Desk's Bluesky review says {action!r} and {text!r}"
                )
            send = items[2]
            if self.stage == self.BSKY_REVIEW:
                return self._step("desk-bluesky-reviewed", "item_select",
                                  view.value(send.item_key), self.BSKY_SEND,
                                  offer, generation, sender)
            if view.selected is None or view.selected.item_key != send.item_key:
                return self._wait("Send selected in Desk's Bluesky review")
            return self._step("desk-bluesky-sent", "item_open",
                              view.value(send.item_key), self.BSKY_POSTED,
                              offer, generation, sender)
        if self.stage == self.BSKY_POSTED:
            if self._send_review(projection) is not None:
                return self._wait("Desk's Bluesky review closed")
            if not _status_shows(projection, PUBLISHING_BSKY_POSTED,
                                 _desktop_tile_bounds(projection, PAD_TILE)):
                return self._wait(f"Pad counter saying {PUBLISHING_BSKY_POSTED!r}")
            return self._focus(STREAMS_TILE, "pad-bluesky-posted", self.DRAFTS_AGAIN,
                               offer, generation, sender)
        if self.stage == self.DRAFTS_AGAIN:
            return self._step("streams-drafts-refresh", "send_key", "r",
                              self.DRAFTS_READ, offer, generation, sender)
        if not _desktop_tile_contains(projection, PUBLISHING_NO_DRAFTS, STREAMS_TILE):
            return self._wait(f"Streams' Drafts saying {PUBLISHING_NO_DRAFTS!r}")
        self.stage = self.final_stage
        self.frame_barrier = offer.offer_id
        return JourneyProgress("streams-no-draft-waiting", True)


PUBLISHING_USER_VOLUME_FILES: dict[str, tuple[str, ...]] = {}

# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Everyday's journey, through the physical viewer.

Everyday is the configuration fantasy-engine ships for daily computing
(fantasy-engine configurations/everyday/configuration.toml).  The fantasy-
engine command builds it for a journey, with the Agent's scripted provider
and Streams' recorded network in place of the real ones, and serves it;
physical_desktop_acceptance.py --through-command --configuration everyday
--journey-build drives this journey on the socket the command names.  The
journey works through what the configuration's Practice binds and grants:
the documents place, the calendar, the two feeds, the drafts collection and
the Bluesky destination, and the Agent's scoped operations.  The command
lends Desk's Bluesky account a recorded network as well
(local_testing/account-recorded.f), so the post the journey sends reaches
no server.

Desk opens Everyday's five entry lenses in tiles, as the Desktop's canonical
layout places them: Pad, File Explorer and Daybook above, Streams and the
Agent below, and Library, which the launcher offers on the drafts
collection, opens beside them.
"""

from __future__ import annotations

from dataclasses import replace
from datetime import date
import re

from rich_terminal.retained_scene import ControlKind, ControlState
from rich_terminal.semantic_documents import BlockKind
from rich_terminal.semantic_items import ItemState, ItemViewRole

from rich_terminal_applet_journeys import (
    ACCOUNT_SIGNED_IN,
    ACCOUNT_SIGNIN_HANDLE,
    ACCOUNT_TITLE,
    AGENT_PROMPT_MARKER,
    AGENT_REVIEW_BUTTONS,
    AGENT_REVIEW_TITLE,
    DIALOG_MORE,
    FEXP_PDF,
    FEXP_PDF_TITLE,
    PAD_OPEN_PROMPT_MARKER,
    PAD_SAVED_NOTICE,
    STREAMS_REFRESHED_CARD,
    AccountSignInSteps,
    AgentAloneJourney,
    StreamsAloneJourney,
    _overlay,
    _overlay_text,
    _status_shows,
)
from rich_terminal_desktop_acceptance import (
    ORDINARY_MENU_CAPTURES,
    FrameBoundJourney,
    JourneyProgress,
    PhysicalDesktopAcceptanceError,
    _collection_claims_in,
    _daybook_dates,
    _desk_prompt_claim,
    _desktop_tile_bounds,
    _desktop_tile_contains,
    _notice_claim,
    _ordinary_menu_in_tile,
    _prompt_claim,
    _require_ordinary_menu_state,
    _residual_contains,
    _tab_in,
    _tab_value,
    _taskbar_has_focus,
)

_WHERE = "the Everyday configuration's Desk"

# Desk's tiles for Everyday's lenses, in the Desktop's canonical layout of
# three columns and two rows, and the taskbar's label of each, its title
# cut to ten characters, while it has focus.
PAD_TILE, FEXP_TILE, DAYBOOK_TILE, STREAMS_TILE, AGENT_TILE, LIBRARY_TILE = range(6)
EVERYDAY_TASKS = (
    "[1:Akashic Pad", "[2:File Explorer", "[3:Daybook", "[4:Streams", "[5:Agent",
)
FOCUS = {
    PAD_TILE: "[1:Akashic Pad*]",
    FEXP_TILE: "[2:File Explorer*]",
    DAYBOOK_TILE: "[3:Daybook*]",
    STREAMS_TILE: "[4:Streams*]",
    AGENT_TILE: "[5:Agent*]",
    LIBRARY_TILE: "[6:Library*]",
}
# Desk focuses a tile's lens by its slot: Alt+1 to Alt+5.
FOCUS_KEY = {tile: f"alt+{tile + 1}" for tile in range(5)}

# Ready while Pad, File Explorer, Daybook and the Agent have started.
EVERYDAY_READY_MARKERS = ("Selection", "Untitled", "Details", "Tools", "Entry", "Agent")

# Pad opens a sample note from the documents place, adds a line at its end
# and saves it; the driver then finds the note on the user volume holding
# the sample's bytes and the line.
EVERYDAY_NOTE = "errands.txt"
EVERYDAY_NOTE_FIRST = "Errands"
EVERYDAY_NOTE_LINE = "bakery: a loaf of rye"
# Daybook's realized calendar: the sample day the documents place's
# daybook.md holds, which Daybook's realize word imported, with its event.
EVERYDAY_SAMPLE_DAY = "2026-11-24"
EVERYDAY_SAMPLE_EVENT = "Project review"

# The Agent's Access menu in its tile, which lists the presets the
# Practice's policy holds and checks the one in use: Chat, where the Agent
# starts, then Assist, which the journey chooses with Down, Down and Enter.
EVERYDAY_ACCESS = replace(
    ORDINARY_MENU_CAPTURES["agent-access"],
    key="everyday-agent-access", tile=AGENT_TILE, focus_marker=FOCUS[AGENT_TILE],
)
EVERYDAY_ACCESS_ASSIST = replace(
    EVERYDAY_ACCESS, key="everyday-agent-access-assist", checked=frozenset({"Assist"}),
)
for _capture in (EVERYDAY_ACCESS, EVERYDAY_ACCESS_ASSIST):
    ORDINARY_MENU_CAPTURES.setdefault(_capture.key, _capture)
del _capture

# What the person asks the Agent, which the scripted provider answers by
# its prompt: the tools its turn offers, then each operation by name with
# its input.  The calendar and the collection are left out: the Practice's
# scopes fill them with what it binds.
EVERYDAY_TOOLS_PROMPT = "tools"
EVERYDAY_AGENDA_PROMPT = "call daybook.agenda.markdown"
EVERYDAY_PDF_PROMPT = 'call fexplorer.file.text {"resource":"vfs://documents/sample.pdf"}'
EVERYDAY_PDF_PAGE = "[page 1]"
EVERYDAY_REMINDER_TITLE = "Renew the library card"
EVERYDAY_REMINDER_PROMPT = (
    'call daybook.reminder.create {"when":"2031-03-14 09:00","zone":"",'
    f'"repeat":"once","title":"{EVERYDAY_REMINDER_TITLE}",'
    '"create_key":"everyday-journey-reminder"}'
)
EVERYDAY_STATUS_PROMPT = "call library.status"
# The draft the Agent writes is a post for the Bluesky destination the
# Practice binds: plain text, written for the destination's profile, so
# Streams lists it among the drafts waiting to be posted.
EVERYDAY_DRAFT_TITLE = "Notes on the sample PDF"
EVERYDAY_DRAFT_CONTENT = "Notes on the sample PDF, read by the Agent."
EVERYDAY_DRAFT_DESTINATION = "org.akashic.streams/bluesky.post"


def everyday_draft_prompt(generation: int) -> str:
    """The prompt that asks for the draft, at Library's logical
    GENERATION, which the status read before it answered, and then, in the
    same run, for the drafts collection's listing.  The run's view of the
    collection moves to the state its own create produced, so the listing
    is filled with that state, not refused as stale, and holds the draft."""

    return (
        'call library.document.create {"expected_logical_generation":'
        f'{generation},"title":"{EVERYDAY_DRAFT_TITLE}",'
        f'"media_type":"text/plain","content":"{EVERYDAY_DRAFT_CONTENT}",'
        f'"destination":"{EVERYDAY_DRAFT_DESTINATION}"}}'
        ' then call library.document.query {"after":null,"limit":8}'
    )


# The tools Practice assist offers in Everyday whose implementations are
# live as the Agent asks: Grid's lens is not open, so a run compiles
# without Grid's operations.
EVERYDAY_ASSIST_TOOLS = frozenset({
    "daybook.agenda.markdown", "daybook.source", "daybook.reminder.create",
    "pad.document.active", "pad.document.text", "pad.document.open",
    "fexplorer.resource.selected", "fexplorer.preview.text", "fexplorer.file.text",
    "fexplorer.resource.reveal",
    "streams.connector.read", "streams.connector.query", "streams.event.query",
    "streams.event.read",
    "library.status", "library.document.query", "library.document.read",
    "library.document.create", "org.akashic.sandbox/test",
})
# A tool whose name says it posts, refreshes, sends, publishes, configures,
# enables or deletes leaves the machine or changes what the person keeps.
EVERYDAY_REFUSED_WORDS = (
    "post", "refresh", "send", "publish", "outbox", "configure", "enable",
    "delete", "burrow",
)

# Streams' Sources view lists each bound feed as a card labelled with its
# binding's label, which a refresh of the recorded feed fills; the Timeline
# then holds the feed's items, each marked New and named by the source.
EVERYDAY_FEED_LABEL = "World news"
EVERYDAY_FEED_URL = "https://feeds.bbci.co.uk/news/world/rss.xml"
EVERYDAY_SCIENCE_LABEL = "Science news"
EVERYDAY_REFRESHED = STREAMS_REFRESHED_CARD[3]
EVERYDAY_EVENT_HEAD = "New  " + EVERYDAY_FEED_LABEL

# Library opens on the drafts collection, filtered by it.
LIBRARY_FILTERED = "Filtered by selected collection"

# Streams' Drafts view, Pad's counter for the destination, Desk's review of
# the post, and what Pad and Streams say once it is posted.
EVERYDAY_DRAFT_WAITING = "not posted"
EVERYDAY_COUNTER = f"Bluesky {len(EVERYDAY_DRAFT_CONTENT)}/300"
EVERYDAY_POST_REVIEW_TITLE = "Send to destination"
EVERYDAY_POST_ACTION = f"Post to Bluesky as @{ACCOUNT_SIGNIN_HANDLE}"
EVERYDAY_POSTED = f"{EVERYDAY_COUNTER}: posted"
EVERYDAY_NO_DRAFTS = "No drafts waiting to be posted."

_GENERATION = re.compile(r'"logical_generation"\s*:\s*(\d+)')


def _task_labels(projection) -> tuple[str, ...]:
    return tuple(
        task.label
        for bar in projection.semantic_taskbar_claims
        for task in bar.tasks
        if task.kind is ControlKind.TASK
    )


class EverydayJourney(AccountSignInSteps, FrameBoundJourney):
    """Everyday's journey: Desk opens the five tiles; Pad opens errands.txt,
    adds a line at its end and saves it; File Explorer previews sample.pdf
    as a document from its first page; Daybook shows the realized calendar
    at the sample day, with its event.  The Agent, under Practice assist,
    says which tools its turn offers, none of which posts, refreshes or
    sends; reads the agenda, and sample.pdf's text by name; and proposes a
    reminder, which the person approves in the Agent's review, and which
    Daybook's automations then list as active.  Streams' Sources view lists
    the two bound feeds; a refresh of World news through the recorded
    binding fills it, and its items show on the Timeline marked New.  The
    Agent reads Library's status and writes a draft into Drafts after the
    person's review, then lists Drafts in the same run, its view of the
    collection moved to the state its own create produced, and the listing
    holds the draft, written for the Bluesky destination; Library, opened
    from Desk's launcher, shows the draft in the drafts collection it opens
    on.  The person signs in to Bluesky over the recorded network
    (AccountSignInSteps) and closes the sheet; Streams' Drafts view lists
    the Agent's draft as not posted, and opening it brings it into Pad with
    the destination's counter.  Post in Pad opens Desk's review, which
    names the account and shows the exact text; Send posts it through
    Streams' outbox, Pad's counter says it is posted, and Streams' Drafts,
    read again, list no draft waiting, since Library recorded the delivery
    on the document."""

    requires_menu_bar = False
    (
        READY, PAD, PAD_PROMPT, PAD_TYPED, PAD_OPENED, PAD_AT_END, PAD_LINE, PAD_ENDED,
        PAD_SAVED,
        FEXP, FEXP_SELECTED, FEXP_PREVIEW,
        DAYBOOK,
        AGENT, ACCESS_OPEN, ACCESS_SECOND, ACCESS_THIRD, ACCESS_CHOSEN, ACCESS_CHECK,
        ACCESS_CHECKED,
        TOOLS_PROMPT, TOOLS_TYPED, TOOLS_LISTED,
        AGENDA_PROMPT, AGENDA_TYPED, AGENDA_READ,
        PDF_PROMPT, PDF_TYPED, PDF_READ,
        REMINDER_PROMPT, REMINDER_TYPED, REMINDER_REVIEW, REMINDER_APPROVED,
        AUTOMATIONS_FOCUS, AUTOMATIONS, CALENDAR_AGAIN,
        STREAMS, SOURCES, SOURCE_SELECTED, REFRESHED, TIMELINE,
        STATUS_FOCUS, STATUS_PROMPT, STATUS_TYPED, STATUS_READ,
        DRAFT_PROMPT, DRAFT_TYPED, DRAFT_REVIEW, DRAFT_APPROVED,
        LAUNCHER, LIBRARY_SELECTED, LIBRARY,
        SIGN_IN,
    ) = range(53)
    # The sign-in's steps, from SIGN_IN; then the sheet saying the account
    # is signed in, and the post.
    (
        SIGNED_IN, SHEET_SHUT, DRAFTS, DRAFT_LISTED, DRAFT_SELECTED, DRAFT_OPENED,
        PAD_POST, POST_REVIEW, POST_SEND, POSTED, DRAFTS_AGAIN, DRAFTS_READ,
        DRAFTS_EMPTY,
    ) = range(SIGN_IN + AccountSignInSteps.SIGN_IN_STEPS,
              SIGN_IN + AccountSignInSteps.SIGN_IN_STEPS + 13)

    # The tile each stage acts in, whose lens must have focus.
    _TILE_STAGES = (
        (PAD, PAD_SAVED, PAD_TILE),
        (FEXP, FEXP_PREVIEW, FEXP_TILE),
        (DAYBOOK, DAYBOOK, DAYBOOK_TILE),
        (AGENT, REMINDER_APPROVED, AGENT_TILE),
        (AUTOMATIONS_FOCUS, CALENDAR_AGAIN, DAYBOOK_TILE),
        (STREAMS, TIMELINE, STREAMS_TILE),
        (STATUS_FOCUS, DRAFT_APPROVED, AGENT_TILE),
    )

    def __init__(self, ready_markers: tuple[str, ...]):
        super().__init__(ready_markers)
        self._cards_before = 0  # the transcript's cards before a request
        self._generation: int | None = None
        self._seen: str | None = None  # the newest cards' end, while waiting
        self.evidence = {}

    @property
    def final_stage(self) -> int:
        return self.DRAFTS_EMPTY

    @property
    def final_cell_markers(self) -> tuple[str, ...]:
        return (FOCUS[STREAMS_TILE], EVERYDAY_NO_DRAFTS)

    # Admission -----------------------------------------------------------

    def _tile(self) -> int | None:
        for first, last, tile in self._TILE_STAGES:
            if first <= self.stage <= last:
                return tile
        return None

    def _admit(self, offer, generation, projection, sender) -> bool:
        """Whether the journey may act on this frame: one newer than its last
        input's frame, in the session's lineage, once any pointer gesture the
        guest owes is complete, with the lens the stage works in focused."""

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

    def _focus(self, tile, milestone, target, offer, generation, sender):
        return self._step(milestone, "send_key", FOCUS_KEY[tile], target, offer,
                          generation, sender)

    # The Agent's transcript ------------------------------------------------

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
        """The cards the transcript carries since the last request."""

        return tuple(
            (item.fields[0].text, item.fields[1].text)
            for item in transcript.content.items
            if item.ordinal >= self._cards_before
        )

    def _ask(self, prompt_text, milestone, typed_stage, offer, generation, projection,
             sender, prompt):
        """Type PROMPT_TEXT into the Agent's Ask prompt once it is open."""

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
        """The text of the newest cards once one of them says MARKER.  Until
        then the journey's wait names how the newest card ends."""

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
        return super()._wait(reason if seen is None else f"{reason}; the newest cards end {seen!r}")

    def _review(self, offer, generation, projection, sender, operation, target, milestone):
        """Approve the Agent's review of OPERATION once its last line has
        been shown: a dialog titled Review required, modal over the Agent's
        tile, whose Approve once waits for that line."""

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

    # The stages ------------------------------------------------------------

    def after_present(self, offer, generation, projection, sender) -> JourneyProgress:
        if not self._admit(offer, generation, projection, sender):
            return JourneyProgress()
        tile = self._tile()
        if tile is not None and not self._focused(projection, tile):
            # Each lens's first stage sent the key that focuses it.
            return self._wait(f"{FOCUS[tile]} focused")
        if self.stage == self.READY:
            labels = _task_labels(projection)
            missing = [task for task in EVERYDAY_TASKS
                       if not any(label.startswith(task) for label in labels)]
            if missing:
                return self._wait(f"Desk's tasks {missing!r}")
            return self._focus(PAD_TILE, "everyday-tiles-open", self.PAD, offer,
                               generation, sender)
        if self.stage <= self.PAD_SAVED:
            return self._pad(offer, generation, projection, sender)
        if self.stage <= self.FEXP_PREVIEW:
            return self._fexp(offer, generation, projection, sender)
        if self.stage <= self.DAYBOOK:
            return self._daybook(offer, generation, projection, sender)
        if self.stage <= self.REMINDER_APPROVED:
            return self._agent(offer, generation, projection, sender)
        if self.stage <= self.CALENDAR_AGAIN:
            return self._automations(offer, generation, projection, sender)
        if self.stage <= self.TIMELINE:
            return self._streams(offer, generation, projection, sender)
        if self.stage <= self.DRAFT_APPROVED:
            return self._draft(offer, generation, projection, sender)
        if self.stage <= self.LIBRARY:
            return self._library(offer, generation, projection, sender)
        if self.stage < self.SIGNED_IN:
            return self._sign_in(self.SIGN_IN, offer, generation, projection, sender)
        return self._post(offer, generation, projection, sender)

    def _pad(self, offer, generation, projection, sender) -> JourneyProgress:
        bounds = _desktop_tile_bounds(projection, PAD_TILE)
        prompt = _prompt_claim(projection, PAD_OPEN_PROMPT_MARKER, bounds)
        if self.stage == self.PAD:
            return self._step("pad-focused", "send_key", "ctrl+o", self.PAD_PROMPT,
                              offer, generation, sender)
        if self.stage == self.PAD_PROMPT:
            if prompt is None:
                return self._wait("Pad's Open prompt")
            return self._step("pad-open-prompt", "send_text", EVERYDAY_NOTE,
                              self.PAD_TYPED, offer, generation, sender)
        if self.stage == self.PAD_TYPED:
            if prompt is None:
                raise PhysicalDesktopAcceptanceError("Pad's Open prompt closed early")
            if prompt.content.text != EVERYDAY_NOTE:
                return self._wait("the note's name typed")
            return self._step("pad-note-named", "send_key", "enter", self.PAD_OPENED,
                              offer, generation, sender)
        if prompt is not None:
            return self._wait("Pad's Open prompt closed")
        areas = _collection_claims_in(projection, ControlKind.TEXT_AREA, bounds)
        notes = [area for area in areas
                 if tuple(area.visible_text)[:1] == (EVERYDAY_NOTE_FIRST,)]
        if len(notes) != 1:
            shown = [tuple(area.visible_text)[:1] for area in areas]
            return self._wait(f"{EVERYDAY_NOTE} open in Pad's editor; its text areas "
                              f"start {shown!r}")
        lines = tuple(notes[0].visible_text)
        if self.stage == self.PAD_OPENED:
            return self._step("pad-note-opened", "send_key", "ctrl+end", self.PAD_AT_END,
                              offer, generation, sender)
        if self.stage == self.PAD_AT_END:
            return self._step("pad-at-end", "send_text", EVERYDAY_NOTE_LINE,
                              self.PAD_LINE, offer, generation, sender)
        if self.stage == self.PAD_LINE:
            if EVERYDAY_NOTE_LINE not in lines:
                return self._wait("the line typed at the note's end")
            return self._step("pad-line-typed", "send_key", "enter", self.PAD_ENDED,
                              offer, generation, sender)
        if self.stage == self.PAD_ENDED:
            return self._step("pad-line-ended", "send_key", "ctrl+s", self.PAD_SAVED,
                              offer, generation, sender)
        if _notice_claim(projection, PAD_SAVED_NOTICE) is None:
            return self._wait("Pad's notice that it saved the note")
        return self._focus(FEXP_TILE, "pad-note-saved", self.FEXP, offer, generation,
                           sender)

    def _fexp(self, offer, generation, projection, sender) -> JourneyProgress:
        bounds = _desktop_tile_bounds(projection, FEXP_TILE)
        left, top, right, bottom = bounds
        tables = [
            claim for claim in projection.semantic_item_view_claims
            if left <= claim.left < claim.right <= right
            and top <= claim.top < claim.bottom <= bottom
            and claim.content.role is ItemViewRole.TABLE
        ]
        table = tables[0] if len(tables) == 1 else None
        if self.stage == self.FEXP:
            if table is None or table.named(FEXP_PDF) is None:
                return self._wait(f"File Explorer's table listing {FEXP_PDF}")
            item = table.named(FEXP_PDF)
            return self._step("fexp-focused", "item_select", table.value(item.item_key),
                              self.FEXP_SELECTED, offer, generation, sender)
        if self.stage == self.FEXP_SELECTED:
            selected_item = None if table is None else table.selected
            if selected_item is None or selected_item.fields[0].text != FEXP_PDF:
                return self._wait(f"{FEXP_PDF} selected")
            tab, _selected = _tab_in(projection, bounds, "Preview", _WHERE)
            return self._step("fexp-pdf-selected", "activate_tab", _tab_value(tab),
                              self.FEXP_PREVIEW, offer, generation, sender)
        _tab, selected = _tab_in(projection, bounds, "Preview", _WHERE)
        if not selected:
            return self._wait("File Explorer's Preview tab selected")
        documents = [
            claim for claim in projection.semantic_document_claims
            if left <= claim.left < claim.right <= right
            and top <= claim.top < claim.bottom <= bottom
        ]
        document = documents[0] if len(documents) == 1 else None
        if document is None or document.block_with(FEXP_PDF_TITLE) is None:
            return self._wait(f"{FEXP_PDF} previewed as a document")
        top_block = document.top_block
        if top_block is None or top_block.kind is not BlockKind.PAGE:
            return self._wait(f"{FEXP_PDF} shown from its first page")
        return self._focus(DAYBOOK_TILE, "fexp-pdf-previewed", self.DAYBOOK, offer,
                           generation, sender)

    def _daybook(self, offer, generation, projection, sender) -> JourneyProgress:
        dates = _daybook_dates(projection)
        if len(dates) != 1:
            return self._wait("Daybook's date")
        shown = date.fromisoformat(dates[0])
        wanted = date.fromisoformat(EVERYDAY_SAMPLE_DAY)
        days = (shown - wanted).days
        if days:
            # Page Up moves a week back, Left a day; Page Down and Right
            # forward, should the clock stand before the sample day.
            key = ("pageup" if days >= 7 else "left") if days > 0 else (
                "pagedown" if days <= -7 else "right")
            return self._step("daybook-toward-sample-day", "send_key", key,
                              self.DAYBOOK, offer, generation, sender)
        if not _desktop_tile_contains(projection, EVERYDAY_SAMPLE_EVENT, DAYBOOK_TILE):
            return self._wait(f"the sample day's {EVERYDAY_SAMPLE_EVENT!r}")
        return self._focus(AGENT_TILE, "daybook-sample-day", self.AGENT, offer,
                           generation, sender)

    def _agent(self, offer, generation, projection, sender) -> JourneyProgress:
        bounds = _desktop_tile_bounds(projection, AGENT_TILE)
        prompt = _prompt_claim(projection, AGENT_PROMPT_MARKER, bounds)
        transcript = self._transcript(projection)
        if self.stage == self.AGENT:
            # A conversation not yet started shows no transcript.
            _require_ordinary_menu_state(offer, EVERYDAY_ACCESS, False)
            return self._step("agent-focused", "activate_ordinary_menu",
                              EVERYDAY_ACCESS.key, self.ACCESS_OPEN, offer, generation,
                              sender)
        if self.stage == self.ACCESS_OPEN:
            _region, _bar, menu = _ordinary_menu_in_tile(offer, EVERYDAY_ACCESS)
            if not menu.state & ControlState.OPEN:
                return self._wait("the Agent's Access menu opened")
            _require_ordinary_menu_state(offer, EVERYDAY_ACCESS, True)
            return self._step("agent-access-open", "send_key", "down",
                              self.ACCESS_SECOND, offer, generation, sender)
        if self.stage == self.ACCESS_SECOND:
            return self._step("agent-access-second", "send_key", "down",
                              self.ACCESS_THIRD, offer, generation, sender)
        if self.stage == self.ACCESS_THIRD:
            return self._step("agent-access-third", "send_key", "enter",
                              self.ACCESS_CHOSEN, offer, generation, sender)
        if self.stage == self.ACCESS_CHOSEN:
            _region, _bar, menu = _ordinary_menu_in_tile(offer, EVERYDAY_ACCESS)
            if menu.state & ControlState.OPEN:
                return self._wait("the Access menu closed by its choice")
            return self._step("agent-assist-chosen", "activate_ordinary_menu",
                              EVERYDAY_ACCESS_ASSIST.key, self.ACCESS_CHECK, offer,
                              generation, sender)
        if self.stage == self.ACCESS_CHECK:
            _region, _bar, menu = _ordinary_menu_in_tile(offer, EVERYDAY_ACCESS)
            if not menu.state & ControlState.OPEN:
                return self._wait("the Agent's Access menu opened again")
            _require_ordinary_menu_state(offer, EVERYDAY_ACCESS_ASSIST, True)
            return self._step("agent-assist-checked", "close_ordinary_menu",
                              EVERYDAY_ACCESS_ASSIST.key, self.ACCESS_CHECKED, offer,
                              generation, sender)
        if self.stage == self.ACCESS_CHECKED:
            _region, _bar, menu = _ordinary_menu_in_tile(offer, EVERYDAY_ACCESS)
            if menu.state & ControlState.OPEN:
                return self._wait("the Access menu closed by Escape")
            return self._step("agent-access-closed", "send_key", "ctrl+l",
                              self.TOOLS_PROMPT, offer, generation, sender)
        if self.stage == self.TOOLS_PROMPT:
            return self._ask(EVERYDAY_TOOLS_PROMPT, "agent-tools-asked", self.TOOLS_TYPED,
                             offer, generation, projection, sender, prompt)
        if self.stage == self.TOOLS_TYPED:
            return self._enter(EVERYDAY_TOOLS_PROMPT, "agent-tools-typed",
                               self.TOOLS_LISTED, offer, generation, sender, prompt)
        if self.stage == self.TOOLS_LISTED:
            text = self._answered(transcript, "Tools offered:")
            if text is None or not text.rstrip().endswith("."):
                return self._wait("the tools the Agent's turn offers")
            listed = text.split("Tools offered:", 1)[1].strip().rstrip(".")
            tools = frozenset(name.strip() for name in listed.split(","))
            self.evidence["tools"] = sorted(tools)
            refused = sorted(name for name in tools
                             if any(word in name for word in EVERYDAY_REFUSED_WORDS))
            if refused:
                raise PhysicalDesktopAcceptanceError(
                    f"the Agent was offered tools that leave the machine: {refused!r}"
                )
            if tools != EVERYDAY_ASSIST_TOOLS:
                raise PhysicalDesktopAcceptanceError(
                    "Practice assist offers "
                    f"{sorted(tools - EVERYDAY_ASSIST_TOOLS)!r} beyond and lacks "
                    f"{sorted(EVERYDAY_ASSIST_TOOLS - tools)!r} of Everyday's tools"
                )
            return self._step("agent-tools-listed", "send_key", "ctrl+l",
                              self.AGENDA_PROMPT, offer, generation, sender)
        if self.stage == self.AGENDA_PROMPT:
            return self._ask(EVERYDAY_AGENDA_PROMPT, "agent-agenda-asked",
                             self.AGENDA_TYPED, offer, generation, projection, sender,
                             prompt)
        if self.stage == self.AGENDA_TYPED:
            return self._enter(EVERYDAY_AGENDA_PROMPT, "agent-agenda-typed",
                               self.AGENDA_READ, offer, generation, sender, prompt)
        if self.stage == self.AGENDA_READ:
            if self._answered(transcript, EVERYDAY_SAMPLE_EVENT) is None:
                return self._wait("the agenda the Agent read")
            return self._step("agent-agenda-read", "send_key", "ctrl+l",
                              self.PDF_PROMPT, offer, generation, sender)
        if self.stage == self.PDF_PROMPT:
            return self._ask(EVERYDAY_PDF_PROMPT, "agent-pdf-asked", self.PDF_TYPED,
                             offer, generation, projection, sender, prompt)
        if self.stage == self.PDF_TYPED:
            return self._enter(EVERYDAY_PDF_PROMPT, "agent-pdf-typed", self.PDF_READ,
                               offer, generation, sender, prompt)
        if self.stage == self.PDF_READ:
            text = self._answered(transcript, EVERYDAY_PDF_PAGE)
            if text is None or FEXP_PDF_TITLE not in text:
                return self._wait(f"{FEXP_PDF}'s text the Agent read by name")
            return self._step("agent-pdf-read", "send_key", "ctrl+l",
                              self.REMINDER_PROMPT, offer, generation, sender)
        if self.stage == self.REMINDER_PROMPT:
            return self._ask(EVERYDAY_REMINDER_PROMPT, "agent-reminder-asked",
                             self.REMINDER_TYPED, offer, generation, projection, sender,
                             prompt)
        if self.stage == self.REMINDER_TYPED:
            return self._enter(EVERYDAY_REMINDER_PROMPT, "agent-reminder-typed",
                               self.REMINDER_REVIEW, offer, generation, sender, prompt)
        if self.stage == self.REMINDER_REVIEW:
            return self._review(offer, generation, projection, sender,
                                "daybook.reminder.create", self.REMINDER_APPROVED,
                                "agent-reminder-reviewed")
        if AgentAloneJourney._review(projection, bounds) is not None:
            return self._wait("the reminder's review closed")
        if self._answered(transcript, '"schedule"') is None:
            return self._wait("the reminder the Agent made")
        return self._focus(DAYBOOK_TILE, "agent-reminder-made", self.AUTOMATIONS_FOCUS,
                           offer, generation, sender)

    def _automations(self, offer, generation, projection, sender) -> JourneyProgress:
        if self.stage == self.AUTOMATIONS_FOCUS:
            return self._step("daybook-focused-again", "send_key", "f4",
                              self.AUTOMATIONS, offer, generation, sender)
        if self.stage == self.AUTOMATIONS:
            if not _desktop_tile_contains(projection, EVERYDAY_REMINDER_TITLE,
                                          DAYBOOK_TILE):
                return self._wait("the Agent's reminder among Daybook's automations")
            if not _desktop_tile_contains(projection, "ACTIVE", DAYBOOK_TILE):
                return self._wait("Daybook's active automations")
            return self._step("daybook-reminder-listed", "send_key", "f4",
                              self.CALENDAR_AGAIN, offer, generation, sender)
        if _desktop_tile_contains(projection, EVERYDAY_REMINDER_TITLE, DAYBOOK_TILE):
            return self._wait("Daybook's calendar after F4")
        return self._focus(STREAMS_TILE, "daybook-calendar-again", self.STREAMS, offer,
                           generation, sender)

    def _streams(self, offer, generation, projection, sender) -> JourneyProgress:
        bounds = _desktop_tile_bounds(projection, STREAMS_TILE)
        if self.stage == self.STREAMS:
            return self._step("streams-focused", "send_key", "s", self.SOURCES, offer,
                              generation, sender)
        if self.stage == self.TIMELINE:
            cards = self._cards(projection, bounds, checkable=False)
            if cards is None:
                return self._wait("Streams' Timeline after Escape")
            heads = [item.fields[0].text for item in cards.content.items]
            if not heads or not all(head.startswith(EVERYDAY_EVENT_HEAD) for head in heads):
                return self._wait(f"the feed's items marked {EVERYDAY_EVENT_HEAD!r}")
            return self._focus(AGENT_TILE, "streams-items-new", self.STATUS_FOCUS, offer,
                               generation, sender)
        sources = self._cards(projection, bounds, checkable=True)
        if sources is None:
            return self._wait("Streams' source cards")
        cards = {item.fields[0].text: item for item in sources.content.items}
        if set(cards) != {EVERYDAY_FEED_LABEL, EVERYDAY_SCIENCE_LABEL}:
            raise PhysicalDesktopAcceptanceError(
                f"Streams' Sources view lists {sorted(cards)!r}, not Everyday's two feeds"
            )
        news = cards[EVERYDAY_FEED_LABEL]
        fields = tuple(field.text for field in news.fields)
        self.evidence.setdefault("sources", {})[self.stage] = {
            label: tuple(field.text for field in item.fields) for label, item in cards.items()
        }
        if self.stage == self.SOURCES:
            if EVERYDAY_FEED_URL not in fields:
                raise PhysicalDesktopAcceptanceError(
                    f"the World news source's card reads {fields!r}"
                )
            return self._step("streams-sources-listed", "item_select",
                              sources.value(news.item_key), self.SOURCE_SELECTED, offer,
                              generation, sender)
        if self.stage == self.SOURCE_SELECTED:
            selected = sources.selected
            if selected is None or selected.item_key != news.item_key:
                return self._wait("the World news source selected")
            return self._step("streams-source-selected", "send_key", "r",
                              self.REFRESHED, offer, generation, sender)
        if not fields[3].startswith(EVERYDAY_REFRESHED):
            return self._wait("the World news source's refresh of the recorded feed")
        return self._step("streams-source-refreshed", "send_key", "escape",
                          self.TIMELINE, offer, generation, sender)

    @staticmethod
    def _cards(projection, bounds, *, checkable: bool):
        """Streams' CARDS view in its tile: the Sources view's checkable
        source cards, or the Timeline's."""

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

    def _draft(self, offer, generation, projection, sender) -> JourneyProgress:
        bounds = _desktop_tile_bounds(projection, AGENT_TILE)
        prompt = _prompt_claim(projection, AGENT_PROMPT_MARKER, bounds)
        transcript = self._transcript(projection)
        if self.stage == self.STATUS_FOCUS:
            return self._step("agent-focused-again", "send_key", "ctrl+l",
                              self.STATUS_PROMPT, offer, generation, sender)
        if self.stage == self.STATUS_PROMPT:
            return self._ask(EVERYDAY_STATUS_PROMPT, "agent-status-asked",
                             self.STATUS_TYPED, offer, generation, projection, sender,
                             prompt)
        if self.stage == self.STATUS_TYPED:
            return self._enter(EVERYDAY_STATUS_PROMPT, "agent-status-typed",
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
        draft = everyday_draft_prompt(self._generation)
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
            return self._wait("the draft's review closed")
        if self._answered(transcript, '"resource"') is None:
            return self._wait("the draft the Agent wrote")
        listed = self._answered(transcript, '"documents"')
        if listed is None:
            return self._wait("the drafts the same run listed after its create")
        if EVERYDAY_DRAFT_TITLE not in listed.rsplit('"documents"', 1)[1]:
            raise PhysicalDesktopAcceptanceError(
                "the run's listing of the drafts after its create does not hold the draft: "
                f"{listed[-240:]!r}"
            )
        self.evidence["draft_listed_in_its_run"] = True
        return self._step("agent-draft-written", "send_key", "alt+h", self.LAUNCHER,
                          offer, generation, sender)

    def _library(self, offer, generation, projection, sender) -> JourneyProgress:
        launcher = self._launcher(projection)
        if self.stage == self.LAUNCHER:
            if launcher is None:
                return self._wait("Desk's launcher")
            item = launcher.named("Library")
            if item is None:
                raise PhysicalDesktopAcceptanceError("Desk's launcher does not offer Library")
            return self._step("desk-launcher-open", "item_select",
                              launcher.value(item.item_key), self.LIBRARY_SELECTED, offer,
                              generation, sender)
        if self.stage == self.LIBRARY_SELECTED:
            if launcher is None or launcher.selected is None or (
                launcher.selected.fields[0].text != "Library"
            ):
                return self._wait("Library selected in Desk's launcher")
            return self._step("desk-launcher-library", "item_open",
                              launcher.value(launcher.selected.item_key), self.LIBRARY, offer,
                              generation, sender)
        if launcher is not None:
            return self._wait("Desk's launcher closed")
        if not _taskbar_has_focus(projection, FOCUS[LIBRARY_TILE]):
            return self._wait("Library open with focus")
        bounds = _desktop_tile_bounds(projection, LIBRARY_TILE)
        if not _residual_contains(projection, LIBRARY_FILTERED, bounds):
            return self._wait("Library opened on the drafts collection")
        if not _residual_contains(projection, EVERYDAY_DRAFT_TITLE, bounds):
            return self._wait("the Agent's draft in the drafts collection")
        # Alt+B, the sign-in's first step, opens the account's sheet.
        return self._step("library-shows-the-draft", "send_key", "alt+b", self.SIGN_IN + 1,
                          offer, generation, sender)

    # The post ----------------------------------------------------------------

    def _drafts(self, projection):
        """Streams' Drafts view in its tile: a card list whose cards are the
        drafts waiting to be posted, each its title and its state."""

        return self._cards(projection, _desktop_tile_bounds(projection, STREAMS_TILE),
                           checkable=False)

    @staticmethod
    def _post_review(projection):
        """Desk's review of the post: the overlay titled with the operation,
        and the list inside it, whose first card holds the action and the
        exact text and whose other rows are Refuse and Send; or None."""

        review = _overlay(projection, EVERYDAY_POST_REVIEW_TITLE)
        if review is None:
            return None
        for view in projection.semantic_item_view_claims:
            if (review.left <= view.left and view.right <= review.right
                    and review.top <= view.top and view.bottom <= review.bottom):
                return view
        return None

    def _post(self, offer, generation, projection, sender) -> JourneyProgress:
        if self.stage == self.SIGNED_IN:
            sheet = _overlay(projection, ACCOUNT_TITLE)
            text = "" if sheet is None else _overlay_text(projection, sheet)
            if ACCOUNT_SIGNED_IN not in text:
                return self._wait(f"the sheet saying {ACCOUNT_SIGNED_IN!r}")
            return self._step("account-signed-in", "send_key", "escape", self.SHEET_SHUT,
                              offer, generation, sender)
        if self.stage == self.SHEET_SHUT:
            if _overlay(projection, ACCOUNT_TITLE) is not None:
                return self._wait("the account's sheet closed")
            return self._focus(STREAMS_TILE, "account-sheet-closed", self.DRAFTS, offer,
                               generation, sender)
        if self.stage == self.DRAFTS:
            if not self._focused(projection, STREAMS_TILE):
                return self._wait(f"{FOCUS[STREAMS_TILE]} focused")
            return self._step("streams-focused-for-drafts", "send_key", "d",
                              self.DRAFT_LISTED, offer, generation, sender)
        if self.stage in (self.DRAFT_LISTED, self.DRAFT_SELECTED):
            drafts = self._drafts(projection)
            items = [] if drafts is None else list(drafts.content.items)
            mine = [item for item in items if item.fields[0].text == EVERYDAY_DRAFT_TITLE]
            if len(mine) != 1:
                shown = [tuple(field.text for field in item.fields) for item in items]
                return self._wait(f"the Agent's draft in Streams' Drafts; they show {shown!r}")
            fields = tuple(field.text for field in mine[0].fields)
            self.evidence.setdefault("drafts", {})[self.stage] = fields
            if fields[1:2] != (EVERYDAY_DRAFT_WAITING,):
                raise PhysicalDesktopAcceptanceError(f"the draft's card reads {fields!r}")
            if self.stage == self.DRAFT_LISTED:
                return self._step("streams-drafts-listed", "item_select",
                                  drafts.value(mine[0].item_key), self.DRAFT_SELECTED,
                                  offer, generation, sender)
            selected = drafts.selected
            if selected is None or selected.item_key != mine[0].item_key:
                return self._wait("the Agent's draft selected in Streams' Drafts")
            return self._step("streams-draft-selected", "item_open",
                              drafts.value(mine[0].item_key), self.DRAFT_OPENED,
                              offer, generation, sender)
        if self.stage == self.DRAFT_OPENED:
            # The draft is in Pad's text area, and the counter in its status
            # bar, which the rich frame carries as a status field's value.
            if not (
                _desktop_tile_contains(projection, EVERYDAY_DRAFT_CONTENT, PAD_TILE)
                and _status_shows(projection, EVERYDAY_COUNTER,
                                  _desktop_tile_bounds(projection, PAD_TILE))
            ):
                return self._wait(f"the draft in Pad with its counter {EVERYDAY_COUNTER!r}")
            return self._focus(PAD_TILE, "pad-draft-opened", self.PAD_POST, offer,
                               generation, sender)
        if self.stage == self.PAD_POST:
            if not self._focused(projection, PAD_TILE):
                return self._wait(f"{FOCUS[PAD_TILE]} focused")
            return self._step("pad-post", "send_key", "ctrl+shift+p", self.POST_REVIEW,
                              offer, generation, sender)
        if self.stage in (self.POST_REVIEW, self.POST_SEND):
            view = self._post_review(projection)
            if view is None:
                return self._wait(f"Desk's review titled {EVERYDAY_POST_REVIEW_TITLE!r}")
            items = list(view.content.items)
            rows = [tuple(field.text for field in item.fields) for item in items]
            self.evidence["post_review"] = rows
            if len(items) != 3 or rows[1][:1] != ("Refuse",) or rows[2][:1] != ("Send",):
                raise PhysicalDesktopAcceptanceError(f"Desk's review of the post shows {rows!r}")
            action, text = rows[0][0], " ".join(rows[0][1:])
            if action != EVERYDAY_POST_ACTION or EVERYDAY_DRAFT_CONTENT not in text:
                raise PhysicalDesktopAcceptanceError(
                    f"Desk's review of the post says {action!r} and {text!r}"
                )
            send = items[2]
            if self.stage == self.POST_REVIEW:
                return self._step("desk-post-reviewed", "item_select", view.value(send.item_key),
                                  self.POST_SEND, offer, generation, sender)
            if view.selected is None or view.selected.item_key != send.item_key:
                return self._wait("Send selected in Desk's review")
            return self._step("desk-post-sent", "item_open", view.value(send.item_key),
                              self.POSTED, offer, generation, sender)
        if self.stage == self.POSTED:
            if self._post_review(projection) is not None:
                return self._wait("Desk's review closed")
            if not _status_shows(projection, EVERYDAY_POSTED,
                                 _desktop_tile_bounds(projection, PAD_TILE)):
                return self._wait(f"Pad's counter saying {EVERYDAY_POSTED!r}")
            return self._focus(STREAMS_TILE, "pad-posted", self.DRAFTS_AGAIN, offer,
                               generation, sender)
        if self.stage == self.DRAFTS_AGAIN:
            if not self._focused(projection, STREAMS_TILE):
                return self._wait(f"{FOCUS[STREAMS_TILE]} focused")
            return self._step("streams-focused-again", "send_key", "r", self.DRAFTS_READ,
                              offer, generation, sender)
        if not _desktop_tile_contains(projection, EVERYDAY_NO_DRAFTS, STREAMS_TILE):
            return self._wait(f"Streams' Drafts saying {EVERYDAY_NO_DRAFTS!r}")
        self.stage = self.final_stage
        self.frame_barrier = offer.offer_id
        return JourneyProgress("streams-no-draft-waiting", True)

    @staticmethod
    def _launcher(projection):
        """Desk's launcher: the overlay's two-column item view of the
        applets Desk can open, Library among them."""

        views = [
            claim
            for claim in projection.semantic_item_view_claims
            if len(claim.content.columns) == 2 and claim.named("Library") is not None
            and claim.named("Akashic Pad") is not None
        ]
        return views[0] if len(views) == 1 else None


# What the journey leaves on the user volume: the note Pad saved, the
# sample's bytes and the line the journey added (physical_desktop_acceptance
# user_volume_expected).
EVERYDAY_USER_VOLUME_FILES = {
    EVERYDAY_NOTE: ("sample", EVERYDAY_NOTE, (EVERYDAY_NOTE_LINE + "\n").encode()),
}

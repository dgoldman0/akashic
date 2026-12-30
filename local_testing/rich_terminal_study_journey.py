# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Study's journey, through the physical viewer.

Study is the configuration fantasy-engine ships for focused research on one
subject — freely licensed astronomy and the solar system
(fantasy-engine configurations/study/configuration.toml).  The fantasy-engine
command builds it for a journey, with the Agent's scripted provider and
Streams' recorded feed network in place of the real ones, and serves it;
physical_desktop_acceptance.py --through-command --configuration study
--journey-build drives this journey on the socket the command names.

Desk opens Study's three entry lenses in tiles: Library (on The solar system
corpus), Pad (in Notes), and the Agent.  The journey:
1. Checks that Library opens filtered on The solar system corpus seeded from
   Sources (including the imported NASA PDFs and fact sheets).
2. Opens welcome.md in Pad, appends a study note line, and saves it to Notes.
3. Opens File Explorer from Desk's launcher, switches to the Sources place,
   and previews early-mars-climate.pdf as a rich semantic document from its
   first page.
4. Opens Streams from Desk's launcher, verifies the two bound public astronomy
   feeds (Astronomy news and Space missions), refreshes Astronomy news through
   the recorded feed binding, and checks its items on the Timeline marked New.
5. Switches the Agent to Practice assist, confirms the exact Study assist tool
   set (with selection-relative File Explorer reads withheld per C7 and no
   external/destructive operations), inspects library.document.query's tool
   description to obtain the allowed resource URIs for The solar system and
   Summaries, reads welcome.md via fexplorer.file.text (verifying Pad's save),
   queries The solar system corpus for mars-fact-sheet.md and
   early-mars-climate.pdf, confirms an out-of-scope collection read is denied,
   reads both captures in one turn with a reviewed library.document.create
   summary into Summaries citing [1] and [2, p. 2], verifies the review modal,
   the SOURCES citation card (exact revisions and PDF page 2), and that
   Summaries now holds the saved summary.
"""

from __future__ import annotations

from dataclasses import replace
import json
import math
import re

from rich_terminal.retained_scene import ControlKind, ControlState
from rich_terminal.semantic_documents import BlockKind
from rich_terminal.semantic_items import ItemState, ItemViewRole

from rich_terminal_applet_journeys import (
    AGENT_PROMPT_MARKER,
    AGENT_REVIEW_BUTTONS,
    DIALOG_MORE,
    PAD_OPEN_PROMPT_MARKER,
    PAD_SAVED_NOTICE,
    STREAMS_REFRESHED_CARD,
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
    _collection_claims_in,
    _notice_claim,
    _ordinary_menu_in_tile,
    _prompt_claim,
    _require_ordinary_menu_state,
    _residual_contains,
    _tab_in,
    _tab_value,
    _taskbar_has_focus,
)

_WHERE = "the Study configuration's Desk"

# Study's three entry tiles in [[practice.entry]] order, plus File Explorer
# and Streams opened from Desk's launcher.
LIBRARY_TILE, PAD_TILE, AGENT_TILE, FEXP_TILE, STREAMS_TILE = range(5)
STUDY_TASKS = (
    "[1:Library", "[2:Akashic Pad", "[3:Agent",
)
FOCUS = {
    LIBRARY_TILE: "[1:Library*]",
    PAD_TILE: "[2:Akashic Pad*]",
    AGENT_TILE: "[3:Agent*]",
    FEXP_TILE: "[4:File Explorer*]",
    STREAMS_TILE: "[5:Streams*]",
}
FOCUS_KEY = {tile: f"alt+{tile + 1}" for tile in range(5)}

STUDY_READY_MARKERS = ("Selection",)
STUDY_TILE_MARKERS = ("Browse", "Selection", "Untitled", "Agent")
STUDY_SCRIPT_APPROVE_TITLE = "Approve a Practice script"
STUDY_SCRIPT_LABEL = "Concept proposals for new corpus captures"
STUDY_SCRIPT_READ_MORE = "Read it to the end to allow it"
STUDY_SCRIPT_ALLOW = "A allows it to run on its triggers"
LIBRARY_FILTERED = "Filtered by selected collection"
STUDY_CORPUS_LABEL = "The solar system"
STUDY_SUMMARIES_LABEL = "Summaries"

STUDY_NOTE = "welcome.md"
STUDY_NOTE_FIRST = "# Study: Astronomy and the Solar System"
STUDY_NOTE_LINE = "Check early Mars density and polar ice models."

STUDY_SOURCES_PLACE = "Sources"
STUDY_PDF = "early-mars-climate.pdf"
STUDY_PDF_TITLE = "EARLY MARS CLIMATE MODELING"
STUDY_FACT_DOC = "mars-fact-sheet.md"

STUDY_NEWS_LABEL = "Astronomy news"
STUDY_NEWS_URL = "https://www.eso.org/public/news/feed/"
STUDY_MISSIONS_LABEL = "Space missions"
STUDY_REFRESHED = STREAMS_REFRESHED_CARD[3]
STUDY_EVENT_HEAD = "New  " + STUDY_NEWS_LABEL

STUDY_ACCESS = replace(
    ORDINARY_MENU_CAPTURES["agent-access"],
    key="study-agent-access", tile=AGENT_TILE, focus_marker=FOCUS[AGENT_TILE],
)
STUDY_ACCESS_ASSIST = replace(
    STUDY_ACCESS, key="study-agent-access-assist", checked=frozenset({"Assist"}),
)
for _capture in (STUDY_ACCESS, STUDY_ACCESS_ASSIST):
    ORDINARY_MENU_CAPTURES.setdefault(_capture.key, _capture)
del _capture

STUDY_TOOLS_PROMPT = "tools"
STUDY_TOOL_DESC_PROMPT = "tool library.document.query"
STUDY_STATUS_PROMPT = "call library.status"
STUDY_NOTE_READ_PROMPT = 'call fexplorer.file.text {"resource":"vfs://notes/welcome.md"}'

# Exact Study assist tools live when Library, Pad, Agent, File Explorer, and
# Streams are open (Grid is closed).  Note C7: fexplorer.resource.selected and
# fexplorer.preview.text are intentionally withheld.
STUDY_ASSIST_TOOLS = frozenset({
    "library.status", "library.document.query", "library.document.read",
    "library.document.create",
    "streams.connector.read", "streams.connector.query",
    "streams.event.query", "streams.event.read",
    "pad.document.active", "pad.document.text", "pad.document.open",
    "fexplorer.file.text",
    "org.akashic.sandbox/test",
})
STUDY_REFUSED_WORDS = (
    "post", "refresh", "send", "publish", "outbox", "configure", "enable",
    "delete", "burrow",
)

STUDY_SUMMARY_TITLE = "Early Mars Summary"
STUDY_SUMMARY_CONTENT = (
    "Mars mean density is 3934 kg/m^3 [1]. "
    "Early Mars ice melting needs an energy source [2, p. 2]."
)
STUDY_OUT_OF_SCOPE_COLLECTION = "akashic:resource:" + ("ff" * 32) + "?revision=0"

_GENERATION = re.compile(r'"logical_generation"\s*:\s*(\d+)')
_ALLOWED_RESOURCE = re.compile(r"([^,():]+?)\s*\((akashic:resource:[0-9a-f]{64}\?revision=0)\)")
_DOC_ROW = re.compile(
    r'"resource"\s*:\s*"(akashic:resource:[0-9a-f]{64}\?revision=0)"[^}]*?"title"\s*:\s*"([^"]+)"'
)
_DOC_ROW_REV = re.compile(
    r'"title"\s*:\s*"([^"]+)"[^}]*?"resource"\s*:\s*"(akashic:resource:[0-9a-f]{64}\?revision=0)"'
)


def _task_labels(projection) -> tuple[str, ...]:
    return tuple(
        task.label
        for bar in projection.semantic_taskbar_claims
        for task in bar.tasks
        if task.kind is ControlKind.TASK
    )


def _study_tile_bounds(projection, tile: int) -> tuple[int, int, int, int]:
    """Return TILE's logical half-open bounds under Desk's live _DESK-GRID
    layout for the current number of visible tasks (3 -> 2x2, 4 -> 2x2,
    5 -> 3x2)."""

    n = max(1, len(_task_labels(projection)))
    cols = math.isqrt(n)
    if cols * cols < n:
        cols += 1
    rows = (n + cols - 1) // cols
    col = tile % cols
    row = tile // cols
    w = projection.cols
    h = max(1, projection.rows - 1)
    tw = max(0, (w - (cols - 1)) // cols)
    th = max(0, (h - (rows - 1)) // rows)
    lw = max(0, (w - (cols - 1)) - tw * (cols - 1))
    lh = max(0, (h - (rows - 1)) - th * (rows - 1))
    left = col * (tw + 1)
    top = row * (th + 1)
    width = lw if col == cols - 1 else tw
    height = lh if row == rows - 1 else th
    return (left, top, min(projection.cols, left + max(1, width)),
            min(projection.rows, top + max(1, height)))


class StudyJourney(FrameBoundJourney):
    """End-to-end physical journey for the shipped Study configuration."""

    requires_menu_bar = False
    (
        READY, SCRIPT_APPROVE, SCRIPT_APPROVED, LIBRARY_CHECK,
        PAD, PAD_PROMPT, PAD_TYPED, PAD_OPENED, PAD_AT_END, PAD_LINE, PAD_ENDED, PAD_SAVED,
        LAUNCHER_FEXP, FEXP_LAUNCH_SEL, FEXP_OPENED, FEXP_SOURCES, FEXP_PDF_SEL, FEXP_PREVIEW,
        LAUNCHER_STREAMS, STREAMS_LAUNCH_SEL, STREAMS_OPENED, STREAMS_SOURCES,
        STREAMS_SRC_SEL, STREAMS_REFRESHED, STREAMS_TIMELINE,
        AGENT, ACCESS_OPEN, ACCESS_SECOND, ACCESS_THIRD, ACCESS_CHOSEN, ACCESS_CHECK,
        ACCESS_CHECKED,
        TOOLS_PROMPT, TOOLS_TYPED, TOOLS_LISTED,
        DESC_PROMPT, DESC_TYPED, DESC_READ,
        NOTE_PROMPT, NOTE_TYPED, NOTE_READ,
        STATUS_PROMPT, STATUS_TYPED, STATUS_READ,
        QUERY_PROMPT, QUERY_TYPED, QUERY_READ,
        REFUSE_PROMPT, REFUSE_TYPED, REFUSE_DONE,
        SUMMARY_PROMPT, SUMMARY_TYPED, SUMMARY_REVIEW, SUMMARY_APPROVED,
        VERIFY_SUMMARIES_PROMPT, VERIFY_SUMMARIES_TYPED, VERIFY_SUMMARIES_DONE,
    ) = range(57)

    _TILE_STAGES = (
        (LIBRARY_CHECK, LIBRARY_CHECK, LIBRARY_TILE),
        (PAD, PAD_SAVED, PAD_TILE),
        (FEXP_SOURCES, FEXP_PREVIEW, FEXP_TILE),
        (STREAMS_SOURCES, STREAMS_TIMELINE, STREAMS_TILE),
        (AGENT, VERIFY_SUMMARIES_DONE, AGENT_TILE),
    )

    def __init__(self, ready_markers: tuple[str, ...]):
        super().__init__(ready_markers)
        self._cards_before = 0
        self._generation: int | None = None
        self._corpus_uri: str | None = None
        self._summaries_uri: str | None = None
        self._mars_fact_uri: str | None = None
        self._mars_pdf_uri: str | None = None
        self._seen: str | None = None
        self.evidence: dict = {}

    @property
    def final_stage(self) -> int:
        return self.VERIFY_SUMMARIES_DONE

    @property
    def final_cell_markers(self) -> tuple[str, ...]:
        return (FOCUS[AGENT_TILE], STUDY_EVENT_HEAD, LIBRARY_FILTERED)

    def _tile(self) -> int | None:
        for first, last, tile in self._TILE_STAGES:
            if first <= self.stage <= last:
                return tile
        return None

    def _admit(self, offer, generation, projection, sender) -> bool:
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

    def _wait(self, reason: str) -> JourneyProgress:
        seen, self._seen = self._seen, None
        return super()._wait(reason if seen is None else f"{reason}; the newest cards end {seen!r}")

    @staticmethod
    def _launcher(projection):
        views = [
            claim
            for claim in projection.semantic_item_view_claims
            if len(claim.content.columns) == 2
            and claim.named("File Explorer") is not None
            and claim.named("Streams") is not None
        ]
        return views[0] if len(views) == 1 else None

    @staticmethod
    def _transcript(projection):
        bounds = _study_tile_bounds(projection, AGENT_TILE)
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
            (item.fields[0].text, item.fields[1].text)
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

    @staticmethod
    def _streams_cards(projection, bounds, *, checkable: bool):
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

    def _review(self, offer, generation, projection, sender, operation, target, milestone):
        bounds = _study_tile_bounds(projection, AGENT_TILE)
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

    # Stages ---------------------------------------------------------------

    def after_present(self, offer, generation, projection, sender) -> JourneyProgress:
        if not self._admit(offer, generation, projection, sender):
            return JourneyProgress()
        tile = self._tile()
        if tile is not None and not self._focused(projection, tile):
            return self._wait(f"{FOCUS[tile]} focused")
        if self.stage in (self.READY, self.SCRIPT_APPROVE):
            sheet = _overlay(projection, STUDY_SCRIPT_APPROVE_TITLE)
            if sheet is None:
                return self._wait(f"Desk's {STUDY_SCRIPT_APPROVE_TITLE!r} screen")
            text = _overlay_text(projection, sheet)
            if STUDY_SCRIPT_LABEL not in text:
                return self._wait(
                    f"script label {STUDY_SCRIPT_LABEL!r} in approval; sees {text[-160:]!r}"
                )
            self.evidence["script_approval"] = text
            if STUDY_SCRIPT_READ_MORE in text:
                return self._step("script-approval-paged", "send_key", "pagedown",
                                  self.SCRIPT_APPROVE, offer, generation, sender)
            if STUDY_SCRIPT_ALLOW not in text:
                return self._wait(f"approval ready ({STUDY_SCRIPT_ALLOW!r})")
            return self._step("script-approved", "send_key", "a",
                              self.SCRIPT_APPROVED, offer, generation, sender)
        if self.stage == self.SCRIPT_APPROVED:
            if _overlay(projection, STUDY_SCRIPT_APPROVE_TITLE) is not None:
                return self._wait("the script approval overlay closed")
            missing_markers = [m for m in STUDY_TILE_MARKERS
                               if m not in projection.text]
            if missing_markers:
                return self._wait(f"Study's tile markers {missing_markers!r}")
            labels = _task_labels(projection)
            missing = [task for task in STUDY_TASKS
                       if not any(label.startswith(task) for label in labels)]
            if missing:
                return self._wait(f"Desk's tasks {missing!r}")
            return self._focus(LIBRARY_TILE, "study-tiles-open", self.LIBRARY_CHECK,
                               offer, generation, sender)
        if self.stage == self.LIBRARY_CHECK:
            bounds = _study_tile_bounds(projection, LIBRARY_TILE)
            left, top, right, bottom = bounds
            if not _status_shows(projection, LIBRARY_FILTERED, bounds):
                return self._wait("Library opened filtered on The solar system corpus")
            # Library publishes its catalog and preview through canonical
            # semantic item views (commit 668e21a7e); verify a real astronomy
            # source appears in Library's retained item views or residual text.
            lib_items = "\n".join(
                field.text
                for claim in projection.semantic_item_view_claims
                if left <= claim.left < claim.right <= right
                and top <= claim.top < claim.bottom <= bottom
                for item in claim.content.items
                for field in item.fields
            )
            if not (
                any(
                    name in lib_items or _residual_contains(projection, name, bounds)
                    for name in ("early-mars-climate", "earth-fact-sheet", "LICENSES.md")
                )
            ):
                return self._wait("Study's astronomy captures listed in Library")
            return self._focus(PAD_TILE, "library-corpus-open", self.PAD, offer,
                               generation, sender)
        if self.stage <= self.PAD_SAVED:
            return self._pad(offer, generation, projection, sender)
        if self.stage <= self.FEXP_PREVIEW:
            return self._fexp(offer, generation, projection, sender)
        if self.stage <= self.STREAMS_TIMELINE:
            return self._streams(offer, generation, projection, sender)
        return self._agent(offer, generation, projection, sender)

    def _pad(self, offer, generation, projection, sender) -> JourneyProgress:
        bounds = _study_tile_bounds(projection, PAD_TILE)
        prompt = _prompt_claim(projection, PAD_OPEN_PROMPT_MARKER, bounds)
        if self.stage == self.PAD:
            return self._step("pad-focused", "send_key", "ctrl+o", self.PAD_PROMPT,
                              offer, generation, sender)
        if self.stage == self.PAD_PROMPT:
            if prompt is None:
                return self._wait("Pad's Open prompt")
            return self._step("pad-open-prompt", "send_text", STUDY_NOTE,
                              self.PAD_TYPED, offer, generation, sender)
        if self.stage == self.PAD_TYPED:
            if prompt is None:
                raise PhysicalDesktopAcceptanceError("Pad's Open prompt closed early")
            if prompt.content.text != STUDY_NOTE:
                return self._wait("the note's name typed")
            return self._step("pad-note-named", "send_key", "enter", self.PAD_OPENED,
                              offer, generation, sender)
        if prompt is not None:
            return self._wait("Pad's Open prompt closed")
        areas = _collection_claims_in(projection, ControlKind.TEXT_AREA, bounds)
        notes = [area for area in areas
                 if tuple(area.visible_text)[:1] == (STUDY_NOTE_FIRST,)]
        if len(notes) != 1:
            shown = [tuple(area.visible_text)[:1] for area in areas]
            return self._wait(f"{STUDY_NOTE} open in Pad's editor; areas start {shown!r}")
        lines = tuple(notes[0].visible_text)
        if self.stage == self.PAD_OPENED:
            return self._step("pad-note-opened", "send_key", "ctrl+end", self.PAD_AT_END,
                              offer, generation, sender)
        if self.stage == self.PAD_AT_END:
            return self._step("pad-at-end", "send_text", STUDY_NOTE_LINE,
                              self.PAD_LINE, offer, generation, sender)
        if self.stage == self.PAD_LINE:
            if not any(STUDY_NOTE_LINE in line for line in lines):
                return self._wait("the study line typed at the note's end")
            return self._step("pad-line-typed", "send_key", "enter", self.PAD_ENDED,
                              offer, generation, sender)
        if self.stage == self.PAD_ENDED:
            return self._step("pad-line-ended", "send_key", "ctrl+s", self.PAD_SAVED,
                              offer, generation, sender)
        clean_tab = (
            f"[{STUDY_NOTE}]" in projection.text
            and f"[{STUDY_NOTE}*]" not in projection.text
        )
        if _notice_claim(projection, PAD_SAVED_NOTICE) is None and not clean_tab:
            return self._wait("Pad's notice that it saved welcome.md")
        return self._step("pad-note-saved", "send_key", "alt+h", self.LAUNCHER_FEXP,
                          offer, generation, sender)

    def _fexp(self, offer, generation, projection, sender) -> JourneyProgress:
        if self.stage in (self.LAUNCHER_FEXP, self.FEXP_LAUNCH_SEL, self.FEXP_OPENED):
            launcher = self._launcher(projection)
            if self.stage == self.LAUNCHER_FEXP:
                if launcher is None:
                    return self._wait("Desk's launcher for File Explorer")
                item = launcher.named("File Explorer")
                if item is None:
                    raise PhysicalDesktopAcceptanceError("Desk's launcher lacks File Explorer")
                return self._step("launcher-fexp-open", "item_select",
                                  launcher.value(item.item_key), self.FEXP_LAUNCH_SEL,
                                  offer, generation, sender)
            if self.stage == self.FEXP_LAUNCH_SEL:
                if launcher is None or launcher.selected is None or (
                    launcher.selected.fields[0].text != "File Explorer"
                ):
                    return self._wait("File Explorer selected in Desk's launcher")
                return self._step("launcher-fexp-selected", "item_open",
                                  launcher.value(launcher.selected.item_key),
                                  self.FEXP_OPENED, offer, generation, sender)
            if launcher is not None:
                return self._wait("Desk's launcher closed after opening File Explorer")
            if not self._focused(projection, FEXP_TILE):
                return self._wait("File Explorer open with focus")
            bounds = _study_tile_bounds(projection, FEXP_TILE)
            left, top, right, bottom = bounds
            trees = [
                claim for claim in projection.semantic_item_view_claims
                if left <= claim.left < claim.right <= right
                and top <= claim.top < claim.bottom <= bottom
                and claim.content.role is ItemViewRole.TREE
            ]
            tree = trees[0] if len(trees) == 1 else None
            if tree is None or tree.named(STUDY_SOURCES_PLACE) is None:
                return self._wait(f"File Explorer's folder tree listing {STUDY_SOURCES_PLACE}")
            src_row = tree.named(STUDY_SOURCES_PLACE)
            return self._step("fexp-opened", "item_select", tree.value(src_row.item_key),
                              self.FEXP_SOURCES, offer, generation, sender)

        bounds = _study_tile_bounds(projection, FEXP_TILE)
        left, top, right, bottom = bounds
        tables = [
            claim for claim in projection.semantic_item_view_claims
            if left <= claim.left < claim.right <= right
            and top <= claim.top < claim.bottom <= bottom
            and claim.content.role is ItemViewRole.TABLE
        ]
        table = tables[0] if len(tables) == 1 else None
        if self.stage == self.FEXP_SOURCES:
            if table is None or table.named(STUDY_PDF) is None:
                return self._wait(f"File Explorer listing {STUDY_PDF} in {STUDY_SOURCES_PLACE}")
            item = table.named(STUDY_PDF)
            return self._step("fexp-sources-listed", "item_select", table.value(item.item_key),
                              self.FEXP_PDF_SEL, offer, generation, sender)
        if self.stage == self.FEXP_PDF_SEL:
            selected = None if table is None else table.selected
            if selected is None or selected.fields[0].text != STUDY_PDF:
                return self._wait(f"{STUDY_PDF} selected in File Explorer")
            tab, _sel = _tab_in(projection, bounds, "Preview", _WHERE)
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
        if document is None or document.block_with(STUDY_PDF_TITLE) is None:
            return self._wait(f"{STUDY_PDF} previewed as a document")
        top_block = document.top_block
        if top_block is None or top_block.kind is not BlockKind.PAGE:
            return self._wait(f"{STUDY_PDF} shown from its first page")
        return self._step("fexp-pdf-previewed", "send_key", "alt+h", self.LAUNCHER_STREAMS,
                          offer, generation, sender)

    def _streams(self, offer, generation, projection, sender) -> JourneyProgress:
        if self.stage in (self.LAUNCHER_STREAMS, self.STREAMS_LAUNCH_SEL, self.STREAMS_OPENED):
            launcher = self._launcher(projection)
            if self.stage == self.LAUNCHER_STREAMS:
                if launcher is None:
                    return self._wait("Desk's launcher for Streams")
                item = launcher.named("Streams")
                if item is None:
                    raise PhysicalDesktopAcceptanceError("Desk's launcher lacks Streams")
                return self._step("launcher-streams-open", "item_select",
                                  launcher.value(item.item_key), self.STREAMS_LAUNCH_SEL,
                                  offer, generation, sender)
            if self.stage == self.STREAMS_LAUNCH_SEL:
                if launcher is None or launcher.selected is None or (
                    launcher.selected.fields[0].text != "Streams"
                ):
                    return self._wait("Streams selected in Desk's launcher")
                return self._step("launcher-streams-selected", "item_open",
                                  launcher.value(launcher.selected.item_key),
                                  self.STREAMS_OPENED, offer, generation, sender)
            if launcher is not None:
                return self._wait("Desk's launcher closed after opening Streams")
            if not self._focused(projection, STREAMS_TILE):
                return self._wait("Streams open with focus")
            return self._step("streams-opened", "send_key", "s", self.STREAMS_SOURCES,
                              offer, generation, sender)

        bounds = _study_tile_bounds(projection, STREAMS_TILE)
        if self.stage == self.STREAMS_TIMELINE:
            cards = self._streams_cards(projection, bounds, checkable=False)
            if cards is None:
                return self._wait("Streams' Timeline after Escape")
            heads = [item.fields[0].text for item in cards.content.items]
            if not heads or not all(head.startswith(STUDY_EVENT_HEAD) for head in heads):
                return self._wait(f"the feed's items marked {STUDY_EVENT_HEAD!r}")
            return self._focus(AGENT_TILE, "streams-items-new", self.AGENT, offer,
                               generation, sender)
        sources = self._streams_cards(projection, bounds, checkable=True)
        if sources is None:
            return self._wait("Streams' source cards")
        cards = {item.fields[0].text: item for item in sources.content.items}
        if set(cards) != {STUDY_NEWS_LABEL, STUDY_MISSIONS_LABEL}:
            raise PhysicalDesktopAcceptanceError(
                f"Streams' Sources view lists {sorted(cards)!r}, not Study's two astronomy feeds"
            )
        news = cards[STUDY_NEWS_LABEL]
        fields = tuple(field.text for field in news.fields)
        self.evidence.setdefault("sources", {})[self.stage] = {
            label: tuple(field.text for field in item.fields) for label, item in cards.items()
        }
        if self.stage == self.STREAMS_SOURCES:
            if STUDY_NEWS_URL not in fields:
                raise PhysicalDesktopAcceptanceError(
                    f"the Astronomy news source's card reads {fields!r}"
                )
            return self._step("streams-sources-listed", "item_select",
                              sources.value(news.item_key), self.STREAMS_SRC_SEL,
                              offer, generation, sender)
        if self.stage == self.STREAMS_SRC_SEL:
            selected = sources.selected
            if selected is None or selected.item_key != news.item_key:
                return self._wait("the Astronomy news source selected")
            return self._step("streams-source-selected", "send_key", "r",
                              self.STREAMS_REFRESHED, offer, generation, sender)
        if not fields[3].startswith(STUDY_REFRESHED):
            return self._wait("the Astronomy news source's refresh of the recorded feed")
        return self._step("streams-source-refreshed", "send_key", "escape",
                          self.STREAMS_TIMELINE, offer, generation, sender)

    def _agent(self, offer, generation, projection, sender) -> JourneyProgress:
        bounds = _study_tile_bounds(projection, AGENT_TILE)
        prompt = _prompt_claim(projection, AGENT_PROMPT_MARKER, bounds)
        transcript = self._transcript(projection)

        if self.stage == self.AGENT:
            _require_ordinary_menu_state(offer, STUDY_ACCESS, False)
            return self._step("agent-focused", "activate_ordinary_menu",
                              STUDY_ACCESS.key, self.ACCESS_OPEN, offer, generation, sender)
        if self.stage == self.ACCESS_OPEN:
            _r, _b, menu = _ordinary_menu_in_tile(offer, STUDY_ACCESS)
            if not menu.state & ControlState.OPEN:
                return self._wait("the Agent's Access menu opened")
            _require_ordinary_menu_state(offer, STUDY_ACCESS, True)
            return self._step("agent-access-open", "send_key", "down",
                              self.ACCESS_SECOND, offer, generation, sender)
        if self.stage == self.ACCESS_SECOND:
            return self._step("agent-access-second", "send_key", "down",
                              self.ACCESS_THIRD, offer, generation, sender)
        if self.stage == self.ACCESS_THIRD:
            return self._step("agent-access-third", "send_key", "enter",
                              self.ACCESS_CHOSEN, offer, generation, sender)
        if self.stage == self.ACCESS_CHOSEN:
            _r, _b, menu = _ordinary_menu_in_tile(offer, STUDY_ACCESS)
            if menu.state & ControlState.OPEN:
                return self._wait("the Access menu closed by its choice")
            return self._step("agent-assist-chosen", "activate_ordinary_menu",
                              STUDY_ACCESS_ASSIST.key, self.ACCESS_CHECK, offer,
                              generation, sender)
        if self.stage == self.ACCESS_CHECK:
            _r, _b, menu = _ordinary_menu_in_tile(offer, STUDY_ACCESS)
            if not menu.state & ControlState.OPEN:
                return self._wait("the Agent's Access menu opened again")
            _require_ordinary_menu_state(offer, STUDY_ACCESS_ASSIST, True)
            return self._step("agent-assist-checked", "close_ordinary_menu",
                              STUDY_ACCESS_ASSIST.key, self.ACCESS_CHECKED, offer,
                              generation, sender)
        if self.stage == self.ACCESS_CHECKED:
            _r, _b, menu = _ordinary_menu_in_tile(offer, STUDY_ACCESS)
            if menu.state & ControlState.OPEN:
                return self._wait("the Access menu closed by Escape")
            return self._step("agent-access-closed", "send_key", "ctrl+l",
                              self.TOOLS_PROMPT, offer, generation, sender)

        if self.stage == self.TOOLS_PROMPT:
            return self._ask(STUDY_TOOLS_PROMPT, "agent-tools-asked", self.TOOLS_TYPED,
                             offer, generation, projection, sender, prompt)
        if self.stage == self.TOOLS_TYPED:
            return self._enter(STUDY_TOOLS_PROMPT, "agent-tools-typed",
                               self.TOOLS_LISTED, offer, generation, sender, prompt)
        if self.stage == self.TOOLS_LISTED:
            text = self._answered(transcript, "Tools offered:")
            if text is None or not text.rstrip().endswith("."):
                return self._wait("the tools Study's Practice assist offers")
            listed = text.split("Tools offered:", 1)[1].strip().rstrip(".")
            tools = frozenset(name.strip() for name in listed.split(","))
            self.evidence["tools"] = sorted(tools)
            refused = sorted(name for name in tools
                             if any(word in name for word in STUDY_REFUSED_WORDS))
            if refused:
                raise PhysicalDesktopAcceptanceError(
                    f"Study's Agent was offered tools that leave the machine: {refused!r}"
                )
            if tools != STUDY_ASSIST_TOOLS:
                raise PhysicalDesktopAcceptanceError(
                    "Study Practice assist offers "
                    f"{sorted(tools - STUDY_ASSIST_TOOLS)!r} beyond and lacks "
                    f"{sorted(STUDY_ASSIST_TOOLS - tools)!r} of Study's tools"
                )
            return self._step("agent-tools-listed", "send_key", "ctrl+l",
                              self.DESC_PROMPT, offer, generation, sender)

        if self.stage == self.DESC_PROMPT:
            return self._ask(STUDY_TOOL_DESC_PROMPT, "agent-desc-asked", self.DESC_TYPED,
                             offer, generation, projection, sender, prompt)
        if self.stage == self.DESC_TYPED:
            return self._enter(STUDY_TOOL_DESC_PROMPT, "agent-desc-typed",
                               self.DESC_READ, offer, generation, sender, prompt)
        if self.stage == self.DESC_READ:
            text = self._answered(transcript, "Allowed resources:")
            if text is None or STUDY_SUMMARIES_LABEL not in text:
                return self._wait("library.document.query's allowed collection URIs")
            allowed_part = text.split("Allowed resources:", 1)[1]
            found = {label.strip(): uri for label, uri in _ALLOWED_RESOURCE.findall(allowed_part)}
            if STUDY_CORPUS_LABEL not in found or STUDY_SUMMARIES_LABEL not in found:
                return self._wait(
                    f"both {STUDY_CORPUS_LABEL!r} and {STUDY_SUMMARIES_LABEL!r} URIs in {allowed_part!r}"
                )
            self._corpus_uri = found[STUDY_CORPUS_LABEL]
            self._summaries_uri = found[STUDY_SUMMARIES_LABEL]
            self.evidence["allowed_collections"] = found
            return self._step("agent-collection-uris-read", "send_key", "ctrl+l",
                              self.NOTE_PROMPT, offer, generation, sender)

        if self.stage == self.NOTE_PROMPT:
            return self._ask(STUDY_NOTE_READ_PROMPT, "agent-note-asked", self.NOTE_TYPED,
                             offer, generation, projection, sender, prompt)
        if self.stage == self.NOTE_TYPED:
            return self._enter(STUDY_NOTE_READ_PROMPT, "agent-note-typed",
                               self.NOTE_READ, offer, generation, sender, prompt)
        if self.stage == self.NOTE_READ:
            if self._answered(transcript, STUDY_NOTE_LINE) is None:
                return self._wait("welcome.md with Pad's saved note read via fexplorer.file.text")
            return self._step("agent-note-read", "send_key", "ctrl+l",
                              self.STATUS_PROMPT, offer, generation, sender)

        if self.stage == self.STATUS_PROMPT:
            return self._ask(STUDY_STATUS_PROMPT, "agent-status-asked", self.STATUS_TYPED,
                             offer, generation, projection, sender, prompt)
        if self.stage == self.STATUS_TYPED:
            return self._enter(STUDY_STATUS_PROMPT, "agent-status-typed",
                               self.STATUS_READ, offer, generation, sender, prompt)
        if self.stage == self.STATUS_READ:
            text = self._answered(transcript, '"logical_generation"')
            found = None if text is None else _GENERATION.search(text)
            if found is None:
                return self._wait("Library's status the Agent read")
            self._generation = int(found.group(1))
            self.evidence["library_generation"] = self._generation
            return self._step("agent-status-read", "send_key", "ctrl+l",
                              self.QUERY_PROMPT, offer, generation, sender)

        query_prompt = (
            f'call library.document.query {{"collection":"{self._corpus_uri}",'
            '"after":null,"limit":32}'
        )
        if self.stage == self.QUERY_PROMPT:
            return self._ask(query_prompt, "agent-corpus-asked", self.QUERY_TYPED,
                             offer, generation, projection, sender, prompt)
        if self.stage == self.QUERY_TYPED:
            return self._enter(query_prompt, "agent-corpus-typed",
                               self.QUERY_READ, offer, generation, sender, prompt)
        if self.stage == self.QUERY_READ:
            text = self._answered(transcript, STUDY_PDF)
            if text is None or STUDY_FACT_DOC not in text:
                return self._wait(f"corpus listing holding {STUDY_FACT_DOC} and {STUDY_PDF}")
            docs: dict[str, str] = {}
            for uri, title in _DOC_ROW.findall(text):
                docs[title] = uri
            for title, uri in _DOC_ROW_REV.findall(text):
                docs.setdefault(title, uri)
            if STUDY_FACT_DOC not in docs or STUDY_PDF not in docs:
                return self._wait(f"resource URIs for {STUDY_FACT_DOC} and {STUDY_PDF}")
            self._mars_fact_uri = docs[STUDY_FACT_DOC]
            self._mars_pdf_uri = docs[STUDY_PDF]
            self.evidence["corpus_docs_count"] = len(docs)
            self.evidence["cited_docs"] = {
                STUDY_FACT_DOC: self._mars_fact_uri,
                STUDY_PDF: self._mars_pdf_uri,
            }
            return self._step("agent-corpus-queried", "send_key", "ctrl+l",
                              self.REFUSE_PROMPT, offer, generation, sender)

        refuse_prompt = (
            'call library.document.read '
            f'{{"collection":"{STUDY_OUT_OF_SCOPE_COLLECTION}",'
            f'"resource":"{self._mars_fact_uri}","domain_revision":1}}'
        )
        if self.stage == self.REFUSE_PROMPT:
            return self._ask(refuse_prompt, "agent-refuse-asked", self.REFUSE_TYPED,
                             offer, generation, projection, sender, prompt)
        if self.stage == self.REFUSE_TYPED:
            return self._enter(refuse_prompt, "agent-refuse-typed",
                               self.REFUSE_DONE, offer, generation, sender, prompt)
        if self.stage == self.REFUSE_DONE:
            if self._answered(transcript, "Tool request was denied.") is None:
                return self._wait("scope refusal for out-of-scope collection read")
            self.evidence["out_of_scope_refused"] = True
            return self._step("agent-scope-refused", "send_key", "ctrl+l",
                              self.SUMMARY_PROMPT, offer, generation, sender)

        summary_prompt = (
            'call library.document.read '
            f'{{"collection":"{self._corpus_uri}","resource":"{self._mars_fact_uri}","domain_revision":1}}'
            ' then call library.document.read '
            f'{{"collection":"{self._corpus_uri}","resource":"{self._mars_pdf_uri}","domain_revision":1}}'
            ' then call library.document.create '
            f'{{"expected_logical_generation":{self._generation},'
            f'"title":"{STUDY_SUMMARY_TITLE}","media_type":"text/markdown",'
            f'"content":"{STUDY_SUMMARY_CONTENT}"}}'
            ' then say Summarized Mars facts [1] and early Mars climate [2, p. 2].'
        )
        if self.stage == self.SUMMARY_PROMPT:
            return self._ask(summary_prompt, "agent-summary-asked", self.SUMMARY_TYPED,
                             offer, generation, projection, sender, prompt)
        if self.stage == self.SUMMARY_TYPED:
            return self._enter(summary_prompt, "agent-summary-typed",
                               self.SUMMARY_REVIEW, offer, generation, sender, prompt)
        if self.stage == self.SUMMARY_REVIEW:
            return self._review(offer, generation, projection, sender,
                                "library.document.create", self.SUMMARY_APPROVED,
                                "agent-summary-reviewed")
        if self.stage == self.SUMMARY_APPROVED:
            if AgentAloneJourney._review(projection, bounds) is not None:
                return self._wait("the summary's review closed")
            if transcript is None:
                return self._wait("the Agent's transcript after summary approval")
            cards = self._new_cards(transcript)
            sources_cards = [body for head, body in cards if head.startswith("SOURCES")]
            if not sources_cards:
                self._seen = "\n".join(f"{h}: {b}" for h, b in cards)[-240:]
                return self._wait("the Agent's SOURCES citation card")
            card_text = sources_cards[-1]
            expected_fact = f"[1] {STUDY_FACT_DOC}, revision 1"
            expected_pdf = f"[2, p. 2] {STUDY_PDF}, revision 1, page 2"
            if expected_fact not in card_text or expected_pdf not in card_text:
                raise PhysicalDesktopAcceptanceError(
                    f"the SOURCES citation card did not cite both exact revisions and PDF page 2: {card_text!r}"
                )
            self.evidence["sources_card"] = card_text
            return self._step("agent-summary-cited-and-saved", "send_key", "ctrl+l",
                              self.VERIFY_SUMMARIES_PROMPT, offer, generation, sender)

        verify_prompt = (
            f'call library.document.query {{"collection":"{self._summaries_uri}",'
            '"after":null,"limit":8}'
        )
        if self.stage == self.VERIFY_SUMMARIES_PROMPT:
            return self._ask(verify_prompt, "agent-summaries-asked",
                             self.VERIFY_SUMMARIES_TYPED, offer, generation, projection,
                             sender, prompt)
        if self.stage == self.VERIFY_SUMMARIES_TYPED:
            return self._enter(verify_prompt, "agent-summaries-typed",
                               self.VERIFY_SUMMARIES_DONE, offer, generation, sender, prompt)
        text = self._answered(transcript, STUDY_SUMMARY_TITLE)
        if text is None or '"documents"' not in text:
            return self._wait(f"{STUDY_SUMMARY_TITLE!r} listed in Summaries")
        self.evidence["summary_in_summaries"] = True
        self.stage = self.final_stage
        self.frame_barrier = offer.offer_id
        return JourneyProgress("study-summary-listed", True)


STUDY_USER_VOLUME_FILES: dict[str, tuple[str, ...]] = {}

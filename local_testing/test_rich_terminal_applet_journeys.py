# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""The journeys for Desk with a single applet, over synthetic frames.

Desk with one applet gives it the whole content area above the taskbar and
its taskbar button is slot 1.  Each test steps a journey through the frames
the physical runner would present and checks the one input each sends.
"""

from __future__ import annotations

import json
import re
import time
import tomllib
from dataclasses import replace
from pathlib import Path
from types import SimpleNamespace

import pytest

import akashic_tui  # noqa: F401  Ensures the selected MegaPad tree is importable.
import agent_transcript
import mixed_text
import physical_desktop_acceptance
import styled_text
import rich_terminal_desktop_acceptance as acceptance_runner
from rich_terminal import text_rules
from rich_terminal.pygame_view import ControlIdentity
from rich_terminal.retained_scene import ControlKind, ControlState, ObjectBounds, StatusSeverity
from rich_terminal.retained_view import (
    MenuBarDraw,
    MenuDraw,
    MenuItemDraw,
    RetainedDrawPlane,
    RetainedRegionDraw,
)
from rich_terminal.semantic_dialogs import ButtonContent, ButtonFlag, DialogContent, DialogFlag
from rich_terminal.semantic_fields import (
    FieldChoice, FieldContent, FieldFlag, FieldKind, FieldRect,
)
from rich_terminal.semantic_content import (
    SemanticContentFlag,
    StyleRun,
    SemanticTextContent,
    SemanticTextItem,
    SemanticTextRole,
    SemanticTextState,
)
from rich_terminal.semantic_items import (
    ItemColumn,
    ItemColumnKind,
    ItemField,
    ItemRole,
    ItemState,
    ItemViewContent,
    ItemViewFlag,
    ItemViewRole,
    ViewItem,
)
from rich_terminal_applet_journeys import (
    SandboxJourney,
    AGENT_LONG_CHANGES,
    AGENT_LONG_EXCHANGE,
    AGENT_LONG_LAST,
    AGENT_LONG_REQUEST,
    AGENT_REVIEW_DETENTS,
    AGENT_REVIEW_BUTTONS,
    AGENT_REVIEW_TITLE,
    DIALOG_MORE,
    AGENT_AUDIT,
    AGENT_EXCHANGE,
    AGENT_MENU_SIGNATURE,
    AGENT_REQUEST,
    AGENT_REVIEW_MARKER,
    AGENT_REVIEW_REASON,
    AGENT_SETTINGS_CHOSEN,
    AGENT_SETTINGS_SHOWN,
    DAYBOOK_DAILY_SCHEDULE,
    DAYBOOK_DELETE_QUESTION,
    DAYBOOK_REMINDER_NOTICE,
    DESK_PROMPT_OVER,
    DESK_PROMPT_TEXT,
    FEXP_COPIED_NOTICE,
    FEXP_CUT_NOTICE,
    FEXP_FOLDER,
    FEXP_FOLDER_LABEL,
    FEXP_FOLDER_NOTICE,
    FEXP_MOVED,
    FEXP_PASTED_NOTICE,
    FEXP_PLACE_LABEL,
    FEXP_READ_ONLY_NOTICE,
    FEXP_READ_ONLY_SOURCE_NOTICE,
    FEXP_SHIPPED,
    FEXP_SHIPPED_FOLDER,
    PAD_READ_ONLY_NOTICE,
    PAD_SAVED_AS,
    PAD_SAVED_NOTICE,
    PAD_SHIPPED,
    PAD_SHIPPED_LINE,
    PAD_SHIPPED_LOCATOR,
    USER_VOLUME_FILES,
    USER_VOLUME_ORIGIN_NAME,
    USER_VOLUME_PLACE_LABELS,
    SMALL_TERMINAL_LARGE_LINE,
    SMALL_TERMINAL_LARGE_PATH,
    STREAMS_CARDS,
    STREAMS_CONTEXT_MARKER,
    STREAMS_FEED_PROMPT,
    STREAMS_FEED_URL,
    STREAMS_LINK,
    STREAMS_NO_SOURCES,
    STREAMS_REPLY_TEXT,
    STREAMS_ROOT_TEXT,
    STREAMS_EMPTY_TIMELINE,
    STREAMS_EVENT_HEAD,
    STREAMS_REFRESHED_CARD,
    STREAMS_SOURCE_CARD,
    STREAMS_SOURCE_LABEL,
    FEXP_PHOTO,
    FEXP_PHOTO_FACTS,
    FEXP_PHOTO_SIZE,
    KEYRING_ABSENT,
    KEYRING_AGAIN_HINT,
    KEYRING_NEW_LABEL,
    KEYRING_LOCK_ROW,
    KEYRING_LOCKED,
    KEYRING_LOCKED_STATUS,
    KEYRING_LOST_HINT,
    KEYRING_NEW_PASSPHRASE,
    KEYRING_PASSPHRASE,
    KEYRING_SET_UP,
    KEYRING_SETUP_ROW,
    KEYRING_START_OVER_ROW,
    KEYRING_STARTED_OVER,
    KEYRING_TITLE,
    KEYRING_UNLOCK_ROW,
    KEYRING_UNLOCKED,
    AgentAloneJourney,
    KeyringJourney,
    DaybookAloneJourney,
    FEXP_ALONE_FOCUS_MARKER,
    FexpAloneJourney,
    PadAloneJourney,
    PhotoJourney,
    DamagedPictureJourney,
    SmallTerminalJourney,
    StreamsAloneJourney,
    SoundLabAloneJourney,
    ObservatoryJourney,
    OBSERVATORY_DEMO_SERIES,
    LIBRARY_CAPTURES,
    LIBRARY_COLLECTION_LABEL,
    LIBRARY_SAMPLES,
    applet_journey,
)
from rich_terminal_desktop_acceptance import (
    SAFE_MODE_NOTICES,
    JourneyProgress,
    PhysicalDesktopAcceptanceError,
    RichScreenProjection,
    _require_desk_launcher_dialog,
    _shows_safe_mode_notice,
)
from test_rich_terminal_desktop_acceptance import (
    SOUNDLAB_FIELD_ID,
    _cell_offer,
    _offer,
    _place_cells,
    _soundlab_field_claims,
)

COLS = acceptance_runner.CANONICAL_DESKTOP_COLS
ROWS = acceptance_runner.CANONICAL_DESKTOP_ROWS
PAD_READY = ("Selection", "Untitled")
DAYBOOK_READY = ("Entry",)
STREAMS_READY = ("STREAMS", "B Bluesky")
EDITOR_ROW = 4
EDITOR_COL = 5
PROMPT_ROW = 82
FIELD_COL = len(" New task: ")
PROMPT_ID = 40_000


def _area_state(lines: tuple[str, ...], primary: tuple[int, int]) -> tuple:
    """Pad's STX1 value for LINES with the caret at PRIMARY."""

    columns = max(1, *(text_rules.string_width(line) for line in lines))
    content = SemanticTextContent(
        1,
        len(lines),
        columns,
        0,
        0,
        len(lines),
        columns,
        SemanticContentFlag(0),
        primary[0],
        primary[1],
        0,
        0,
        tuple(
            SemanticTextItem(
                row + 1,
                row,
                0,
                1,
                columns,
                SemanticTextRole.CONTENT,
                SemanticTextState(0),
                line,
            )
            for row, line in enumerate(lines)
        ),
    )
    return acceptance_runner._semantic_text_content_state(content)


def _screen(rows: dict[int, str], menus: tuple) -> RichScreenProjection:
    lines = tuple(rows.get(row, "").ljust(COLS) for row in range(ROWS))
    return RichScreenProjection(
        COLS,
        ROWS,
        lines,
        COLS * ROWS,
        menu_bar_count=len(menus),
        menu_signatures=menus,
        menu_bar_identities=tuple(
            ControlIdentity(1, 1, 30_100 + index) for index in range(len(menus))
        ),
    )


def _prompt(label: str, typed: str, *, row: int, caret: int | None = None):
    """The shared prompt over ROW: a TEXT field in a modal region, its label
    then TYPED with the caret at CARET, by default its end."""

    start = len(label) + 2
    content = FieldContent(
        1 + len(typed),
        FieldKind.TEXT,
        FieldFlag(0),
        FieldRect(1, 0, len(label), 1),
        FieldRect(start, 0, COLS - start, 1),
        text=typed,
        caret=len(typed) if caret is None else caret,
    )
    return acceptance_runner._SemanticFieldClaim(
        ControlIdentity(1, 1, PROMPT_ID), 0, row, COLS, row + 1, label,
        ControlState.VISIBLE | ControlState.ENABLED | ControlState.SELECTED,
        content, modal=True,
    )


def _held(frame: RichScreenProjection, prompt) -> RichScreenProjection:
    """FRAME with PROMPT open over it: every control beneath is inactive."""

    inactive = set(frame.menu_bar_identities)
    for claims in (
        frame.semantic_collection_claims,
        frame.semantic_item_view_claims,
        frame.semantic_document_claims,
        frame.semantic_tabset_claims,
        frame.semantic_field_claims,
        frame.covered_root_claims,
    ):
        inactive.update(claim.identity for claim in claims)
    return replace(
        frame,
        semantic_field_claims=frame.semantic_field_claims + ((prompt,) if prompt else ()),
        inactive_controls=frozenset(inactive),
    )


def _places_tree(labels: tuple[str, ...], *, selected: str | None = None):
    """An explorer's folder tree: a row for each place, by LABELS in order,
    each able to open, SELECTED's row selected."""

    return tuple(
        ViewItem(index + 1, 0, index, 0,
                 ItemState.EXPANDABLE | (ItemState.SELECTED if label == selected
                                         else ItemState(0)),
                 ItemRole.ITEM, (ItemField(label),))
        for index, label in enumerate(labels)
    )


def _tree_claim(control_id: int, items, bounds=(0, 2, 29, 60)):
    return acceptance_runner._SemanticItemViewClaim(
        ControlIdentity(1, 1, control_id), *bounds,
        ItemViewContent(1, ItemViewRole.TREE, ItemViewFlag(0),
                        (ItemColumn(ItemColumnKind.TEXT),), len(items), 0, len(items),
                        items),
    )


PAD_SIDEBAR_ID = 20_010


def _pad_frame(
    text: str,
    primary: tuple[int, int],
    *,
    focused: bool = True,
    lines: tuple[str, ...] | None = None,
    style_runs: tuple[tuple[int, int, int, int], ...] = (),
    places: tuple[str, ...] = (FEXP_PLACE_LABEL,),
    status: str = "",
):
    """Pad's editor showing TEXT, or several LINES with STYLE_RUNS as
    (item key, start, length, meaning), with the caret at PRIMARY; its
    sidebar's tree listing PLACES; and STATUS, a document's path, in its
    status bar."""

    lines = (text,) if lines is None else lines
    caret_line = lines[primary[0] - 1]
    before = len(text_rules.characters(caret_line[: primary[1]], keep_tab=True))
    projection = _screen(
        {
            0: " File  Build  Edit  Selection  View  Go  Help",
            2: " Untitled",
            81: f" {status}  Ln {primary[0]}, Col {before + 1}",
            ROWS - 1: "[1:Akashic Pad*]" if focused else "[1:Akashic Pad]",
        },
        (acceptance_runner.PAD_MENU_SIGNATURE,),
    )
    state = ControlState.VISIBLE | ControlState.ENABLED
    # The search results panel beside the editor starts higher up.
    results = acceptance_runner._SemanticCollectionClaim(
        ControlKind.TEXT_AREA,
        ControlIdentity(1, 1, 20_003),
        230,
        1,
        COLS,
        60,
        visible_text=(),
        content_revision=1,
        content_state=_area_state(("",), (1, 0)),
        state=state,
    )
    editor = acceptance_runner._SemanticCollectionClaim(
        ControlKind.TEXT_AREA,
        ControlIdentity(1, 1, 20_000),
        0,
        3,
        229,
        60,
        visible_text=lines,
        content_revision=1,
        content_state=_area_state(lines, primary),
        state=state | ControlState.SELECTED,
        style_runs=style_runs,
    )
    output = acceptance_runner._SemanticCollectionClaim(
        ControlKind.TEXT_AREA,
        ControlIdentity(1, 1, 20_002),
        0,
        60,
        COLS,
        80,
        visible_text=(),
        content_revision=1,
        content_state=_area_state(("",), (1, 0)),
        state=state,
    )
    sidebar = _tree_claim(PAD_SIDEBAR_ID, _places_tree(places), (0, 3, 40, 60))
    projection = replace(
        projection, semantic_collection_claims=(results, editor, output),
        semantic_item_view_claims=(sidebar,),
    )
    for row, line in enumerate(lines):
        projection = _place_cells(
            projection, EDITOR_ROW + row, EDITOR_COL, mixed_text.visual(line)
        )
    return projection


def _question(message: str, buttons, *, row: int = 30, col: int = 60):
    """An application's question in a modal region: MESSAGE on one line,
    then BUTTONS, each (label, flags), along the dialog's last row."""

    width = max(len(message) + 4, 12 * len(buttons) + 4)
    content = DialogContent(1, DialogFlag(0), 3, FieldRect(2, 0, 7, 1),
                            FieldRect(2, 2, len(message), 1), message=message)
    state = ControlState.VISIBLE | ControlState.ENABLED
    claims = tuple(
        acceptance_runner._SemanticButtonClaim(
            ControlIdentity(1, 1, PROMPT_ID + 1 + index),
            col + 2 + 12 * index, row + 4, col + 12 + 12 * index, row + 5, label,
            state | (ControlState.SELECTED if flags & ButtonFlag.DEFAULT else 0),
            ButtonContent(flags),
        )
        for index, (label, flags) in enumerate(buttons)
    )
    return acceptance_runner._SemanticDialogClaim(
        ControlIdentity(1, 1, PROMPT_ID), col, row, col + width, row + 6, "Confirm",
        ControlState.VISIBLE, content, modal=True, buttons=claims,
    )


def _notice(message: str, severity: StatusSeverity = StatusSeverity.NEUTRAL):
    """The app shell's notice saying MESSAGE, centred on the bottom row, its
    bar four cells wider than its text."""

    width = len(message) + 4
    left = (COLS - width) // 2
    content = DialogContent(1, DialogFlag.NOTICE, severity, FieldRect(0, 0, 0, 0),
                            FieldRect(2, 0, len(message), 1), message=message)
    return acceptance_runner._SemanticDialogClaim(
        ControlIdentity(1, 1, 40_000), left, ROWS - 1, left + width, ROWS, "",
        ControlState.VISIBLE, content)


def _noticed(frame: RichScreenProjection, notice) -> RichScreenProjection:
    """FRAME with NOTICE over its bottom row, which holds nothing modal."""

    return replace(frame, semantic_dialog_claims=frame.semantic_dialog_claims + (notice,))


def _notice_offer(message: str):
    """CELL with MESSAGE in the notice's bar on the bottom row."""

    width = len(message) + 4
    return _cell_offer(1, ((ROWS - 1, (COLS - width) // 2 + 2, message),))


def _asked(frame: RichScreenProjection, dialog) -> RichScreenProjection:
    """FRAME with DIALOG open over it: every control beneath is inactive."""

    held = _held(frame, None)
    return replace(held, semantic_field_claims=frame.semantic_field_claims,
                   semantic_dialog_claims=(dialog,))


PAD_QUESTION_BUTTONS = (
    ("Discard", ButtonFlag.DESTRUCTIVE),
    ("Cancel", ButtonFlag.DEFAULT | ButtonFlag.CANCEL),
)


def _pad_question_offer(text: str):
    return _cell_offer(1, ((EDITOR_ROW, EDITOR_COL, mixed_text.visual(text)),
                           (32, 62, "Discard unsaved changes?")))


def _pad_prompt_frame(typed: str):
    """Pad's Open prompt over its status row, with Pad's menu bar and text
    areas rich and inactive beneath it."""

    return _held(_pad_frame("", (1, 0)), _prompt("Open:", typed, row=81))


def _pad_prompt_offer(typed: str = ""):
    return _cell_offer(1, ((81, 1, f"Open: {typed}"),))


def _keyed(key: int, runs) -> tuple[tuple[int, int, int, int], ...]:
    return tuple((key, start, length, meaning) for start, length, meaning in runs)


def _run(journey, steps, *, generation: int = 9) -> list:
    sent = []

    def sender(method, value, offer, frame_generation):
        assert frame_generation == generation
        sent.append((method, value))
        return "progress"

    progress = []
    for index, (offer, frame) in enumerate(steps):
        offer = replace(offer, offer_id=index + 1)
        before = len(sent)
        result = journey.after_present(offer, generation, frame, sender)
        progress.append((result, sent[before:]))
    return progress


def _pad_offer(text: str):
    return _cell_offer(1, ((EDITOR_ROW, EDITOR_COL, mixed_text.visual(text)),))


def test_pad_alone_types_mixed_text_and_moves_by_whole_characters() -> None:
    full = mixed_text.PAD_TEXT
    cluster = full.index(mixed_text.PAD_CLUSTER)
    family = full.index(mixed_text.PAD_FAMILY)
    family_end = family + len(mixed_text.PAD_FAMILY)
    shortened = full[:family] + full[family_end:]
    lamed = full.index(mixed_text.PAD_HEBREW) + 1
    journey = applet_journey("pad", PAD_READY)
    assert isinstance(journey, PadAloneJourney)
    blank = _cell_offer(1, ())
    steps = (
        # Desk starts Pad without focus; Alt+1 gives it.
        (blank, _pad_frame("", (1, 0), focused=False)),
        (blank, _pad_frame("", (1, 0))),
        # The guest may paint between typed characters.
        (_pad_offer(full[:4]), _pad_frame(full[:4], (1, 4))),
        (_pad_offer(full), _pad_frame(full, (1, len(full)))),
        (blank, _pad_frame(full, (1, cluster))),
        (blank, _pad_frame(full, (1, cluster + 2))),
        (blank, _pad_frame(full, (1, family_end))),
        (_pad_offer(shortened), _pad_frame(shortened, (1, family))),
        (_pad_offer(full), _pad_frame(full, (1, family_end))),
        (blank, _pad_frame(full, (1, lamed))),
        # Ctrl+W asks first; Cancel keeps the buffer.
        (_pad_question_offer(full),
         _asked(_pad_frame(full, (1, lamed)),
                _question("Discard unsaved changes?", PAD_QUESTION_BUTTONS))),
        (_pad_offer(full), _pad_frame(full, (1, lamed))),
        # Ctrl+O opens the prompt over the editor.
        (_pad_prompt_offer(), _pad_prompt_frame("")),
        (_pad_prompt_offer(styled_text.NOTES_PATH), _pad_prompt_frame(styled_text.NOTES_PATH)),
        (_pad_prompt_offer(styled_text.NOTES_PATH), _pad_prompt_frame(styled_text.NOTES_PATH)),
        (
            blank,
            _pad_frame(
                "",
                (3, 0),
                lines=(styled_text.NOTES_HEADING, styled_text.NOTES_LINE, ""),
                style_runs=_keyed(1, styled_text.NOTES_HEADING_RUNS)
                + _keyed(2, styled_text.NOTES_LINE_RUNS),
            ),
        ),
        (
            _pad_offer(styled_text.EXAMPLE_LINE),
            _pad_frame(
                "",
                (3, 0),
                lines=(styled_text.EXAMPLE_LINE, "9 SQUARE .", ""),
                style_runs=_keyed(1, styled_text.EXAMPLE_LINE_RUNS),
            ),
        ),
    )
    results = _run(journey, steps)
    value = "1,1,20000,1,{}".format
    follow = styled_text.NOTES_LINE.index(styled_text.NOTES_LINK_WORD) + 2
    assert [(result.milestone, sent) for result, sent in results] == [
        (None, [("send_key", "alt+1")]),
        ("pad-ready", [("send_text", full)]),
        (None, []),
        ("pad-mixed-text-typed", [("text_place", value(cluster))]),
        ("pad-caret-placed-on-cluster", [("send_key", "right")]),
        ("pad-caret-moved-over-cluster", [("text_place", value(family_end))]),
        ("pad-caret-after-emoji-sequence", [("send_key", "backspace")]),
        ("pad-emoji-sequence-deleted", [("send_key", "ctrl+z")]),
        ("pad-emoji-sequence-restored", [("text_place", value(lamed))]),
        ("pad-caret-placed-in-hebrew", [("send_key", "ctrl+w")]),
        ("pad-close-question-shown", [("activate_button", f"1,1,{PROMPT_ID + 2}")]),
        ("pad-close-cancelled", [("send_key", "ctrl+o")]),
        ("pad-open-prompt-shown", [("send_text", styled_text.NOTES_PATH)]),
        ("pad-notes-path-typed", [("send_key", "enter")]),
        # A frame before the prompt closes waits.
        (None, []),
        ("pad-markdown-styled", [("text_follow", f"1,1,20000,2,{follow}")]),
        ("pad-link-followed-to-forth", []),
    ]
    assert results[-1][0].complete
    assert journey.stage == journey.final_stage
    assert journey.final_cell_markers == ("[1:Akashic Pad*]", styled_text.EXAMPLE_LINE)


def test_pad_alone_sends_again_a_key_held_back_until_a_newer_frame() -> None:
    """The terminal holds a key back while a newer frame is on its way, such
    as the one a notice's end sends.  The journey then decides again from
    that frame and sends the key again, bound to it, rather than wait for
    the caret to move as though the key had gone."""

    full = mixed_text.PAD_TEXT
    cluster = full.index(mixed_text.PAD_CLUSTER)
    family = full.index(mixed_text.PAD_FAMILY)
    family_end = family + len(mixed_text.PAD_FAMILY)
    shortened = full[:family] + full[family_end:]
    journey = PadAloneJourney(PAD_READY)
    blank = _cell_offer(1, ())
    frames = (
        (blank, _pad_frame("", (1, 0))),
        (_pad_offer(full), _pad_frame(full, (1, len(full)))),
        (blank, _pad_frame(full, (1, cluster))),
        (blank, _pad_frame(full, (1, cluster + 2))),
        (blank, _pad_frame(full, (1, family_end))),
        # The newer frame, with the caret where it was.
        (blank, _pad_frame(full, (1, family_end))),
        (_pad_offer(shortened), _pad_frame(shortened, (1, family))),
    )
    held = ["backpressured"]
    sent = []

    def sender(method, value, offer, frame_generation):
        sent.append((method, value, offer.offer_id))
        return held.pop() if value == "backspace" and held else "progress"

    milestones = []
    for index, (offer, frame) in enumerate(frames):
        offer = replace(offer, offer_id=index + 1)
        milestones.append(journey.after_present(offer, 9, frame, sender).milestone)
    assert sent[-3:] == [
        ("send_key", "backspace", 5),
        ("send_key", "backspace", 6),
        ("send_key", "ctrl+z", 7),
    ]
    assert milestones[-3:] == [
        "pad-caret-after-emoji-sequence",
        "pad-caret-after-emoji-sequence",
        "pad-emoji-sequence-deleted",
    ]
    assert journey.stage == PadAloneJourney.RESTORED


@pytest.mark.parametrize(
    ("buttons", "held", "message"),
    (
        # Discard as the default, Cancel only a cancel button.
        ((("Discard", ButtonFlag.DEFAULT), ("Cancel", ButtonFlag.CANCEL)), True,
         "Discard is not destructive"),
        ((("Discard", ButtonFlag.DESTRUCTIVE), ("Cancel", ButtonFlag.CANCEL)), True,
         "Cancel is not the default"),
        ((("Discard", ButtonFlag.DESTRUCTIVE),), True, "exactly Discard and Cancel"),
        # The editor beneath the question still takes input.
        (PAD_QUESTION_BUTTONS, False, "controls beneath it active"),
    ),
)
def test_pad_alone_refuses_a_question_that_does_not_hold_pad(buttons, held, message) -> None:
    full = mixed_text.PAD_TEXT
    lamed = full.index(mixed_text.PAD_HEBREW) + 1
    journey = PadAloneJourney(PAD_READY)
    journey.stage = PadAloneJourney.CLOSE_ASKED
    journey._lineage = journey._offer_lineage(_cell_offer(1, ()), 9)
    journey._editor_bounds = (0, 3, 229, 60)
    frame = _asked(_pad_frame(full, (1, lamed)),
                   _question("Discard unsaved changes?", buttons))
    if not held:
        frame = replace(frame, inactive_controls=frozenset())

    def sender(*_args):
        raise AssertionError("no input may be sent")

    with pytest.raises(PhysicalDesktopAcceptanceError, match=message):
        journey.after_present(_pad_question_offer(full), 9, frame, sender)


def test_pad_alone_refuses_a_cancel_that_lost_the_buffer() -> None:
    journey = PadAloneJourney(PAD_READY)
    journey.stage = PadAloneJourney.CLOSE_CANCELLED
    journey._lineage = journey._offer_lineage(_cell_offer(1, ()), 9)
    journey._editor_bounds = (0, 3, 229, 60)

    def sender(*_args):
        raise AssertionError("no input may be sent")

    with pytest.raises(PhysicalDesktopAcceptanceError, match="did not keep"):
        journey.after_present(_pad_offer(""), 9, _pad_frame("", (1, 0)), sender)


def test_pad_alone_refuses_missing_style_runs() -> None:
    journey = PadAloneJourney(PAD_READY)
    journey.stage = PadAloneJourney.NOTES_OPENED
    journey._lineage = None
    journey._editor_bounds = (0, 3, 229, 60)
    frame = _pad_frame(
        "",
        (3, 0),
        lines=(styled_text.NOTES_HEADING, styled_text.NOTES_LINE, ""),
        style_runs=_keyed(1, styled_text.NOTES_HEADING_RUNS),
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="style runs"):
        _run(journey, ((_cell_offer(1, ()), frame),))


@pytest.mark.parametrize(
    ("stage", "text", "primary", "message"),
    (
        # Right moved one scalar, into the middle of the combined accent.
        (
            PadAloneJourney.PAST_CLUSTER,
            mixed_text.PAD_TEXT,
            (1, mixed_text.PAD_TEXT.index(mixed_text.PAD_CLUSTER) + 1),
            "caret",
        ),
        # Backspace deleted only the emoji sequence's last scalar.
        (
            PadAloneJourney.FAMILY_DELETED,
            mixed_text.PAD_TEXT.replace(mixed_text.PAD_FAMILY, mixed_text.PAD_FAMILY[:-1]),
            (1, 0),
            "all of it",
        ),
        (PadAloneJourney.TYPED, "Hx ", (1, 3), "diverged"),
    ),
)
def test_pad_alone_refuses_wrong_results(stage, text, primary, message) -> None:
    journey = PadAloneJourney(PAD_READY)
    journey.stage = stage
    journey._before = {stage: (1, 0)}
    journey._lineage = journey._offer_lineage(_cell_offer(1, ()), 9)

    def sender(*_args):
        raise AssertionError("no input may be sent")

    with pytest.raises(PhysicalDesktopAcceptanceError, match=message):
        journey.after_present(_pad_offer(text), 9, _pad_frame(text, primary), sender)


AGENDA_ID = 20_004


def _daybook_agenda(task: str, *, checked: bool = False):
    """Daybook's agenda: three sections, keyed by kind, and one task under
    TASKS, keyed 16."""

    box = ItemState.CHECKABLE | (ItemState.CHECKED if checked else ItemState(0))
    items = (
        ViewItem(2, 0, 0, 0, ItemState(0), ItemRole.SECTION, (ItemField("SCHEDULE"),)),
        ViewItem(1, 0, 1, 0, ItemState(0), ItemRole.SECTION, (ItemField("TASKS"),)),
        ViewItem(16, 1, 2, 1, box, ItemRole.ITEM, (ItemField(task), ItemField(""))),
        ViewItem(3, 0, 3, 0, ItemState(0), ItemRole.SECTION, (ItemField("NOTES"),)),
    )
    return acceptance_runner._SemanticItemViewClaim(
        ControlIdentity(1, 1, AGENDA_ID),
        26,
        4,
        60,
        12,
        ItemViewContent(
            1,
            ItemViewRole.SECTIONS,
            ItemViewFlag(0),
            (ItemColumn(ItemColumnKind.TEXT), ItemColumn(ItemColumnKind.TEXT)),
            len(items),
            0,
            len(items),
            items,
        ),
    )


def _daybook_frame(
    *,
    prompt: str | None = None,
    caret: int | None = None,
    agenda: str | None = None,
    checked: bool = False,
    notice: bool = False,
):
    """Daybook's menu, calendar and agenda, with its task prompt holding
    PROMPT open over them when given."""

    rows = {0: " File  Entry  Go  Reminders  Help", ROWS - 1: "[1:Daybook*]"}
    projection = _screen(rows, (acceptance_runner.DAYBOOK_MENU_SIGNATURE,))
    grid = acceptance_runner._SemanticCollectionClaim(
        ControlKind.TEXT_GRID,
        ControlIdentity(1, 1, 20_001),
        0,
        1,
        25,
        11,
        content_revision=1,
        primary_key=1,
        content_state=_area_state(("1",), (1, 0)),
    )
    projection = replace(projection, semantic_collection_claims=(grid,))
    if prompt is not None and agenda is None:
        agenda = "Water the plants"
    if agenda is not None:
        projection = replace(
            projection,
            semantic_item_view_claims=(_daybook_agenda(agenda, checked=checked),),
        )
    if prompt is not None:
        projection = _held(
            projection, _prompt("New task:", prompt, row=PROMPT_ROW, caret=caret)
        )
    if notice:
        projection = _noticed(projection, _notice(DAYBOOK_REMINDER_NOTICE))
    return projection


AUTOMATIONS_ID = 20_005
DAILY_KEY = 9


def _daybook_automations(*, selected: bool = False, daily: bool = True):
    """Daybook's automations: the boot's two reminders under ACTIVE, the
    daily one keyed DAILY_KEY, and SELECTED when SELECTED."""

    state = ItemState.SELECTED if selected else ItemState(0)
    items = (
        ViewItem(1, 0, 0, 0, ItemState(0), ItemRole.SECTION, (ItemField("ACTIVE"),)),
        ViewItem(8, 1, 1, 1, ItemState(0), ItemRole.ITEM,
                 (ItemField("Water the plants"), ItemField("next 12:02"))),
    )
    if daily:
        items += (ViewItem(DAILY_KEY, 1, 2, 1, state, ItemRole.ITEM,
                           (ItemField(DAYBOOK_DAILY_SCHEDULE), ItemField("next 09:00"))),)
    return acceptance_runner._SemanticItemViewClaim(
        ControlIdentity(1, 1, AUTOMATIONS_ID),
        1,
        4,
        60,
        12,
        ItemViewContent(
            1,
            ItemViewRole.SECTIONS,
            ItemViewFlag(0),
            (ItemColumn(ItemColumnKind.TEXT), ItemColumn(ItemColumnKind.TEXT)),
            len(items),
            0,
            len(items),
            items,
        ),
    )


def _automations_frame(*, selected: bool = False, daily: bool = True):
    """Daybook's menu and its automations in place of the calendar."""

    rows = {0: " File  Entry  Go  Automations  Help", ROWS - 1: "[1:Daybook*]"}
    projection = _screen(rows, (acceptance_runner.DAYBOOK_MENU_SIGNATURE,))
    return replace(
        projection,
        semantic_item_view_claims=(_daybook_automations(selected=selected, daily=daily),),
    )


def _automations_offer(*, question: bool = False):
    cells = ((6, 2, DAYBOOK_DAILY_SCHEDULE),)
    if question:
        cells += ((32, 62, DAYBOOK_DELETE_QUESTION),)
    return _cell_offer(1, cells)


def _prompt_offer(text: str, caret: int | None = None):
    reversed_cells = () if caret is None else ((PROMPT_ROW, caret),)
    return _cell_offer(
        1, ((PROMPT_ROW, FIELD_COL, mixed_text.visual(text)),), reversed_cells
    )


def test_daybook_alone_adds_a_mixed_task_through_its_prompt() -> None:
    task = mixed_text.DAYBOOK_TASK
    emoji_end = task.index(mixed_text.DAYBOOK_EMOJI) + len(mixed_text.DAYBOOK_EMOJI)
    head, shortened = task[:emoji_end], task[: emoji_end - len(mixed_text.DAYBOOK_EMOJI)]
    entry = mixed_text.DAYBOOK_ENTRY
    visual_task = mixed_text.visual(task)
    han = FIELD_COL + text_rules.string_width(
        visual_task[: visual_task.index(mixed_text.DAYBOOK_HAN)]
    )
    han_offset = task.index(mixed_text.DAYBOOK_HAN)
    journey = applet_journey("daybook", DAYBOOK_READY)
    assert isinstance(journey, DaybookAloneJourney)
    blank = _cell_offer(1, ())
    steps = (
        (blank, _daybook_frame()),
        (blank, _daybook_frame(prompt="")),
        (_prompt_offer(head), _daybook_frame(prompt=head)),
        (_prompt_offer(shortened), _daybook_frame(prompt=shortened)),
        (_prompt_offer(task), _daybook_frame(prompt=task)),
        # The caret has not reached the Han character yet.
        (_prompt_offer(task), _daybook_frame(prompt=task)),
        (_prompt_offer(task, han), _daybook_frame(prompt=task, caret=han_offset)),
        (_prompt_offer(entry), _daybook_frame(prompt=entry)),
        # Enter has not closed the prompt yet.
        (_prompt_offer(entry), _daybook_frame(prompt=entry)),
        (
            _cell_offer(1, ((10, 28, "[ ] " + mixed_text.visual(entry)),)),
            _daybook_frame(agenda=entry),
        ),
        # The CHECK has not reached Daybook yet.
        (
            _cell_offer(1, ((10, 28, "[ ] " + mixed_text.visual(entry)),)),
            _daybook_frame(agenda=entry),
        ),
        (
            _cell_offer(1, ((10, 28, "[x] " + mixed_text.visual(entry)),)),
            _daybook_frame(agenda=entry, checked=True),
        ),
        # F4 has not shown the automations yet.
        (
            _cell_offer(1, ((10, 28, "[x] " + mixed_text.visual(entry)),)),
            _daybook_frame(agenda=entry, checked=True),
        ),
        (_automations_offer(), _automations_frame()),
        (_automations_offer(), _automations_frame(selected=True)),
        # Delete has not asked yet.
        (_automations_offer(), _automations_frame(selected=True)),
        (
            _automations_offer(question=True),
            _asked(_automations_frame(selected=True),
                   _question(DAYBOOK_DELETE_QUESTION, DAYBOOK_QUESTION_BUTTONS)),
        ),
        (_automations_offer(), _automations_frame(selected=True)),
        (
            _cell_offer(1, ((10, 28, "[x] " + mixed_text.visual(entry)),)),
            _daybook_frame(agenda=entry, checked=True),
        ),
        # The reminder has not fired yet.
        (
            _cell_offer(1, ((10, 28, "[x] " + mixed_text.visual(entry)),)),
            _daybook_frame(agenda=entry, checked=True),
        ),
        (
            _notice_offer(DAYBOOK_REMINDER_NOTICE),
            _daybook_frame(agenda=entry, checked=True, notice=True),
        ),
    )
    results = _run(journey, steps)
    assert [(result.milestone, sent) for result, sent in results] == [
        ("daybook-ready", [("send_key", "ctrl+n")]),
        ("daybook-prompt-opened", [("send_text", head)]),
        ("daybook-prompt-head-typed", [("send_key", "backspace")]),
        ("daybook-emoji-sequence-deleted", [("send_text", task[len(shortened):])]),
        ("daybook-mixed-task-typed",
         [("text_place", f"1,1,{PROMPT_ID},0,{han_offset}")]),
        (None, []),
        ("daybook-prompt-caret-on-han", [("send_text", mixed_text.DAYBOOK_INSERT)]),
        ("daybook-prompt-text-inserted-at-click", [("send_key", "enter")]),
        (None, []),
        ("daybook-mixed-task-added", [("item_check", f"1,1,{AGENDA_ID},16")]),
        (None, []),
        ("daybook-task-checked", [("send_key", "f4")]),
        (None, []),
        ("daybook-automations-shown",
         [("item_select", f"1,1,{AUTOMATIONS_ID},{DAILY_KEY}")]),
        ("daybook-daily-reminder-selected", [("send_key", "delete")]),
        (None, []),
        ("daybook-delete-question-shown",
         [("activate_button", f"1,1,{PROMPT_ID + 2}")]),
        ("daybook-delete-cancelled", [("send_key", "f4")]),
        ("daybook-calendar-shown-again", []),
        (None, []),
        ("daybook-reminder-notice", []),
    ]
    assert not any(result.complete for result, _ in results[:-1])
    assert results[-1][0].complete
    assert journey.final_cell_markers == ("[1:Daybook*]", mixed_text.visual(entry))


def test_daybook_alone_refuses_a_partial_backspace_and_leaked_semantics() -> None:
    task = mixed_text.DAYBOOK_TASK
    emoji_end = task.index(mixed_text.DAYBOOK_EMOJI) + len(mixed_text.DAYBOOK_EMOJI)
    head = task[:emoji_end]

    def sender(*_args):
        raise AssertionError("no input may be sent")

    journey = DaybookAloneJourney(DAYBOOK_READY)
    journey.stage = DaybookAloneJourney.EMOJI_DELETED
    journey._lineage = journey._offer_lineage(_cell_offer(1, ()), 9)
    partial = head[:-1]
    with pytest.raises(PhysicalDesktopAcceptanceError, match="whole emoji"):
        journey.after_present(
            _prompt_offer(partial), 9, _daybook_frame(prompt=partial), sender
        )

    # While the prompt is open, everything beneath it is inactive.
    leaked = replace(_daybook_frame(prompt=head), inactive_controls=frozenset())
    journey = DaybookAloneJourney(DAYBOOK_READY)
    journey.stage = DaybookAloneJourney.HEAD_TYPED
    journey._lineage = journey._offer_lineage(_cell_offer(1, ()), 9)
    with pytest.raises(PhysicalDesktopAcceptanceError, match="beneath it active"):
        journey.after_present(_prompt_offer(head), 9, leaked, sender)
    # Nor may it withhold the agenda.
    bare = replace(_daybook_frame(prompt=head), semantic_item_view_claims=())
    with pytest.raises(PhysicalDesktopAcceptanceError, match="calendar or agenda"):
        journey.after_present(_prompt_offer(head), 9, bare, sender)


DAYBOOK_QUESTION_BUTTONS = (
    ("Delete", ButtonFlag.DESTRUCTIVE),
    ("Cancel", ButtonFlag.DEFAULT | ButtonFlag.CANCEL),
)


def test_daybook_alone_refuses_a_cancel_that_lost_the_daily_reminder() -> None:
    def sender(*_args):
        raise AssertionError("no input may be sent")

    journey = DaybookAloneJourney(DAYBOOK_READY)
    journey.stage = DaybookAloneJourney.DELETE_CANCELLED
    journey._lineage = journey._offer_lineage(_cell_offer(1, ()), 9)
    offer = replace(_automations_offer(), offer_id=1)
    with pytest.raises(PhysicalDesktopAcceptanceError, match="keep Daybook's daily"):
        journey.after_present(offer, 9, _automations_frame(daily=False), sender)


def test_daybook_alone_refuses_a_delete_that_is_not_destructive() -> None:
    def sender(*_args):
        raise AssertionError("no input may be sent")

    journey = DaybookAloneJourney(DAYBOOK_READY)
    journey.stage = DaybookAloneJourney.DELETE_ASKED
    journey._lineage = journey._offer_lineage(_cell_offer(1, ()), 9)
    buttons = (
        ("Delete", ButtonFlag(0)),
        ("Cancel", ButtonFlag.DEFAULT | ButtonFlag.CANCEL),
    )
    frame = _asked(_automations_frame(selected=True),
                   _question(DAYBOOK_DELETE_QUESTION, buttons))
    offer = replace(_automations_offer(question=True), offer_id=1)
    with pytest.raises(PhysicalDesktopAcceptanceError, match="is not destructive"):
        journey.after_present(offer, 9, frame, sender)


TIMELINE_ID = 30_001
CONTEXT_ID = 30_002


def _streams_cards(posts, selected: int, control_id: int, *, link: bool = True):
    """Streams' cards for POSTS, keyed by row from 1, with row SELECTED
    selected and the web link a LINK run when LINK."""

    items = []
    for row, (head, text, reply) in enumerate(posts):
        runs = ()
        if link and STREAMS_LINK in text:
            runs = (
                StyleRun(text.index(STREAMS_LINK), len(STREAMS_LINK), styled_text.LINK),
            )
        state = ItemState.SELECTED if row == selected else ItemState(0)
        fields = (ItemField(head), ItemField(text, runs), ItemField(reply))
        items.append(ViewItem(row + 1, 0, row, 0, state, ItemRole.ITEM, fields))
    return acceptance_runner._SemanticItemViewClaim(
        ControlIdentity(1, 1, control_id),
        0,
        3,
        COLS,
        ROWS - 4,
        ItemViewContent(
            1,
            ItemViewRole.CARDS,
            ItemViewFlag(0),
            (ItemColumn(ItemColumnKind.TEXT),) * 3,
            len(items),
            0,
            len(items),
            tuple(items),
        ),
    )


def _streams_frame(cards, *, context: bool = False):
    rows = {
        1: "  STREAMS",
        2: "  offline | arrows select | T thread | / search",
        ROWS - 1: "[1:Streams*]",
    }
    if context:
        rows[3] = "  " + STREAMS_CONTEXT_MARKER
    return replace(_screen(rows, ()), semantic_item_view_claims=(cards,))


def _timeline_frame(cards=None):
    """Streams' Timeline: empty before any source, else the events' CARDS."""

    rows = {
        1: "  STREAMS",
        2: "  R refresh | arrows select | / search | S sources | B Bluesky | C draft",
        ROWS - 1: "[1:Streams*]",
    }
    if cards is None:
        rows[4] = "  " + STREAMS_EMPTY_TIMELINE + ". Press S, then F to add a feed."
    return replace(_screen(rows, ()), semantic_item_view_claims=(cards,) if cards else ())


EVENTS_ID = 30_004


def _events_cards(heads):
    items = tuple(
        ViewItem(row + 1, 0, row, 0,
                 ItemState.SELECTED if row == 0 else ItemState(0), ItemRole.ITEM,
                 (ItemField(head), ItemField(f"Item {row}"),
                  ItemField(f"https://example.test/item/{row}")))
        for row, head in enumerate(heads)
    )
    return acceptance_runner._SemanticItemViewClaim(
        ControlIdentity(1, 1, EVENTS_ID), 0, 3, COLS, ROWS - 4,
        ItemViewContent(
            1, ItemViewRole.CARDS, ItemViewFlag(0),
            (ItemColumn(ItemColumnKind.TEXT),) * 3, len(items), 0, len(items), items,
        ),
    )


def _streams_offer(*, context: bool = False):
    placements = [(5, 3, STREAMS_ROOT_TEXT), (8, 3, STREAMS_REPLY_TEXT)]
    if context:
        placements.append((3, 2, STREAMS_CONTEXT_MARKER))
    return _cell_offer(1, tuple(placements))


def test_streams_alone_selects_and_opens_a_reply_through_its_cards() -> None:
    journey = applet_journey("streams", STREAMS_READY)
    assert isinstance(journey, StreamsAloneJourney)
    timeline = _streams_offer()
    context = _streams_offer(context=True)
    steps = (
        (_cell_offer(1, ()), _timeline_frame()),
        # The B has not reached Streams yet.
        (_cell_offer(1, ()), _timeline_frame()),
        (timeline, _streams_frame(_streams_cards(STREAMS_CARDS, 0, TIMELINE_ID))),
        # The SELECT has not reached Streams yet.
        (timeline, _streams_frame(_streams_cards(STREAMS_CARDS, 0, TIMELINE_ID))),
        (timeline, _streams_frame(_streams_cards(STREAMS_CARDS, 1, TIMELINE_ID))),
        # The OPEN has not reached Streams yet.
        (timeline, _streams_frame(_streams_cards(STREAMS_CARDS, 1, TIMELINE_ID))),
        (
            context,
            _streams_frame(
                _streams_cards(STREAMS_CARDS[:2], 1, CONTEXT_ID), context=True
            ),
        ),
    )
    results = _run(journey, steps)
    assert [(result.milestone, sent) for result, sent in results] == [
        ("streams-timeline-empty", [("send_key", "b")]),
        (None, []),
        ("streams-cards-shown", [("item_select", f"1,1,{TIMELINE_ID},2")]),
        (None, []),
        ("streams-reply-selected", [("item_open", f"1,1,{TIMELINE_ID},2")]),
        (None, []),
        ("streams-context-opened", [("send_key", "s")]),
    ]
    assert journey.stage == StreamsAloneJourney.SOURCES


SOURCES_ID = 30_003


def _source_cards(*, checked: bool, revision: int, refreshed: bool = False):
    """Streams' one source card, a checkable card checked when CHECKED, as
    it reads before or after its refresh."""

    fields = list(STREAMS_REFRESHED_CARD if refreshed else STREAMS_SOURCE_CARD)
    fields[1] = fields[1].replace("revision 1", f"revision {revision}")
    state = ItemState.SELECTED | ItemState.CHECKABLE
    if checked:
        state |= ItemState.CHECKED
    item = ViewItem(1, 0, 0, 0, state, ItemRole.ITEM,
                    tuple(ItemField(text) for text in fields))
    return acceptance_runner._SemanticItemViewClaim(
        ControlIdentity(1, 1, SOURCES_ID), 0, 3, COLS, ROWS - 4,
        ItemViewContent(
            1, ItemViewRole.CARDS, ItemViewFlag(0),
            (ItemColumn(ItemColumnKind.TEXT),) * 5, 1, 0, 1, (item,),
        ),
    )


def _sources_frame(*, cards=None, prompt=None, empty: bool = False):
    rows = {
        1: "  STREAMS",
        2: "  F feed | R refresh | E toggle | O on open | N name | D remove | Esc timeline",
        ROWS - 1: "[1:Streams*]",
    }
    if empty:
        rows[4] = "  " + STREAMS_NO_SOURCES + ". F adds a feed."
    frame = replace(_screen(rows, ()), semantic_item_view_claims=(cards,) if cards else ())
    return _held(frame, prompt) if prompt else frame


def test_streams_alone_adds_refreshes_and_switches_off_a_source() -> None:
    journey = StreamsAloneJourney(STREAMS_READY)
    journey._lineage = journey._offer_lineage(_cell_offer(1, ()), 9)
    journey.stage = StreamsAloneJourney.SOURCES
    blank = _cell_offer(1, ())
    checked = _cell_offer(1, ((3, 1, "[x] " + STREAMS_SOURCE_LABEL),))
    unchecked = _cell_offer(1, ((3, 1, "[ ] " + STREAMS_SOURCE_LABEL),))
    heads = (STREAMS_EVENT_HEAD + "  Wed, 03 Dec 2026", STREAMS_EVENT_HEAD)
    prompt_row = ROWS - 2
    steps = (
        (blank, _sources_frame(empty=True)),
        (blank, _sources_frame(prompt=_prompt(STREAMS_FEED_PROMPT, "", row=prompt_row))),
        # The typing has not reached the prompt yet.
        (blank, _sources_frame(prompt=_prompt(STREAMS_FEED_PROMPT, "", row=prompt_row))),
        (blank, _sources_frame(
            prompt=_prompt(STREAMS_FEED_PROMPT, STREAMS_FEED_URL, row=prompt_row))),
        (checked, _sources_frame(cards=_source_cards(checked=True, revision=1))),
        # The refresh has not ended yet.
        (checked, _sources_frame(cards=_source_cards(checked=True, revision=1))),
        (checked, _sources_frame(
            cards=_source_cards(checked=True, revision=1, refreshed=True))),
        # The CHECK has not reached Streams yet.
        (checked, _sources_frame(
            cards=_source_cards(checked=True, revision=1, refreshed=True))),
        (unchecked, _sources_frame(
            cards=_source_cards(checked=False, revision=2, refreshed=True))),
        # Escape has not reached Streams yet.
        (unchecked, _sources_frame(
            cards=_source_cards(checked=False, revision=2, refreshed=True))),
        (_cell_offer(1, ((3, 1, STREAMS_EVENT_HEAD),)),
         _timeline_frame(_events_cards(heads))),
    )
    results = _run(journey, steps)
    assert [(result.milestone, sent) for result, sent in results] == [
        ("streams-sources-empty", [("send_key", "f")]),
        ("streams-feed-prompt", [("send_text", STREAMS_FEED_URL)]),
        (None, []),
        ("streams-feed-typed", [("send_key", "enter")]),
        ("streams-source-added", [("send_key", "r")]),
        (None, []),
        ("streams-source-refreshed", [("item_check", f"1,1,{SOURCES_ID},1")]),
        (None, []),
        ("streams-source-switched-off", [("send_key", "escape")]),
        (None, []),
        ("streams-timeline-events", []),
    ]
    assert results[-1][0].complete
    assert journey.final_cell_markers == ("[1:Streams*]", STREAMS_EVENT_HEAD)


def test_streams_alone_refuses_a_source_card_that_reads_wrong() -> None:
    def sender(*_args):
        raise AssertionError("no input may be sent")

    journey = StreamsAloneJourney(STREAMS_READY)
    journey._lineage = journey._offer_lineage(_cell_offer(1, ()), 9)
    journey.stage = StreamsAloneJourney.SOURCE
    offer = _cell_offer(1, ((3, 1, "[x] " + STREAMS_SOURCE_LABEL),))
    off = _sources_frame(cards=_source_cards(checked=False, revision=1))
    with pytest.raises(PhysicalDesktopAcceptanceError, match="begin enabled"):
        journey.after_present(offer, 9, off, sender)
    later = _sources_frame(cards=_source_cards(checked=True, revision=2))
    with pytest.raises(PhysicalDesktopAcceptanceError, match="new source card reads"):
        journey.after_present(offer, 9, later, sender)
    stale = _cell_offer(1, ((3, 1, "[x] " + STREAMS_SOURCE_LABEL),
                            (ROWS - 2, 1, STREAMS_FEED_PROMPT + " " + STREAMS_FEED_URL)))
    added = _sources_frame(cards=_source_cards(checked=True, revision=1))
    with pytest.raises(PhysicalDesktopAcceptanceError, match="closed feed prompt"):
        journey.after_present(stale, 9, added, sender)


def test_streams_alone_requires_the_link_run_and_a_select_that_stays() -> None:
    def sender(*_args):
        raise AssertionError("no input may be sent")

    journey = StreamsAloneJourney(STREAMS_READY)
    journey._lineage = journey._offer_lineage(_cell_offer(1, ()), 9)
    journey.stage = StreamsAloneJourney.BLUESKY
    unlinked = _streams_frame(_streams_cards(STREAMS_CARDS, 0, TIMELINE_ID, link=False))
    with pytest.raises(PhysicalDesktopAcceptanceError, match="web link"):
        journey.after_present(_streams_offer(), 9, unlinked, sender)

    # A SELECT selects; only an OPEN opens the context.
    journey.stage = StreamsAloneJourney.SELECTED
    opened = _streams_frame(
        _streams_cards(STREAMS_CARDS, 1, TIMELINE_ID), context=True
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="SELECT"):
        journey.after_present(_streams_offer(context=True), 9, opened, sender)


AGENT_VIEW_ID = 40_001
AGENT_TOP = 1
AGENT_BODY = 80


def _agent_rows(cards) -> list[int]:
    """Each card's screen rows at the full width: its header, and a row for
    each line of its text."""

    return [
        1 + len(text_rules.layout_lines(text, 0, COLS - 4)) for _header, text in cards
    ]


def _agent_view(cards, above: int, *, selected: int | None = None, styled: bool = True):
    """The Agent's transcript of CARDS with ABOVE screen rows above its view,
    carrying the cards with a row in the view."""

    rows = _agent_rows(cards)
    first, row = 0, above
    while row >= rows[first]:
        row -= rows[first]
        first += 1
    used, count = -row, 0
    for card_rows in rows[first:]:
        if used >= AGENT_BODY:
            break
        used += card_rows
        count += 1
    items = []
    for ordinal in range(first, first + count):
        header, text = cards[ordinal]
        runs = (StyleRun(0, len(header), styled_text.HEADING),) if styled else ()
        state = ItemState.SELECTED if ordinal == selected else ItemState(0)
        items.append(ViewItem(ordinal + 1, 0, ordinal, 0, state, ItemRole.ITEM,
                              (ItemField(header, runs), ItemField(text))))
    columns = (ItemColumn(ItemColumnKind.TEXT), ItemColumn(ItemColumnKind.TEXT, wrap=True))
    return acceptance_runner._SemanticItemViewClaim(
        ControlIdentity(1, 1, AGENT_VIEW_ID),
        0,
        AGENT_TOP,
        COLS,
        AGENT_TOP + AGENT_BODY,
        ItemViewContent(1, ItemViewRole.CARDS, ItemViewFlag(0), columns, len(cards),
                        first, count, tuple(items), row),
    )


def _agent_frame(view=None, rows: dict[int, str] | None = None, menus=()):
    rows = {ROWS - 1: "[1:Agent*]", **(rows or {})}
    projection = _screen(rows, menus)
    if view is not None:
        projection = replace(projection, semantic_item_view_claims=(view,))
    return projection


def _agent_prompt_frame(typed: str):
    """The Ask prompt over the Agent's last row, its menu and transcript
    rich and inactive beneath it."""

    frame = _agent_frame(_agent_view(STORED, STORED_END), menus=(AGENT_MENU_SIGNATURE,))
    return _held(frame, _prompt("Ask:", typed, row=82))


DESK_PROMPT_ID = 40_002


def _desk_prompt_frame(typed: str, *, caret: int | None = None, anchor: int | None = None):
    """Desk's Ask prompt across the taskbar row: the taskbar gone, the
    Agent's menu and transcript rich and inactive beneath it."""

    frame = _screen({ROWS - 1: " Ask: " + typed}, (AGENT_MENU_SIGNATURE,))
    frame = replace(frame, semantic_item_view_claims=(_agent_view(STORED, STORED_END),))
    prompt = replace(_prompt("Ask:", typed, row=ROWS - 1, caret=caret),
                     identity=ControlIdentity(1, 1, DESK_PROMPT_ID))
    if anchor is not None:
        prompt = replace(prompt, content=replace(prompt.content, anchor=anchor))
    return _held(frame, prompt)


def _agent_offer(last: str, *placements):
    """CELL with LAST on the transcript's last row, where card text starts."""

    return _cell_offer(1, ((AGENT_TOP + AGENT_BODY - 1, 3, last), *placements))


def _agent_menu_offer(last: str, *, access_open: bool = False, checked: str = "Chat"):
    """_agent_offer(LAST) whose retained plane holds the Agent's menu bar
    across the top of Desk's single tile, its Access menu open on the three
    presets of Desk with the Agent's Practice, CHECKED checked, when
    ACCESS_OPEN asks."""

    ordinary = ControlState.VISIBLE | ControlState.ENABLED
    entries = ()
    access = ordinary
    if access_open:
        access = ordinary | ControlState.OPEN | ControlState.SELECTED
        entries = tuple(
            MenuItemDraw(50_100 + order,
                         ordinary | (ControlState.CHECKED if label == checked else 0)
                         | (ControlState.SELECTED if order == 0 else 0),
                         order, label, "")
            for order, label in enumerate(("Chat", "Read-only", "Assist"))
        )
    menus = tuple(
        MenuDraw(50_001 + order, access if label == "Access" else ordinary, order, label,
                 entries if label == "Access" else ())
        for order, label in enumerate(AGENT_MENU_SIGNATURE)
    )
    bar = MenuBarDraw(50_000, ordinary, 0, 0, ObjectBounds(0, 0, COLS, 1), menus)
    region = RetainedRegionDraw(1, 1, 1, 0, 0, COLS, ROWS, 0, 0, 0, 0, 0, False, (bar,))
    offer = _agent_offer(last)
    return replace(offer, retained=RetainedDrawPlane(True, True, (region,)))


STORED = agent_transcript.CARDS
STORED_END = sum(_agent_rows(STORED)) - AGENT_BODY
APPROVED = STORED + AGENT_EXCHANGE
APPROVED_END = sum(_agent_rows(APPROVED)) - AGENT_BODY
LONG_APPROVED = APPROVED + AGENT_LONG_EXCHANGE
LONG_APPROVED_END = sum(_agent_rows(LONG_APPROVED)) - AGENT_BODY
REVIEW_ID = 40_010
REVIEW_LINES = ("AGENT", AGENT_REVIEW_REASON, AGENT_REVIEW_MARKER)
# The long review's lines in view: at its top, part way down, and at its end.
LONG_CHANGE_LINES = tuple(f"Simulated change {change} of {AGENT_LONG_CHANGES}."
                          for change in range(1, AGENT_LONG_CHANGES + 1))
LONG_TOP = ("AGENT", AGENT_REVIEW_REASON) + LONG_CHANGE_LINES[:30]
LONG_MIDDLE = LONG_CHANGE_LINES[15:47]
LONG_END = LONG_CHANGE_LINES[-31:] + (AGENT_REVIEW_MARKER,)


SETTINGS_ID = 40_020


def _agent_settings_frame(shown, choices):
    """The Agent's run settings in its transcript's place: a CHOICE field a
    setting, by label, on rows 3, 5, 7 and 9, showing SHOWN's choice of
    CHOICES' labels."""

    claims = []
    for index, label in enumerate(("Model", "Reasoning", "Speed", "Verbosity")):
        labels = choices[label]
        content = FieldContent(
            index + 1, FieldKind.CHOICE, FieldFlag(0), FieldRect(2, 0, 15, 1),
            FieldRect(18, 0, COLS - 21, 1), value=labels.index(shown[label]),
            choices=tuple(FieldChoice(value, choice) for value, choice in enumerate(labels)),
        )
        row = 2 * index + 4
        state = ControlState.VISIBLE | ControlState.ENABLED
        if index == 0:
            state |= ControlState.SELECTED
        claims.append(acceptance_runner._SemanticFieldClaim(
            ControlIdentity(1, 1, SETTINGS_ID + index), 1, row, COLS - 1, row + 1, label,
            state, content,
        ))
    return replace(_agent_frame(menus=(AGENT_MENU_SIGNATURE,)),
                   semantic_field_claims=tuple(claims))


SETTINGS_CHOICES = {
    "Model": ("Swift", "Deliberate"),
    "Reasoning": ("Low", "Medium"),
    "Speed": ("Standard",),
    "Verbosity": ("Auto", "Low", "Medium", "High"),
}
CHOSEN_CHOICES = {**SETTINGS_CHOICES, "Reasoning": ("Low", "High"),
                  "Speed": ("Standard", "Fast")}


def _agent_review(lines=REVIEW_LINES, *, approve=True, buttons=AGENT_REVIEW_BUTTONS,
                  modal=True):
    """The Agent's review over its tile: LINES as its message, then Approve
    once, which F6 chooses and which APPROVE says can be chosen, and Deny,
    which F7 chooses, the default and cancel button."""

    width = max(len(line) for line in lines)
    content = DialogContent(1, DialogFlag(0), 0, FieldRect(2, 0, len(AGENT_REVIEW_TITLE), 1),
                            FieldRect(2, 2, width, len(lines)), message="\n".join(lines))
    enabled = ControlState.VISIBLE | ControlState.ENABLED
    flags = (ButtonFlag(0), ButtonFlag.DEFAULT | ButtonFlag.CANCEL)
    states = (enabled if approve else ControlState.VISIBLE,
              enabled | ControlState.SELECTED)
    claims = tuple(
        acceptance_runner._SemanticButtonClaim(
            ControlIdentity(1, 1, REVIEW_ID + 1 + index),
            4 + 30 * index, 76, 24 + 30 * index, 77, label, states[index],
            ButtonContent(flags[index]), shortcut,
        )
        for index, (label, shortcut) in enumerate(buttons)
    )
    return acceptance_runner._SemanticDialogClaim(
        ControlIdentity(1, 1, REVIEW_ID), 1, 2, COLS - 1, 80, AGENT_REVIEW_TITLE,
        ControlState.VISIBLE, content, modal=modal, buttons=claims,
    )


def _agent_review_frame(review=None):
    """The Agent's review open over its tile, its menu rich and inactive
    beneath it and its transcript withheld under the dialog."""

    return _asked(_agent_frame(menus=(AGENT_MENU_SIGNATURE,)),
                  _agent_review() if review is None else review)


REVIEW_OFFER = _agent_offer("", (31, 2, AGENT_REVIEW_MARKER))


def test_agent_alone_scrolls_its_transcript_and_approves_a_review() -> None:
    journey = applet_journey("agent", ("Agent",))
    assert isinstance(journey, AgentAloneJourney)
    at_end = (_agent_offer(agent_transcript.LAST), _agent_frame(_agent_view(STORED, STORED_END)))
    scrolled = (
        _agent_offer(agent_transcript.STEPS[-3]),
        _agent_frame(_agent_view(STORED, STORED_END - 3)),
    )
    # The request streams before the review, and the reply and its record
    # arrive after the approval.
    streaming = STORED + AGENT_EXCHANGE[:1] + (
        ("AGENT  ...", AGENT_EXCHANGE[1][1].removesuffix(" Approved.")),
    ) + AGENT_EXCHANGE[2:]
    typed_over = DESK_PROMPT_TEXT[:1] + DESK_PROMPT_OVER + DESK_PROMPT_TEXT[4:]
    desk = _agent_offer(agent_transcript.LAST)
    steps = (
        at_end,
        # The wheel has not reached the Agent yet.
        at_end,
        scrolled,
        at_end,
        (desk, _desk_prompt_frame("")),
        # The guest may paint between typed characters.
        (desk, _desk_prompt_frame(DESK_PROMPT_TEXT[:3])),
        (desk, _desk_prompt_frame(DESK_PROMPT_TEXT)),
        # The PLACE has not moved the caret yet.
        (desk, _desk_prompt_frame(DESK_PROMPT_TEXT)),
        (desk, _desk_prompt_frame(DESK_PROMPT_TEXT, caret=1)),
        (desk, _desk_prompt_frame(DESK_PROMPT_TEXT, caret=4, anchor=1)),
        (desk, _desk_prompt_frame(typed_over[:2] + DESK_PROMPT_TEXT[4:])),
        (desk, _desk_prompt_frame(typed_over)),
        # Escape has not closed the prompt yet.
        (desk, _desk_prompt_frame(typed_over)),
        at_end,
        (_agent_offer(""), _agent_prompt_frame("")),
        (_agent_offer(""), _agent_prompt_frame(AGENT_REQUEST)),
        # The review says more lies below, and Approve once waits.
        (REVIEW_OFFER, _agent_review_frame(
            _agent_review(REVIEW_LINES + (DIALOG_MORE,), approve=False))),
        # The paging has not reached the Agent yet.
        (REVIEW_OFFER, _agent_review_frame(
            _agent_review(REVIEW_LINES + (DIALOG_MORE,), approve=False))),
        (REVIEW_OFFER, _agent_review_frame()),
        (
            _agent_offer(AGENT_AUDIT),
            _agent_frame(_agent_view(streaming, APPROVED_END, styled=False)),
        ),
        (_agent_offer(AGENT_AUDIT), _agent_frame(_agent_view(APPROVED, APPROVED_END))),
        (_agent_offer(""), _agent_settings_frame(AGENT_SETTINGS_SHOWN, SETTINGS_CHOICES)),
        # The adjustment has not reached the Agent yet.
        (_agent_offer(""), _agent_settings_frame(AGENT_SETTINGS_SHOWN, SETTINGS_CHOICES)),
        (_agent_offer(""), _agent_settings_frame(
            {**AGENT_SETTINGS_SHOWN, "Reasoning": "Medium"}, SETTINGS_CHOICES)),
        (_agent_offer(""), _agent_settings_frame(AGENT_SETTINGS_CHOSEN, CHOSEN_CHOICES)),
        # Escape has not closed the settings yet.
        (_agent_offer(""), _agent_settings_frame(AGENT_SETTINGS_CHOSEN, CHOSEN_CHOICES)),
        (_agent_offer(AGENT_AUDIT), _agent_frame(_agent_view(APPROVED, APPROVED_END))),
        (_agent_offer(""), _agent_prompt_frame("")),
        (_agent_offer(""), _agent_prompt_frame(AGENT_LONG_REQUEST)),
        # The long review opens at its top, more below, and Approve once waits.
        (REVIEW_OFFER, _agent_review_frame(
            _agent_review(LONG_TOP + (DIALOG_MORE,), approve=False))),
        # The wheel has not reached the Agent yet.
        (REVIEW_OFFER, _agent_review_frame(
            _agent_review(LONG_TOP + (DIALOG_MORE,), approve=False))),
        (REVIEW_OFFER, _agent_review_frame(
            _agent_review(LONG_MIDDLE + (DIALOG_MORE,), approve=False))),
        # The end shows, but no paint has unlocked Approve once yet.
        (REVIEW_OFFER, _agent_review_frame(_agent_review(LONG_END, approve=False))),
        (REVIEW_OFFER, _agent_review_frame(_agent_review(LONG_END))),
        (_agent_menu_offer(AGENT_LONG_LAST),
         _agent_frame(_agent_view(LONG_APPROVED, LONG_APPROVED_END))),
        # The activation has not opened the Access menu yet.
        (_agent_menu_offer(AGENT_LONG_LAST),
         _agent_frame(_agent_view(LONG_APPROVED, LONG_APPROVED_END))),
        (_agent_menu_offer(AGENT_LONG_LAST, access_open=True),
         _agent_frame(_agent_view(LONG_APPROVED, LONG_APPROVED_END))),
        # Escape has not closed it yet.
        (_agent_menu_offer(AGENT_LONG_LAST, access_open=True),
         _agent_frame(_agent_view(LONG_APPROVED, LONG_APPROVED_END))),
        (_agent_menu_offer(AGENT_LONG_LAST),
         _agent_frame(_agent_view(LONG_APPROVED, LONG_APPROVED_END))),
    )
    results = _run(journey, steps)
    desk_value = f"1,1,{DESK_PROMPT_ID},0,{{}}".format
    assert [(result.milestone, sent) for result, sent in results] == [
        ("agent-transcript-at-end", [("item_scroll", f"1,1,{AGENT_VIEW_ID},-1")]),
        (None, []),
        ("agent-transcript-scrolled", [("send_key", "end")]),
        ("agent-transcript-end-again", [("send_key", "alt+a")]),
        ("desk-prompt-opened", [("send_text", DESK_PROMPT_TEXT)]),
        (None, []),
        ("desk-prompt-typed", [("text_place", desk_value(1))]),
        (None, []),
        ("desk-prompt-caret-placed", [("text_extend", desk_value(4))]),
        ("desk-prompt-selected", [("send_text", DESK_PROMPT_OVER)]),
        (None, []),
        ("desk-prompt-replaced", [("send_key", "escape")]),
        (None, []),
        ("desk-prompt-cancelled", [("send_key", "ctrl+l")]),
        ("agent-prompt-opened", [("send_text", AGENT_REQUEST)]),
        ("agent-request-typed", [("send_key", "enter")]),
        ("agent-review-paged", [("send_key", "pagedown")]),
        ("agent-review-paged", [("send_key", "pagedown")]),
        ("agent-review-unlocked", [("activate_button", f"1,1,{REVIEW_ID + 1}")]),
        (None, []),
        ("agent-review-approved", [("send_key", "f8")]),
        ("agent-settings-shown", [("field_adjust", f"1,1,{SETTINGS_ID + 1},1")]),
        (None, []),
        ("agent-reasoning-adjusted", [("field_activate", f"1,1,{SETTINGS_ID}")]),
        ("agent-model-chosen", [("send_key", "escape")]),
        (None, []),
        ("agent-settings-closed", [("send_key", "ctrl+l")]),
        ("agent-long-prompt-opened", [("send_text", AGENT_LONG_REQUEST)]),
        ("agent-long-request-typed", [("send_key", "enter")]),
        ("agent-long-review-scrolled",
         [("dialog_scroll", f"1,1,{REVIEW_ID},{AGENT_REVIEW_DETENTS}")]),
        (None, []),
        ("agent-long-review-scrolled",
         [("dialog_scroll", f"1,1,{REVIEW_ID},{AGENT_REVIEW_DETENTS}")]),
        (None, []),
        ("agent-long-review-unlocked", [("activate_button", f"1,1,{REVIEW_ID + 1}")]),
        ("agent-long-review-approved", [("activate_ordinary_menu", "agent-access")]),
        (None, []),
        ("agent-access-menu-opened", [("close_ordinary_menu", "agent-access")]),
        (None, []),
        ("agent-access-menu-closed", []),
    ]
    assert results[-1][0].complete
    assert journey.final_cell_markers == ("[1:Agent*]", AGENT_LONG_LAST)


def test_agent_alone_refuses_an_access_menu_the_policy_does_not_hold() -> None:
    """The Access menu must list exactly the three presets of Desk with the
    Agent's Practice, with the one in use checked."""

    journey = applet_journey("agent", ("Agent",))
    journey.stage = AgentAloneJourney.ACCESS_OPENED
    journey._lineage = journey._offer_lineage(_agent_menu_offer(AGENT_LONG_LAST), 9)
    frame = _agent_frame(_agent_view(LONG_APPROVED, LONG_APPROVED_END))
    offer = _agent_menu_offer(AGENT_LONG_LAST, access_open=True, checked="Assist")

    def sender(*_args):
        raise AssertionError("no input may be sent")

    with pytest.raises(PhysicalDesktopAcceptanceError, match="popup checks"):
        journey.after_present(replace(offer, offer_id=5), 9, frame, sender)
    region = offer.retained.regions[0]
    bar = region.draws[0]
    access = next(menu for menu in bar.menus if menu.label == "Access")
    four = replace(access, entries=(*access.entries, MenuItemDraw(
        50_199, ControlState.VISIBLE | ControlState.ENABLED, 3, "Library-Burrow", "")))
    wider = replace(offer, retained=replace(offer.retained, regions=(replace(
        region, draws=(replace(bar, menus=tuple(
            four if menu.label == "Access" else menu for menu in bar.menus)),)),)))
    with pytest.raises(PhysicalDesktopAcceptanceError, match="ordinary popup rows changed"):
        journey.after_present(replace(wider, offer_id=6), 9, frame, sender)


def test_agent_alone_refuses_a_selection_a_wrong_scroll_and_leaked_semantics() -> None:
    def sender(*_args):
        raise AssertionError("no input may be sent")

    def journey_at(stage: int) -> AgentAloneJourney:
        journey = AgentAloneJourney(("Agent",))
        journey._lineage = journey._offer_lineage(_cell_offer(1, ()), 9)
        journey.stage = stage
        journey._end_row = STORED_END
        return journey

    offer = _agent_offer(agent_transcript.LAST)
    selected = _agent_frame(_agent_view(STORED, STORED_END, selected=1))
    with pytest.raises(PhysicalDesktopAcceptanceError, match="selected a card"):
        journey_at(AgentAloneJourney.READY).after_present(offer, 9, selected, sender)
    plain = _agent_frame(_agent_view(STORED, STORED_END, styled=False))
    with pytest.raises(PhysicalDesktopAcceptanceError, match="is styled"):
        journey_at(AgentAloneJourney.READY).after_present(offer, 9, plain, sender)
    early = _agent_frame(_agent_view(STORED, STORED_END - 1))
    with pytest.raises(PhysicalDesktopAcceptanceError, match="not at its end"):
        journey_at(AgentAloneJourney.READY).after_present(offer, 9, early, sender)
    with pytest.raises(PhysicalDesktopAcceptanceError, match="does not end"):
        journey_at(AgentAloneJourney.READY).after_present(
            _agent_offer(agent_transcript.STEPS[-1]), 9,
            _agent_frame(_agent_view(STORED, STORED_END)), sender,
        )
    one_row = _agent_frame(_agent_view(STORED, STORED_END - 1))
    with pytest.raises(PhysicalDesktopAcceptanceError, match="3 rows"):
        journey_at(AgentAloneJourney.SCROLLED).after_present(offer, 9, one_row, sender)
    # A review that lets Approve once be chosen before its last line, offers
    # other buttons, is not modal, or leaves the Agent's menu active.
    early = _agent_review_frame(_agent_review(REVIEW_LINES + (DIALOG_MORE,)))
    with pytest.raises(PhysicalDesktopAcceptanceError, match="before the review was read"):
        journey_at(AgentAloneJourney.REVIEW).after_present(REVIEW_OFFER, 9, early, sender)
    swapped = _agent_review_frame(_agent_review(buttons=(("Approve once", "F7"), ("Deny", "F6"))))
    with pytest.raises(PhysicalDesktopAcceptanceError, match="offers"):
        journey_at(AgentAloneJourney.REVIEW).after_present(REVIEW_OFFER, 9, swapped, sender)
    loose = _agent_review_frame(_agent_review(modal=False))
    with pytest.raises(PhysicalDesktopAcceptanceError, match="not modal"):
        journey_at(AgentAloneJourney.REVIEW).after_present(REVIEW_OFFER, 9, loose, sender)
    active = replace(_agent_frame(menus=(AGENT_MENU_SIGNATURE,)),
                     semantic_dialog_claims=(_agent_review(),))
    with pytest.raises(PhysicalDesktopAcceptanceError, match="active"):
        journey_at(AgentAloneJourney.REVIEW).after_present(REVIEW_OFFER, 9, active, sender)


def test_agent_alone_refuses_a_desk_prompt_that_is_not_modal_for_all_of_desk() -> None:
    """Desk's prompt takes the whole taskbar row with no taskbar beside it,
    holds every control beneath it inactive, keeps the Agent rich, opens
    only when asked, and shows what was typed into it."""

    def sender(*_args):
        raise AssertionError("no input may be sent")

    def journey_at(stage: int) -> AgentAloneJourney:
        journey = AgentAloneJourney(("Agent",))
        journey._lineage = journey._offer_lineage(_cell_offer(1, ()), 9)
        journey.stage = stage
        journey._end_row = STORED_END
        return journey

    offer = _agent_offer(agent_transcript.LAST)
    opened = _desk_prompt_frame("")
    with pytest.raises(PhysicalDesktopAcceptanceError, match="beneath it active"):
        journey_at(AgentAloneJourney.DESK_PROMPT).after_present(
            offer, 9, replace(opened, inactive_controls=frozenset()), sender)
    bar = acceptance_runner._SemanticTaskBarClaim(
        ControlIdentity(1, 1, 30_200), ControlState.VISIBLE | ControlState.ENABLED,
        acceptance_runner._LogicalRectangle(0, ROWS - 1, 10, ROWS), ())
    with pytest.raises(PhysicalDesktopAcceptanceError, match="taskbar beside it"):
        journey_at(AgentAloneJourney.DESK_PROMPT).after_present(
            offer, 9, replace(opened, semantic_taskbar_claims=(bar,)), sender)
    narrow = replace(opened, semantic_field_claims=tuple(
        replace(claim, right=COLS - 1) for claim in opened.semantic_field_claims))
    with pytest.raises(PhysicalDesktopAcceptanceError, match="whole taskbar row"):
        journey_at(AgentAloneJourney.DESK_PROMPT).after_present(offer, 9, narrow, sender)
    withheld = replace(opened, semantic_item_view_claims=())
    with pytest.raises(PhysicalDesktopAcceptanceError, match="withheld the Agent"):
        journey_at(AgentAloneJourney.DESK_PROMPT).after_present(offer, 9, withheld, sender)
    with pytest.raises(PhysicalDesktopAcceptanceError, match="gave 'hellx'"):
        journey_at(AgentAloneJourney.DESK_TYPED).after_present(
            offer, 9, _desk_prompt_frame("hellx"), sender)
    # Desk's prompt opened unasked hides the taskbar: a lost focus.
    for stage in (AgentAloneJourney.ENDED, AgentAloneJourney.PROMPT):
        with pytest.raises(PhysicalDesktopAcceptanceError, match="lost focus"):
            journey_at(stage).after_present(offer, 9, opened, sender)


def _sandbox_status(*steps: int) -> dict:
    return {"cores": [{"core": core, "state": "idle", "semantic_steps": count}
                      for core, count in enumerate(steps)]}


def _sandbox_measured(journey: SandboxJourney, name: str, before, after) -> bool:
    """Measure the run NAME between two statuses, the second polled after
    its answer."""

    journey.observe_status(_sandbox_status(*before))
    journey._cores_at_request = journey._cores
    journey._polls_at_answer = journey._polls
    if journey._measure(name):
        raise AssertionError("a run was measured before a status after its answer")
    journey.observe_status(_sandbox_status(*after))
    return journey._measure(name)


def test_the_sandbox_journey_requires_its_jobs_on_a_worker_core() -> None:
    # On one core every job runs on core 0, which nothing refuses.
    alone = SandboxJourney(("Agent",))
    assert _sandbox_measured(alone, "short", (100,), (900,))
    assert _sandbox_measured(alone, "long", (900,), (9_000,))
    assert _sandbox_measured(alone, "probe", (9_000,), (9_500,))

    # On four cores Probe's job and the long run's own work show on a
    # worker; core 0's steps are recorded whatever they are.
    journey = SandboxJourney(("Agent",))
    assert _sandbox_measured(journey, "short", (100, 0, 0, 0), (900, 50, 0, 0))
    assert _sandbox_measured(journey, "long", (900, 50, 0, 0), (9_000, 3_050, 0, 0))
    assert journey.evidence["long_run"]["busiest_worker"] == 1
    assert journey.evidence["long_run"]["extra_steps_by_core"][1] == 2_950
    assert _sandbox_measured(journey, "probe", (9_000, 3_050, 0, 0), (9_500, 3_100, 0, 0))
    assert journey.evidence["rises"]["probe"] == {0: 500, 1: 50, 2: 0, 3: 0}

    refused = SandboxJourney(("Agent",))
    with pytest.raises(PhysicalDesktopAcceptanceError, match="ran on no worker core"):
        _sandbox_measured(refused, "probe", (100, 0, 0, 0), (900, 0, 0, 0))
    assert _sandbox_measured(refused, "short", (100, 0, 0, 0), (900, 50, 0, 0))
    with pytest.raises(PhysicalDesktopAcceptanceError, match="did not move its work"):
        _sandbox_measured(refused, "long", (900, 50, 0, 0), (90_000, 100, 0, 0))


KEYRING_SCREEN_ID = 40_030


def _keyring_screen(status: str, rows: tuple[str, ...],
                    selected: int = 0) -> RichScreenProjection:
    """Desk's keyring screen over Pad: a modal dialog titled Keyring whose
    message is STATUS, around a list of ROWS with row SELECTED selected."""

    left, top, right, bottom = 60, 30, 136, 42
    content = DialogContent(1, DialogFlag(0), 0, FieldRect(2, 0, 7, 1),
                            FieldRect(2, 2, len(status), 1), message=status)
    dialog = acceptance_runner._SemanticDialogClaim(
        ControlIdentity(1, 1, KEYRING_SCREEN_ID), left, top, right, bottom,
        KEYRING_TITLE, ControlState.VISIBLE, content, modal=True)
    items = tuple(
        ViewItem(index + 1, 0, index, 0,
                 ItemState.SELECTED if index == selected else ItemState(0),
                 ItemRole.ITEM, (ItemField(row),))
        for index, row in enumerate(rows)
    )
    view = acceptance_runner._SemanticItemViewClaim(
        ControlIdentity(1, 1, KEYRING_SCREEN_ID + 1),
        left + 2, top + 6, right - 2, top + 6 + len(rows),
        ItemViewContent(1, ItemViewRole.LIST, ItemViewFlag(0),
                        (ItemColumn(ItemColumnKind.TEXT),), len(items), 0, len(items),
                        items),
    )
    frame = _asked(_pad_frame("", (1, 0)), dialog)
    return replace(frame, semantic_item_view_claims=frame.semantic_item_view_claims + (view,))


def _keyring_prompt(typed: str, *, masked: bool = True,
                    hint: str = "") -> RichScreenProjection:
    """Desk's prompt for a new passphrase across the taskbar row over Pad,
    holding TYPED, which a MASKED field shows as one mask character a
    character, its empty field showing HINT."""

    label = KEYRING_NEW_LABEL
    shown = "*" * len(typed) if masked else typed
    frame = _screen({0: " File  Build  Edit  Selection  View  Go  Help",
                     ROWS - 1: f" {label} {shown or hint}"},
                    (acceptance_runner.PAD_MENU_SIGNATURE,))
    prompt = _prompt(label, shown, row=ROWS - 1)
    prompt = replace(prompt, identity=ControlIdentity(1, 1, DESK_PROMPT_ID),
                     content=replace(prompt.content,
                                     flags=FieldFlag.MASKED if masked else FieldFlag(0),
                                     placeholder=hint))
    return _held(frame, prompt)


def _keyring_prompt_offer(typed: str):
    """CELL with Desk's prompt for a new passphrase on the bottom row,
    masking TYPED."""

    return _cell_offer(1, ((ROWS - 1, 1, f"{KEYRING_NEW_LABEL} {'*' * len(typed)}"),))


def test_the_keyring_journey_sets_up_locks_and_starts_over_through_desks_screen() -> None:
    journey = applet_journey("keyring", PAD_READY)
    assert isinstance(journey, KeyringJourney)
    blank = _cell_offer(1, ())
    pad = _pad_frame("", (1, 0))
    typed = KEYRING_PASSPHRASE
    new = KEYRING_NEW_PASSPHRASE
    locked = (KEYRING_UNLOCK_ROW, KEYRING_START_OVER_ROW)
    steps = (
        (blank, pad),
        # Alt+K has not opened the screen yet.
        (blank, pad),
        (blank, _keyring_screen(KEYRING_ABSENT, (KEYRING_SETUP_ROW, "Cancel"))),
        (_keyring_prompt_offer(""), _keyring_prompt("")),
        # The typing has not reached Desk yet.
        (_keyring_prompt_offer(""), _keyring_prompt("")),
        (_keyring_prompt_offer(typed), _keyring_prompt(typed)),
        # Enter has not reached Desk yet, then the field empties without
        # its hint, which the second entry needs.
        (_keyring_prompt_offer(typed), _keyring_prompt(typed)),
        (_keyring_prompt_offer(""), _keyring_prompt("")),
        (_keyring_prompt_offer(""), _keyring_prompt("", hint=KEYRING_AGAIN_HINT)),
        (_keyring_prompt_offer(typed), _keyring_prompt(typed, hint=KEYRING_AGAIN_HINT)),
        # A frame drawn before Desk took the last Enter, then the derivation
        # runs in Desk's ticks.
        (_keyring_prompt_offer(typed), _keyring_prompt(typed, hint=KEYRING_AGAIN_HINT)),
        (blank, pad),
        (_notice_offer(KEYRING_SET_UP), _noticed(pad, _notice(KEYRING_SET_UP))),
        (blank, _keyring_screen(KEYRING_UNLOCKED, (KEYRING_LOCK_ROW, "Change the passphrase"))),
        (_notice_offer(KEYRING_LOCKED), _noticed(pad, _notice(KEYRING_LOCKED))),
        (blank, _keyring_screen(KEYRING_LOCKED_STATUS, locked)),
        # Down has not reached the screen yet.
        (blank, _keyring_screen(KEYRING_LOCKED_STATUS, locked)),
        (blank, _keyring_screen(KEYRING_LOCKED_STATUS, locked, selected=1)),
        (_keyring_prompt_offer(""), _keyring_prompt("", hint=KEYRING_LOST_HINT)),
        (_keyring_prompt_offer(new), _keyring_prompt(new, hint=KEYRING_LOST_HINT)),
        (_keyring_prompt_offer(""), _keyring_prompt("", hint=KEYRING_AGAIN_HINT)),
        (_keyring_prompt_offer(new), _keyring_prompt(new, hint=KEYRING_AGAIN_HINT)),
        (blank, pad),
        (_notice_offer(KEYRING_STARTED_OVER), _noticed(pad, _notice(KEYRING_STARTED_OVER))),
    )
    results = _run(journey, steps)
    assert [(result.milestone, sent) for result, sent in results] == [
        ("keyring-ready", [("send_key", "alt+k")]),
        (None, []),
        ("keyring-screen-offers-setup", [("send_key", "enter")]),
        ("keyring-first-prompt", [("send_text", typed)]),
        (None, []),
        ("keyring-first-typed-masked", [("send_key", "enter")]),
        (None, []),
        (None, []),
        ("keyring-again-prompt", [("send_text", typed)]),
        ("keyring-again-typed-masked", [("send_key", "enter")]),
        (None, []),
        (None, []),
        ("keyring-set-up", [("send_key", "alt+k")]),
        ("keyring-screen-offers-lock", [("send_key", "enter")]),
        ("keyring-locked", [("send_key", "alt+k")]),
        ("keyring-screen-offers-start-over", [("send_key", "down")]),
        (None, []),
        ("keyring-start-over-selected", [("send_key", "enter")]),
        ("keyring-start-over-first-prompt", [("send_text", new)]),
        ("keyring-start-over-first-typed-masked", [("send_key", "enter")]),
        ("keyring-start-over-again-prompt", [("send_text", new)]),
        ("keyring-start-over-again-typed-masked", [("send_key", "enter")]),
        (None, []),
        ("keyring-started-over", []),
    ]
    assert results[-1][0].complete
    assert journey.final_cell_markers == (KEYRING_STARTED_OVER,)


def test_the_keyring_journey_sends_again_a_key_backpressured_after_a_notice() -> None:
    """The locked notice lasts a moment: Alt+K sent on its frame may be
    backpressured, and a later frame that no longer shows the notice sends
    it again."""

    journey = KeyringJourney(PAD_READY)
    journey._lineage = journey._offer_lineage(_cell_offer(1, ()), 9)
    journey.stage = KeyringJourney.LOCKING
    pad = _pad_frame("", (1, 0))
    answers = iter(("backpressured", "progress"))
    sent = []

    def sender(method, value, _offer, _generation):
        sent.append((method, value))
        return next(answers)

    journey.after_present(replace(_notice_offer(KEYRING_LOCKED), offer_id=1), 9,
                          _noticed(pad, _notice(KEYRING_LOCKED)), sender)
    assert journey.stage == KeyringJourney.LOCKING
    journey.after_present(replace(_cell_offer(1, ()), offer_id=2), 9, pad, sender)
    assert sent == [("send_key", "alt+k"), ("send_key", "alt+k")]
    assert journey.stage == KeyringJourney.SCREEN_LOCKED


def test_the_keyring_journey_refuses_a_passphrase_shown() -> None:
    """Desk's prompt must mask the passphrase in its field and in CELL, and
    only while it is asking, or just after, may it hold the taskbar row."""

    def sender(*_args):
        raise AssertionError("no input may be sent")

    def journey_at(stage: int) -> KeyringJourney:
        journey = KeyringJourney(PAD_READY)
        journey._lineage = journey._offer_lineage(_cell_offer(1, ()), 9)
        journey.stage = stage
        return journey

    typed = KEYRING_PASSPHRASE
    with pytest.raises(PhysicalDesktopAcceptanceError, match="is not masked"):
        journey_at(KeyringJourney.FIRST_TYPED).after_present(
            _keyring_prompt_offer(typed), 9, _keyring_prompt(typed, masked=False), sender)
    shown = _cell_offer(1, ((ROWS - 1, 1, f"{KEYRING_NEW_LABEL} {typed}"),))
    with pytest.raises(PhysicalDesktopAcceptanceError, match="CELL shows the passphrase"):
        journey_at(KeyringJourney.AGAIN_TYPED).after_present(
            shown, 9, _keyring_prompt(typed, hint=KEYRING_AGAIN_HINT), sender)
    with pytest.raises(PhysicalDesktopAcceptanceError, match="lost focus"):
        journey_at(KeyringJourney.LOCKING).after_present(
            _keyring_prompt_offer(""), 9, _keyring_prompt(""), sender)


def test_every_single_applet_profile_has_a_journey() -> None:
    assert physical_desktop_acceptance.APPLETS == akashic_tui.DESKTOP_APT1_CHECKS
    for name in akashic_tui.DESKTOP_APT1_CHECKS:
        profile = akashic_tui.PROFILES[f"desktop-apt1-{name}"]
        journey = applet_journey(name, profile.ready_markers)
        assert journey.ready_markers == profile.ready_markers
        # The runner checks these on the final frame; a journey without
        # them fails only once it has done everything else.
        assert journey.final_cell_markers, name
        # Desk and the one applet, nothing else but the Agent's demo provider
        # and the device-flow fixture that gives it a catalog.
        # Observatory is checked beside Worlds, which hands it a run.
        # The sandbox check is Desk with the Agent, whose scripted provider
        # asks the sandbox, and Probe, which its autoexec defines.  The
        # keyring check is Desk with Pad, since the keyring is Desk's own,
        # and the account checks Desk with Streams, which asks for it.
        applets = {"small-terminal": ("pad",), "keyring": ("pad",), "photo": ("fexp",),
                   "account": ("streams",), "account-signin": ("streams",),
                   "paste": ("pad",),
                   "damaged": ("fexp",),
                   "observatory": ("observatory", "worlds"),
                   "sandbox": ("agent",)}.get(name, (name,))
        provider = {
            "agent": (akashic_tui._DESK_AGENT_PROVIDER, akashic_tui._DAYBOOK_AGENT_DEVFLOW),
            "sandbox": (akashic_tui._DESK_AGENT_PROVIDER,),
        }.get(name, ())
        assert profile.roots == (
            "tui/desk-apt1.f",
            *(akashic_tui.desk_applet(applet).module for applet in applets),
            *provider,
        )
        # The development Practice's rules, with the check's applets as
        # its entry lenses: the sandbox's Probe after the Agent.  Library's
        # lens opens on the bound collection, and its Practice names
        # Library's resident as well, which holds its store and lends the
        # lens its runtime.  The Agent's holds the sample
        # configurations' three presets, without Practice Library Burrow.
        practice = (
            akashic_tui._DESKTOP_SANDBOX_PROBE_PRACTICE if name == "sandbox"
            else akashic_tui.practice_description(
                [(akashic_tui.desk_applet(applet).component, True) for applet in applets]
            )
        )
        if name == "library":
            practice = akashic_tui.lens_on_binding(
                practice, "org.akashic.library.applet", akashic_tui.LIBRARY_COLLECTION,
            ) + akashic_tui.LIBRARY_RESIDENT
        if name == "agent":
            practice = akashic_tui.practice_without_preset(
                practice, "practice-library-burrow")
        assert profile.practice == practice, name
    assert akashic_tui._DAYBOOK_AGENT_SOURCE_BOOT in (
        akashic_tui.PROFILES["desktop-apt1-agent"].autoexec
    )


def test_desk_with_the_agent_holds_the_sample_configurations_presets() -> None:
    """Desk with the Agent's Practice is the development Practice without
    Practice Library Burrow: its presets are the sample configurations'
    three, every operation row keeps its other presets, and the rows only
    that preset reached are gone with it.  So its Access menu lists three,
    the three the journey's capture expects."""

    practice = tomllib.loads(
        akashic_tui.PROFILES["desktop-apt1-agent"].practice.decode("utf-8"))["practice"]
    development = tomllib.loads(
        akashic_tui.DEVELOPMENT_PRACTICE.decode("utf-8"))["practice"]
    burrow = "practice-library-burrow"
    assert tuple(preset["selector"] for preset in practice["preset"]) == (
        akashic_tui.AGENT_ALONE_PRESETS)
    assert [preset for preset in development["preset"] if preset["selector"] != burrow] == (
        practice["preset"])
    assert practice["operation"] == [
        dict(row, presets=[name for name in row["presets"] if name != burrow])
        for row in development["operation"] if row["presets"] != [burrow]
    ]
    labels = {"chat-only": "Chat", "practice-read": "Read-only", "practice-assist": "Assist"}
    capture = acceptance_runner.ORDINARY_MENU_CAPTURES["agent-access"]
    assert capture.entries == tuple(
        (labels[selector], "") for selector in akashic_tui.AGENT_ALONE_PRESETS)
    assert capture.tile is None and capture.checked == frozenset({"Chat"})
    # Every other part of the description stays as written.
    assert {key: value for key, value in practice.items()
            if key not in ("preset", "operation", "entry")} == {
        key: value for key, value in development.items()
        if key not in ("preset", "operation")}


def test_daybook_alone_boots_the_reminder_its_journey_waits_for() -> None:
    assert DAYBOOK_REMINDER_NOTICE == f"Reminder: {akashic_tui.DAYBOOK_REMINDER_TITLE}"
    seed = akashic_tui.daybook_reminders_seed(akashic_tui.DAYBOOK_APT1_REMINDER_DELAY_S)
    autoexec = akashic_tui.PROFILES["desktop-apt1-daybook"].autoexec
    assert seed.forth in autoexec
    assert f"' {seed.word} _boot-daybook-desc _boot-records-in\n" in autoexec
    assert f"DBSVC-NOW 1000 / {akashic_tui.DAYBOOK_APT1_REMINDER_DELAY_S} +" in seed.forth
    # The reminders are made in the service Desk opens, so the boot spells
    # none of its files.
    assert "DBSVC-OPEN" in seed.forth and ".bin" not in seed.forth


def _checks_seeds():
    """Each profile whose applet starts from records its boot writes: its
    applet, and the seeds it runs, in order."""

    tui = akashic_tui
    return {
        "desktop-apt1-daybook": ("daybook", (
            tui.daybook_reminders_seed(tui.DAYBOOK_APT1_REMINDER_DELAY_S),
        )),
        "desktop-apt1-agent": ("agent", (
            tui.RecordsSeed(agent_transcript.forth_seed(), agent_transcript.SEED_WORD),
        )),
        "desktop-daybook-reminders": ("daybook", (
            tui.daybook_reminders_seed(tui.DAYBOOK_REMINDER_DELAY_S),
        )),
    }


def test_the_checks_seed_records_in_the_home_desk_gives_their_applet() -> None:
    """Desk with Daybook and Desk with the Agent start from records their
    boot writes before Desk starts: Daybook's reminders, and the Agent's
    long conversation.  Each seed runs in the home that the
    Practice's activation gives the stores of the applet's component
    (PACT-STORE-PLACES), the home Desk then binds those stores in, so no
    seed names a place or a folder.  The boot defines the word that runs
    them once, before Desk takes the applet's descriptor, over the Practice
    the build enrolled (the profile's practice); a Desk whose applets start
    from nothing has no such word, so the canonical Desktop's boot is as it
    was."""

    helper = akashic_tui._DESK_RECORDS_SEED
    for name, (applet, seeds) in _checks_seeds().items():
        autoexec = akashic_tui.PROFILES[name].autoexec
        descriptor = f"_boot-{applet}-desc"
        assert autoexec.count(helper) == 1, name
        rules = akashic_tui.DEVELOPMENT_PRACTICE
        if name == "desktop-apt1-agent":
            rules = akashic_tui.practice_without_preset(rules, "practice-library-burrow")
        assert akashic_tui.PROFILES[name].practice.startswith(rules), name
        filled = autoexec.index(
            f"{descriptor} {akashic_tui.desk_applet(applet).entry}\n")
        queued = autoexec.index(
            f"{descriptor} ACAT-F-ENABLED ACAT-F-BUILTIN OR DESK-QUEUE-BUILTIN\n")
        assert autoexec.index(helper) < filled, name
        last = filled
        for seed in seeds:
            call = f"' {seed.word} {descriptor} _boot-records-in\n"
            assert autoexec.count(call) == 1, (name, seed.word)
            assert last < autoexec.index(seed.forth) < autoexec.index(call) < queued
            last = autoexec.index(call)
            for spelled in ("PLACES-DEFAULT", "PLSET-HOME", "/records", "org.akashic"):
                assert spelled not in seed.forth, (name, seed.word, spelled)
    for name in ("desktop-apt1", "desktop", "desktop-apt1-pad", "desktop-apt1-streams"):
        assert "_boot-records-in" not in akashic_tui.PROFILES[name].autoexec, name


def test_daybook_alone_starts_from_the_sample_day() -> None:
    """The sample day the Daybook check's agenda lists is the image's sample
    daybook.md.  Its Practice binds Daybook's document as the calendar, whose
    seed in the shipping form imports that sample from the documents place,
    where the user volume holds the image's samples; Daybook's realize word
    writes it as the document when the build enrolls the Practice.  The
    linked form keeps the sample in Daybook's home, the one place, so its
    binding imports nothing."""

    profile = akashic_tui.PROFILES["desktop-apt1-daybook"]
    assert profile.form_bindings is akashic_tui.daybook_calendar_binding
    shipping = profile.form_bindings(True).decode()
    linked = profile.form_bindings(False).decode()
    assert 'owner = "org.akashic.daybook"' in shipping
    assert 'component = "org.akashic.daybook"' in shipping
    assert 'import = "vfs://documents/daybook.md"' in shipping
    assert shipping.replace('import = "vfs://documents/daybook.md"\n', "") == linked
    assert "import" not in linked
    assert akashic_tui.SAMPLE_FILES["daybook.md"] == akashic_tui.DAYBOOK_SAMPLE
    assert f"- [ ] {akashic_tui.SAMPLE_DATE} | " in akashic_tui.DAYBOOK_SAMPLE.decode()
    # Daybook opens on the day its clock reads, so the machine's clock
    # starts at noon UTC on the sample day, whichever day the check runs.
    profile = akashic_tui.PROFILES["desktop-apt1-daybook"]
    assert profile.sample_date_clock
    noon = akashic_tui.SAMPLE_CLOCK_MS // 1000
    assert time.strftime("%Y-%m-%d %H:%M:%S", time.gmtime(noon)) == (
        f"{akashic_tui.SAMPLE_DATE} 12:00:00"
    )
    assert replace(profile, sample_date_clock=False, form_bindings=None) == replace(
        akashic_tui.PROFILES["desktop-apt1"],
        roots=profile.roots,
        resources=profile.resources,
        autoexec=profile.autoexec,
        ready_markers=profile.ready_markers,
        stable_markers=profile.stable_markers,
        initial_files=profile.initial_files,
        practice=profile.practice,
    )
    # Its Practice opens Daybook alone.
    assert profile.practice == akashic_tui.practice_description(
        [(akashic_tui.desk_applet("daybook").component, True)]
    )


def test_library_alone_lists_the_samples_its_collection_imports() -> None:
    """The collection the Library check's Practice binds is made from the
    files of the documents place, where the shipping form's user volume
    holds the image's text samples, and Desk with one applet has no others:
    the journey's captures are those samples, in the order of their names,
    under the binding's label.  The linked form's collection imports
    nothing, as its enrollment boot reads no seed."""

    profile = akashic_tui.PROFILES["desktop-apt1-library"]
    assert profile.form_bindings is akashic_tui.library_collection_binding
    shipping = profile.form_bindings(True).decode()
    linked = profile.form_bindings(False).decode()
    assert f'label = "{LIBRARY_COLLECTION_LABEL}"' in shipping
    assert 'owner = "org.akashic.library"' in shipping
    assert 'component = "org.akashic.library.applet"' in shipping
    assert shipping.replace('import = "vfs://documents/"\n', "") == linked
    assert "import" not in linked
    assert LIBRARY_COLLECTION_LABEL == akashic_tui.LIBRARY_COLLECTION_LABEL
    assert LIBRARY_SAMPLES == akashic_tui.DESKTOP_SAMPLES
    samples = akashic_tui._sample_files(profile.roots, documents=True)
    assert LIBRARY_CAPTURES == tuple(sorted(samples))
    assert all(samples[name] == (LIBRARY_SAMPLES / name).read_bytes()
               for name in LIBRARY_CAPTURES)


def test_the_small_terminal_differs_from_desk_with_pad_only_in_text_room() -> None:
    small = akashic_tui.PROFILES["desktop-apt1-small-terminal"]
    pad = akashic_tui.PROFILES["desktop-apt1-pad"]
    assert replace(small, rich_terminal=pad.rich_terminal) == pad
    policy = small.rich_terminal.retained_policy
    assert replace(policy, total_utf8_bytes=pad.rich_terminal.retained_policy.total_utf8_bytes) == (
        pad.rich_terminal.retained_policy
    )
    # Still a valid terminal: it holds at least one whole glyph run.
    assert policy.max_glyph_run_bytes <= policy.total_utf8_bytes
    assert policy.total_utf8_bytes < pad.rich_terminal.retained_policy.total_utf8_bytes


def _empty_frame(*placements):
    """A frame whose retained scene is empty, so the viewer shows CELL, with
    Pad focused in the taskbar and PLACEMENTS in CELL."""

    offer = _cell_offer(1, (*placements, (ROWS - 1, 0, "[1:Akashic Pad*]")))
    offer = replace(offer, retained=replace(offer.retained, regions=()))
    projection = acceptance_runner.reconstruct_retained_screen(
        offer, require_menu_bar=False, allow_empty=True
    )
    return offer, projection


def test_an_empty_retained_scene_is_rebuilt_only_when_a_journey_expects_it() -> None:
    offer, projection = _empty_frame((5, 3, SMALL_TERMINAL_LARGE_LINE))
    with pytest.raises(PhysicalDesktopAcceptanceError, match="one ordinary base region"):
        acceptance_runner.reconstruct_retained_screen(offer, require_menu_bar=False)
    assert projection.draw_count == 0
    assert projection.lines == tuple(offer.cell.lines())
    assert projection.find_cells(SMALL_TERMINAL_LARGE_LINE, 5, 0, COLS) == [3]
    assert not (projection.menu_signatures or projection.semantic_collection_claims)
    assert SmallTerminalJourney.allows_empty_retained_frames
    assert not PadAloneJourney.allows_empty_retained_frames
    assert not acceptance_runner.DesktopAcceptanceJourney.allows_empty_retained_frames


def test_small_terminal_shows_unfitting_screens_as_cell_and_returns_to_rich() -> None:
    journey = applet_journey("small-terminal", PAD_READY)
    assert isinstance(journey, SmallTerminalJourney)
    ready = (_cell_offer(1, ((2, 1, "Untitled"),)), _pad_frame("", (1, 0)))
    example = (
        _cell_offer(1, ((EDITOR_ROW, EDITOR_COL, styled_text.EXAMPLE_LINE),)),
        _pad_frame(styled_text.EXAMPLE_LINE, (1, 0)),
    )
    steps = (
        ready,
        # Ctrl+O has not reached Pad yet.
        ready,
        # The prompt over Pad's empty editor fits.
        (_pad_prompt_offer(), _pad_prompt_frame("")),
        (_pad_prompt_offer(SMALL_TERMINAL_LARGE_PATH),
         _pad_prompt_frame(SMALL_TERMINAL_LARGE_PATH)),
        _empty_frame((EDITOR_ROW, EDITOR_COL, SMALL_TERMINAL_LARGE_LINE)),
        _empty_frame((PROMPT_ROW, 1, "Open: ")),
        _empty_frame((PROMPT_ROW, 1, f"Open: {styled_text.EXAMPLE_PATH}")),
        # example.f is loading, still as CELL.
        _empty_frame((EDITOR_ROW, EDITOR_COL, styled_text.EXAMPLE_LINE)),
        example,
    )
    results = _run(journey, steps)
    assert [(result.milestone, sent) for result, sent in results] == [
        ("small-terminal-pad-rich", [("send_key", "ctrl+o")]),
        (None, []),
        ("small-terminal-prompt-shown-rich", [("send_text", SMALL_TERMINAL_LARGE_PATH)]),
        ("small-terminal-large-path-typed", [("send_key", "enter")]),
        ("small-terminal-large-file-shown-as-cell", [("send_key", "ctrl+o")]),
        ("small-terminal-prompt-shown-again", [("send_text", styled_text.EXAMPLE_PATH)]),
        ("small-terminal-example-path-typed", [("send_key", "enter")]),
        (None, []),
        ("small-terminal-rich-again", []),
    ]
    assert results[-1][0].complete
    assert journey.final_cell_markers == ("[1:Akashic Pad*]", styled_text.EXAMPLE_LINE)


def test_small_terminal_refuses_a_screen_that_fit_or_a_plain_start() -> None:
    def sender(*_args):
        raise AssertionError("no input may be sent")

    def journey_at(stage: int) -> SmallTerminalJourney:
        journey = SmallTerminalJourney(PAD_READY)
        journey._lineage = journey._offer_lineage(_cell_offer(1, ()), 9)
        journey.stage = stage
        return journey

    # The start must be rich, even when CELL shows all the ready markers.
    offer, empty = _empty_frame((0, 1, "File  Edit  Selection"), (2, 1, "Untitled"))
    with pytest.raises(PhysicalDesktopAcceptanceError, match="not shown rich"):
        journey_at(SmallTerminalJourney.READY).after_present(offer, 9, empty, sender)
    # The prompt over Pad's empty editor shown as CELL did not fit.
    offer, empty = _empty_frame((81, 1, "Open: "))
    with pytest.raises(PhysicalDesktopAcceptanceError, match="did not fit"):
        journey_at(SmallTerminalJourney.PROMPT).after_present(offer, 9, empty, sender)
    # A large file shown rich means the terminal held it.
    large = _pad_frame(SMALL_TERMINAL_LARGE_LINE, (1, 0))
    with pytest.raises(PhysicalDesktopAcceptanceError, match="fit the small terminal"):
        journey_at(SmallTerminalJourney.LARGE).after_present(
            _cell_offer(1, ((EDITOR_ROW, EDITOR_COL, SMALL_TERMINAL_LARGE_LINE),)),
            9, large, sender)


def test_frames_of_desk_with_one_applet_may_lack_a_menu_bar() -> None:
    # A frame of residual glyphs alone, as while a painted overlay, such as
    # the Agent's review, withholds the only applet's menu.
    offer = _offer("xxxxx\nyyyyy")
    region = offer.retained.regions[0]
    draws = tuple(draw for draw in region.draws if not isinstance(draw, MenuBarDraw))
    offer = replace(
        offer,
        retained=replace(offer.retained, regions=(replace(region, draws=draws),)),
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="no semantic menu bar"):
        acceptance_runner.reconstruct_retained_screen(offer)
    projection = acceptance_runner.reconstruct_retained_screen(
        offer, require_menu_bar=False
    )
    assert projection.menu_bar_count == 0
    assert acceptance_runner.DesktopAcceptanceJourney.requires_menu_bar
    assert not PadAloneJourney.requires_menu_bar
    assert not DaybookAloneJourney.requires_menu_bar


def test_daybook_alone_requires_the_notice_in_rich_and_cell() -> None:
    entry = mixed_text.DAYBOOK_ENTRY
    checked = _cell_offer(1, ((10, 28, "[x] " + mixed_text.visual(entry)),))
    journey = applet_journey("daybook", DAYBOOK_READY)
    journey.stage = DaybookAloneJourney.NOTICE_WAIT
    journey._lineage = journey._offer_lineage(checked, 9)

    def sender(*_):
        raise AssertionError("waiting for the notice sends nothing")

    # Only CELL shows the notice: the rich frame lacks it, so wait.
    offer = replace(_notice_offer(DAYBOOK_REMINDER_NOTICE), offer_id=1)
    frame = _daybook_frame(agenda=entry, checked=True)
    assert not journey.after_present(offer, 9, frame, sender).complete
    assert DAYBOOK_REMINDER_NOTICE in journey.waiting
    # The rich frame shows it but CELL does not.
    offer = replace(checked, offer_id=2)
    frame = _daybook_frame(agenda=entry, checked=True, notice=True)
    with pytest.raises(PhysicalDesktopAcceptanceError, match="CELL does not show"):
        journey.after_present(offer, 9, frame, sender)
    # A reminder is neutral; a notice of another meaning, modal, or off the
    # bottom row is not the reminder's.
    for notice, message in (
        (_notice(DAYBOOK_REMINDER_NOTICE, StatusSeverity.WARNING), "WARNING, not NEUTRAL"),
        (replace(_notice(DAYBOOK_REMINDER_NOTICE), modal=True), "not a plain notice"),
        (replace(_notice(DAYBOOK_REMINDER_NOTICE), top=ROWS - 2, bottom=ROWS - 1),
         "not on the bottom row"),
    ):
        offer = replace(_notice_offer(DAYBOOK_REMINDER_NOTICE), offer_id=3)
        frame = _noticed(_daybook_frame(agenda=entry, checked=True), notice)
        with pytest.raises(PhysicalDesktopAcceptanceError, match=message):
            journey.after_present(offer, 9, frame, sender)


def test_a_run_in_safe_mode_finds_its_notice_as_a_warning_in_rich_and_cell() -> None:
    frame = _pad_frame("", (1, 0))
    boot = SAFE_MODE_NOTICES["boot"]
    offer = _notice_offer(boot)
    assert not _shows_safe_mode_notice(offer, frame)
    shown = _noticed(frame, _notice(boot, StatusSeverity.WARNING))
    assert _shows_safe_mode_notice(offer, shown)
    with pytest.raises(PhysicalDesktopAcceptanceError, match="CELL does not show"):
        _shows_safe_mode_notice(_cell_offer(1, ()), shown)
    neutral = _noticed(frame, _notice(boot))
    with pytest.raises(PhysicalDesktopAcceptanceError, match="NEUTRAL, not WARNING"):
        _shows_safe_mode_notice(offer, neutral)
    # Safe mode the system settings ask for has its own notice; the boot
    # option's does not stand for it.
    config = SAFE_MODE_NOTICES["config"]
    assert not _shows_safe_mode_notice(offer, shown, "config")
    assert _shows_safe_mode_notice(
        _notice_offer(config),
        _noticed(frame, _notice(config, StatusSeverity.WARNING)),
        "config",
    )


def test_a_physical_run_ends_in_the_safe_mode_it_asked_for(tmp_path) -> None:
    """The launchers require the guest to report safe mode for the reason
    the run asked, or off when it asked for none: a normal run that ends in
    safe mode met an anomaly, or settings that ask for it."""

    evidence = tmp_path / "evidence"
    evidence.mkdir()
    (evidence / "final-guest-diagnostics.json").write_text(
        json.dumps({"check_mode": {"safe_mode": "config"}})
    )
    assert physical_desktop_acceptance.safe_mode_reason(tmp_path) == "config"
    mismatch = physical_desktop_acceptance.safe_mode_mismatch
    for reason in (None, "boot", "config"):
        assert mismatch(reason, reason) is None
    assert mismatch("anomaly", None) == (
        "not asked for, but the guest reported it on (anomaly)"
    )
    assert mismatch("config", None) == (
        "not asked for, but the guest reported it on (config)"
    )
    assert mismatch(None, "config") == (
        "asked for (config), but the guest did not report it"
    )
    assert mismatch("boot", "config") == (
        "asked for (config), but the guest reported it for boot"
    )


FEXP_READY = ("Details", "Tools")


def _fexp_tree(expanded: bool):
    """File Explorer's folder tree: its root, and one folder once expanded."""

    root = SimpleNamespace(item_key=1, parent_key=0, state=ItemState.EXPANDABLE
                           | (ItemState.EXPANDED if expanded else ItemState(0)))
    folder = SimpleNamespace(item_key=2, parent_key=1, state=ItemState.EXPANDABLE)
    return SimpleNamespace(content=SimpleNamespace(items=(root, folder) if expanded else (root,)),
                           value=lambda key: f"item:{key}")


def _upload_status(begin=0, chunk=0, commit=0, abort=0, present=0) -> dict:
    """A status poll's frame counters for an upload beside the screen."""

    return {"rich_terminal": {"frames_by_type": {
        "0x1000": begin, "0x1001": chunk, "0x1002": commit, "0x000C": abort,
        "0x2001": present,
    }}}


class _UploadProbe:
    """Drive File Explorer's paced-link check through its first preview."""

    def __init__(self, monkeypatch):
        self.journey = FexpAloneJourney(FEXP_READY, paced_link=True)
        self.journey.stage = self.journey.PICTURE_PREVIEWED
        self.tree = _fexp_tree(False)
        self.sent = []
        self.offers = 0
        monkeypatch.setattr(FexpAloneJourney, "_tree",
                            staticmethod(lambda projection: self.tree))

    def frame(self, *, pictures=(), **counts):
        self.journey.observe_status(_upload_status(**counts))
        self.offers += 1

        def sender(method, value, offer, generation):
            self.sent.append((method, value))
            return "progress"

        return self.journey._probe_upload(
            SimpleNamespace(offer_id=self.offers, scope=None), 9, None, sender,
            list(pictures))


def test_fexp_on_a_paced_link_answers_input_while_its_picture_uploads(monkeypatch) -> None:
    probe = _UploadProbe(monkeypatch)
    journey = probe.journey
    # The picture is being prepared; nothing goes until its chunks do.  The
    # screen may not change meanwhile, so the runner shows the journey the
    # frame on screen after each status poll.
    assert journey.acts_between_frames
    assert probe.frame(present=40) == JourneyProgress()
    assert probe.frame(begin=1, present=40) == JourneyProgress()
    assert probe.sent == []
    assert probe.frame(begin=1, chunk=3, present=41).milestone == (
        "fexp-input-sent-during-upload")
    assert probe.sent == [("item_expand", "item:1")]
    assert not journey.acts_between_frames
    # A frame before the answer, then the answer while chunks still go.
    assert probe.frame(begin=1, chunk=6, present=42) == JourneyProgress()
    probe.tree = _fexp_tree(True)
    assert probe.frame(begin=1, chunk=9, present=43).milestone == (
        "fexp-input-answered-during-upload")
    assert journey.frame_barrier == probe.offers
    assert probe.frame(begin=1, chunk=12, present=43) == JourneyProgress()
    assert probe.frame(begin=1, chunk=20, commit=1, present=45,
                       pictures=("sunset",)).milestone == "fexp-picture-shown-after-input"
    assert probe.sent[-1] == ("item_collapse", "item:1")
    assert probe.frame(begin=1, chunk=20, commit=1, present=45,
                       pictures=("sunset",)) == JourneyProgress()
    probe.tree = _fexp_tree(False)
    assert probe.frame(begin=1, chunk=20, commit=1, present=46, pictures=("sunset",)) is None
    assert journey.evidence == {"paced_upload": {
        "sent": dict(resource_begin=1, resource_chunk=3, resource_commit=0,
                     resource_abort=0, present_commit=41),
        "answered": dict(resource_begin=1, resource_chunk=9, resource_commit=0,
                         resource_abort=0, present_commit=43),
        "shown": dict(resource_begin=1, resource_chunk=20, resource_commit=1,
                      resource_abort=0, present_commit=45),
    }}


@pytest.mark.parametrize(("answer", "pictures", "message"), (
    (dict(chunk=20, commit=1, present=45), (), "arrived before the frame answering"),
    (dict(chunk=9, present=43), ("sunset",), "arrived before the frame answering"),
    (dict(chunk=9, abort=1, present=43), (), "upload stopped"),
    (dict(chunk=9, present=41), (), "committed no frame"),
))
def test_fexp_on_a_paced_link_refuses_an_answer_that_waited(
    monkeypatch, answer, pictures, message
) -> None:
    probe = _UploadProbe(monkeypatch)
    probe.frame(begin=1, chunk=3, present=41)
    probe.tree = _fexp_tree(True)
    with pytest.raises(PhysicalDesktopAcceptanceError, match=message):
        probe.frame(begin=1, pictures=pictures, **answer)


def test_fexp_on_a_paced_link_needs_the_upload_to_outlast_the_input(monkeypatch) -> None:
    probe = _UploadProbe(monkeypatch)
    with pytest.raises(PhysicalDesktopAcceptanceError, match="too fast"):
        probe.frame(begin=1, chunk=20, commit=1, present=45, pictures=("sunset",))
    probe = _UploadProbe(monkeypatch)
    probe.frame(begin=1, chunk=3, present=41)
    probe.tree = _fexp_tree(True)
    probe.frame(begin=1, chunk=9, present=43)
    with pytest.raises(PhysicalDesktopAcceptanceError, match="no chunk"):
        probe.frame(begin=1, chunk=9, commit=1, present=45, pictures=("sunset",))


def test_only_a_paced_link_checks_an_upload() -> None:
    plain = applet_journey("fexp", FEXP_READY)
    assert plain._probe is None and plain.evidence is None
    plain.stage = plain.PICTURE_PREVIEWED
    assert not plain.acts_between_frames
    paced = applet_journey("fexp", FEXP_READY, paced_link=True)
    assert paced._probe == "pending" and paced.evidence == {"paced_upload": {}}
    # The other journeys run unchanged on a paced link.
    assert applet_journey("pad", PAD_READY, paced_link=True).evidence is None


def _photo_frame(width, height, *, resource=7):
    """A frame offer carrying one picture resource of WIDTH by HEIGHT."""

    manifest = SimpleNamespace(owner_id=1, owner_generation=2, resource_id=resource,
                               width=width, height=height, byte_length=width * height * 4)
    return SimpleNamespace(retained=SimpleNamespace(resources=(manifest,)))


# File Explorer's preview at its largest: 195 by 78 cells of 11 by 21 pixels.
_PHOTO_SHOWN = SimpleNamespace(left=85, top=3, right=280, bottom=81, owner_id=1,
                               owner_generation=2, resource_id=7)


def test_the_photo_check_needs_the_photo_itself() -> None:
    """The terminal decodes QOI, so it holds the whole photo, decoded from
    the file, and fits it into the preview itself."""

    assert (FEXP_PHOTO, FEXP_PHOTO_SIZE) == (
        akashic_tui.SAMPLE_PHOTO_NAME, akashic_tui.SAMPLE_PHOTO_SIZE)
    width, height = FEXP_PHOTO_SIZE
    assert FEXP_PHOTO_FACTS == f"QOI, {width} \u00d7 {height}"
    journey = PhotoJourney(("Details", "Tools"))
    with pytest.raises(PhysicalDesktopAcceptanceError, match="cell size"):
        journey._require_photo_itself(_photo_frame(2160, 1620), _PHOTO_SHOWN)
    journey.cell_pixels = (11, 21)
    journey._require_photo_itself(_photo_frame(2160, 1620), _PHOTO_SHOWN)
    assert journey.evidence == {"photo": {
        "photo_pixels": [2160, 1620], "area_cells": [195, 78], "cell_pixels": [11, 21],
        "area_pixels": [2145, 1638], "held_pixels": [2160, 1620],
        "held_bytes": 2160 * 1620 * 4,
    }}
    # A copy made for the area, of any size, is not the photo itself.
    for width, height in ((2145, 1609), (160, 120), (1080, 810)):
        with pytest.raises(PhysicalDesktopAcceptanceError, match="not the photo itself"):
            journey._require_photo_itself(_photo_frame(width, height), _PHOTO_SHOWN)
    with pytest.raises(PhysicalDesktopAcceptanceError, match="does not carry"):
        journey._require_photo_itself(_photo_frame(2160, 1620, resource=8), _PHOTO_SHOWN)


def test_the_damaged_check_needs_one_upload_the_terminal_answered() -> None:
    """The damaged file goes to the terminal once: one upload begun, sent and
    committed, which the terminal refused, and none after it."""

    journey = DamagedPictureJourney(FEXP_READY)
    journey.observe_status(_upload_status(begin=2, chunk=5, commit=2, present=30))
    journey._before = dict(journey._frames)
    journey.observe_status(_upload_status(begin=3, chunk=6, commit=2, present=31))
    assert journey._sent_once() is None
    journey.observe_status(_upload_status(begin=3, chunk=6, commit=3, present=32))
    assert journey._sent_once() == dict(resource_begin=1, resource_chunk=1,
                                        resource_commit=1, resource_abort=0)
    # Sent again, stopped, or answered with nothing sent: not one upload.
    for counts in (dict(begin=4, chunk=7, commit=4), dict(begin=3, chunk=6, abort=1, commit=2),
                   dict(begin=2, chunk=5, commit=3)):
        journey.observe_status(_upload_status(present=33, **counts))
        with pytest.raises(PhysicalDesktopAcceptanceError, match="not as one upload"):
            journey._sent_once()


TABLE_ID, TREE_ID = 31_000, 31_001


def _fexp_frame(selected: str = "large.txt", *, status: bool = True, rename: str | None = None,
                caret: int | None = None, anchor: int | None = None, delete: bool = False,
                goto: str | None = None, warned: bool = False, listed: str = "large.txt",
                renamed: bool = False):
    """Desk with File Explorer: its detail table listing LISTED and the
    sample picture with SELECTED selected, its folder tree, its menu bar,
    and the selected path in its status bar; with RENAME, the rename prompt
    holding it over the tile, with GOTO, the Go to prompt holding it, with
    DELETE, its delete question over the table, with WARNED, its warning that the path
    was not found, and with RENAMED, its notice that the file was
    renamed."""

    rows = {0: " File  Edit  View  Tools", ROWS - 1: "[1:File Explorer*]"}
    if status:
        rows[81] = f" /{selected}"
    frame = _screen(rows, (acceptance_runner.FEXPLORER_MENU_SIGNATURE,))
    names = (listed, acceptance_runner.FEXPLORER_PICTURE)
    items = tuple(
        ViewItem(ordinal + 1, 0, ordinal, 0,
                 ItemState.SELECTED if name == selected else ItemState(0), ItemRole.ITEM,
                 (ItemField(name), ItemField("2K"), ItemField("file")))
        for ordinal, name in enumerate(names)
    )
    table = acceptance_runner._SemanticItemViewClaim(
        ControlIdentity(1, 1, TABLE_ID), 30, 2, COLS, 60,
        ItemViewContent(1, ItemViewRole.TABLE, ItemViewFlag(0),
                        (ItemColumn(ItemColumnKind.TEXT, "Name"),
                         ItemColumn(ItemColumnKind.NUMBER, "Size"),
                         ItemColumn(ItemColumnKind.TEXT, "Type")),
                        len(items), 0, len(items), items),
    )
    root = ViewItem(1, 0, 0, 0, ItemState.EXPANDABLE, ItemRole.ITEM,
                    (ItemField(FEXP_PLACE_LABEL),))
    tree = acceptance_runner._SemanticItemViewClaim(
        ControlIdentity(1, 1, TREE_ID), 0, 2, 29, 60,
        ItemViewContent(1, ItemViewRole.TREE, ItemViewFlag(0),
                        (ItemColumn(ItemColumnKind.TEXT),), 1, 0, 1, (root,)),
    )
    frame = replace(frame, semantic_item_view_claims=(table, tree))
    if rename is not None:
        prompt = _prompt("Rename:", rename, row=81, caret=caret)
        if anchor is not None:
            prompt = replace(prompt, content=replace(prompt.content, anchor=anchor))
        frame = _held(frame, prompt)
    if goto is not None:
        frame = _held(frame, _prompt("Go to:", goto, row=81))
    if warned:
        frame = _noticed(frame, _notice("Path not found", StatusSeverity.WARNING))
    if renamed:
        frame = _noticed(frame, _notice("Renamed", StatusSeverity.NEUTRAL))
    if delete:
        # The question covers part of the detail table, which stays rich in
        # the layer beneath it, held there with none of its strings evidence
        # of what shows.
        frame = replace(frame, semantic_item_view_claims=(tree,), covered_root_claims=(table,))
        frame = _asked(frame, _question("Delete the selected item?", (
            ("Delete", ButtonFlag.DESTRUCTIVE),
            ("Cancel", ButtonFlag.DEFAULT | ButtonFlag.CANCEL),
        )))
    return frame


def test_fexp_alone_renames_through_its_prompt_and_cancels_its_delete_question() -> None:
    journey = FexpAloneJourney(FEXP_READY)
    journey.stage = FexpAloneJourney.FILE_SELECTED
    journey._lineage = journey._offer_lineage(_cell_offer(1, ()), 9)
    prompt_offer = _cell_offer(1, ((81, 1, "Rename: large.txt"),))
    question_offer = _cell_offer(1, ((32, 62, "Delete the selected item?"),))
    blank = _cell_offer(1, ())
    steps = (
        (blank, _fexp_frame()),
        (prompt_offer, _fexp_frame(status=False, rename="large.txt")),
        # The caret has not moved yet.
        (blank, _fexp_frame(status=False, rename="large.txt")),
        (blank, _fexp_frame(status=False, rename="large.txt", caret=0)),
        (blank, _fexp_frame(status=False, rename="large.txt", caret=5, anchor=0)),
        # The guest may paint between typed characters.
        (blank, _fexp_frame(status=False, rename="no.txt")),
        (blank, _fexp_frame(status=False, rename="notes.txt")),
        # Enter has not closed the prompt yet.
        (blank, _fexp_frame(status=False, rename="notes.txt")),
        # The file is renamed and selected, but the notice is not up yet.
        (blank, _fexp_frame("notes.txt", listed="notes.txt")),
        (_notice_offer("Renamed"), _fexp_frame("notes.txt", listed="notes.txt", renamed=True)),
        (question_offer, _fexp_frame("notes.txt", listed="notes.txt", delete=True)),
        # Cancel has not closed the question yet.
        (question_offer, _fexp_frame("notes.txt", listed="notes.txt", delete=True)),
        (blank, _fexp_frame("notes.txt", listed="notes.txt")),
        (blank, _fexp_frame(status=False, goto="/", listed="notes.txt")),
        # The guest may paint between typed characters.
        (blank, _fexp_frame(status=False, goto="/no-such", listed="notes.txt")),
        (blank, _fexp_frame(status=False, goto="/no-such-folder", listed="notes.txt")),
        # Enter has closed the prompt, and the warning is not up yet.
        (blank, _fexp_frame("notes.txt", listed="notes.txt")),
        (_notice_offer("Path not found"),
         _fexp_frame("notes.txt", listed="notes.txt", warned=True)),
    )
    results = _run(journey, steps)
    value = f"1,1,{PROMPT_ID},0,{{}}".format
    assert [(result.milestone, sent) for result, sent in results] == [
        ("fexp-file-selected", [("send_key", "f2")]),
        ("fexp-rename-prompt-opened", [("text_place", value(0))]),
        (None, []),
        ("fexp-rename-caret-placed", [("text_extend", value(5))]),
        ("fexp-rename-stem-selected", [("send_text", "notes")]),
        (None, []),
        ("fexp-rename-stem-replaced", [("send_key", "enter")]),
        (None, []),
        (None, []),
        ("fexp-renamed", [("send_key", "delete")]),
        ("fexp-delete-question-shown", [("activate_button", f"1,1,{PROMPT_ID + 2}")]),
        (None, []),
        ("fexp-delete-cancelled", [("send_key", "ctrl+g")]),
        ("fexp-goto-opened", [("send_text", "no-such-folder")]),
        (None, []),
        ("fexp-goto-typed", [("send_key", "enter")]),
        (None, []),
        ("fexp-goto-warned", [("item_select", f"1,1,{TABLE_ID},2")]),
    ]
    assert journey.stage == FexpAloneJourney.PICTURE_SELECTED


def test_fexp_alone_retries_its_step_after_a_warning_that_has_ended() -> None:
    """The warning lasts two seconds: input refused for backpressure is sent
    again on a later frame, once the warning has gone."""

    journey = FexpAloneJourney(FEXP_READY)
    journey.stage = FexpAloneJourney.GOTO_WARNED
    journey._lineage = journey._offer_lineage(_cell_offer(1, ()), 9)
    statuses = iter(("backpressured", "progress"))
    sent = []

    def sender(method, value, *_):
        sent.append((method, value))
        return next(statuses)

    offer = replace(_notice_offer("Path not found"), offer_id=1)
    journey.after_present(offer, 9, _fexp_frame("notes.txt", listed="notes.txt", warned=True),
                          sender)
    assert journey.stage == FexpAloneJourney.GOTO_WARNED
    offer = replace(_cell_offer(1, ()), offer_id=2)
    journey.after_present(offer, 9, _fexp_frame("notes.txt", listed="notes.txt"), sender)
    assert sent == [("item_select", f"1,1,{TABLE_ID},2")] * 2
    assert journey.stage == FexpAloneJourney.PICTURE_SELECTED


def test_fexp_alone_refuses_a_rename_that_held_the_wrong_span_or_left_the_table_active() -> None:
    def sender(*_args):
        raise AssertionError("no input may be sent")

    def journey_at(stage):
        journey = FexpAloneJourney(FEXP_READY)
        journey.stage = stage
        journey._lineage = journey._offer_lineage(_cell_offer(1, ()), 9)
        return journey

    with pytest.raises(PhysicalDesktopAcceptanceError, match="gave 'noteslarge.txt'"):
        journey_at(FexpAloneJourney.RENAME_TYPED).after_present(
            _cell_offer(1, ()), 9, _fexp_frame(status=False, rename="noteslarge.txt"), sender)
    active = replace(_fexp_frame(status=False, rename="large.txt"),
                     inactive_controls=frozenset())
    with pytest.raises(PhysicalDesktopAcceptanceError, match="beneath it active"):
        journey_at(FexpAloneJourney.RENAME_PROMPT).after_present(
            _cell_offer(1, ((81, 1, "Rename: large.txt"),)), 9, active, sender)
    # The delete question, likewise, holds the table and tree beneath it,
    # the table it covers too, which must not fall back.
    question = _cell_offer(1, ((32, 62, "Delete the selected item?"),))
    asked = _fexp_frame(delete=True)
    for frame, message in (
        (replace(asked, inactive_controls=frozenset()), "beneath it active"),
        (replace(asked, inactive_controls=asked.inactive_controls
                 - {ControlIdentity(1, 1, TABLE_ID)}), "left 1 controls beneath it active"),
        (replace(asked, covered_root_claims=()), "detail table fell back"),
    ):
        with pytest.raises(PhysicalDesktopAcceptanceError, match=message):
            journey_at(FexpAloneJourney.DELETE_ASKED).after_present(question, 9, frame, sender)


def _launcher(*, modal=True, lines=None, inactive=False, beneath=True, shell=True):
    """Desk's launcher: its dialog titled Applets around its two-column list,
    in the shell's frame, File Explorer's pane and the taskbar inactive
    beneath it, unless BENEATH leaves File Explorer's menu bar active."""

    message = "\n".join(lines or ("select an applet",
                                  "Up/Down PgUp/PgDn Home/End  Enter open  Esc close"))
    rows = message.count("\n") + 1
    content = DialogContent(1, DialogFlag(0), 0, FieldRect(2, 0, 7, 1),
                            FieldRect(1, 1, 50, rows), message=message)
    dialog = acceptance_runner._SemanticDialogClaim(
        ControlIdentity(1, 1, 50_000), 20, 10, 88, 24, "Applets",
        ControlState.VISIBLE, content, modal=modal)
    items = (ViewItem(1, 0, 0, 0, ItemState.SELECTED, ItemRole.ITEM,
                      (ItemField("File Explorer"), ItemField("running"))),)
    # A list of two columns is a table.
    view = acceptance_runner._SemanticItemViewClaim(
        ControlIdentity(1, 1, 50_001), 21, 13, 87, 23,
        ItemViewContent(1, ItemViewRole.TABLE, ItemViewFlag(0),
                        (ItemColumn(ItemColumnKind.TEXT), ItemColumn(ItemColumnKind.TEXT)),
                        len(items), 0, len(items), items))
    pane = acceptance_runner._SemanticPaneClaim(
        1, 1, 40_000, 1, 2, acceptance_runner._LogicalRectangle(0, 0, COLS, ROWS - 1),
        acceptance_runner._LogicalRectangle(0, 0, COLS, ROWS - 1), "File Explorer", True)
    bar = acceptance_runner._SemanticTaskBarClaim(
        ControlIdentity(1, 1, 30_200), ControlState.VISIBLE,
        acceptance_runner._LogicalRectangle(0, ROWS - 1, 10, ROWS), ())
    projection = _screen({ROWS - 1: "[1:File Explorer*]"},
                         (acceptance_runner.FEXPLORER_MENU_SIGNATURE,))
    held = {bar.identity} | ({projection.menu_bar_identities[0]} if beneath else set())
    projection = replace(
        projection,
        semantic_dialog_claims=(dialog,), semantic_item_view_claims=(view,),
        semantic_pane_claims=(pane,) if shell else (),
        semantic_taskbar_claims=(bar,) if shell else (),
        inactive_controls=frozenset(held | ({view.identity} if inactive else set())),
    )
    return projection, view


def test_fexp_lists_stay_rich_beneath_the_launcher() -> None:
    """File Explorer's table and tree lie in the layer beneath Desk's
    launcher, covered and inactive; a frame without them fell back."""

    projection, view = _launcher()
    # File Explorer's task keeps its selection beneath the launcher, inactive.
    task = acceptance_runner._SemanticTaskClaim(
        ControlIdentity(1, 1, 30_201), ControlKind.TASK,
        ControlState.VISIBLE | ControlState.SELECTED, 0,
        acceptance_runner._LogicalRectangle(0, ROWS - 1, 15, ROWS),
        FEXP_ALONE_FOCUS_MARKER, "")
    bar, = projection.semantic_taskbar_claims
    projection = replace(projection, semantic_taskbar_claims=(replace(bar, tasks=(task,)),),
                         inactive_controls=projection.inactive_controls | {task.identity})
    table, tree = _fexp_frame().semantic_item_view_claims
    beneath = replace(projection, covered_root_claims=(table, tree),
                      inactive_controls=projection.inactive_controls
                      | {table.identity, tree.identity})
    journey = FexpAloneJourney(FEXP_READY)
    journey.stage = FexpAloneJourney.LAUNCHER_OPENED
    journey._lineage = journey._offer_lineage(_cell_offer(1, ()), 9)
    (result, sent), = _run(journey, ((_cell_offer(1, ()), beneath),))
    assert result.milestone == "desk-launcher-opened"
    assert sent == [("item_open", view.value(view.named("File Explorer").item_key))]
    journey = FexpAloneJourney(FEXP_READY)
    journey.stage = FexpAloneJourney.LAUNCHER_OPENED
    journey._lineage = journey._offer_lineage(_cell_offer(1, ()), 9)
    with pytest.raises(PhysicalDesktopAcceptanceError, match="fell back beneath the launcher"):
        _run(journey, ((_cell_offer(1, ()), projection),))


def test_the_launcher_is_a_modal_dialog_around_its_list() -> None:
    projection, view = _launcher()
    assert _require_desk_launcher_dialog(projection, view).title == "Applets"


@pytest.mark.parametrize("kwargs,message", (
    ({"modal": False}, "not modal"),
    ({"lines": ("select an applet",)}, "launcher says"),
    ({"inactive": True}, "is inactive"),
    ({"beneath": False}, "1 controls beneath it active"),
    ({"shell": False}, "without the shell"),
))
def test_the_launcher_check_refuses_a_launcher_that_is_not_that(kwargs, message) -> None:
    projection, view = _launcher(**kwargs)
    with pytest.raises(PhysicalDesktopAcceptanceError, match=message):
        _require_desk_launcher_dialog(projection, view)


def test_agent_alone_refuses_a_long_review_that_fits_or_unlocks_early() -> None:
    """The long review must be taller than its dialog, so the wheel has
    something to scroll, and Approve once must wait for its end."""

    def sender(*_args):
        raise AssertionError("no input may be sent")

    def journey_at(stage: int) -> AgentAloneJourney:
        journey = AgentAloneJourney(("Agent",))
        journey._lineage = journey._offer_lineage(_cell_offer(1, ()), 9)
        journey.stage = stage
        return journey

    fits = _agent_review_frame(_agent_review(("AGENT",) + LONG_END))
    with pytest.raises(PhysicalDesktopAcceptanceError, match="nothing to scroll"):
        journey_at(AgentAloneJourney.LONG_REVIEW).after_present(REVIEW_OFFER, 9, fits, sender)
    early = _agent_review_frame(_agent_review(LONG_TOP + (DIALOG_MORE,)))
    with pytest.raises(PhysicalDesktopAcceptanceError, match="before the long review"):
        journey_at(AgentAloneJourney.LONG_REVIEW).after_present(REVIEW_OFFER, 9, early, sender)
    elsewhere = _agent_review_frame(_agent_review(LONG_MIDDLE + (DIALOG_MORE,), approve=False))
    with pytest.raises(PhysicalDesktopAcceptanceError, match="does not open at its reason"):
        journey_at(AgentAloneJourney.LONG_REVIEW).after_present(
            REVIEW_OFFER, 9, elsewhere, sender)


# File Explorer and Pad on the user volume.  The journeys follow the places
# the build declares (akashic_tui._user_volume_boot_lines), and the files
# they leave there name what the image ships.

def test_the_user_volume_journeys_follow_the_builds_declaration() -> None:
    tui = akashic_tui
    assert FEXP_PLACE_LABEL == tui.PLACES_BOOT_LABEL
    assert USER_VOLUME_PLACE_LABELS == tuple(
        place[2] for place in (tui.USER_VOLUME_DOCUMENTS, tui.USER_VOLUME_RECORDS,
                               tui.USER_VOLUME_ORIGIN)
    )
    assert USER_VOLUME_ORIGIN_NAME == tui.USER_VOLUME_ORIGIN[0]
    assert PAD_SHIPPED_LOCATOR == f"vfs://{tui.USER_VOLUME_ORIGIN[0]}/{PAD_SHIPPED}"
    # Each applet's own shipped configuration, which its profile ships.
    shipped = f"{FEXP_SHIPPED_FOLDER}/{FEXP_SHIPPED}"
    assert shipped in tui.PROFILES["desktop-apt1-fexp"].resources
    assert PAD_SHIPPED in tui.PROFILES["desktop-apt1-pad"].resources
    assert (tui.SOURCE_ROOT / PAD_SHIPPED).read_text().splitlines()[0] == PAD_SHIPPED_LINE
    assert FEXP_MOVED in tui.SAMPLE_FILES
    assert USER_VOLUME_FILES == {
        "fexp": {FEXP_SHIPPED: ("shipped", shipped),
                 f"{FEXP_FOLDER}/{FEXP_MOVED}": ("document", FEXP_MOVED),
                 FEXP_MOVED: None},
        "pad": {PAD_SAVED_AS: ("shipped", PAD_SHIPPED)},
    }


def test_only_file_explorer_and_pad_follow_the_user_volume() -> None:
    for name, ready in (("fexp", FEXP_READY), ("pad", PAD_READY)):
        assert applet_journey(name, ready)._place_labels == (FEXP_PLACE_LABEL,)
        journey = applet_journey(name, ready, user_volume=True)
        assert journey._place_labels == USER_VOLUME_PLACE_LABELS
    # Pad ends on the user volume once its sidebar lists the file it saved
    # in Documents.
    pad = applet_journey("pad", PAD_READY, user_volume=True)
    assert pad.final_stage == PadAloneJourney.SIDEBAR_EXPANDED
    assert pad.final_cell_markers == ("[1:Akashic Pad*]", PAD_SAVED_AS)
    assert applet_journey("pad", PAD_READY).final_stage == PadAloneJourney.LINK_FOLLOWED
    assert isinstance(applet_journey("daybook", DAYBOOK_READY, user_volume=True),
                      DaybookAloneJourney)


DOCS = (("encrypted.pdf", "1K", "file"), ("guide.md", "4K", "file"),
        ("notes.txt", "2K", "file"), ("sunset.qoi", "9K", "file"),
        (FEXP_MOVED, "50", "file"))
FOLDER_ROW = (FEXP_FOLDER, "", "dir")
SHIPPED_ROW = (FEXP_SHIPPED, "903", "file")
DOCS_FOLDER = (FOLDER_ROW,) + DOCS
DOCS_MOVED = tuple(row for row in DOCS_FOLDER if row[0] != FEXP_MOVED)
DOCS_COPIED = DOCS_MOVED + (SHIPPED_ROW,)
ORIGIN_ROWS = (("autoexec.f", "10K", "file"), ("tui", "", "dir"))
SHIPPED_ROWS = (SHIPPED_ROW, ("fexplorer.uidl", "1K", "file"))
RECORD = "practice-head-a.bin"
RECORD_ROWS = ((RECORD, "4K", "file"),)


def _listing(rows, *, status: str, selected: str | None = None, place: str = "Documents",
             labels: tuple[str, ...] = USER_VOLUME_PLACE_LABELS, prompt=None, notice=None):
    """Desk with File Explorer: its table listing ROWS, each (name, size,
    type), SELECTED's selected; its folder tree, the rows of LABELS with
    PLACE's selected; STATUS in its status bar; PROMPT, a prompt held over
    it; and NOTICE, its notice."""

    frame = _screen({0: " File  Edit  View  Tools", 81: f" {status}",
                     ROWS - 1: "[1:File Explorer*]"},
                    (acceptance_runner.FEXPLORER_MENU_SIGNATURE,))
    items = tuple(
        ViewItem(ordinal + 1, 0, ordinal, 0,
                 ItemState.SELECTED if name == selected else ItemState(0), ItemRole.ITEM,
                 (ItemField(name), ItemField(size), ItemField(kind)))
        for ordinal, (name, size, kind) in enumerate(rows)
    )
    table = acceptance_runner._SemanticItemViewClaim(
        ControlIdentity(1, 1, TABLE_ID), 30, 2, COLS, 60,
        ItemViewContent(1, ItemViewRole.TABLE, ItemViewFlag(0),
                        (ItemColumn(ItemColumnKind.TEXT, "Name"),
                         ItemColumn(ItemColumnKind.NUMBER, "Size"),
                         ItemColumn(ItemColumnKind.TEXT, "Type")),
                        len(items), 0, len(items), items),
    )
    tree = _tree_claim(TREE_ID, _places_tree(labels, selected=place))
    frame = replace(frame, semantic_item_view_claims=(table, tree))
    if prompt is not None:
        frame = _held(frame, prompt)
    if notice is not None:
        frame = _noticed(frame, notice)
    return frame


def _row(rows, name: str) -> str:
    """The value of an input naming NAME's row of a listing of ROWS."""

    return f"1,1,{TABLE_ID},{[row[0] for row in rows].index(name) + 1}"


def _place(label: str) -> str:
    """The value of an input naming the tree's row of the place LABEL."""

    return f"1,1,{TREE_ID},{USER_VOLUME_PLACE_LABELS.index(label) + 1}"


def _cells(*placements):
    return _cell_offer(1, tuple(placements))


def _notice_cells(message: str):
    return (ROWS - 1, (COLS - len(message) - 4) // 2 + 2, message)


def _fexp_at(stage: int, *, user_volume: bool = True) -> FexpAloneJourney:
    journey = FexpAloneJourney(FEXP_READY, user_volume=user_volume)
    journey.stage = stage
    journey._lineage = journey._offer_lineage(_cell_offer(1, ()), 9)
    return journey


def test_fexp_on_the_user_volume_works_across_its_places() -> None:
    """From the last preview's Details tab to the folder it opens: a folder
    made and a document moved into it, a shipped file copied from the
    origin, a paste into the origin and a cut from the records place
    refused, each with its notice."""

    blank = _cells()
    warning = StatusSeverity.WARNING
    origin, records = USER_VOLUME_PLACE_LABELS[2], USER_VOLUME_PLACE_LABELS[1]
    shipped_folder = f"{origin}/{FEXP_SHIPPED_FOLDER}"
    steps = (
        (blank, _listing(DOCS, status="Documents/sunset.qoi", selected="sunset.qoi")),
        (_cells((81, 1, "New folder: ")),
         _listing(DOCS, status="", prompt=_prompt(FEXP_FOLDER_LABEL, "", row=81))),
        # The guest may paint between typed characters.
        (blank, _listing(DOCS, status="", prompt=_prompt(FEXP_FOLDER_LABEL, "dra", row=81))),
        (blank, _listing(DOCS, status="", prompt=_prompt(FEXP_FOLDER_LABEL, FEXP_FOLDER,
                                                         row=81))),
        # The folder stands, and its notice is not up yet.
        (blank, _listing(DOCS_FOLDER, status="Documents/drafts", selected=FEXP_FOLDER)),
        (_cells(_notice_cells(FEXP_FOLDER_NOTICE)),
         _listing(DOCS_FOLDER, status="Documents/drafts", selected=FEXP_FOLDER,
                  notice=_notice(FEXP_FOLDER_NOTICE))),
        (blank, _listing(DOCS_FOLDER, status=f"Documents/{FEXP_MOVED}", selected=FEXP_MOVED)),
        (_cells(_notice_cells(FEXP_CUT_NOTICE)),
         _listing(DOCS_FOLDER, status=f"Documents/{FEXP_MOVED}", selected=FEXP_MOVED,
                  notice=_notice(FEXP_CUT_NOTICE))),
        (blank, _listing(DOCS_FOLDER, status="Documents/drafts", selected=FEXP_FOLDER)),
        (_cells(_notice_cells(FEXP_PASTED_NOTICE)),
         _listing(DOCS_MOVED, status="Documents/drafts", selected=FEXP_FOLDER,
                  notice=_notice(FEXP_PASTED_NOTICE))),
        (blank, _listing(((FEXP_MOVED, "50", "file"),), status="Documents/drafts")),
        (blank, _listing(ORIGIN_ROWS, status=f"{origin}/", place=origin)),
        (blank, _listing(ORIGIN_ROWS, status="", place=origin,
                         prompt=_prompt("Go to:", "/", row=81))),
        (blank, _listing(ORIGIN_ROWS, status="", place=origin,
                         prompt=_prompt("Go to:", "/" + FEXP_SHIPPED_FOLDER, row=81))),
        (blank, _listing(SHIPPED_ROWS, status=shipped_folder, place=origin)),
        (blank, _listing(SHIPPED_ROWS, status=f"{shipped_folder}/{FEXP_SHIPPED}",
                         selected=FEXP_SHIPPED, place=origin)),
        (_cells(_notice_cells(FEXP_COPIED_NOTICE)),
         _listing(SHIPPED_ROWS, status=f"{shipped_folder}/{FEXP_SHIPPED}",
                  selected=FEXP_SHIPPED, place=origin, notice=_notice(FEXP_COPIED_NOTICE))),
        (blank, _listing(DOCS_MOVED, status="Documents/")),
        (_cells(_notice_cells(FEXP_PASTED_NOTICE), (5, 31, FEXP_SHIPPED)),
         _listing(DOCS_COPIED, status="Documents/", notice=_notice(FEXP_PASTED_NOTICE))),
        (blank, _listing(ORIGIN_ROWS, status=f"{origin}/", place=origin)),
        (_cells(_notice_cells(FEXP_READ_ONLY_NOTICE)),
         _listing(ORIGIN_ROWS, status=f"{origin}/", place=origin,
                  notice=_notice(FEXP_READ_ONLY_NOTICE, warning))),
        (blank, _listing(RECORD_ROWS, status=f"{records}/", place=records)),
        (blank, _listing(RECORD_ROWS, status=f"{records}/{RECORD}", selected=RECORD,
                         place=records)),
        (_cells(_notice_cells(FEXP_CUT_NOTICE)),
         _listing(RECORD_ROWS, status=f"{records}/{RECORD}", selected=RECORD,
                  place=records, notice=_notice(FEXP_CUT_NOTICE))),
        (blank, _listing(DOCS_COPIED, status="Documents/")),
        (_cells(_notice_cells(FEXP_READ_ONLY_SOURCE_NOTICE)),
         _listing(DOCS_COPIED, status="Documents/",
                  notice=_notice(FEXP_READ_ONLY_SOURCE_NOTICE, warning))),
        (blank, _listing(RECORD_ROWS, status=f"{records}/", place=records)),
        (blank, _listing(DOCS_COPIED, status="Documents/")),
    )
    journey = _fexp_at(FexpAloneJourney.DETAILS_SHOWN)
    results = _run(journey, steps)
    assert [(result.milestone, sent) for result, sent in results] == [
        ("fexp-details-last", [("send_key", "ctrl+shift+n")]),
        ("fexp-folder-prompt-opened", [("send_text", FEXP_FOLDER)]),
        (None, []),
        ("fexp-folder-named", [("send_key", "enter")]),
        (None, []),
        ("fexp-folder-made", [("item_select", _row(DOCS_FOLDER, FEXP_MOVED))]),
        ("fexp-move-selected", [("send_key", "ctrl+x")]),
        ("fexp-move-cut", [("item_select", _row(DOCS_FOLDER, FEXP_FOLDER))]),
        ("fexp-folder-targeted", [("send_key", "ctrl+v")]),
        ("fexp-moved", [("item_open", _row(DOCS_MOVED, FEXP_FOLDER))]),
        ("fexp-moved-into-folder", [("item_select", _place(origin))]),
        ("fexp-origin-listed", [("send_key", "ctrl+g")]),
        ("fexp-origin-goto-opened", [("send_text", FEXP_SHIPPED_FOLDER)]),
        ("fexp-origin-goto-typed", [("send_key", "enter")]),
        ("fexp-shipped-listed", [("item_select", _row(SHIPPED_ROWS, FEXP_SHIPPED))]),
        ("fexp-shipped-selected", [("send_key", "ctrl+c")]),
        ("fexp-shipped-copied", [("item_select", _place("Documents"))]),
        ("fexp-documents-targeted", [("send_key", "ctrl+v")]),
        ("fexp-shipped-pasted", [("item_select", _place(origin))]),
        ("fexp-origin-targeted", [("send_key", "ctrl+v")]),
        ("fexp-origin-paste-refused", [("item_select", _place(records))]),
        ("fexp-records-listed", [("item_select", _row(RECORD_ROWS, RECORD))]),
        ("fexp-record-selected", [("send_key", "ctrl+x")]),
        ("fexp-record-cut", [("item_select", _place("Documents"))]),
        ("fexp-record-targeted", [("send_key", "ctrl+v")]),
        ("fexp-record-paste-refused", [("item_select", _place(records))]),
        ("fexp-record-kept", [("item_select", _place("Documents"))]),
        ("fexp-documents-relisted", [("item_open", _row(DOCS_COPIED, FEXP_FOLDER))]),
    ]
    assert journey.stage == FexpAloneJourney.DIRECTORY_OPENED
    assert journey._directory == FEXP_FOLDER


def test_fexp_in_the_linked_build_opens_a_directory_after_its_previews() -> None:
    journey = _fexp_at(FexpAloneJourney.DETAILS_SHOWN, user_volume=False)
    rows = (("tui", "", "dir"),) + DOCS
    (result, sent), = _run(journey, ((_cells(), _listing(
        rows, status="/sunset.qoi", selected="sunset.qoi", place=FEXP_PLACE_LABEL,
        labels=(FEXP_PLACE_LABEL,))),))
    assert (result.milestone, sent) == ("fexp-details-last", [("item_open", _row(rows, "tui"))])
    assert journey.stage == FexpAloneJourney.DIRECTORY_OPENED


def test_fexp_requires_the_places_of_its_build_in_order() -> None:
    def sender(*_args):
        raise AssertionError("no input may be sent")

    frame = _listing(DOCS, status="Documents/sunset.qoi", selected="sunset.qoi")
    for labels, user_volume in (
        ((FEXP_PLACE_LABEL,), True),
        (("Records", "Documents", "System"), True),
        (USER_VOLUME_PLACE_LABELS, False),
    ):
        listed = _listing(DOCS, status="/sunset.qoi", selected="sunset.qoi",
                          place=labels[0], labels=labels)
        with pytest.raises(PhysicalDesktopAcceptanceError, match="lists the places"):
            _fexp_at(FexpAloneJourney.DETAILS_SHOWN, user_volume=user_volume).after_present(
                _cells(), 9, listed, sender)
    # A place's row that cannot open is no place.
    tree = frame.semantic_item_view_claims[1]
    items = (replace(tree.content.items[0], state=ItemState(0)),) + tree.content.items[1:]
    closed = replace(frame, semantic_item_view_claims=(
        frame.semantic_item_view_claims[0],
        replace(tree, content=replace(tree.content, items=items))))
    with pytest.raises(PhysicalDesktopAcceptanceError, match="lists the places"):
        _fexp_at(FexpAloneJourney.DETAILS_SHOWN).after_present(_cells(), 9, closed, sender)


def test_fexp_on_the_user_volume_refuses_what_its_places_do_not_allow() -> None:
    def sender(*_args):
        raise AssertionError("no input may be sent")

    origin, records = USER_VOLUME_PLACE_LABELS[2], USER_VOLUME_PLACE_LABELS[1]
    pasted = _cells(_notice_cells(FEXP_PASTED_NOTICE), (5, 31, FEXP_SHIPPED))
    # The copy shows another size than its source did.
    journey = _fexp_at(FexpAloneJourney.COPY_PASTED)
    journey._shipped_size = "903"
    resized = tuple((name, "1K", kind) if name == FEXP_SHIPPED else (name, size, kind)
                    for name, size, kind in DOCS_COPIED)
    with pytest.raises(PhysicalDesktopAcceptanceError, match="shows \\('1K', 'file'\\)"):
        journey.after_present(pasted, 9, _listing(resized, status="Documents/",
                                                  notice=_notice(FEXP_PASTED_NOTICE)), sender)
    # A refusal is a warning.
    journey = _fexp_at(FexpAloneJourney.ORIGIN_REFUSED)
    with pytest.raises(PhysicalDesktopAcceptanceError, match="NEUTRAL, not WARNING"):
        journey.after_present(
            _cells(_notice_cells(FEXP_READ_ONLY_NOTICE)), 9,
            _listing(ORIGIN_ROWS, status=f"{origin}/", place=origin,
                     notice=_notice(FEXP_READ_ONLY_NOTICE)), sender)
    # The refused cut took the record away, or moved it into Documents.
    journey = _fexp_at(FexpAloneJourney.RECORDS_KEPT)
    journey._cut_file = RECORD
    with pytest.raises(PhysicalDesktopAcceptanceError, match="refused cut took"):
        journey.after_present(_cells(), 9, _listing((), status=f"{records}/", place=records),
                              sender)
    journey = _fexp_at(FexpAloneJourney.DOCUMENTS_RELISTED)
    journey._cut_file = RECORD
    with pytest.raises(PhysicalDesktopAcceptanceError, match=f"lists {RECORD}"):
        journey.after_present(_cells(), 9, _listing(DOCS_COPIED + RECORD_ROWS,
                                                    status="Documents/"), sender)
    # A folder File Explorer made a file.
    journey = _fexp_at(FexpAloneJourney.FOLDER_MADE)
    filed = ((FEXP_FOLDER, "0", "file"),) + DOCS
    with pytest.raises(PhysicalDesktopAcceptanceError, match="not a folder"):
        journey.after_present(_cells(), 9, _listing(filed, status="Documents/drafts",
                                                    selected=FEXP_FOLDER), sender)


def _pad_documents_open(frame, *children: str):
    """FRAME with Pad's sidebar showing the user volume's places, Documents
    open with CHILDREN listed under it."""

    items = []
    for index, label in enumerate(USER_VOLUME_PLACE_LABELS):
        opened = index == 0
        items.append(ViewItem(index + 1, 0, len(items), 0,
                              ItemState.EXPANDABLE
                              | (ItemState.EXPANDED if opened else ItemState(0)),
                              ItemRole.ITEM, (ItemField(label),)))
        if opened:
            for offset, child in enumerate(children):
                items.append(ViewItem(100 + offset, 1, len(items), 1, ItemState(0),
                                      ItemRole.ITEM, (ItemField(child),)))
    sidebar = _tree_claim(PAD_SIDEBAR_ID, tuple(items), (0, 3, 40, 60))
    return replace(frame, semantic_item_view_claims=(sidebar,))


def _pad_shipped_frame(*, prompt=None, notice=None, status="/" + PAD_SHIPPED):
    """Pad on the user volume showing pad.toml, with PROMPT held over it."""

    frame = _pad_frame("", (1, 0), lines=(PAD_SHIPPED_LINE, ""),
                       places=USER_VOLUME_PLACE_LABELS, status=status)
    if prompt is not None:
        frame = _held(frame, prompt)
    if notice is not None:
        frame = _noticed(frame, notice)
    return frame


def test_pad_on_the_user_volume_saves_a_read_only_file_into_documents() -> None:
    blank = _cells()
    example = _pad_frame("", (3, 0), lines=(styled_text.EXAMPLE_LINE, "9 SQUARE .", ""),
                         style_runs=_keyed(1, styled_text.EXAMPLE_LINE_RUNS),
                         places=USER_VOLUME_PLACE_LABELS)
    path = "/" + PAD_SHIPPED
    saved = "/" + PAD_SAVED_AS
    steps = (
        (_pad_offer(styled_text.EXAMPLE_LINE), example),
        (_pad_prompt_offer(), _held(example, _prompt("Open:", "", row=81))),
        (blank, _held(example, _prompt("Open:", PAD_SHIPPED_LOCATOR, row=81))),
        # Enter has not closed the prompt yet, then pad.toml shows.
        (blank, _held(example, _prompt("Open:", PAD_SHIPPED_LOCATOR, row=81))),
        (_pad_offer(PAD_SHIPPED_LINE), _pad_shipped_frame()),
        # The warning is not up yet.
        (blank, _pad_shipped_frame()),
        (_cells(_notice_cells(PAD_READ_ONLY_NOTICE)),
         _pad_shipped_frame(notice=_notice(PAD_READ_ONLY_NOTICE, StatusSeverity.WARNING))),
        (_cells((81, 1, "Save as: " + path)),
         _pad_shipped_frame(prompt=_prompt("Save as:", path, row=81, caret=len(path)))),
        (blank, _pad_shipped_frame(prompt=_prompt("Save as:", path, row=81, caret=0))),
        (blank, _pad_shipped_frame(prompt=replace(
            _prompt("Save as:", path, row=81, caret=len(path)),
            content=replace(_prompt("Save as:", path, row=81).content, anchor=0)))),
        # The guest may paint between typed characters.
        (blank, _pad_shipped_frame(prompt=_prompt("Save as:", PAD_SAVED_AS[:3], row=81))),
        (blank, _pad_shipped_frame(prompt=_prompt("Save as:", PAD_SAVED_AS, row=81))),
        # Saved, and the notice is not up yet.
        (_cells((81, 1, saved)), _pad_shipped_frame(status=saved)),
        (_cells(_notice_cells(PAD_SAVED_NOTICE), (81, 1, saved)),
         _pad_shipped_frame(status=saved, notice=_notice(PAD_SAVED_NOTICE))),
        # A frame the guest painted before it read the EXPAND, then
        # Documents open, listing the saved file.
        (_cells((81, 1, saved)), _pad_shipped_frame(status=saved)),
        (_cells((81, 1, saved)),
         _pad_documents_open(_pad_shipped_frame(status=saved), "welcome.txt", PAD_SAVED_AS)),
    )
    journey = PadAloneJourney(PAD_READY, user_volume=True)
    journey.stage = PadAloneJourney.LINK_FOLLOWED
    journey._lineage = journey._offer_lineage(_cell_offer(1, ()), 9)
    journey._editor_bounds = (0, 3, 229, 60)
    results = _run(journey, steps)
    value = f"1,1,{PROMPT_ID},0,{{}}".format
    assert [(result.milestone, sent) for result, sent in results] == [
        ("pad-link-followed-to-forth", [("send_key", "ctrl+o")]),
        ("pad-shipped-prompt-shown", [("send_text", PAD_SHIPPED_LOCATOR)]),
        ("pad-shipped-locator-typed", [("send_key", "enter")]),
        (None, []),
        ("pad-shipped-opened", [("send_key", "ctrl+s")]),
        (None, []),
        ("pad-shipped-save-refused", [("send_key", "ctrl+shift+s")]),
        ("pad-save-as-prompt-shown", [("text_place", value(0))]),
        ("pad-save-as-caret-placed", [("text_extend", value(len(path)))]),
        ("pad-save-as-path-selected", [("send_text", PAD_SAVED_AS)]),
        (None, []),
        ("pad-save-as-name-typed", [("send_key", "enter")]),
        (None, []),
        ("pad-saved-as", [("item_expand", f"1,1,{PAD_SIDEBAR_ID},1")]),
        (None, []),
        ("pad-sidebar-lists-saved", []),
    ]
    assert results[-1][0].complete


def test_pad_lists_the_places_of_its_build_in_its_sidebar() -> None:
    def sender(*_args):
        return "progress"

    linked = _pad_frame("", (1, 0))
    shipping = _pad_frame("", (1, 0), places=USER_VOLUME_PLACE_LABELS)
    for frame, user_volume in ((linked, True), (shipping, False)):
        journey = PadAloneJourney(PAD_READY, user_volume=user_volume)
        journey._lineage = journey._offer_lineage(_cell_offer(1, ()), 9)
        with pytest.raises(PhysicalDesktopAcceptanceError, match="Pad's tree lists the places"):
            journey.after_present(_cell_offer(1, ()), 9, frame, sender)
    journey = PadAloneJourney(PAD_READY, user_volume=True)
    journey._lineage = journey._offer_lineage(_cell_offer(1, ()), 9)
    assert journey.after_present(_cell_offer(1, ()), 9, shipping, sender).milestone == (
        "pad-ready")


def test_pad_on_the_user_volume_refuses_a_save_that_stood_or_left_its_mark() -> None:
    def sender(*_args):
        raise AssertionError("no input may be sent")

    def journey_at(stage):
        journey = PadAloneJourney(PAD_READY, user_volume=True)
        journey.stage = stage
        journey._lineage = journey._offer_lineage(_cell_offer(1, ()), 9)
        journey._editor_bounds = (0, 3, 229, 60)
        return journey

    # The save in the read-only place was taken as done.
    with pytest.raises(PhysicalDesktopAcceptanceError, match="NEUTRAL, not WARNING"):
        journey_at(PadAloneJourney.SAVE_REFUSED).after_present(
            _cells(_notice_cells(PAD_READ_ONLY_NOTICE)), 9,
            _pad_shipped_frame(notice=_notice(PAD_READ_ONLY_NOTICE)), sender)
    saved = "/" + PAD_SAVED_AS
    with pytest.raises(PhysicalDesktopAcceptanceError, match="still marks"):
        journey_at(PadAloneJourney.SAVED_AS).after_present(
            _cells(_notice_cells(PAD_SAVED_NOTICE)), 9,
            _pad_shipped_frame(status=saved + " *", notice=_notice(PAD_SAVED_NOTICE)), sender)
    with pytest.raises(PhysicalDesktopAcceptanceError, match="Save As prompt holds"):
        journey_at(PadAloneJourney.SAVE_AS_PROMPT).after_present(
            _cells(), 9, _pad_shipped_frame(prompt=_prompt("Save as:", "", row=81)), sender)


def _fake_tools(responses, calls=None):
    """A pinned toolchain whose e2fsck, dumpe2fs and debugfs answer from
    RESPONSES: the return codes of e2fsck's journal replay and of its
    check, where the journal starts, and each path's bytes or None where
    debugfs finds nothing.  CALLS, when given, collects every command."""

    def run(argv, env, capture_output, check):
        assert env == {"PINNED": "1"} and capture_output and not check
        if calls is not None:
            calls.append(argv)
        if argv[0] == "e2fsck" and argv[1:3] == ("-E", "journal_only"):
            assert argv[3] == "-y"
            return SimpleNamespace(returncode=responses["replay"], stdout=b"",
                                   stderr=b"")
        if argv[0] == "e2fsck":
            assert argv[1:3] == ("-f", "-n")
            return SimpleNamespace(returncode=responses["e2fsck"], stdout=b"Pass 5\n",
                                   stderr=b"")
        if argv[0] == "dumpe2fs":
            assert argv[1] == "-h"
            header = ("Filesystem features:      has_journal needs_recovery extent\n"
                      f"Journal start:            {responses['journal']}\n")
            return SimpleNamespace(returncode=0, stdout=header.encode(), stderr=b"")
        assert argv[0] == "debugfs" and argv[1] == "-R"
        path = argv[2].removeprefix("cat ")
        content = responses["paths"].get(path)
        banner = b"debugfs 1.47.4 (6-Mar-2025)\n"
        if content is None:
            return SimpleNamespace(returncode=0, stdout=b"",
                                   stderr=banner + f"{path}: File not found by ext2_lookup \n"
                                   .encode())
        return SimpleNamespace(returncode=0, stdout=content, stderr=banner)

    toolchain = ({}, {"PINNED": "1"}, {"e2fsck": {"path": "e2fsck"},
                                       "dumpe2fs": {"path": "dumpe2fs"},
                                       "debugfs": {"path": "debugfs"}})
    return run, toolchain


def test_the_driver_builds_the_shipping_form_unless_asked_for_the_linked_one(tmp_path) -> None:
    """Every profile the driver runs builds the shipping form by default, and
    --linked builds the linked form, to which each of the shipping form's
    options still adds its part."""

    common = ["--akashic-root", str(tmp_path), "--megapad-root", str(tmp_path),
              "--font", str(tmp_path / "font.ttf"), "--output-parent", str(tmp_path)]

    def form(*argv: str) -> tuple[bool, bool, bool, bool]:
        args = physical_desktop_acceptance.parse_arguments([*common, *argv])
        return args.linked, args.system_volume, args.token_modules, args.user_volume

    assert form() == form("--applet", "fexp") == (False, True, True, True)
    assert form("--user-volume") == (False, True, True, True)
    assert form("--linked") == form("--linked", "--applet", "pad") == (
        True, False, False, False)
    assert form("--linked", "--user-volume") == (True, False, False, True)
    assert form("--linked", "--system-volume", "--token-modules") == (
        True, True, True, False)
    assert {"desktop-apt1", *physical_desktop_acceptance.COMMAND_JOURNEYS.values()} | {
        f"desktop-apt1-{applet}" for applet in physical_desktop_acceptance.APPLETS
    } == akashic_tui.SHIPPING_FORM_PROFILES


def test_the_driver_checks_what_a_journey_leaves_on_the_user_volume(tmp_path, monkeypatch) -> None:
    tui = akashic_tui
    expected = physical_desktop_acceptance.user_volume_expected("fexp", tui)
    shipped = (tui.SOURCE_ROOT / FEXP_SHIPPED_FOLDER / FEXP_SHIPPED).read_bytes()
    folder = tui.USER_VOLUME_DOCUMENTS[1]
    assert expected == {
        f"{folder}/{FEXP_SHIPPED}": shipped,
        f"{folder}/{FEXP_FOLDER}/{FEXP_MOVED}": tui.SAMPLE_FILES[FEXP_MOVED],
        f"{folder}/{FEXP_MOVED}": None,
    }
    assert physical_desktop_acceptance.user_volume_expected("pad", tui) == {
        f"{folder}/{PAD_SAVED_AS}": (tui.SOURCE_ROOT / PAD_SHIPPED).read_bytes(),
    }
    assert physical_desktop_acceptance.user_volume_expected("daybook", tui) == {}
    # The canonical journey renames the large sample and saves nothing: the
    # renamed file holds the sample's bytes, and none stands at its old name.
    assert physical_desktop_acceptance.user_volume_expected(None, tui) == {
        f"{folder}/{acceptance_runner.RENAMED_FILE}":
            tui.SAMPLE_FILES[acceptance_runner.POINTER_LIST_FILE],
        f"{folder}/{acceptance_runner.POINTER_LIST_FILE}": None,
    }
    image = tmp_path / "desktop-user.img"
    image.write_bytes(bytes(1024))
    check = physical_desktop_acceptance.user_volume_problems
    # The journal still holds transactions, as a volume stopped while
    # mounted may: they are replayed into a copy, which every check reads,
    # and the copy is gone afterwards.
    good = {"replay": 1, "e2fsck": 0, "journal": 17,
            "paths": {path: content for path, content in expected.items()
                      if content is not None}}
    calls: list = []
    run, toolchain = _fake_tools(good, calls)
    monkeypatch.setattr(physical_desktop_acceptance.subprocess, "run", run)
    problems, record = check(image, expected, toolchain)
    assert problems == [] and record["problems"] == []
    assert record["replay"]["returncode"] == 1
    assert record["e2fsck"]["returncode"] == 0
    assert record["journal"] == {"start": "17", "needs_recovery": True}
    assert record["paths"][f"{folder}/{FEXP_MOVED}"]["found"] == "absent"
    assert record["paths"][f"{folder}/{FEXP_SHIPPED}"]["bytes"] == len(shipped)
    replayed = str(tmp_path / "desktop-user-replayed.img")
    assert calls[0] == ("dumpe2fs", "-h", str(image))
    assert all(argv[-1] == replayed for argv in calls[1:])
    assert not (tmp_path / "desktop-user-replayed.img").exists()
    # A replay e2fsck refuses, a volume it refuses, a copy that differs, a
    # file that is missing, and a moved file still in its old place.
    bad = {"replay": 8, "e2fsck": 4, "journal": 17, "paths": {
        f"{folder}/{FEXP_SHIPPED}": shipped[:-1] + b"!",
        f"{folder}/{FEXP_MOVED}": tui.SAMPLE_FILES[FEXP_MOVED],
    }}
    run, toolchain = _fake_tools(bad)
    monkeypatch.setattr(physical_desktop_acceptance.subprocess, "run", run)
    problems, _record = check(image, expected, toolchain)
    assert problems[0].startswith("e2fsck's journal replay answered 8")
    assert problems[1].startswith("e2fsck -f -n answered 4")
    assert problems[2:] == [
        f"{folder}/{FEXP_SHIPPED} holds {len(shipped)} bytes that differ from the "
        f"{len(shipped)} it should",
        f"{folder}/{FEXP_FOLDER}/{FEXP_MOVED} cannot be read: "
        f"['{folder}/{FEXP_FOLDER}/{FEXP_MOVED}: File not found by ext2_lookup ']",
        f"{folder}/{FEXP_MOVED} is still there",
    ]


def test_fexp_fails_when_the_table_highlights_a_row_file_explorer_has_not_selected() -> None:
    """File Explorer's table shows a row selected only when that row is File
    Explorer's selection, so the listing of a folder, whose selection is
    the folder itself, highlights none, and a SELECT on the row the journey
    wants chooses it.  A table that highlights that row while the status
    bar shows another selection fails the journey: a SELECT there would
    change nothing."""

    origin = USER_VOLUME_PLACE_LABELS[2]
    folder = f"{origin}/{FEXP_SHIPPED_FOLDER}"
    journey = _fexp_at(FexpAloneJourney.SHIPPED_LISTED)
    results = _run(journey, ((_cells(), _listing(SHIPPED_ROWS, status=folder, place=origin)),))
    assert [(result.milestone, sent) for result, sent in results] == [
        ("fexp-shipped-listed", [("item_select", _row(SHIPPED_ROWS, FEXP_SHIPPED))]),
    ]
    assert journey.stage == FexpAloneJourney.SHIPPED_SELECTED
    journey = _fexp_at(FexpAloneJourney.SHIPPED_LISTED)
    with pytest.raises(PhysicalDesktopAcceptanceError,
                       match=re.escape(f"highlights {FEXP_SHIPPED}, which File Explorer has not")):
        _run(journey, ((_cells(), _listing(SHIPPED_ROWS, status=folder,
                                           selected=FEXP_SHIPPED, place=origin)),))


# The journey through the fantasy-engine command.

def test_the_driver_takes_the_configurations_form_through_the_command(tmp_path) -> None:
    """Through the command the trees come from the command and the
    configuration settles the form and the server, so the driver refuses
    the options that would say otherwise, and without the command it still
    needs its two checkouts."""

    parse = physical_desktop_acceptance.parse_arguments
    base = ["--font", str(tmp_path / "font.ttf"), "--output-parent", str(tmp_path)]
    command = [*base, "--through-command", str(tmp_path / "fantasy-engine")]
    args = parse(command)
    assert args.through_command == tmp_path / "fantasy-engine"
    assert args.akashic_root is None and args.workspace is None
    assert (args.linked, args.system_volume, args.token_modules, args.user_volume) == (
        False, False, False, False)
    assert parse([*command, "--workspace", str(tmp_path)]).workspace == tmp_path
    # The Desktop unless another shipped configuration with a journey is
    # named, built for use unless the journey build is asked for.
    assert (args.configuration, args.journey_build) == ("desktop", False)
    built = parse([*command, "--configuration", "desktop", "--journey-build"])
    assert (built.configuration, built.journey_build) == ("desktop", True)
    refused = (["--linked"], ["--user-volume"], ["--applet", "pad"], ["--cores", "2"],
               ["--screen-profile"], ["--akashic-root", str(tmp_path)],
               ["--workspace", str(tmp_path), "--components", str(tmp_path / "lock")],
               ["--configuration", "no-such-configuration"])
    for extra in refused:
        with pytest.raises(SystemExit):
            parse([*command, *extra])
    for missing in (base, [*base, "--workspace", str(tmp_path),
                           "--akashic-root", str(tmp_path), "--megapad-root", str(tmp_path)],
                    [*base, "--journey-build", "--akashic-root", str(tmp_path),
                     "--megapad-root", str(tmp_path)]):
        with pytest.raises(SystemExit):
            parse(missing)
    assert physical_desktop_acceptance.COMMAND_JOURNEYS == {
        "desktop": "desktop-apt1",
        "everyday": "desktop-apt1-everyday",
        "publishing": "desktop-apt1-publishing",
        "study": "desktop-apt1-study",
        "workshop": "desktop-apt1-workshop",
    }
    assert physical_desktop_acceptance.command_configuration("desktop") == "desktop-journey"
    workshop = parse([*command, "--configuration", "workshop", "--journey-build"])
    assert (workshop.configuration, workshop.journey_build) == ("workshop", True)
    assert physical_desktop_acceptance.command_configuration("workshop") == "workshop-journey"
    assert physical_desktop_acceptance.command_journey_files("workshop") == "workshop"
    everyday = parse([*command, "--configuration", "everyday", "--journey-build"])
    assert (everyday.configuration, everyday.journey_build) == ("everyday", True)


def test_the_journey_gives_its_configuration_the_journeys_terminal() -> None:
    geometry = physical_desktop_acceptance.with_journey_geometry
    text = ('[configuration]\nformat = 1\ntitle = "Desktop"\n\n'
            '# The terminal\n[viewer]\ncols = 160\nrows = 48\nfont-size = 16\n\n'
            '[[practice.entry]]\ncomponent = "org.akashic.pad"\n')
    changed = geometry(text, 280, 84)
    assert tomllib.loads(changed)["viewer"] == {"cols": 280, "rows": 84, "font-size": 16}
    assert {key: value for key, value in tomllib.loads(changed).items() if key != "viewer"} == {
        key: value for key, value in tomllib.loads(text).items() if key != "viewer"}
    assert "cols = 160" not in changed and changed.count("[viewer]") == 1
    bare = '[configuration]\nformat = 1\ntitle = "Pad"\n'
    assert tomllib.loads(geometry(bare, 280, 84))["viewer"] == {"cols": 280, "rows": 84}
    with pytest.raises(ValueError, match="not a whole number"):
        geometry(bare + '[viewer]\ncols = "wide"\n', 280, 84)


def test_workshop_requires_live_toolbar_buttons_in_the_right_tile() -> None:
    from rich_terminal_workshop_journey import WorkshopJourney

    bounds = (80, 0, 160, 23)
    frame = acceptance_runner.RichScreenProjection(160, 48, (" " * 120 + "[ Run ]",), 1)
    assert WorkshopJourney._action(frame, bounds, "Run") is None
    run = acceptance_runner._SemanticButtonClaim(
        ControlIdentity(1, 1, 7), 120, 21, 130, 22, "Run",
        ControlState.VISIBLE | ControlState.ENABLED, ButtonContent(ButtonFlag.DEFAULT),
    )
    frame = replace(frame, semantic_button_claims=(run,))
    assert WorkshopJourney._action(frame, bounds, "Run") == "1,1,7"
    for wrong in (
        replace(run, state=ControlState.VISIBLE), replace(run, left=12, right=22),
        replace(run, right=122), replace(run, content=ButtonContent(ButtonFlag(0))),
    ):
        assert WorkshopJourney._action(
            replace(frame, semantic_button_claims=(wrong,)), bounds, "Run") is None
    assert WorkshopJourney._action(
        replace(frame, inactive_controls=frozenset({run.identity})), bounds, "Run") is None


def test_workshop_preview_requires_the_status_field_next_to_its_button() -> None:
    from rich_terminal_workshop_journey import WorkshopJourney

    button = acceptance_runner._SemanticButtonClaim(
        ControlIdentity(1, 1, 8), 131, 1, 160, 2, "Show operations",
        ControlState.VISIBLE | ControlState.ENABLED, ButtonContent(ButtonFlag(0)),
    )
    field = acceptance_runner._SemanticStatusFieldClaim(
        1, 1, 9, 103, 1, 131, 2, 0, "", "Pad   5 operations", StatusSeverity.NEUTRAL, True,
    )
    frame = acceptance_runner.RichScreenProjection(
        160, 48, ("", " " * 103 + field.value), 1, semantic_button_claims=(button,),
    )
    args = ((80, 0, 160, 23), "Pad", "5 operations", "Show operations")
    assert WorkshopJourney._preview(frame, *args) is None
    for wrong in (replace(field, value="Pad"), replace(field, top=2, bottom=3),
                  replace(field, right=115)):
        assert WorkshopJourney._preview(replace(frame, semantic_status_field_claims=(wrong,)), *args) is None
    assert WorkshopJourney._preview(replace(frame, semantic_status_field_claims=(field,)), *args) == "1,1,8"


def test_workshop_checks_its_own_window_and_menu_tile() -> None:
    import rich_terminal_workshop_journey as workshop

    size = akashic_tui.acceptance_geometry("desktop-apt1-workshop")
    assert size == workshop.WorkshopJourney.expected_geometry == (160, 48)
    assert akashic_tui.acceptance_geometry("desktop-apt1") == (280, 84)
    frame = acceptance_runner.RichScreenProjection(*size, (), 0)
    acceptance_runner._require_canonical_desktop_geometry(frame, size)
    with pytest.raises(acceptance_runner.PhysicalDesktopAcceptanceError, match="160x48"):
        acceptance_runner._require_canonical_desktop_geometry(replace(frame, rows=47), size)
    assert tuple(item.label for item in workshop.CONTROL_CAPTURES) == ("Terminal", "Result", "Help")
    for item in workshop.CONTROL_CAPTURES:
        assert acceptance_runner.ORDINARY_MENU_CAPTURES[item.key] == item
        assert acceptance_runner._desktop_tile_bounds(frame, item.tile, item.grid) == (80, 0, 160, 23)


def test_the_command_says_where_it_serves(tmp_path) -> None:
    serving = physical_desktop_acceptance.serving_socket
    log = tmp_path / "command.log"
    log.write_text("Building desktop-journey\nServing desktop-journey on "
                   "/run/user/1000/fantasy-engine/desktop-journey.sock; Ctrl+C stops it\n")
    running = SimpleNamespace(poll=lambda: None, returncode=None)
    assert serving(log, running, float("inf"), "desktop-journey") == Path(
        "/run/user/1000/fantasy-engine/desktop-journey.sock")
    log.write_text("Building desktop-journey\n")
    stopped = SimpleNamespace(poll=lambda: 1, returncode=1)
    with pytest.raises(RuntimeError, match=r"stopped before it served \(status 1\)"):
        serving(log, stopped, float("inf"), "desktop-journey")


def test_release_mode_binds_the_lock_file_and_the_manifests_commits(tmp_path, monkeypatch) -> None:
    """In release mode the evidence names the lock file's digest and the
    commits the session manifest records, and no git runs."""

    folder = tmp_path / "desktop-journey"
    folder.mkdir()
    built_from = {"components": {"akashic": "a" * 40, "megapad": "b" * 40, "lm1": "c" * 40},
                  "configuration": {"sha256": "d" * 64}}
    (folder / "machine-session.json").write_text(json.dumps({"built_from": built_from}))
    lock = tmp_path / "components.toml"
    lock.write_text("[megapad]\n")

    def no_git(*arguments, **options):
        raise AssertionError("release mode runs no git")

    monkeypatch.setattr(physical_desktop_acceptance.subprocess, "check_output", no_git)
    args = SimpleNamespace(workspace=None, components=None, through_command=tmp_path)
    binding = physical_desktop_acceptance.command_binding(args, folder)
    assert binding == {"mode": "release", "built_from": built_from,
                       "lock_file": {"path": str(lock),
                                     "sha256": physical_desktop_acceptance.sha256(lock)}}


def test_release_mode_runs_the_trees_the_command_prepares(tmp_path, monkeypatch) -> None:
    printed = "".join(f"{name}: {tmp_path / name}\n" for name in ("megapad", "akashic", "lm1"))
    seen = []

    def prepare(arguments, **options):
        seen.append((arguments[3:], options["cwd"]))
        return SimpleNamespace(returncode=0, stdout=printed, stderr="warning: unpushed\n")

    monkeypatch.setattr(physical_desktop_acceptance.subprocess, "run", prepare)
    args = SimpleNamespace(workspace=None, components=tmp_path / "lock.toml",
                           cache_dir=tmp_path / "cache", through_command=tmp_path / "fe")
    trees = physical_desktop_acceptance.command_trees(args)
    assert trees == {name: tmp_path / name for name in ("megapad", "akashic", "lm1")}
    assert seen == [(["prepare", "--components", str(tmp_path / "lock.toml"),
                      "--cache-dir", str(tmp_path / "cache")], tmp_path / "fe")]
    workspace = SimpleNamespace(workspace=tmp_path / "ws", components=None, cache_dir=None)
    assert physical_desktop_acceptance.command_trees(workspace)["akashic"] == tmp_path / "ws" / "akashic"


def test_everydays_journey_runs_only_on_the_configuration_the_command_builds() -> None:
    """Everyday's journey drives the Everyday configuration fantasy-engine
    ships, which only the command builds: its profile gives the journey its
    ready markers and the shipping form, the harness builds no image of it,
    and the driver finds on the user volume the note Pad saved, the sample's
    bytes and the line the journey added."""

    from rich_terminal_everyday_journey import (
        EVERYDAY_NOTE, EVERYDAY_NOTE_LINE, EVERYDAY_READY_MARKERS, EverydayJourney,
    )

    profile = akashic_tui.PROFILES["desktop-apt1-everyday"]
    assert profile.ready_markers == EVERYDAY_READY_MARKERS
    assert akashic_tui.build_form("desktop-apt1-everyday") == (True, True, True)
    with pytest.raises(SystemExit, match="fantasy-engine ships"):
        akashic_tui.build_image("desktop-apt1-everyday")
    journey = EverydayJourney(profile.ready_markers)
    # The journey ends on Streams' Drafts once the person posted the
    # Agent's draft, after Library showed it.
    assert journey.final_cell_markers and journey.final_stage == EverydayJourney.DRAFTS_EMPTY
    assert EverydayJourney.LIBRARY < EverydayJourney.SIGN_IN < EverydayJourney.SIGNED_IN
    expected = physical_desktop_acceptance.user_volume_expected(
        physical_desktop_acceptance.command_journey_files("everyday"), akashic_tui)
    folder = akashic_tui.USER_VOLUME_DOCUMENTS[1]
    assert expected == {f"{folder}/{EVERYDAY_NOTE}": akashic_tui._desktop_sample(EVERYDAY_NOTE)
                        + (EVERYDAY_NOTE_LINE + "\n").encode()}
    assert physical_desktop_acceptance.command_journey_files("desktop") is None


def test_publishings_journey_runs_only_on_the_configuration_the_command_builds(tmp_path) -> None:
    """Publishing's journey drives the Publishing configuration fantasy-engine
    ships, which only the command builds, and parses the forwarded web
    listener URL the command logs before serving."""

    from rich_terminal_publishing_journey import (
        PUBLISHING_READY_MARKERS, PublishingJourney,
    )

    profile = akashic_tui.PROFILES["desktop-apt1-publishing"]
    assert profile.ready_markers == PUBLISHING_READY_MARKERS
    assert akashic_tui.build_form("desktop-apt1-publishing") == (True, True, True)
    with pytest.raises(SystemExit, match="fantasy-engine ships"):
        akashic_tui.build_image("desktop-apt1-publishing")
    journey = PublishingJourney(profile.ready_markers, web_url="http://127.0.0.1:8080/")
    assert journey.final_cell_markers and journey.final_stage == PublishingJourney.DRAFTS_EMPTY
    assert PublishingJourney.SITE_PUBLISHED < PublishingJourney.SIGN_IN < PublishingJourney.SIGNED_IN
    assert journey._site_action() == "Publish to Website (http://127.0.0.1:8080)"
    log = tmp_path / "command.log"
    log.write_text(
        "publishing-journey's web listener is at http://127.0.0.1:41234/\n"
        "Serving publishing-journey on /run/user/1000/fe/publishing-journey.sock; Ctrl+C stops it\n"
    )
    assert physical_desktop_acceptance.serving_web_url(log, "publishing-journey") == (
        "http://127.0.0.1:41234/"
    )


def test_studys_journey_runs_only_on_the_configuration_the_command_builds() -> None:
    """Study's journey drives the Study configuration fantasy-engine ships,
    which only the command builds."""

    from rich_terminal_study_journey import (
        STUDY_READY_MARKERS, STUDY_USER_VOLUME_FILES, StudyJourney,
    )

    profile = akashic_tui.PROFILES["desktop-apt1-study"]
    assert profile.ready_markers == STUDY_READY_MARKERS
    assert akashic_tui.build_form("desktop-apt1-study") == (True, True, True)
    with pytest.raises(SystemExit, match="fantasy-engine ships"):
        akashic_tui.build_image("desktop-apt1-study")
    journey = StudyJourney(profile.ready_markers)
    assert journey.final_cell_markers and journey.final_stage == StudyJourney.VERIFY_SUMMARIES_DONE
    assert StudyJourney.FEXP_PREVIEW < StudyJourney.STREAMS_TIMELINE < StudyJourney.SUMMARY_REVIEW
    assert physical_desktop_acceptance.user_volume_expected(
        physical_desktop_acceptance.command_journey_files("study"), akashic_tui) == STUDY_USER_VOLUME_FILES

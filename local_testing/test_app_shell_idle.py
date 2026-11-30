"""Execute the production app-shell loop words and their idle decision.

The loop, pass, posted-action drain, tick check, idle predicates and
deadline words are production Forth from app-shell.f, run in both semantic
engines.  The clock, IDLE-UNTIL, input, paint, terminal service, resize
poll and YIELD? are fixtures, so each test can script exactly what a pass
sees and observe every sleep the loop requests.
"""

import re

import pytest

from test_rich_terminal_control_map import MegaForthRuntime, ROOT, _definitions

MASK64 = (1 << 64) - 1

# Each fixture replaces one production word or external dependency.
FIXTURES = {
    "MS@": ": MS@ ( -- ms ) FAKE-MS @ ;",
    # IDLE-UNTIL records every deadline and jumps the fake clock to it.  A
    # deadline of -1 waits for input, which the fixture delivers at once.
    "IDLE-UNTIL": """: IDLE-UNTIL ( deadline -- )
        1 SLEEPS +!  SLEEPS @ 1- CELLS DEADLINES + OVER SWAP !
        DUP -1 = IF DROP INPUT-ON-WAKE @ INPUT-AT ! EXIT THEN
        DUP FAKE-MS @ U> IF FAKE-MS ! ELSE DROP THEN ;""",
    # YIELD? counts passes and ends the loop after the scripted number.
    "YIELD?": """: YIELD? ( -- )
        1 YIELDS +!  YIELDS @ PASS-LIMIT @ U< 0= IF ASHELL-QUIT THEN ;""",
    "_ASHELL-TERM-SERVICE": ": _ASHELL-TERM-SERVICE ( -- ) ;",
    # An event of several steps the owner holds gives one step a poll.
    "_ASHELL-POLL-INPUT": """: _ASHELL-POLL-INPUT ( -- has-event )
        HELD-STEPS @ IF -1 HELD-STEPS +!  1 INPUTS +!  TRUE EXIT THEN
        INPUT-AT @ 0= IF FALSE EXIT THEN
        INPUT-AT @ FAKE-MS @ U> IF FALSE EXIT THEN
        0 INPUT-AT !  1 INPUTS +!  TRUE ;""",
    "_ASHELL-DISPATCH-EVENT": ": _ASHELL-DISPATCH-EVENT ( -- ) ASHELL-DIRTY! ;",
    "_ASHELL-CHECK-HW-RESIZE": ": _ASHELL-CHECK-HW-RESIZE ( -- ) 1 RESIZE-POLLS +! ;",
    # A paint shows the toast the shell raised, and its time starts once
    # that output has gone out, which a refused flush puts off.
    "_ASHELL-PAINT": """: _ASHELL-PAINT ( -- )
        _UTUI-NEEDS-PAINT @ IF 0 _UTUI-NEEDS-PAINT ! ASHELL-DIRTY! THEN
        _ASHELL-DIRTY @ IF
            0 _ASHELL-DIRTY !  1 PAINTS +!
            REDIRTY @ IF ASHELL-DIRTY! THEN
            -1 _ASHELL-OUTPUT-PENDING !
        THEN
        _ASHELL-OUTPUT-PENDING @ IF
            FLUSH-REFUSED @ 0= IF
                0 _ASHELL-OUTPUT-PENDING !
                ASHELL-TOAST-VISIBLE? IF _ASHELL-TOAST-ARM THEN
            THEN
        THEN ;""",
    "_ASHELL-ACTIVATE": ": _ASHELL-ACTIVATE ( -- ) ;",
    "_ASHELL-DIRTY-TOAST-RECT": ": _ASHELL-DIRTY-TOAST-RECT ( -- ) ;",
    "SCR-DIRTY?": ": SCR-DIRTY? ( -- flag ) FALSE ;",
    # The shell reads the callbacks through the descriptor accessors; the
    # fixture descriptor holds the tick callback, then the service callback.
    "APP.TICK-XT": ": APP.TICK-XT ( desc -- a ) ;",
    "APP.SERVICE-XT": ": APP.SERVICE-XT ( desc -- a ) CELL+ ;",
    "_UTUI-NEEDS-PAINT": "VARIABLE _UTUI-NEEDS-PAINT",
    # The document's media service reports work while MEDIA-WORK counts down.
    "UTUI-SERVICE": """: UTUI-SERVICE ( -- worked? )
        1 MEDIA-SERVICES +!
        MEDIA-WORK @ DUP IF -1 MEDIA-WORK +! THEN 0<> ;""",
    "_ASHELL-POST-Q0": "CREATE _ASHELL-POST-Q0 16 CELLS ALLOT",
    # KDOS's heap is not loaded; a queue past 16 actions finds no memory.
    "ALLOCATE": ": ALLOCATE ( u -- a ior ) DROP 0 -1 ;",
    "FREE": ": FREE ( a -- ) DROP ;",
    "_ASHELL-TOAST-MSG": "CREATE _ASHELL-TOAST-MSG 2 CELLS ALLOT",
    # The notice's text goes in a fixed buffer instead of the heap.
    "_ASHELL-ROOM": """: _ASHELL-ROOM ( bytes cap-var buf-var -- ok? )
        TOAST-ROOM SWAP !  64 SWAP !  64 > 0= ;""",
}

FIXTURE_STATE = """
VARIABLE FAKE-MS   VARIABLE SLEEPS   VARIABLE YIELDS   VARIABLE PASS-LIMIT
VARIABLE INPUT-AT  VARIABLE INPUT-ON-WAKE  VARIABLE INPUTS
VARIABLE PAINTS    VARIABLE REDIRTY  VARIABLE FLUSH-REFUSED
VARIABLE RESIZE-POLLS  VARIABLE TICKS  VARIABLE ACTIONS
VARIABLE TICK-POSTS  VARIABLE TICK-QUITS
VARIABLE OWNER-PENDING  VARIABLE OWNER-ASKED  VARIABLE HELD-STEPS
VARIABLE OWNER-DEADLINE  -1 OWNER-DEADLINE !
VARIABLE SERVICES  VARIABLE SERVICE-WORK
VARIABLE MEDIA-SERVICES  VARIABLE MEDIA-WORK
CREATE DEADLINES 64 CELLS ALLOT
CREATE TOAST-ROOM 64 ALLOT
CREATE TEST-DESC 0 , 0 ,
"""

# TEST-SERVICE reports work while SERVICE-WORK counts down.
TEST_WORDS = b"""
: TEST-ACTION ( -- ) 1 ACTIONS +! ;
: TEST-TICK ( instance -- )
    DROP 1 TICKS +!
    TICK-POSTS @ IF ['] TEST-ACTION ASHELL-POST DROP THEN
    TICK-QUITS @ IF ASHELL-QUIT THEN ;
: TEST-OWNER-PENDING ( context -- flag )
    OWNER-ASKED !  OWNER-PENDING @ ;
: TEST-OWNER-HELD ( context -- flag ) DROP HELD-STEPS @ 0<> ;
: TEST-OWNER-DEADLINE ( context -- ms|-1 ) DROP OWNER-DEADLINE @ ;
CREATE TEST-OWNER ASHELL-TERMINAL-DESC-SIZE ALLOT
TEST-OWNER ASHELL-TERMINAL-DESC-SIZE 0 FILL
4242 TEST-OWNER _ASHT.CONTEXT !
' TEST-OWNER-PENDING TEST-OWNER _ASHT.PENDING-XT !
' TEST-OWNER-HELD TEST-OWNER _ASHT.HELD-XT !
' TEST-OWNER-DEADLINE TEST-OWNER _ASHT.DEADLINE-XT !
TEST-OWNER _ASHELL-TERM-OWNER !
: TEST-SERVICE ( instance -- worked? )
    DROP 1 SERVICES +!
    SERVICE-WORK @ DUP IF -1 SERVICE-WORK +! THEN 0<> ;
' TEST-TICK ' TEST-SERVICE
"""


class IdleLoopHarness:
    ROOTS = (
        "_ASHELL-LOOP", "ASHELL-POST", "ASHELL-QUIT", "ASHELL-DIRTY!",
        "ASHELL-TOAST", "_ASHELL-NEXT-DEADLINE", "ASHELL-TERMINAL-DESC-SIZE",
        "_ASHT.CONTEXT", "_ASHT.PENDING-XT", "_ASHT.HELD-XT",
        "_ASHT.DEADLINE-XT",
    )

    def __init__(self, backend):
        self.runtime = MegaForthRuntime(execution_backend=backend)
        source = (ROOT / "akashic/tui/app-shell.f").read_text()
        # The optional guard section redefines public words as guarded
        # wrappers; the unguarded originals are the production behaviour.
        source = source[: source.index("§14 — Guard")]
        self.definitions = _definitions(source)
        self.definitions.update(FIXTURES)
        chunks, seen = [FIXTURE_STATE], set()

        def include(name):
            if name in seen:
                return
            seen.add(name)
            declaration = self.definitions[name]
            code = re.sub(r"\\[^\n]*|\([^)]*\)", "", declaration)
            for token in code.split():
                if token != name and token in self.definitions:
                    include(token)
            chunks.append(declaration)

        for name in self.ROOTS:
            include(name)
        self.runtime.evaluate("\n".join(chunks).encode(), step_budget=3_000_000)
        self.runtime.evaluate(TEST_WORDS, step_budget=100_000)
        self.service_xt = self.runtime.main_context.data.pop()
        self.tick_xt = self.runtime.main_context.data.pop()

    def variable(self, name, value=None):
        word = self.runtime.find(name)
        assert word is not None, name
        if value is None:
            return self.runtime.memory.read64(word.body_address)
        self.runtime.memory.write64(word.body_address, value & MASK64)
        return None

    def start(self, *, now=1000, tick=True, tick_ms=50, passes=8,
              service=False):
        """Arm the shell the way _ASHELL-SETUP leaves it, at fake time NOW."""

        self.variable("FAKE-MS", now)
        self.variable("PASS-LIMIT", passes)
        desc = self.runtime.find("TEST-DESC").body_address
        self.runtime.memory.write64(desc, self.tick_xt if tick else 0)
        self.runtime.memory.write64(
            desc + 8, self.service_xt if service else 0
        )
        self.variable("_ASHELL-DESC", desc)
        self.variable("_ASHELL-TICK-MS", tick_ms)
        self.variable("_ASHELL-LAST-TICK", now)
        self.variable("_ASHELL-RUNNING", MASK64)

    def run(self):
        self.runtime.execute("_ASHELL-LOOP", step_budget=3_000_000)
        assert self.runtime.main_context.data.snapshot() == ()
        assert self.runtime.main_context.returns.snapshot() == ()

    def deadlines(self):
        base = self.runtime.find("DEADLINES").body_address
        return [
            self.runtime.memory.read64(base + 8 * index)
            for index in range(self.variable("SLEEPS"))
        ]

    def next_deadline(self):
        self.runtime.execute("_ASHELL-NEXT-DEADLINE", step_budget=100_000)
        return self.runtime.main_context.data.pop()


@pytest.fixture(params=["python", "native"])
def shell(request):
    return IdleLoopHarness(request.param)


def test_quiet_passes_sleep_until_each_next_tick(shell):
    shell.start(passes=6)
    shell.run()
    # Quiet pass, sleep to the tick, tick pass, quiet pass, sleep, ...
    assert shell.deadlines() == [1050, 1100, 1150]
    assert shell.variable("TICKS") == 3
    assert shell.variable("FAKE-MS") == 1150


def test_a_pass_that_consumed_input_does_not_sleep(shell):
    shell.start(passes=2)
    shell.variable("INPUT-AT", 1000)
    shell.run()
    # The input pass painted; only the following quiet pass sleeps.
    assert shell.variable("INPUTS") == 1
    assert shell.variable("PAINTS") == 1
    assert shell.variable("SLEEPS") == 1


def test_a_tick_that_posts_an_action_drains_it_before_sleeping(shell):
    shell.start(passes=3)
    shell.variable("TICK-POSTS", 1)
    shell.variable("_ASHELL-LAST-TICK", 1000 - 50)
    shell.run()
    # Tick pass, drain pass, then a quiet pass sleeps to the next tick.
    assert shell.variable("TICKS") == 1
    assert shell.variable("ACTIONS") == 1
    assert shell.deadlines()[0] == 1050


def test_paint_that_dirties_itself_again_never_sleeps(shell):
    shell.start(passes=6)
    shell.variable("REDIRTY", 1)
    shell.variable("_ASHELL-DIRTY", MASK64)
    shell.run()
    assert shell.variable("PAINTS") == 6
    assert shell.variable("SLEEPS") == 0


def test_a_refused_flush_keeps_the_loop_awake(shell):
    shell.start(passes=5)
    shell.variable("FLUSH-REFUSED", 1)
    shell.variable("_ASHELL-DIRTY", MASK64)
    shell.run()
    assert shell.variable("SLEEPS") == 0
    assert shell.variable("_ASHELL-OUTPUT-PENDING") == MASK64


def test_a_live_owner_with_pending_work_keeps_the_loop_awake(shell):
    shell.start(passes=5)
    shell.variable("_ASHELL-TERM-OWNS", MASK64)
    shell.variable("OWNER-PENDING", MASK64)
    shell.run()
    assert shell.variable("SLEEPS") == 0
    assert shell.variable("OWNER-ASKED") == 4242
    assert shell.variable("RESIZE-POLLS") == 0


def test_a_pass_paints_an_event_the_owner_gives_in_steps_once_whole(shell):
    """A scroll's detents or a text's characters come one a poll.  While
    the owner holds the rest of the event, each pass takes a step and does
    not paint, and does not sleep; the pass that takes the last paints."""
    shell.start(passes=4)
    shell.variable("_ASHELL-TERM-OWNS", MASK64)
    shell.variable("HELD-STEPS", 3)
    shell.run()
    assert shell.variable("INPUTS") == 3
    assert shell.variable("PAINTS") == 1
    assert shell.variable("SLEEPS") == 1


def test_a_quiet_live_owner_lets_the_loop_sleep_until_the_tick(shell):
    shell.start(passes=6)
    shell.variable("_ASHELL-TERM-OWNS", MASK64)
    shell.run()
    # The owner reports resizes as input, so no one-tick resize poll bounds
    # the sleep; with no tick the loop would wait for input alone.
    assert shell.deadlines() == [1050, 1100, 1150]
    assert shell.variable("OWNER-ASKED") == 4242


def test_a_quiet_live_owner_without_a_tick_waits_for_input(shell):
    shell.start(tick=False, passes=2)
    shell.variable("_ASHELL-TERM-OWNS", MASK64)
    shell.variable("INPUT-ON-WAKE", 1)
    shell.run()
    assert shell.deadlines()[0] == MASK64
    assert shell.variable("INPUTS") == 1


def test_a_quiet_live_owner_wakes_the_loop_at_its_deadline(shell):
    # A rich terminal's owner names when its next full refresh falls due;
    # without a tick, the loop would otherwise wait for input alone.
    shell.start(tick=False, passes=3)
    shell.variable("_ASHELL-TERM-OWNS", MASK64)
    shell.variable("OWNER-DEADLINE", 1700)
    shell.run()
    assert shell.deadlines()[0] == 1700
    assert shell.variable("FAKE-MS") >= 1700
    # With a tick, the earlier of the two wakes the loop.
    shell.variable("SLEEPS", 0)
    shell.variable("YIELDS", 0)
    shell.start(passes=2)
    shell.variable("_ASHELL-TERM-OWNS", MASK64)
    shell.variable("OWNER-DEADLINE", 1020)
    shell.run()
    assert shell.deadlines()[0] == 1020


def test_a_toast_without_a_tick_wakes_at_its_expiry(shell):
    shell.start(tick=False, passes=3)
    shell.runtime.evaluate(b'S" saved" 20 ASHELL-TOAST', step_budget=100_000)
    shell.run()
    # The paint's output shows the toast and goes out at once, which
    # starts its time.  Its expiry at 1020
    # is earlier than the one-tick resize poll at 1050; the expiry pass
    # repaints to clear the toast.
    assert shell.deadlines()[0] == 1020
    assert shell.variable("_ASHELL-TOAST-WAS-VIS") == 0
    assert shell.variable("PAINTS") == 2


def test_a_toast_counts_its_time_from_a_late_paint_that_shows_it(shell):
    shell.start(tick=False, passes=3)
    shell.runtime.evaluate(b'S" saved" 20 ASHELL-TOAST', step_budget=100_000)
    # The paint comes 100 ms after the toast was raised, as a slow one
    # would.  Until output that shows it goes out the toast has not begun
    # to end, so it sets no deadline: only the resize poll bounds the sleep.
    shell.variable("FAKE-MS", 1100)
    assert shell.next_deadline() == 1150
    shell.run()
    assert shell.deadlines()[0] == 1120
    assert shell.variable("_ASHELL-TOAST-WAS-VIS") == 0
    assert shell.variable("PAINTS") == 2


def test_a_toast_counts_its_time_from_when_its_output_goes_out(shell):
    shell.start(tick=False, passes=2)
    shell.runtime.evaluate(b'S" saved" 20 ASHELL-TOAST', step_budget=100_000)
    # The terminal refuses the output that shows the toast, as it does while
    # a slow frame is still on its way, so the toast has not begun to end.
    shell.variable("FLUSH-REFUSED", 1)
    shell.run()
    assert shell.variable("PAINTS") == 1
    assert shell.variable("_ASHELL-TOAST-ARMED") == 0
    # The output goes out 300 ms later; the toast's time starts then.
    shell.variable("FLUSH-REFUSED", 0)
    shell.variable("FAKE-MS", 1300)
    shell.variable("YIELDS", 0)
    shell.variable("PASS-LIMIT", 1)
    shell.variable("_ASHELL-RUNNING", MASK64)
    shell.run()
    assert shell.variable("_ASHELL-TOAST-ARMED") == MASK64
    assert shell.variable("_ASHELL-TOAST-EXPIRY") == 1320


def test_without_an_owner_the_resize_poll_bounds_every_sleep(shell):
    shell.start(tick=False, now=5000, tick_ms=50, passes=3)
    assert shell.next_deadline() == 5050
    shell.variable("_ASHELL-TERM-OWNS", MASK64)
    assert shell.next_deadline() == MASK64


def test_the_tick_deadline_is_the_last_tick_plus_the_interval(shell):
    shell.start(now=7000, tick_ms=125)
    shell.variable("_ASHELL-LAST-TICK", 6990)
    shell.variable("_ASHELL-TERM-OWNS", MASK64)
    assert shell.next_deadline() == 7115


def test_a_service_that_finds_work_keeps_the_loop_awake(shell):
    shell.start(passes=6, service=True)
    shell.variable("SERVICE-WORK", 3)
    shell.run()
    # Three passes do service work without sleeping; the fourth is quiet and
    # sleeps to the tick, the tick pass works, and the last sleeps again.
    assert shell.variable("SERVICES") == 6
    assert shell.deadlines() == [1050, 1100]
    assert shell.variable("TICKS") == 1


def test_a_quiet_service_lets_the_loop_sleep_until_the_tick(shell):
    shell.start(passes=6, service=True)
    shell.run()
    assert shell.variable("SERVICES") == 6
    assert shell.deadlines() == [1050, 1100, 1150]


def test_pictures_still_decoding_keep_the_loop_awake_without_an_app_service(shell):
    shell.start(passes=6)
    shell.variable("_ASHELL-HAS-UIDL", MASK64)
    shell.variable("MEDIA-WORK", 3)
    shell.run()
    # Three passes decode a slice without sleeping, as an app's own service
    # work does; then the quiet pass sleeps to the tick.
    assert shell.variable("MEDIA-SERVICES") == 6
    assert shell.deadlines() == [1050, 1100]
    assert shell.variable("SERVICES") == 0


def test_a_shell_without_a_document_has_no_media_to_service(shell):
    shell.start(passes=4, service=True)
    shell.variable("MEDIA-WORK", 3)
    shell.run()
    assert shell.variable("MEDIA-SERVICES") == 0
    assert shell.variable("SERVICES") == 4


def test_a_quit_during_the_pass_skips_the_sleep_and_the_yield(shell):
    shell.start(passes=8)
    shell.variable("TICK-QUITS", 1)
    shell.variable("_ASHELL-LAST-TICK", 1000 - 50)
    shell.run()
    assert shell.variable("TICKS") == 1
    assert shell.variable("SLEEPS") == 0
    assert shell.variable("YIELDS") == 0


def test_the_service_runs_after_deferred_actions_and_before_the_tick():
    source = (ROOT / "akashic/tui/app-shell.f").read_text()
    pass_ = re.search(r"(?ms)^: _ASHELL-PASS\b.*?_ASHELL-PAINT ;", source)[0]
    code = re.sub(r"\\[^\n]*|\([^)]*\)", "", pass_)
    assert code.index("_ASHELL-DRAIN-POSTED") < code.index(
        "_ASHELL-CHECK-SERVICE"
    ) < code.index("_ASHELL-CHECK-TICK")


def test_loop_sleeps_only_after_its_pass_and_before_the_yield():
    source = (ROOT / "akashic/tui/app-shell.f").read_text()
    loop = re.search(r"(?ms)^: _ASHELL-LOOP\b.*?^\s*REPEAT ;", source)[0]
    code = re.sub(r"\\[^\n]*|\([^)]*\)", "", loop)
    assert code.index("_ASHELL-PASS") < code.index("_ASHELL-RUNNING @ IF")
    assert code.index("_ASHELL-RUNNING @ IF") < code.index("IDLE-UNTIL")
    assert code.index("IDLE-UNTIL") < code.index("YIELD?")

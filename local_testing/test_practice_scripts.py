#!/usr/bin/env python3
"""The image tool's catalog of Practice scripts, and the scripts it ships.

toolchain/image/scripts.py holds the scripts the image tool ships, by code
id (docs/runtime/practice-script.md).  The suite checks that every script
in the catalog meets the strict bar of release plan decision 32 under
Uroko's checker (toolchain/language/measure.py's module_problems): each
word of its module has its stack effect worked out from its code all the
way down, no effect mismatches its stack comment, and its step word's
effect is ( input -- output status ); and that the checker names what keeps
a module from that bar.  On the native executor, each catalog module
registers its code id with its step word as it loads, at a version whose
source digest local_testing/practice_scripts.json records, so a source
changed under a version already recorded fails until the module takes a
new version; and the development script answers that its run is over.
The tool reads a Practice's code ids, composes their modules, refuses a
code id it does not ship, and finds the script modules an image holds.
"""

from __future__ import annotations

import hashlib
import json
from pathlib import Path

import pytest

from akashic_path import AKASHIC_ROOT  # noqa: E402  (also puts the root on the path)
from native_forth import NativeForth
from toolchain.image import scripts
from toolchain.image.megapad import SOURCE_ROOT
from toolchain.language.measure import module_problems
from toolchain.language.vocabulary import megapad_root

MEGAPAD = megapad_root(AKASHIC_ROOT)
RATCHET = Path(__file__).with_name("practice_scripts.json")

SUITE = NativeForth(
    (*(script.module for script in scripts.SHIPPED_SCRIPTS.values()),
     "interop/codecs/json-value.f"),
    prelude=(
        "CREATE T-IN CV-SIZE ALLOT  T-IN CV-INIT",
        "\\ A script's registration: its version and whether its step word is XT.",
        ": T-REGISTERED  ( id-a id-u xt -- ) >R PSCRIPT-FIND R> = SWAP . . CR ;",
        "\\ A step's input in T-IN: { trigger: { change: { plan: [N entries],",
        "\\ note: \"Noted\" } }, state: PLACE, result: { ok: OK? } }.",
        ": T-MAP  ( n value -- ) CV-MAP! THROW ;",
        ": T-SLOT  ( key-a key-u i map -- child ) CV-MAP-SLOT! THROW ;",
        "VARIABLE T-PLAN  VARIABLE T-V",
        ": T-BEGIN  ( n place ok? -- ) T-IN CV-FREE 3 T-IN T-MAP"
        " S\" result\" 2 T-IN T-SLOT DUP T-V ! 1 SWAP T-MAP S\" ok\" 0 T-V @ T-SLOT CV-BOOL!"
        " S\" state\" 1 T-IN T-SLOT CV-INT!"
        " S\" trigger\" 0 T-IN T-SLOT DUP T-V ! 1 SWAP T-MAP"
        " S\" change\" 0 T-V @ T-SLOT DUP T-V ! 2 SWAP T-MAP"
        " S\" note\" 1 T-V @ T-SLOT >R S\" Noted\" R> CV-STRING! THROW"
        " S\" plan\" 0 T-V @ T-SLOT DUP T-PLAN ! CV-LIST! THROW ;",
        ": T-ENTRY  ( i -- map ) T-PLAN @ CV-LIST-NTH ;",
        "\\ Entry I as { KEY: true }.",
        ": T-FLAG  ( key-a key-u i -- ) T-ENTRY DUP T-V ! 1 SWAP T-MAP 0 T-V @ T-SLOT -1 SWAP CV-BOOL! ;",
        "\\ Entry I as { operation: OP, input: { text: \"x\" }, stop: STOP? }.",
        ": T-CALL  ( op stop? i -- ) T-ENTRY DUP T-V ! 3 SWAP T-MAP"
        " S\" stop\" 2 T-V @ T-SLOT CV-BOOL! S\" operation\" 0 T-V @ T-SLOT CV-INT!"
        " S\" input\" 1 T-V @ T-SLOT DUP T-V ! 1 SWAP T-MAP"
        " S\" text\" 0 T-V @ T-SLOT >R S\" x\" R> CV-STRING! THROW ;",
        "CREATE T-BUF 1024 ALLOT",
        "\\ A step's answer as its typed form.",
        ": T-SHOW  ( output -- ) T-BUF 1024 IVJSON-TYPED-ENCODE THROW T-BUF SWAP TYPE CR ;",
    ),
)


@pytest.fixture(scope="module")
def forth():
    if not (MEGAPAD / "kdos.f").is_file():
        pytest.skip("MegaPad checkout not found; set MEGAPAD_ROOT")
    return SUITE.shared()


def lines_of(forth, program: list[str]) -> list[str]:
    output = forth.run(program, 400_000_000).decode("latin-1")
    assert "??" not in output, output[-3000:]
    return [line.strip() for line in output.replace("\r", "").split("\n") if line.strip()]


@pytest.mark.parametrize("script", list(scripts.SHIPPED_SCRIPTS.values()),
                         ids=lambda script: script.code)
def test_every_shipped_script_meets_the_strict_bar(script):
    assert scripts.check(script, megapad=MEGAPAD) == []


def test_the_checker_names_what_keeps_a_module_from_the_bar(tmp_path):
    """A definition whose effect mismatches its comment, one the strict run
    cannot work out, a word the top level names that is not defined, a
    step word of another effect and a step word the module lacks are each
    named."""

    (tmp_path / "scripts").mkdir()
    (tmp_path / "scripts" / "bad.f").write_text(
        ": SHORT  ( a b -- ) DROP ;\n"
        ": CALLS  ( -- ) NO-SUCH-WORD ;\n"
        ": STEP  ( input -- output ) ;\n"
        "NOT-DEFINED-EITHER\n",
        encoding="utf-8",
    )
    problems = module_problems(
        tmp_path, MEGAPAD, "scripts/bad.f",
        {"STEP": scripts.STEP_EFFECT, "MISSING": scripts.STEP_EFFECT},
    )
    text = "\n".join(problems)
    assert "scripts/bad.f:1 SHORT: its effect ( x -- ) mismatches its comment ( a b -- )" in text
    assert "scripts/bad.f:2 CALLS: the strict run does not work out its effect" in text
    assert "its top level names NOT-DEFINED-EITHER, which is not defined" in text
    assert "scripts/bad.f: STEP has the effect ( -- ), not ( input -- output status )" in text
    assert "scripts/bad.f: defines no word MISSING" in text
    assert module_problems(tmp_path, MEGAPAD, "scripts/none.f") == [
        "scripts/none.f: no such module"]


def test_each_module_registers_its_code_at_a_recorded_version(forth):
    """Each catalog module registers its code id with its step word as it
    loads, at a version the ratchet holds with the module's source digest.
    The person's approval names the version, so a source changed under a
    recorded version fails: the module takes a new version, recorded with
    its digest."""

    ratchet = json.loads(RATCHET.read_text(encoding="utf-8"))
    assert sorted(ratchet) == sorted(scripts.SHIPPED_SCRIPTS)
    for code, script in scripts.SHIPPED_SCRIPTS.items():
        row = lines_of(forth, [f"S\" {code}\" ' {script.step} T-REGISTERED"])[0]
        version, same = row.split()
        assert same == "-1", f"{script.module} registers another step word for {code}"
        recorded = ratchet[code]
        assert recorded["module"] == script.module
        digest = hashlib.sha256((SOURCE_ROOT / script.module).read_bytes()).hexdigest()
        assert version in recorded["versions"], (
            f"{script.module} registers version {version}, which the ratchet does not "
            f"record; record its source digest {digest} for it"
        )
        assert recorded["versions"][version] == digest, (
            f"{script.module} changed under version {version}, which a person's approval "
            "names: give the module a new version and record its source digest"
        )


def test_the_development_script_is_done_at_once(forth):
    """Whatever started its run, its step answers { done: true } with the
    status 0, the same value at every step."""

    rows = lines_of(forth, [
        "T-IN SCRIPT-DONE-STEP . DUP CV-TYPE@ . DUP CV-LEN@ . "
        "S\" done\" ROT CV-MAP-FIND DUP CV-TYPE@ . CV-DATA@ . CR",
        "T-IN SCRIPT-DONE-STEP DROP T-IN SCRIPT-DONE-STEP DROP = . CR",
        "CV-T-MAP . CV-T-BOOL . CR",
    ])
    status, kind, length, value_kind, value = (int(n) for n in rows[0].split())
    cv_map, cv_bool = (int(n) for n in rows[2].split())
    assert (status, kind, length, value_kind, value) == (0, cv_map, 1, cv_bool, -1)
    assert rows[1] == "-1"


def test_the_scripted_script_asks_for_what_its_change_lists(forth):
    """The development script that checks of the runner follow: at each
    step it asks for the call the next entry of its change's plan names,
    keeping its place as its state; after the last, or with no plan, it is
    done, with the change's note or "Done" without one; an entry that says
    trap traps, one that says invalid answers an integer, and a refused
    call after an entry that says stop ends the run."""

    rows = lines_of(forth, [
        "2 0 -1 T-BEGIN 1 0 0 T-CALL 2 0 1 T-CALL T-IN SCRIPT-SCRIPTED-STEP . T-SHOW",
        "2 1 -1 T-BEGIN 1 0 0 T-CALL 2 0 1 T-CALL T-IN SCRIPT-SCRIPTED-STEP . T-SHOW",
        "2 2 -1 T-BEGIN 1 0 0 T-CALL 2 0 1 T-CALL T-IN SCRIPT-SCRIPTED-STEP . T-SHOW",
        "1 0 -1 T-BEGIN S\" trap\" 0 T-FLAG T-IN SCRIPT-SCRIPTED-STEP . DROP CR",
        "1 0 -1 T-BEGIN S\" invalid\" 0 T-FLAG T-IN SCRIPT-SCRIPTED-STEP . T-SHOW",
        "2 1 0 T-BEGIN 1 -1 0 T-CALL 2 0 1 T-CALL T-IN SCRIPT-SCRIPTED-STEP . T-SHOW",
        "2 1 0 T-BEGIN 1 0 0 T-CALL 2 0 1 T-CALL T-IN SCRIPT-SCRIPTED-STEP . T-SHOW",
        "0 0 -1 T-BEGIN T-IN SCRIPT-SCRIPTED-STEP . T-SHOW",
        "T-IN CV-FREE 0 T-IN T-MAP T-IN SCRIPT-SCRIPTED-STEP . T-SHOW",
    ])
    call = '["map",{{"state":["int",{place}],"call":["map",{{"operation":["int",{op}],' \
           '"input":["map",{{"text":["string","x"]}}]}}]}}]'
    done = '["map",{"done":["bool",true],"note":["string","Noted"]}]'
    assert rows[0] == "0 " + call.format(place=1, op=1)
    assert rows[1] == "0 " + call.format(place=2, op=2)
    assert rows[2] == "0 " + done
    assert rows[3] == "1"
    assert rows[4] == '0 ["int",7]'
    assert rows[5] == "0 " + done
    assert rows[6] == "0 " + call.format(place=2, op=2)
    assert rows[7] == "0 " + done
    assert rows[8] == '0 ["map",{"done":["bool",true],"note":["string","Done"]}]'


def test_the_tool_reads_code_ids_and_composes_their_modules():
    practice = {
        "script": [
            {"name": "a", "code": "org.akashic.script.devtools.done"},
            {"name": "b", "code": "org.akashic.script.devtools.done"},
            {"name": "c"},
            {"name": "d", "code": 7},
        ],
        "operation": [{"component": "c", "operation": "o"}],
    }
    assert scripts.codes(practice) == ("org.akashic.script.devtools.done",)
    assert scripts.codes({}) == ()
    assert scripts.codes({"script": "x"}) == ()
    assert scripts.modules(scripts.codes(practice)) == ("scripts/devtools/done.f",)
    with pytest.raises(scripts.ScriptError, match="no script the image tool ships registers "
                                                  "the code 'org.example.none'"):
        scripts.modules(("org.akashic.script.devtools.done", "org.example.none"))
    assert scripts.held((
        "utils/string.f", "scripts/devtools/done.f", "runtime/practice-script.f",
        "scripts/devtools/done.f",
    )) == ("scripts/devtools/done.f",)
    assert scripts.held(("utils/string.f",)) == ()

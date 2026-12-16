#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Parser paths that left the wrong cells, held to their stack comments.

The stack-effect checker of toolchain/language found these paths returning
more or fewer cells than their words' comments promise, or reading the cells
of a span in the wrong order.  Each case runs the path on the emulator and
checks both the cells it leaves and their values:

- STR-PARSE-TOKEN on blank input gives the four cells of an empty token
  and an empty rest;
- YAML-BUILD-RESET, which yaml.f runs while it loads, keeps the default
  output vectors and leaves the stack alone;
- YAML-KEY? gives three zeros for a key the text runs out before, and
  YAML-HAS? one;
- YAML-KEY reads a line with no colon at the mapping's indent as a key
  with an empty value, and YAML-EACH-KEY gives the value's cursor under
  the key, as their comments say;
- YAML-INTEGER? on a value that starts with 0, YAML-GET-STRING on an
  empty value, YAML-UNESCAPE on a bad hex escape, YAML-NTH past the
  first item and YAML-COUNT over a nested value keep their cells, and
  YAML-INT writes what YAML-NUM writes;
- YAML-GET-FLOAT-STR, TOML-GET-FLOAT-STR and TOML-GET-DATETIME-STR give
  the token's span;
- TOML-KEY? past a line that starts with a character no key may start
  with, and TOML-UNESCAPE on a bad hex escape, keep their cells;
- the six parsers' FAIL words abort when told to, without taking a cell of
  the caller's as ABORT"'s flag;
- CSS-SKIP-VALUE steps over a character no value starts with, and
  CSS-EXPAND-TRBL gives nine zeros for an empty value;
- XML-GET-CDATA gives the section's text, closed or not;
- URL-QUERY-FIND gives three zeros for a key the query lacks.
"""

from __future__ import annotations

from forth_snapshot import ForthSnapshot, run_file_tests, transcript_checks


SNAPSHOT = ForthSnapshot(
    (
        "utils/string.f",
        "utils/yaml.f",
        "utils/toml.f",
        "utils/json.f",
        "css/css.f",
        "markup/xml.f",
        "net/url.f",
    ),
    prelude=(
        "VARIABLE T-DEPTH",
        ": T{  ( -- )  DEPTH T-DEPTH ! ;",
        ": }T  ( -- )  DEPTH T-DEPTH @ - .\" cells=\" . ;",
        ": T.SPAN  ( a u -- )  [CHAR] | EMIT TYPE [CHAR] | EMIT SPACE ;",
    ),
)

check, check_fn, check_emitted = transcript_checks(SNAPSHOT.run)


def test_parse_token_blank_input_gives_four_cells():
    check("blank input", [
        ': T1  S"    " T{ STR-PARSE-TOKEN }T . DROP . DROP ;',
        "T1",
    ], "cells=2 0 0")
    check("a token and its rest", [
        ': T1  S"  ab cd" STR-PARSE-TOKEN 2SWAP T.SPAN T.SPAN ;',
        "T1",
    ], "|ab| | cd|")


def test_yaml_build_reset_keeps_its_vectors():
    check("vectors after load", [
        ": T1  YAML-EMIT-XT @ ['] _YAML-DEFAULT-EMIT = ."
        "      YAML-TYPE-XT @ ['] _YAML-DEFAULT-TYPE = . ;",
        "T1",
    ], "-1 -1")
    check("reset after a buffer target", [
        "CREATE T-BUF 16 ALLOT",
        ": T1  T-BUF 16 YAML-SET-OUTPUT T{ YAML-BUILD-RESET }T"
        "      [CHAR] Q YAML-EMIT ;",
        "T1",
    ], "cells=0 Q")


def test_yaml_key_miss_at_the_end_gives_three_zeros():
    # The text "a: 1\nb: 2\n\n": its first nine bytes end on a key's line and
    # all eleven on a blank line, which YAML-KEY reaches by a path of its own.
    # YAML-KEY kept the spent cursor under its 0 0 on both, so YAML-KEY? left
    # five cells and YAML-HAS? three.
    doc = [
        "CREATE T-DOC 11 ALLOT",
        ': T-DOC!  S" a: 1 b: 2  " T-DOC SWAP CMOVE'
        "  10 T-DOC 4 + C!  10 T-DOC 9 + C!  10 T-DOC 10 + C! ;",
    ]
    check("miss as the text ends", doc + [
        ': T1  T-DOC! T-DOC 9 S" zz" T{ YAML-KEY? }T . . . ;',
        "T1",
    ], "cells=-1 0 0 0")
    check("miss after a blank line", doc + [
        ': T1  T-DOC! T-DOC 11 S" zz" T{ YAML-KEY? }T . . . ;',
        "T1",
    ], "cells=-1 0 0 0")
    check("YAML-HAS? miss", doc + [
        ': T1  T-DOC! T-DOC 9 S" zz" T{ YAML-HAS? }T . ;',
        "T1",
    ], "cells=-3 0")
    check("hit", doc + [
        ': T1  T-DOC! T-DOC 9 S" b" T{ YAML-KEY? }T . YAML-GET-INT . ;',
        "T1",
    ], "cells=-1 -1 2")


def test_yaml_line_without_a_colon_is_a_key_with_an_empty_value():
    # The text "a: 1\nfoo\n".  _YAML-EXTRACT-KEY gave two cells, not four,
    # for the line "foo", which has no colon, and its key scan ran on past
    # the line's end; YAML-KEY then dropped its own cursor and took the
    # caller's cells.
    doc = [
        "CREATE T-DOC 9 ALLOT",
        ': T-DOC!  S" a: 1 foo " T-DOC SWAP CMOVE'
        "  10 T-DOC 4 + C!  10 T-DOC 8 + C! ;",
    ]
    check("a miss past the line", doc + [
        ': T1  T-DOC! T-DOC 9 S" zz" T{ YAML-KEY? }T . . . ;',
        "T1",
    ], "cells=-1 0 0 0")
    check("the line itself", doc + [
        ': T1  T-DOC! T-DOC 9 S" foo" T{ YAML-KEY? }T . . C@ . ;',
        "T1",
    ], "cells=-1 -1 1 10")
    check("the key before it", doc + [
        ': T1  T-DOC! T-DOC 9 S" a" YAML-KEY? . YAML-GET-INT . ;',
        "T1",
    ], "-1 1")


def test_yaml_each_key_gives_the_value_under_the_key():
    # YAML-EACH-KEY ( addr len -- addr' len' key-a key-l flag ) once swapped
    # the cursor and the key, following _YAML-EXTRACT-KEY's header comment,
    # which gave its results in the opposite order to its code.
    doc = [
        "CREATE T-DOC 10 ALLOT",
        ': T-DOC!  S" a: 1 b: 2 " T-DOC SWAP CMOVE'
        "  10 T-DOC 4 + C!  10 T-DOC 9 + C! ;",
    ]
    check("first pair", doc + [
        ': T1  T-DOC! YAML-EACH-RESET T-DOC 10 T{ YAML-EACH-KEY }T'
        "      . T.SPAN YAML-GET-INT . ;",
        "T1",
    ], "cells=3 -1 |a| 1")
    check("second pair", doc + [
        ': T1  T-DOC! YAML-EACH-RESET T-DOC 10 YAML-EACH-KEY DROP 2DROP'
        "      YAML-SKIP-LINE YAML-EACH-KEY . T.SPAN YAML-GET-INT . ;",
        "T1",
    ], "-1 |b| 2")


def test_yaml_scalar_and_sequence_words_keep_their_cells():
    # The text "a: 0\nb: 1\n".  _YAML-IS-INT?'s check for 0b compared the
    # cursor's length with 66 where it meant the character, so any value
    # that starts with 0 and has text after it lost a cell.
    doc = [
        "CREATE T-DOC 10 ALLOT",
        ': T-DOC!  S" a: 0 b: 1 " T-DOC SWAP CMOVE'
        "  10 T-DOC 4 + C!  10 T-DOC 9 + C! ;",
    ]
    check("integer starting with 0", doc + [
        ': T1  T-DOC! T-DOC 10 S" a" YAML-KEY T{ YAML-INTEGER? }T . ;',
        "T1",
    ], "cells=-1 -1")
    check("hex integer", [
        ': T1  S" 0x1F" T{ YAML-INTEGER? }T . ;',
        "T1",
    ], "cells=-1 -1")
    # YAML-GET-STRING left the empty cursor under its 0 0.
    check("empty string value", [
        ': T1  YAML-CLEAR-ERR  HERE 0 T{ YAML-GET-STRING }T . .'
        '  YAML-ERR @ ." err=" . ;',
        "T1",
    ], "cells=0 0 0 err=2")
    # A bad hex digit in \u dropped the escape's address as well as the
    # digit, and the cursor's length after the loop.
    check("bad hex escape", [
        "CREATE T-BUF 16 ALLOT",
        ': T1  S" a\\uZZZZb" T-BUF 16 T{ YAML-UNESCAPE }T ." len=" DUP .'
        "  0 DO T-BUF I + C@ . LOOP ;",
        "T1",
    ], "cells=-3 len=5 97 239 191 189 98")
    # YAML-BLOCK-NEXT's same-indent test compared the cursor's length with
    # the base indent, and YAML-COUNT dropped a cell at a nested line.
    # The text "- a\n  x: 1\n- b\n".
    seq = [
        "CREATE T-SEQ 15 ALLOT",
        ': T-SEQ!  S" - a   x: 1 - b " T-SEQ SWAP CMOVE'
        "  10 T-SEQ 3 + C!  10 T-SEQ 10 + C!  10 T-SEQ 14 + C! ;",
    ]
    check("the item after a nested value", seq + [
        ': T1  T-SEQ! T-SEQ 15 1 T{ YAML-NTH }T YAML-GET-STRING T.SPAN ;',
        "T1",
    ], "cells=-1 |b|")
    check("count over a nested value", seq + [
        ': T1  T-SEQ! T-SEQ 15 T{ YAML-COUNT }T . ;',
        "T1",
    ], "cells=-1 2")
    check("YAML-INT is YAML-NUM", [
        "CREATE T-OUT 64 ALLOT",
        ': T1  T-OUT 64 YAML-SET-OUTPUT  0 YAML-INT 32 YAML-EMIT'
        "  1234567 YAML-INT 32 YAML-EMIT  -7 YAML-INT"
        "  YAML-OUTPUT-RESULT T.SPAN  YAML-BUILD-RESET ;",
        "T1",
    ], "|0 1234567 -7|")


def test_float_strings_give_the_token_span():
    check("YAML float", [
        ': T1  S"   3.25 # note" T{ YAML-GET-FLOAT-STR }T T.SPAN ;',
        "T1",
    ], "cells=0 |3.25|")
    check("YAML float at the end", [
        ': T1  S" -1.5e3" YAML-GET-FLOAT-STR T.SPAN ;',
        "T1",
    ], "|-1.5e3|")
    check("TOML float before a comma", [
        ': T1  S" 6.02e23, 2" T{ TOML-GET-FLOAT-STR }T T.SPAN ;',
        "T1",
    ], "cells=0 |6.02e23|")
    check("TOML datetime before a brace", [
        ': T1  S" 1979-05-27T07:32:00Z}" TOML-GET-DATETIME-STR T.SPAN ;',
        "T1",
    ], "|1979-05-27T07:32:00Z|")


def test_toml_key_and_escape_paths_keep_their_cells():
    # The text "@x = 1\nk = 2".  _TOML-EXTRACT-KEY's character test takes
    # the character, and the branch for a key that starts with a character
    # no key may start with dropped one more cell, the caller's.
    doc = [
        "CREATE T-DOC 12 ALLOT",
        ': T-DOC!  S" @x = 1 k = 2" T-DOC SWAP CMOVE  10 T-DOC 6 + C! ;',
    ]
    check("a key past a line no key starts", doc + [
        ': T1  T-DOC! T-DOC 12 S" k" T{ TOML-KEY? }T . T.SPAN ;',
        "T1",
    ], "cells=-1 -1 |2|")
    # A bad hex digit in \u dropped the escape's address as well as the
    # digit, and the cursor's length after the loop.
    check("bad hex escape", [
        "CREATE T-BUF 16 ALLOT",
        ': T1  S" a\\uZZZZb" T-BUF 16 T{ TOML-UNESCAPE }T ." len=" DUP .'
        "  0 DO T-BUF I + C@ . LOOP ;",
        "T1",
    ], "cells=-3 len=5 97 239 191 189 98")


FAIL_WORDS = (
    ("YAML-ABORT-ON-ERROR", "YAML-FAIL", "YAML error"),
    ("TOML-ABORT-ON-ERROR", "TOML-FAIL", "TOML error"),
    ("JSON-ABORT-ON-ERROR", "JSON-FAIL", "JSON error"),
    ("CSS-ABORT-ON-ERROR", "CSS-FAIL", "CSS error"),
    ("MU-ABORT-ON-ERROR", "MU-FAIL", "Markup error"),
    ("URL-ABORT-ON-ERROR", "URL-FAIL", "URL error"),
)


def test_fail_words_abort_when_told_to():
    # A zero under the code was the flag ABORT" took, so the word went on.
    for switch, fail, message in FAIL_WORDS:
        check(f"{fail} aborts", [
            f"-1 {switch} !",
            f': T1  0 3 {fail} ." WENT-ON" ;',
            "T1",
        ], message, not_expected="WENT-ON")
        check(f"{fail} records and returns", [
            f': T1  7 3 T{{ {fail} }}T . ;',
            "T1",
        ], "cells=-1 7")


def test_css_skip_value_steps_over_one_character():
    check("unknown character", [
        ': T1  S" !x" T{ CSS-SKIP-VALUE }T T.SPAN ;',
        "T1",
    ], "cells=0 |x|")


def test_css_expand_trbl_empty_value_gives_nine_cells():
    check("blank value", [
        ': T1  S"    " T{ CSS-EXPAND-TRBL }T . 2DROP 2DROP 2DROP 2DROP ;',
        "T1",
    ], "cells=7 0")
    check("two values", [
        ': T1  S" 1px 2px" T{ CSS-EXPAND-TRBL }T .'
        "      T.SPAN T.SPAN T.SPAN T.SPAN ;",
        "T1",
    ], "cells=7 2 |2px| |1px| |2px| |1px|")


def test_xml_cdata_gives_two_cells():
    check("closed section", [
        ': T1  S" <![CDATA[a<b]]> tail" T{ XML-GET-CDATA }T T.SPAN ;',
        "T1",
    ], "cells=0 |a<b|")
    check("unclosed section", [
        ': T1  S" <![CDATA[abc" T{ XML-GET-CDATA }T T.SPAN ;',
        "T1",
    ], "cells=0 |abc|")


def test_url_query_find_missing_key_gives_three_cells():
    check("missing key", [
        ': T1  S" a=1&b=2" S" c" T{ URL-QUERY-FIND }T . . . ;',
        "T1",
    ], "cells=-1 0 0 0")
    check("present key", [
        ': T1  S" a=1&b=22" S" b" T{ URL-QUERY-FIND }T . T.SPAN ;',
        "T1",
    ], "cells=-1 -1 |22|")


if __name__ == "__main__":
    run_file_tests(__file__)

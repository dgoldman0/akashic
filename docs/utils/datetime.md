<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Checked UTC date and time

`akashic/utils/datetime.f` provides state-free Gregorian calendar conversion
and exact bounded UTC formatting. Load it with:

```forth
REQUIRE datetime.f
```

The checked epoch-second and formatting words cover `1970-01-01T00:00:00Z` through
`9999-12-31T23:59:59Z`, corresponding to Unix epoch seconds
`0..253402300799`. Units are part of every public word name; the module never
silently guesses whether a scalar is seconds or milliseconds.

## Statuses

| Status | Meaning |
|---|---|
| `DT-S-OK` | Operation completed |
| `DT-S-INVALID` | Invalid call shape, such as negative capacity |
| `DT-S-CAPACITY` | Destination is smaller than the exact result |
| `DT-S-SYNTAX` | Invalid calendar month or day |
| `DT-S-RANGE` | Epoch/year or caller span is outside its range |
| `DT-S-PROTECTED` | Destination names protected memory |
| `DT-S-PLATFORM` | The platform could not qualify the span |
| `DT-S-INTERNAL` | Reserved internal failure class |

`DT-STATUS-VALID? ( status -- flag )` admits exactly this status vocabulary.

## Calendar conversion

```forth
DT-MONTH-DAYS   ( year month -- days status )
DT-EPOCH-S>YMD  ( epoch-s -- year month day status )
DT-YMD>EPOCH-S  ( year month day -- epoch-s status )
DT-WEEKDAY      ( epoch-s -- weekday status )
```

These words validate their public inputs and use constant-time civil-date
arithmetic. Failure results are zero-filled before the status: `0 status`, or
`0 0 0 status` for `DT-EPOCH-S>YMD`.

```forth
2000 2 DT-MONTH-DAYS        \ 29 DT-S-OK
0 DT-EPOCH-S>YMD            \ 1970 1 1 DT-S-OK
2000 2 29 DT-YMD>EPOCH-S    \ 951782400 DT-S-OK
951782400 DT-WEEKDAY        \ 2 DT-S-OK (a Tuesday)
```

`DT-WEEKDAY` returns the ISO 8601 weekday of the day containing the scalar,
Monday 1 through Sunday 7. Given UTC seconds it names the UTC day; given
local seconds (a local date and time encoded with `DT-YMD>EPOCH-S`) it names
the local day.

## Signed Unix days

`DT-DAYS>YMD ( epoch-days -- year month day )` converts any signed cell of
days from 1970-01-01 to a proleptic Gregorian date. Years use astronomical
numbering, with year zero before year one. `DT-DAYS>WEEKDAY ( epoch-days --
weekday )` returns the ISO weekday of the same date, from Monday 1 to Sunday 7.

`DT-EPOCH-MS>DAY ( epoch-ms -- ms-of-day epoch-days )` splits a signed Unix
timestamp at UTC midnight. For example, −1 millisecond gives 86,399,999
milliseconds into day −1, Wednesday 1969-12-31. The JavaScript engine uses
these three words for the full range of its Date values.

## Exact formatters

```forth
DT-DATE-S          ( epoch-s destination capacity -- written status )
DT-RFC3339-UTC-S   ( epoch-s destination capacity -- written status )
```

`DT-DATE-S` writes exactly 10 bytes as `YYYY-MM-DD`.
`DT-RFC3339-UTC-S` writes exactly 20 bytes as
`YYYY-MM-DDTHH:MM:SSZ`. Neither appends a terminator.

The formatter qualifies the complete caller-advertised destination span before
writing. Invalid epochs, negative or insufficient capacities, and inaccessible
spans return `0 status` without changing any destination byte. On success only
the exact 10- or 20-byte prefix is changed; additional capacity and canaries
remain untouched.

```forth
CREATE stamp 32 ALLOT
1718465400 stamp 32 DT-RFC3339-UTC-S
\ returns 20 DT-S-OK; stamp contains 2024-06-15T15:30:00Z
```

The fixed lengths are available as `DT-DATE-S-LENGTH` and
`DT-RFC3339-UTC-S-LENGTH`. The upper scalar bound is
`DT-EPOCH-S-MAX`.

## RFC 3339 text

```forth
DT-RFC3339?           ( a u -- flag )
DT-RFC3339-ANY-CASE?  ( a u -- flag )
```

Both words say whether text is an RFC 3339 `date-time`: a full date, `T`,
hours, minutes and seconds with an optional fraction, then `Z` or a numeric
offset, as `1985-04-12T23:20:50.52Z` or `1996-12-19T16:39:57-08:00`.  The
day must exist in its month, hours run to 23, minutes to 59, and a second
may be 60, which the RFC keeps for a leap second; an offset's hours and
minutes are held to the same ranges.  The words read the text and name no
instant, so a year may run from 0000 to 9999, outside the epoch range of the
conversion words.  `DT-RFC3339?` takes `T` and `Z` in upper case only, the
limit RFC 3339 section 5.6 lets XML formats such as Atom set;
`DT-RFC3339-ANY-CASE?` also takes the lower-case `t` and `z` the RFC's
grammar allows.  The syndication writers check dates with them.

## Clock access

```forth
DT-CLOCK-VALID?  ( -- flag )
DT-NOW-MS        ( -- epoch-ms )
DT-NOW-S         ( -- epoch-s )
```

These thin BIOS accessors read the wall clock; they do not participate in
calendar conversion state. `DT-CLOCK-VALID?` is the BIOS `EPOCH-VALID?`: true
once the wall clock has been set since reset, by `EPOCH!` or by the host.
Until then `DT-NOW-MS` counts up from zero at reset and names no calendar
instant, so code that needs real dates checks `DT-CLOCK-VALID?` first. The
wall clock can also jump whenever it is set, so intervals and timeouts use
`MS@` uptime, never these words. Code that needs deterministic or
authenticated time should accept the scalar from its caller and use the
conversion/formatting words directly.

## Ownership and concurrency

The module contains no `VARIABLE`, writable table, guard, clock singleton, or
formatter workspace. Independent calls may be interleaved freely. The caller
owns every output buffer and is responsible for serializing concurrent writes
to the same bytes.

The former truncating formatters, permissive ISO parser, ambiguous `DT-NOW`
alias, and process-global calendar scratch have been removed rather than kept
as compatibility surfaces.

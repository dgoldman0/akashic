<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Scheduled actions and dispatch

Two modules carry scheduled work between Daybook, Desk and the Agent
without any of them importing another:
- [`interop/scheduled-action.f`](../../akashic/interop/scheduled-action.f)
  (`SACT-`) is the closed catalog of actions a schedule can name, and
  their operands.
- [`interop/scheduled-dispatch.f`](../../akashic/interop/scheduled-dispatch.f)
  (`SDSP-`) is the portable contract through which Daybook's runner hands
  an occurrence to Desk's broker, and through which the broker hands each
  run to the handler of its action, the Agent's for Agent runs.

## The catalog

| Action | Name | Class |
|---|---|---|
| `SACT-REMINDER` (1) | `daybook.reminder` | `SACT-MANUAL`: a due item for review; never dispatched |
| `SACT-AGENT-RUN` (2) | `agent.run.request` | `SACT-AUTOMATIC`: one bounded Agent run, started by Desk's broker under a schedule permission |
| `SACT-SCRIPT-RUN` (3) | `practice.script.run` | `SACT-AUTOMATIC`: one run of a Practice script ([practice-script.md](../runtime/practice-script.md)), started by Desk's broker under the person's approval of the script |

`SACT-NAME$ ( action -- a u )` gives an action's name and `SACT-NAMED ( a u
-- action|0 )` the action a name names, as a Practice's description names
the action each handler runs ([practice-enroll.md](../runtime/practice-enroll.md)).
Each action has one schema, `SACT-SCHEMA` (1). `SACT-CLASS ( action schema
-- class|0 )` answers 0 for anything outside the catalog, and
`SACT-OPERANDS-OK? ( action schema operands u -- status )` checks operands.
A reminder takes none. `SACT-EFFECTS-OK? ( action schema effects -- flag )`
says which effects an action's runs may have: none, or observing its
document, for an Agent run; some of observing, navigating, mutating and
persisting, and nothing else, for a script run; none for a reminder.
`SACT-LIMITS ( action operands -- effects time disclosure output )` gives
the effects and limits a [schedule permission](../runtime/schedule-permission.md)
records from checked operands: the third is an Agent run's reply bytes and
a script run's calls.

### An Agent run's operands

An Agent run's operands are variable length, so a prompt is as long as it
needs to be. The real limit is how much the chosen model's provider
accepts, which the Agent checks before a run starts.

Every field is either a cell or a string. A string is a cell holding its
length, then its bytes, zero-padded to a cell. The fields come in a fixed
order, so one request has exactly one encoding:

| Field | Rule |
|---|---|
| schema | 1 |
| flags | `SACT-F-CONTEXT` when the run reads a document, else 0 |
| effects | `CAP-E-OBSERVE` with a document, which the run only observes; else 0 |
| time ms | positive |
| disclosure bytes | positive, and at least the prompt's length, since the prompt is disclosed; Daybook sets it to the prompt and the document |
| output bytes | positive: how much of the reply is kept |
| verbosity | 0 to 3, the Agent's `ARVERB-` values |
| provider id | nonempty text without control characters |
| model id | nonempty text without control characters |
| effort id | text without control characters; empty when the model has none |
| tier id | the same |
| context locator | 320 bytes, present only with `SACT-F-CONTEXT`: one exact version of a document ([qualified locator](qualified-locator.md), exact-domain mode) |
| prompt | nonempty UTF-8; tabs and line feeds are the only control characters |

A schedule therefore names its model exactly; the run never falls back to
whatever is selected. The operands never hold a live grant, an LBIND, a
component pointer or an XT.

To build operands, fill a draft (`SACT-DRAFT-SIZE`) with addresses and
lengths through `SACT-D!` and the `SACT-D.` fields. Then call
`SACT-AGENT-ENCODE ( draft dest cap -- bytes status )`, which writes the
canonical bytes and checks them. A destination too small takes nothing,
and the call answers `SACT-S-SMALL` with the size needed.
`SACT-PROVIDER$`, `SACT-MODEL$`, `SACT-EFFORT$`, `SACT-TIER$`,
`SACT-PROMPT$` and `SACT-O.CONTEXT` read the parts back.

`SACT-SAY-MODEL ( operands append context -- )` says the model the
operands name with its effort, tier and verbosity, such as `gpt-slow, high
effort, priority tier, medium verbosity`. `SACT-SAY-LIMITS ( time
disclosure output append context -- )` says the limits, such as `10 min to
run, 101 bytes to disclose, 16384 bytes of reply`; a time is in whole
minutes, whole seconds, or milliseconds. Each passes its words to APPEND
( address length context -- ), which may grow a buffer or only count, so
Desk's approval and Daybook's details say them in the same words.

`SACT-DIGEST ( action schema operands u dest -- )` is SHA3-256 of the
domain `akashic.sched.operands.v1`, the action, schema and length as u64,
and the bytes. A [schedule permission](../runtime/schedule-permission.md)
binds this digest, so changing the model, prompt or limits needs approval
again.

### A script run's operands

A script run's operands name one script as the Practice's policy holds it,
which is what the person approves
([practice-script.md](../runtime/practice-script.md)). The policy writes them
(`PPOL-SCRIPT-OPERANDS`, [practice-policy.md](../runtime/practice-policy.md)),
and Desk compiles a run only while the policy still gives the same bytes. A
fixed head of `SACT-SCRIPT-HEAD` (112) bytes comes first, then two strings,
in the same string form as an Agent run's:

| Field | Rule |
|---|---|
| schema | 1 |
| engine | positive: the policy's engine (`PPOL-ENGINE-NATIVE`, 1) |
| version | positive: the version the script's module registered |
| effects | the effects of the rows the policy holds for the script: nonzero, and only observe, navigate, mutate and persist |
| steps, calls, changes, time ms, disclosure bytes, backlog | the script's budgets, each positive |
| rows digest | 32 bytes, not all zero: `PPOL-SCRIPT-ROWS-DIGEST`, the script's rows and triggers |
| name | nonempty text without control characters |
| code id | the same |

The operands must fill their bytes exactly, with zero padding.
`SACT-SR.ENGINE` to `SACT-SR.BACKLOG` and `SACT-SR.ROWS` address the head's
fields, `SACT-SCRIPT-NAME$` and `SACT-SCRIPT-CODE$` read the strings, and
`SACT-SCRIPT-SIZE ( name-u code-u -- bytes )` gives the size for a name and
a code id. Since the digest binds them, a changed row, trigger, budget, code
or version needs the person's approval again.

`SACT-SAY-SCRIPT ( operands append context -- )` says the budgets, such as
`4 steps, 3 calls, 1 change, 2 min to run, 4096 bytes to disclose, a backlog
of 25`. `SACT-SAY-GRANT ( action time disclosure output append context -- )`
says what a permission grants from `SACT-LIMITS`: for a script run its
time, disclosure and calls, `2 min to run, 4096 bytes to disclose, 3 calls`;
for another action what `SACT-SAY-LIMITS` says.

### Outcomes and reasons

Daybook, Desk and the Agent report a run's end with one closed vocabulary.
`SACT-OUTCOME-OK? ( outcome reason -- flag )` accepts only these pairs:

| Outcome | Reasons |
|---|---|
| completed | none |
| blocked | not approved, revoked, changed, another Practice, Agent unavailable, model unavailable, too large for the model, out of room, invalid, a run already in progress, document unavailable, script runner unavailable, a binding or its owner cannot be used |
| not started | missed, Desk restarted before it ran |
| cancelled | revoked, by you, Desk shut down |
| stopped for review | asked to use a tool, asked for approval, the document changed |
| ran out | time, reply too long, over the disclosure limit, out of steps, out of calls, out of changes |
| failed | provider error, provider did not start, document unreadable, internal error, a binding or its owner cannot be used, its step trapped, its step answered an invalid value, a call was refused |
| indeterminate | interrupted, Agent's record uncertain, Agent has no record, conflicting request |

A script run's own reasons are `SACT-R-RUNNER`, `SACT-R-BINDING`,
`SACT-R-TRAPPED`, `SACT-R-STEP-INVALID`, `SACT-R-REFUSED`, `SACT-R-STEPS`,
`SACT-R-CALLS` and `SACT-R-CHANGES`; it shares the others, such as time and
disclosure, with an Agent run.

`SACT-OUTCOME$` and `SACT-REASON$` give each a short phrase for display.
`SACT-LINE-OK?` checks single-line display text such as titles and
summaries.

## The dispatch contract

### Requests

A request is a fixed header (`SDSP-REQUEST-HEAD`, 288 bytes) followed by
three strings:
- the schedule's title;
- its trigger, a summary of when it runs;
- its operands.

The header holds:
- the action and schema;
- the Practice;
- the store's identity, and the schedule's RID and revision;
- the occurrence id and kind, and the dispatch key;
- the permission's RID and revision;
- the operand and trigger digests;
- the tail length and the size the request was made for.

A request holds no object, pointer or callback, so it can be copied byte
for byte.

To build one:
1. Size it with `SDSP-REQUEST-SIZE`.
2. Clear it with `SDSP-REQUEST-INIT`.
3. Fill the header through the `SDSP-R.` fields.
4. Append the title, trigger and operands with `SDSP-TAIL+`.

The dispatch key is `SDSP-KEY ( store rid id dest -- )`: SHA3-256 of the
domain `akashic.daybook.dispatch.v1`, the store's identity, the schedule
RID and the occurrence id as u64. There is one key per occurrence, and the
Agent maps it to exactly one run in its
[run store](../tui/applets/agent/dispatch-store.md).

`SDSP-REQUEST-OK? ( request occurrence? -- status )` checks a request
whole:
- its recorded size;
- an automatic action;
- a store, a schedule and a positive revision;
- a nonempty one-line title, a one-line trigger, and valid operands whose
  digest matches the header.

A request that hands over an occurrence must also name the Practice, an
occurrence kind (on time, missed or Run Now), a positive occurrence id, and
that occurrence's own dispatch key. Any other request, such as an approval
or a standing check, names no occurrence. It may leave the Practice for
Desk to supply.

### Responses

A response (`SDSP-RESPONSE-SIZE ( capacity -- bytes )`) holds:
- the outcome and reason;
- the run's RID;
- the permission's RID and revision, and the Practice that approved it;
- a summary of up to the capacity the caller set.

A summary never holds run content. `SDSP-SUMMARY!` answers `SDSP-S-SMALL`
when the summary is longer than the capacity, and records its length so
the caller can ask again with room for it.

### The client

Desk fills a client record (`SDSP-CLIENT-SIZE`) with
`SDSP-CLIENT-INIT ( context client -- )` and the `SDSP-C.` word fields, and
lends it to the sources of scheduled work its Practice names; Daybook's
resident gives it to Daybook's service, and the Practice's script runner
keeps it for its scripts. Each word answers
`SDSP-S-UNAVAILABLE` when the client is missing, damaged, or lacks that
word. Desk's [broker](../tui/applets/desk/schedule-broker.md) fills it,
and `SDSP-CLIENT-FINI ( client -- )` frees what it keeps once the broker
closes.

Each source gives the client one word back: `SDSP-LABEL! ( xt context
client -- status )` names its label word `( rid context -- address length
)` under its own context, replacing the one that context gave before, and
an XT of 0 withdraws it. The client keeps a word for each context, in a
table that grows with them, so it answers `SDSP-S-NOMEM` when the table
cannot grow. `SDSP-LABEL ( rid client -- address length )` asks the words
in the order they were given and answers the first name one gives a
schedule, or 0 0 when none does, so that Desk's screens name each
permission by its own source's words: a Daybook schedule's title, a
script's label.

`SDSP-GRANTS ( client -- n )` is a number the broker moves on whenever it
grants or revokes a permission, the permission store's generation. A
source that keeps something open while a request stands approved, as the
script runner keeps a script's watches, compares it with the number it
saw last and asks again how its requests stand only when it moved; a
client without that word answers 0.

| Word | Effect | Answers |
|---|---|---|
| `SDSP-SUBMIT` | `( request response client -- status )` | started, waiting, ended, invalid, unavailable |
| `SDSP-STATUS` | `( key response client -- status )` | running, waiting, ended, unknown, unavailable, small |
| `SDSP-CANCEL` | `( key client -- status )` | ok, unknown, invalid, unavailable |
| `SDSP-ASK` | `( request client -- ask-id status )` | pending, allowed, invalid, unavailable |
| `SDSP-ASKED` | `( ask-id response client -- status )` | pending, allowed, refused, gone |
| `SDSP-CHECK` | `( request client -- standing status )` | standing: approved, none, withdrawn, changed, another Practice, unavailable |
| `SDSP-MODELS` | `( buffer capacity client -- bytes status )` | a model list, or small |
| `SDSP-DESCRIBE` | `( locator facts client -- status )` | ok, small, invalid, unavailable |
| `SDSP-WATCH` | `( request trigger authority client -- standing status )` | standing as `SDSP-CHECK`; ok, invalid, nomem, unavailable |
| `SDSP-GRANTS` | `( client -- n )` | the permissions' generation, 0 without the word |

`SDSP-DESCRIBE` asks the owner of the document a locator names what it is
now. It fills a facts record (`SDSP-FACTS-SIZE`, set up by
`SDSP-FACTS-INIT ( address cap facts -- )` with a title buffer) with the
title, the current revision (`SDSP-F.REVISION`) and the size
(`SDSP-F.SIZE`). `SDSP-FACTS-TITLE$` reads the title back. A title longer
than the buffer answers small, with its length in `SDSP-F.TITLE-U`; the
resource contract bounds titles by `RCON-TITLE-MAX`, so a buffer that size
always holds one. The broker answers it by attaching the document through
its owner, describing it as Desk itself, and letting it go at once.

`SDSP-WATCH` asks for the authority under which the runner of a Practice's
scripts follows the feed of trigger `trigger`, its index in the policy's
Triggers table, of the script whose run `request` asks for, a request that
names no occurrence. The broker answers how the request stands, and only
when it stands approved does it fill `authority`, an authority record
(below): a facet with the trigger's feed alone, observe only, narrowed to
the binding the trigger follows, and a read-only Mandate that lasts the
activation. It lends the record's child Context until the runner gives it
back with the release word. The status is invalid for a request of another
action, one that names an occurrence or a negative trigger, and for a
watch Desk cannot compile, nomem when there was no room for it.

### The handler

A component that runs one kind of scheduled action fills a handler record
(`SDSP-HANDLER-SIZE`) with `SDSP-HANDLER-INIT ( context handler -- )` and
the `SDSP-H.` word fields, and registers it with Desk's
[broker](../tui/applets/desk/schedule-broker.md) for that action, as the
Practice's policy allows. `SDSP-HANDLER-VALID?` checks a record's header,
and `SDSP-H-WORD ( handler slot -- context xt | 0 )` gives the word at a
slot with its context; a missing, damaged or moved record has no words.

| Word | Effect |
|---|---|
| start | `( request authority source response context -- status )` |
| status | `( key response context -- status )` |
| cancel | `( key reason context -- status )` |
| models | `( buffer capacity context -- bytes status )` |
| idle? | `( context -- flag )` |
| vet | `( request context -- reason\|0 )` |

Start gets a request, the authority the broker compiled for the run, and
`source`: a resource client for the document the run names, lent for that
start alone, or 0. It answers as status would after
the attempt:

| Answer | Meaning |
|---|---|
| started | The run started, and the response names it. |
| waiting | It cannot start a run now. It keeps this run's place in line until start or cancel names the dispatch key again. |
| running, ended, small | A run with that dispatch key already exists. |
| ended | It refused, and the response says why. |

Any other answer means it could not answer. Status, cancel and models
answer as the client's words do, and a response names the run's
permission. Cancel ends a run for `reason`, or gives up a waiting run's
place. Idle? says whether start could start a run now. Vet says why the
handler could not run an approval's request, which names no occurrence,
as an `SACT-R-` reason, or 0 when it could.

The authority record (`SDSP-AUTHORITY-SIZE`) holds the Practice head, the
child Context, the Mandate and the facet the broker compiled for one start
or one watch, the broker's release word with its context, and the caller:
the component instance the requests made under the authority name, Desk's
own for a script, as Desk's authority service names it for the Agent, or
0 for none (`SDSP-AUTH.` fields). The record for a start is the broker's
scratch, and so are the Mandate and the facet any record points at, until
the broker is next called: their taker copies what it needs of them.

The broker owns the child Context. A handler that does not start the run
drops every reference it holds to the Context before start answers, and
frees only what it made itself; the broker then frees the Context. A
handler that starts the run keeps the Context for it until the run has
ended and nothing of the handler's refers to it any more, and then calls
the release word `( child release-context -- )` with it, and the broker
frees it. So the broker hears of every run's end, a cancelled run's too,
and frees each Context itself.

### Model lists

A model list holds:
- a count;
- the provider id;
- for each model:
  - its id, label and flags (`SDSP-M-VERBOSITY`);
  - its efforts and its tiers, each as a count followed by an id and a label
    for each one.

Check it with `SDSP-LIST-OK? ( list u -- flag )` before reading it. The
`SDSP-LIST-`, `SDSP-MODEL-` and `SDSP-CHOICE-` words then read it without
leaving its bytes. Desk writes lists with `SDSP-PUT` and `SACT-STR!`.

## Qualification

`local_testing/test_scheduled_action.py` (84 tests, native executor)
checks:
- the catalog;
- the words a run's model and limits, a script run's budgets and a
  permission's grant are said in, each part reaching the appender with its
  context;
- the canonical bytes against a Python encoder, including a prompt with
  tabs, line feeds and multibyte text;
- a script run's operands from a Python encoder, read by the catalog's
  words, and the limits a permission records from them;
- every refusal of malformed operands and drafts, a script run's among
  them, and the effects each action's runs may have;
- the operand digest and dispatch key against `hashlib`;
- every outcome and reason pair against the table above;
- requests and each rule they are checked against;
- responses;
- clients without words, or with a damaged header, the watch and grants
  words among them;
- label words from several sources, each replaced or withdrawn by its own
  context, asked in the order they were given;
- model lists, including truncated ones and ones with trailing bytes.

The handler record and the authority record are checked through the
broker that uses them, in `local_testing/test_schedule_broker.py` with a
fake handler and in `local_testing/test_desk_schedule_agent.py` with the
Agent's dispatcher.

Disabling any one of 27 guarded behaviors makes a test fail, as does
disabling any one of 14 in the words a run's model and limits are said in,
which Desk's approval tests check too.

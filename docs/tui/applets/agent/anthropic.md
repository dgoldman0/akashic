<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Native Anthropic Messages Provider

The Anthropic provider runs the Agent on Claude through Anthropic's Messages
API, entirely in native Akashic over KDOS's TLS transport. Like the OpenAI
provider, it invokes no Python, host bridge or emulator service, and it
works with an API key the user makes in the Claude Console. A claude.ai
plan does not include API use, so the provider has no sign-in flow.

## Modules

```text
akashic/tui/applets/agent/providers/anthropic/config.f
akashic/tui/applets/agent/providers/anthropic/request-codec.f
akashic/tui/applets/agent/providers/anthropic/event-codec.f
akashic/tui/applets/agent/providers/anthropic/messages.f
akashic/tui/applets/agent/providers/anthropic/models.f
akashic/tui/applets/agent/providers/anthropic/source.f
```

`messages.f` implements the provider-neutral `APROV` callbacks over an `NIO`
port. `request-codec.f` writes request bodies, `event-codec.f` reads the
server-sent events of a reply, and `models.f` is the model catalog, the
provider's run-settings port. `source.f` owns the whole construction
environment in one allocation: the configuration, the catalog, a zeroizing
credential with its API-key adapter, and a KDOS TLS transport.

```forth
REQUIRE tui/applets/agent/providers/anthropic/source.f

: USE-ANTHROPIC  ( -- )
    ANTHROPIC-SOURCE-NEW
    0<> ABORT" Anthropic source allocation failed"
    AGENT-SOURCE! ;
```

To offer Anthropic beside other providers, add its source to a choice
(`provider-choice.f`, described in [provider.md](provider.md)); the
`agent-providers-ui` harness profile runs the Agent with Anthropic and
OpenAI that way.

Three modules serve every provider that speaks to a remote model.
`tool-wire.f` names a capability for the wire: the first 55 bytes of its
id, with each byte other than a letter, digit, underscore or hyphen made an
underscore, then an underscore and eight hexadecimal digits of the id's
FNV-1a hash. The name stays within the 64 bytes both APIs allow, and a
call's name finds its capability again. `instructions.f` holds the Agent's
system instructions, which the Anthropic and Codex providers send.
`config-text.f` keeps a configuration's text whose length no format sets,
such as a path, a model or instructions, in a field sized to its value.

## Requests

Each request is `POST /v1/messages` to `api.anthropic.com` on port 443,
with `stream: true`. Its head carries `anthropic-version: 2026-10-21`, the
betas the configuration asks for in `anthropic-beta`, and the API key in
`x-api-key`. The provider borrows the key from the credential for the one
callback that writes it (`AAUTH-WITH-ACCESS`, then `HREQ-SECRET-HEADER`),
and clears the head once it is sent. The body holds, in order:

- `model`, `max_tokens` and `stream`;
- `system`, the Agent's instructions;
- `thinking: {"type": "adaptive"}`, with `block_binding` set to
  `prefix_mismatch_behavior: "drop_block"` under the
  `thinking-binding-controls-2026-08-01` beta;
- `output_config.effort`, always set, so a request never depends on the
  API's default;
- `fallbacks: "default"` under the `server-side-fallback-2026-07-01` beta,
  for models that have server-side fallback;
- `cache_control: {"type": "ephemeral"}`, which caches the conversation's
  prefix from one request to the next;
- the tools of the turn's gateway, each a name, a description and the
  capability's input schema, with `tool_choice: {"type": "auto"}`; a turn
  without a gateway sends neither;
- `messages`.

`max_tokens` is 64,000, or the turn's own output limit when that is
smaller, which leaves the model room to think as well as reply. The
provider sends no `temperature`, `top_p` or `top_k`, which these models
refuse, never ends `messages` with an assistant prefill, and never forces a
tool, which they also refuse.

Every buffer a request needs grows to what it holds. Each encoder writes
into the buffer it is given and, when that is too small, returns the length
it needs with `ANTREQ-S-CAPACITY`. `ANT-TURN-RUN-U` gives the exact bytes a
turn's prompt and reference take, which the provider reports through
`APROV-INPUT` with a room of -1. A reference document goes in the same user
message as the prompt, ahead of it: first a text block saying that the next
text is a reference document to read as data, then the document's text.

## Conversations and thinking

Claude's thinking blocks come back with empty text and a signature, and a
later request must send each one back unchanged, after a conversation that
has only grown at its end. The provider keeps every run's messages exactly
as they went and came: the user's turn, each assistant message rebuilt from
its stream, and each message of tool results. An assistant message's blocks
are the `content_block_start` objects the stream sent, with the text,
thinking, signature or tool input their deltas brought written in, still
escaped as the API sent them. When the run ends, its messages enter the
model context as one provider item named `messages`, which the
conversation snapshot keeps byte for byte.

A request's history replays those items in order, so a run goes back
exactly as it went. A run another provider made, or one made before the
Agent switched providers, goes back as plain user and assistant text, and
tool items go back only inside the runs that made them. The runtime drops
a failed or cancelled run's items, so a run that did not finish never
reaches a later request. Should a replayed block meet a conversation that
changed, `drop_block` makes the API drop that block rather than refuse the
request.

Signatures can be long, so nothing on the way holds a fixed size: the
event-stream parser (`net/sse.f`) grows its line and data buffers to an
event's length and frees them with the session, the event codec reads
values in place, and the model context checks a provider item's JSON at
its own length rather than under the 64 KiB gate of `JSON-VALID?`. The
conversation snapshot is sized to what it holds as well
([persistence.md](persistence.md)), so only memory bounds a run's messages,
signatures included, and a reply's text.

## Replies

`event-codec.f` reads each event's JSON: `message_start`,
`content_block_start`, `content_block_delta` (text, thinking, signature and
`input_json_delta`), `content_block_stop`, `message_delta` with its stop
reason, `message_stop`, `ping` and `error`. Text deltas reach the runtime
as they arrive, joined into one text event per poll, so a read holding
many deltas posts one event to the runtime's queue rather than dozens.

The stop reason decides what follows:

| Stop reason | What the provider does |
|---|---|
| `end_turn`, `stop_sequence` | Ends the run, its reply and its messages recorded |
| `tool_use` | Runs the calls, then continues the run with their results |
| `refusal` | Fails the run: "Claude declined the request", with the category and explanation when the API gives them |
| `max_tokens` | Fails the run: the reply reached its output limit |
| `model_context_window_exceeded` | Fails the run: the conversation is longer than the model's context window |

A response that stops for tool use can hold several `tool_use` blocks. The
provider hands the runtime one call at a time, through the tool gateway and
its approval policy. A call naming no tool the turn offers, or with input
that fails the tool's schema, gets an error result of the provider's own.
Once the last result is in, every result goes back in one user message,
each with `is_error` when its call failed, and the run continues.

An `error` event, such as `overloaded_error`, fails the run with the API's
type and message. An HTTP error shows the message of the API's error
object, kept whole however long the body, or the status when the body
holds none. A request whose sending
fails is sent once more on a fresh connection.

With server-side fallback, a response can hold `fallback` blocks, each where
a model that declined gave way to another. Before the last of them the
provider keeps only text and fallback blocks: the declining model's
thinking and tool calls are dropped, as the API asks.

## Models

The catalog is fixed, so it is ready at once and asks the API for nothing.

| Model | Id | Server-side fallback |
|---|---|---|
| Claude Opus 5.5 (default) | `claude-opus-5-5` | yes |
| Claude Sonnet 5.5 | `claude-sonnet-5-5` | yes |
| Claude Haiku 5.5 | `claude-haiku-5-5` | no |

Each model takes the efforts low, medium, high, xhigh and max, and starts at
medium, the API's own default for Claude Opus 5.5 and Claude Haiku 5.5,
which the request still states. None has a service tier or a verbosity
setting. Choosing a model writes its id, its effort and whether to ask for
fallback into the provider's configuration. Claude Haiku 5.5 has no
server-side fallback, so its requests carry no `fallbacks` field. A
designated turn runs on a copy configured the same way (`ANTMC-DESIGNATE`),
and the selection stays as it was.

The configuration keeps its host in the 253 bytes a DNS name may have and
its effort in a field sized to the API's words. Its path, model and system
prompt are text fields sized to their values (`config-text.f`): a field
borrows a literal and owns a copy of anything else, so only memory bounds
them. `ANTC-COPY` gives a copy text of its own and `ANTC-FREE` frees it;
the provider, its sessions and the source copy and free their
configurations that way, and a copy that memory cannot hold fails with
`ANTR-S-NOMEM`.

## Credentials

The key goes through the Agent's masked entry, Ctrl+K, as the OpenAI key
does: the prompt's buffer is zeroed on submit, cancel and shutdown, and
the runtime hands the key to the source's API-key adapter
(`ARUNTIME-AUTH-SET`). The key lives in memory only. The provider never
prints it, adds it to a transcript or stores it in a file, and
`ARUNTIME-AUTH-CLEAR` zeroes the credential.

`api.anthropic.com` verifies against the machine's global root set, as
every public host does; the source installs no trust root.

## Checks

- `test_anthropic_codec.py` checks the request codec's bytes, from a
  turn's run message to a whole request, the replayed history and the
  exact length at the encoder's capacity, and the event codec over
  synthetic events of every kind, malformed ones and a 150 KB signature.
- `test_anthropic_provider.py` runs whole turns through the Agent's
  runtime over a scripted transport double. A tool turn sends its thinking
  block back byte for byte with the tool call and its result, and the next
  turn sends the run back exactly. The snapshot keeps a 120 KB signature
  byte for byte. Other turns cover several calls, a call to no tool, input
  that fails its schema, a fallback, a refusal, an overloaded error, HTTP
  401 and 502 replies, a reply cut off at its limit, a stream that ends
  early, many small deltas in one read and a chunked stream. The catalog
  and the source are checked apart.
- `test_agent_provider_choice.py` runs the provider through a choice with
  OpenAI's source, and the run settings' Provider field.
- `test_sse_growth.py` checks the event-stream parser's growing buffers.

Every fixture is synthetic: no key is real, and no traffic was recorded
from an account.

## Live check

The `anthropic-live` profile runs one tool turn and a follow-up against
`api.anthropic.com` through the provider, its source and the Agent's
runtime. It reaches Anthropic's servers and costs money, so only a person
runs it, with the user-mode network, slirp, which needs no
administrator rights or TAP device, and an API key:

```bash
read -rsp 'Anthropic key: ' ANTHROPIC_API_KEY && echo && export ANTHROPIC_API_KEY
python3 akashic/local_testing/akashic_tui.py smoke --profile anthropic-live \
  --nic slirp --max-steps 30000000000 --timeout 900
unset ANTHROPIC_API_KEY
```

`read -rsp` asks for the key and takes it without echoing it or leaving it
in the shell's history.

The smoke command reads the key from `ANTHROPIC_API_KEY` when it runs, and
without one it stops before it builds an image, makes the network card or
reaches any server. The
guest names a buffer on its screen and waits; the command writes the key
there, then its length, and the guest hands it to the runtime as the
masked entry does and zeroes the buffer. The image, the screen and the log
never hold the key. The first turn asks the model to call a capture tool
once; the second asks what it recorded, which sends the first run back
with its thinking. Each turn is judged by its reply, its last assistant
message: the runtime opens the reply as the turn starts, so a tool turn's
call and result follow it. For each run the check prints its messages'
size, its thinking blocks and its longest signature, then clears the key,
checks that the credential is zeroed, and ends with `ANTHROPIC LIVE PASS`.

It passed on 2026-11-29 with 11 checks in 28 seconds. The tool turn's run
took 1,634 bytes, with one thinking block whose signature is 984 bytes; the
follow-up's run took 209 bytes, without thinking.

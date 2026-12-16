<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Akashic

**A standard library for KDOS / [Megapad-64 Forth Machine](https://github.com/dgoldman0/megapad/), written entirely in Forth.**

Akashic provides a self-contained Forth software stack for building applications
on the 64-bit KDOS environment: numeric primitives, audio synthesis, 2D
rendering with font rasterization, HTTP clients and servers, document and CSS
engines, reactive UI, concurrency primitives, and AT Protocol foundations.

Everything targets the Megapad-64 cell size (8 bytes), uses the KDOS memory model (dictionary, heap, XMEM, and hardware-banked memory), and follows a consistent set of conventions described below.

---

## Status

Assume everything is rough draft, both in this project and in the megapad project.

Feel free to drop by and discuss this project in the Tinkerers Guild channel of the Barayin-Adamah server: https://discord.gg/AnrXxhs3b2

## Architecture at a Glance

Modules are organized as a layered dependency graph and load declared
dependencies through `REQUIRE`. Image and package qualification validates the
actual closure rather than relying on this overview as an acyclicity claim.

```
atproto ─────── cbor ──────────────────────────┐
   │                                           │
   ├── net (http, ws, url, headers, base64)    │
   │    │                                      │
   │    └── utils (json, string, toml, yaml,   │
   │              datetime, table)             │
   │                                           │
web (server, router, middleware, template) ─────┤
   │                                           │
liraq (uidl, lel, state-tree, lcf, profile)    │
   │                                           │
   ├── sml (core, tree)                        │
   │                                           │
   ├── dom ─── css (css, bridge) ─── markup    │
   │                                           │
   ├── render ─── font ─── text               │
   │    │                                      │
   │    └── math (fp16, fp32, vec2, mat2d,    │
   │              trig, fft, simd, color, …)   │
   │                                           │
   └── audio (synth, osc, env, fm, fx, …)      │
        │                                      │
        └── math  ─────────────────────────────┘
                                               │
concurrency (channel, event, rwlock, semaphore) ┘
```

At the base sits **math/**, which supplies the numeric types everything else relies on. **audio/** and **render/** both draw heavily from math. **dom/**, **css/**, and **markup/** form a document processing spine. **liraq/** sits on top, consuming DOM, SML, and state-tree to drive reactive user interfaces. **net/** and **web/** provide the networking layers. **atproto/** provides partial Bluesky/AT Protocol foundations over net, CBOR, and JSON; Streams owns the bounded application-facing feed model.

**concurrency/** is a standalone pillar — it talks only to KDOS spinlocks and events, and any module that needs inter-task communication pulls it in independently.

---

## Module Guide

### math/ — Numerics, Geometry, DSP, and Cryptography

Megapad-64's tile engine provides hardware FP16 arithmetic (IEEE 754 half-precision, 10-bit mantissa). Akashic builds the rest of the numeric tower on top of it:

- **FP16 and FP16-ext** — core half-float words plus extended operations (square root, reciprocal, comparison chains). This is the default precision for coordinates, colors, and audio samples across the library.
- **FP32** — software-emulated single-precision float for situations that need more mantissa bits. Used by the LEL expression evaluator and some statistics routines.
- **Fixed-point** — 16.16 fixed-point for pixel-exact layout math where half-float rounding is too coarse.
- **Vectors and matrices** — `V2-` 2D vector operations and `M2D-` 2×3 affine matrices, both in FP16. Dot, cross, normalize, rotate, scale, invert.
- **Trigonometry** — `TRIG-SIN`, `TRIG-COS`, `TRIG-SINCOS`, `TRIG-ATAN2` via table lookup and linear interpolation, operating in FP16.
- **Color** — RGBA8888 packing/unpacking, HSL↔RGB conversion, alpha blending in FP16, palette generation. The packed 32-bit format is the currency of the render pipeline.
- **Bézier curves** — quadratic and cubic evaluation, flattening to line segments (used by the font rasterizer's contour walker and general vector drawing).
- **FFT** — radix-2 Cooley-Tukey, in-place decimation-in-time on paired FP16 arrays. Twiddle factors are computed on-the-fly via `TRIG-SINCOS` rather than stored, avoiding accumulation error in 10-bit mantissa. Forward/inverse transforms, magnitude, power spectrum, convolution, and cross-correlation.
- **SIMD** — access to the 512-bit tile engine's six vector modes. Raw lane read/write, horizontal reduce, batched multiply-accumulate, and high-level helpers for bulk FP16 operations.
- **Statistics and regression** — running mean/variance/stddev, Welford's online algorithm, min/max tracking, histograms, linear regression, polynomial fit, time-series moving averages (SMA, EMA, DEMA), and advanced statistics (skewness, kurtosis, percentiles).
- **Probability** — discrete and continuous distributions, random sampling.
- **DSP filters** — biquad coefficients (low-pass, high-pass, band-pass, notch, peaking EQ), shared with the audio synth.
- **Cryptography** — a protocol-neutral caller-span utility plus checked
  platform entropy and one-shot SHA-256 and SHA-512 over the chip accelerator.
  The shared span boundary rejects unmapped and platform-protected memory
  without pretending to prove allocator ownership. Entropy delegates that
  physical policy and health enforcement to BIOS rather than duplicating
  MMIO access; hashing provides multi-span input, scoped ownership, and
  failure cleanup. Caller-owned HMAC-SHA-256 stages its digest and zeroes
  key-bearing workspace before a successful return. Ed25519 consumes the
  checked SHA-512 boundary without exposing an ambient streaming context.
  The generic JOSE layer begins with a state-free, canonical unpadded
  Base64url codec rather than reusing the permissive network decoder, plus
  bounded caller-owned JSON mechanics with strict Unicode, duplicate-key,
  and transactional publication rules. Caller-owned NIST P-256 key and point
  operations keep the chip Field ALU transaction across each complete
  computation, use fixed 256-round scalar schedules, and reject aliases with
  every lower cryptographic scratch and ownership region. Deterministic
  ECDSA-P256 builds fixed-width JOSE signatures with RFC 6979 nonces and
  verifies them through the same caller-owned hardware-backed boundary.
  Strict public P-256 JWK parsing, canonical emission, and RFC 7638
  thumbprints provide protocol-neutral key representation above that curve
  layer, while strict compact JWS composes canonical Base64url, protected
  JSON, and ES256 without importing JWT or OAuth claim policy. The standalone
  OAuth utility layer begins with checked RFC 7636 PKCE S256 generation and
  derivation backed by hardware entropy and SHA-256. A separate stateless
  form-component codec supplies bounded `application/x-www-form-urlencoded`
  serialization and strict decoding without inheriting the legacy URL
  builder's global scratch.
  Opaque access, refresh, and identity tokens live in caller-owned guarded
  storage with staged replacement and zeroization. Refresh-token rotation uses
  a caller-owned one-shot descriptor bound to the exact token object,
  generation, and nonce; no unleased refresh borrow or ordinary update path
  bypasses that transaction. Standalone RFC 9449 DPoP proof
  construction derives its public JWK, obtains a fresh entropy-backed `jti`,
  hashes token68 credentials for `ath`, and signs transactionally with the
  hardware-backed ES256 stack. Strict authorization-server metadata parsing
  retains bounded endpoint, scope, client-authentication, signing-algorithm,
  PKCE, PAR, response-issuer, and client-metadata capabilities without
  importing transport, discovery, AT Protocol, or application policy.
- **Sorting and interpolation** — in-place quicksort, linear/cubic interpolation, search utilities.

### audio/ — Synthesis, Sequencing, and Audio I/O

A complete audio synthesis toolkit built on FP16 PCM buffers. The signal flow follows a classic modular architecture:

**Oscillators** (`osc.f`) generate the raw waveforms — sine, sawtooth, square, and triangle — from a phase accumulator. Each oscillator is a small descriptor (frequency, phase, shape) that writes a block of FP16 samples into a PCM buffer.

**Envelopes** (`env.f`) provide ADSR amplitude shaping. Attack, decay, sustain, and release are specified in FP16 time-per-stage; the envelope multiplies an oscillator's output sample-by-sample.

**Subtractive synthesis** (`synth.f`) wraps one or two oscillators, a resonant biquad filter (low-pass, high-pass, or band-pass using Robert Bristow-Johnson coefficients from math/filter), and two ADSR envelopes (amplitude and filter cutoff modulation) into a 72-byte voice descriptor. The caller creates as many voices as needed for polyphony. `SYNTH-NOTE-ON` sets frequency and velocity; `SYNTH-RENDER` fills a buffer.

**FM synthesis** (`fm.f`) implements 2-operator and 4-operator frequency modulation with configurable modulation indices and operator ratios.

**Effects** (`fx.f`) provide delay, feedback delay, chorus, and reverb. **LFO** (`lfo.f`) is a low-frequency oscillator for parameter modulation. **Noise** (`noise.f`) generates white and pink noise. **Portamento** (`porta.f`) handles pitch glide between notes. **Karplus-Strong** (`pluck.f`) models plucked-string synthesis with a delay line and low-pass filter.

**Mixing** (`mix.f`) sums multiple PCM buffers with per-channel gain and panning. **Signal chains** (`chain.f`) connect generators and effects into a processing graph.

**Polyphony** (`poly.f`) manages note allocation across a pool of voices — note stealing, voice age tracking, release priority.

**Sequencer** (`seq.f`) drives patterns of note-on/note-off events over time, ticked forward by the caller.

**MIDI** (`midi.f`) parses MIDI messages (note on/off, control change, program change, pitch bend) and translates them into sequencer events.

**WAV** (`wav.f`) encodes and decodes RIFF/WAV files, converting between PCM buffers and byte streams for storage or network transmission.

### render/ — Surfaces, Drawing, Layout, and Image Codecs

The render pipeline turns data into pixels. At its core is the **surface** — an RGBA8888 pixel buffer described by an 80-byte descriptor (width, height, stride, data pointer, clip rectangle). All drawing operations write into surfaces.

**Drawing primitives** (`draw.f`) provide filled and outlined rectangles, horizontal and vertical lines, and arbitrary pixel writes — all clip-aware. **Line drawing** (`line.f`) implements Bresenham's algorithm. **Paint** (`paint.f`) adds flood fill.

**Compositing** (`composite.f`) is entirely integer-math — no floating-point in the inner loop. It implements the full Porter-Duff family (source-over, source-in, source-out, source-atop, XOR) plus blend modes (multiply, screen, overlay, darken, lighten). A fast-path bulk scanline operation (`COMP-SCANLINE-OVER`) composites entire rows. Monochrome glyph blitting (`COMP-BLIT-MONO`) is the bridge between the font rasterizer and the surface.

**Box model** (`box.f`) builds a CSS-like box tree from DOM nodes — content, padding, border, and margin rectangles with FP16 dimensions.

**Layout** (`layout.f`) takes a box tree and a viewport size and resolves positions: block flow, inline flow, width/height calculation, margin collapsing — enough of CSS 2.1 to render real documents.

**Image codecs**: BMP (`bmp.f`) writes Windows bitmap files with proper row padding. QOI implements the Quite OK Image format — a modern, fast, lossless codec. Its decoder (`qoi.f`) works a chunk of the file and a row of the picture at a time and needs nothing else; the encoder (`qoi-encode.f`) writes a surface.

**DOM-to-BMP** (`dom2bmp.f`) is the end-to-end glue. Given an HTML string and a viewport size, it parses HTML into a DOM tree, extracts `<style>` tags, builds a box tree, runs layout, paints into a surface (including text via the font pipeline), and encodes the result as a BMP:

```
HTML string → markup parser → DOM tree → CSS style resolution
  → box tree → layout → paint (with font raster) → BMP bytes
```

### media/ — Sources, File Kinds, and Pictures

The media layer is what a viewer stands on, below any widget. A **media source** (`source.f`) is the bytes of one thing, read at any offset; a VFS file (`vfs-source.f`) and bytes already in memory are the first kinds. **Kinds** (`kind.f`) tell what a file is from its first bytes, then its name: QOI, PNG, JPEG, GIF, BMP and WAV by signature, then text (valid UTF-8 with no NUL), HTML by its opening tag or name, and binary otherwise.

A **picture copy** (`picture.f`) is one picture no larger than a size its caller asks for, as RGBA8 rows with the SHA3-256 digest of those bytes. It decodes in bounded steps, scales down by alpha-weighted averaging as it decodes, never enlarges, and takes exactly the memory that copy needs from the caller's memory source. Each user asks for the size it shows: a text-mode view a couple of pixels a cell, a rich terminal what its pixel answer said. Only QOI decodes so far.

A **document** (`document.f`) is text read top to bottom with its structure: headings, paragraphs, code, rules and figures, inside quotes and list items, with what each character means and where its links go. A reader finds the structure in one pass over a source, and a block's text is read again only when a view reaches it; `markup/markdown.f` is the first reader.

On top of it, the TUI's **media widget** (`tui/widgets/media.f`) shows a file the way its kind is shown — a **picture widget** (`tui/widgets/picture.f`) drawing the picture in half-block cells, a text area holding the whole file, or the file's facts — and UIDL makes one from each `<media>` element, decoding pictures from the host's per-pass service. The **document view** (`tui/widgets/document.f`) shows a document on the rows a rich terminal gives it too, scrolls by rows, follows links, and draws each figure with a picture widget.

### font/ — TrueType Parsing, Rasterization, and Caching

**TTF parsing** (`ttf.f`) reads TrueType font files by walking the table directory and extracting the tables the rasterizer needs: `head` (units-per-em, index format), `maxp` (limits), `cmap` (character-to-glyph mapping, format 4 segment arrays), `loca` (glyph offsets), and `glyf` (glyph outlines). Composite glyphs (glyphs built from other glyphs) are supported.

**Rasterization** (`raster.f`) converts glyph outlines to pixels using even-odd scanline fill with configurable N×N supersampling (default 6×6). The contour walker handles TrueType on-curve and off-curve points: consecutive off-curve quadratic Bézier control points generate implied on-curve midpoints per the TrueType spec, then `BZ-QUAD-FLATTEN` from math/bezier breaks curves into line segments. Each output pixel gets 0–255 coverage from the supersampling grid; the caller's alpha blending (via `COMP-BLIT-MONO`) composites the glyph onto the background.

**Glyph cache** (`cache.f`) avoids re-rasterizing the same glyph at the same size. Keyed by glyph index and pixel size, it stores pre-rendered bitmaps and metrics for fast repeated drawing.

### text/ — UTF-8 and Text Layout

`utf8.f` handles encoding, decoding, and validation of UTF-8 byte sequences — the interchange format for all string data in Akashic. `layout.f` does word-wrap text layout: given a string, a font, and a line width, it produces positioned glyph runs ready for the rasterizer.

### dom/ — Document Object Model

An arena-backed DOM with five node types: element, text, comment, document, and document fragment. Each node is a compact fixed-size descriptor. The arena allocator avoids per-node heap allocation — the entire tree is destroyed in one `ARENA-DESTROY` call.

The DOM supports the usual tree operations (create, append, insert, remove, clone, traverse) plus query methods like `DOM-GET-BY-TAG` and `DOM-GET-BY-ID`. Attribute storage uses a linked list per element. A stylesheet can be attached via `DOM-SET-STYLESHEET` so the CSS bridge can resolve styles during layout.

### css/ — Stylesheet Parsing and Style Resolution

`css.f` is a tokenizer and declaration parser that handles the subset of CSS needed by the render pipeline — properties like `color`, `background-color`, `margin`, `padding`, `border`, `width`, `height`, `font-size`, `display`, and `text-align`. Selector matching covers type selectors, class selectors, ID selectors, descendant combinators, and the universal selector, with full specificity calculation.

`bridge.f` connects the CSS engine to the DOM. Given a DOM tree with an attached stylesheet, it walks every element, matches selectors, resolves cascading and specificity, and attaches computed style values that the box model and layout engine consume.

### markup/ — XML, HTML, and Inert Text Projection

A two-layer parser. `core.f` provides the shared low-level machinery: tag scanning, attribute name/value extraction, entity decoding (`&amp;`, `&lt;`, `&gt;`, `&quot;`, `&#NNN;`, `&#xHHH;`), and the cursor-based (`addr len`) parse loop.

`xml.f` adds XML-specific rules (self-closing tags, namespaces). `html.f` adds HTML5 specifics — void elements (`<br>`, `<img>`, `<hr>`, `<meta>`, `<input>`, etc.) that don't require closing tags, and the HTML5 named entity set. Both produce DOM trees via the `dom/` module.

`markdown.f` reads Markdown into a document (`media/document.f`), as the CommonMark reference parser reads it, with GitHub tables shown as their lines. `html-entities.f` holds the WHATWG list of named character references that Markdown and HTML share.

`readable-text.f` is a separate bounded projection path for untrusted UTF-8
plain text and a strict inert HTML subset. It allocates no DOM, executes no
active content, and writes only folded readable text into caller-owned storage.

### sml/ — Sequential Markup Language

SML is a modality-neutral document format for one-dimensional user interfaces — it describes what content exists and how it's structured, without assuming a screen. A 1D UI is inherently sequential: the user navigates forward or backward through items, optionally grouped by scope containers.

The spec defines 25 element types across six categories: envelopes (`<sml>`, `<head>`), metadata (`<title>`, `<meta>`, `<link>`, `<style>`, `<cue-def>`), scope containers (`<seq>`, `<ring>`, `<gate>`, `<trap>`), positional items (`<item>`, `<act>`, `<val>`, `<pick>`, `<ind>`, `<tick>`, `<alert>`), structural elements (`<announce>`, `<shortcut>`, `<hint>`, `<gap>`, `<lane>`), and inline elements.

`core.f` parses SML documents, classifying elements, validating nesting rules, and checking required attributes. `tree.f` builds the navigable SML tree that the LIRAQ UI framework consumes.

### liraq/ — Reactive UI Framework

LIRAQ is the declarative UI layer. It ties together SML documents, a reactive state tree, an expression evaluator, and a layout configuration system into a framework for building interactive interfaces.

**State tree** (`state-tree.f`) is a hierarchical key-value store with seven value types (string, integer, boolean, null, float, array, object). Nodes are 96-byte descriptors arranged in a tree. Changes are journaled: each mutation records old and new values so listeners can react efficiently. The API supports path-based access (`ST-PATH`), array indexing, and subtree operations.

**LEL** (`lel.f`) is the LIRAQ Expression Language — a Pratt parser evaluator for data-binding expressions. LEL is pure, total, and deterministic: every expression produces a value, never an error. Division by zero yields 0, a missing path yields null, and type mismatches silently coerce. It supports arithmetic, comparison, string concatenation, conditional (`?:`), property access, array indexing, and built-in functions. LEL expressions bind UI elements to state tree values; when the state changes, the expressions are re-evaluated and the UI updates.

**UIDL** (`uidl.f`) parses UIDL XML documents into a static-pool element tree. It defines a bounded element and arrangement vocabulary, with an FNV-1a hash table for element lookup by ID. Each element carries optional `bind=` and `when=` attributes — LEL expressions for data binding and conditional visibility. Collections support `<template>` and `<empty>` children for list rendering.

**LCF** (`lcf.f`) handles layout configuration, and **profile** (`profile.f`) provides performance instrumentation for the UI pipeline.

### concurrency/ — Channels, Locks, and Synchronization

Built on KDOS spinlocks and events, the concurrency module provides four primitives:

**Channels** (`channel.f`) are Go-style bounded CSP channels. Each channel is a descriptor embedding a circular buffer, a per-channel spinlock, and two events (not-full, not-empty). Sending blocks when the buffer is full; receiving blocks when it's empty. Two API flavors exist: single-cell values and arbitrary-size buffered elements. `CHAN-SELECT` polls multiple channels and returns the first one with data. Closed-channel semantics follow Go conventions: sends throw, receives on an empty closed channel return 0.

**Events** (`event.f`) provide a blocking/waking mechanism — one task waits on an event, another signals it.

**Reader-writer locks** (`rwlock.f`) allow concurrent readers or exclusive writers, with RAII-style cleanup via `CATCH`.

**Semaphores** (`semaphore.f`) are standard counting semaphores for resource limiting.

### net/ — HTTP Client, WebSocket, and Protocol Utilities

**HTTP client** (`http.f`) implements HTTP/1.1 with a bounded DNS cache, chunked transfer-encoding, automatic redirect following, optional bearer-token auth, configurable timeouts, and response parsing. All socket operations are vectored through execution-token variables so tests can substitute mock I/O without real network access.

**WebSocket** (`ws.f`) handles the upgrade handshake (including inline SHA-1 for the `Sec-WebSocket-Accept` header), frame masking, ping/pong, and fragment reassembly for text and binary messages.

**URL and URI** (`url.f`, `uri.f`) parse and decompose URLs and URIs into scheme, host, port, path, query, and fragment components. **Headers** (`headers.f`) manages HTTP header collections. **Base64** (`base64.f`) provides standard Base64 encoding and decoding.

**Media type** (`media-type.f`) parses one bounded HTTP media-type field value
into caller-owned type, subtype, and parameter views. It validates syntax and
retains duplicate parameters without imposing an application admission policy.

**Public address** (`public-address.f`) provides the conservative IPv4
predicate used by the native TLS connector after DNS and before any remote
ARP/TCP work. The connector defaults to that policy and permits replacement
only while closed for a separately reviewed network composition.

**HTTP resource** (`http-resource.f`) owns bounded, provider-neutral HTTPS GET
orchestration over an exact target-to-NIO lease. It retains same-origin
redirect chains, caller-admitted media, validators, body, and separate primary
and cleanup outcomes without depending on KDOS, Desk, Streams, or a decoder.

### web/ — HTTP Server

A full HTTP server stack:

**Server** (`server.f`) runs the accept loop — it binds a socket, listens, and for each connection runs the request→dispatch→response lifecycle. All socket operations are vectored via XT variables for testability.

**Request** (`request.f`) parses incoming HTTP requests: method, path, version, headers, and optional body. **Response** (`response.f`) builds HTTP responses: status line, headers, and body content.

**Router** (`router.f`) matches incoming requests against registered routes. Routes are stored in a bounded table with method, pattern, and handler execution-token. Pattern matching supports path parameters (`:param` syntax) for dynamic segments.

**Middleware** (`middleware.f`) chains request processors — each middleware word can inspect/modify the request, call the next handler, and post-process the response.

**Template** (`template.f`) is a string-based template engine for generating HTML responses with variable interpolation.

### cbor/ — Binary Serialization

`cbor.f` implements RFC 8949 CBOR encoding and decoding — integers (positive and negative), byte strings, text strings, arrays, maps, booleans, null, and tags. Decoding is zero-copy where possible, returning pointers into the input buffer.

`dag-cbor.f` extends the base encoder with the DAG-CBOR profile used by the AT Protocol: deterministic map key ordering and CID tag handling for content-addressed data structures.

### Streams information integration

Streams is a standalone Desk applet that follows the user's feeds. Each feed
is a source: an input connector in the SR3 store, whose subscription
checkpoint remembers what the feed last listed by item identity and content
fingerprint. Refreshes run one at a time through Desk's external I/O service,
and the Timeline lists the latest refresh's items newest first, marked New or
Changed against what the source listed before. The JSON Feed 1/1.1, RSS 2.0
and Atom 1.0 codecs size their models to the document within the caller's
memory budget. Other applets and the Agent read sources and events through
Desk's typed capabilities, which leave out each source's address. A Bluesky
page shows one public author's posts, and a local draft keeps one unpublished
post, until Bluesky authors become sources and posting moves to Pad. Watching
web pages for changes is not part of this release.

See
[`docs/tui/applets/streams/information-integration.md`](docs/tui/applets/streams/information-integration.md)
for the target boundary and
[`docs/tui/applets/streams/streams.md`](docs/tui/applets/streams/streams.md) for
the exact current contract.

### atproto/ — Bluesky / AT Protocol Foundations

Foundational AT Protocol pieces for interacting with Bluesky PDS servers. This
is not yet a complete, qualified application client: the existing session,
XRPC, and repository helpers are legacy single-context modules. Streams uses a
separate per-instance provider and bounded model for explicit credential-free
public author-feed reads through Desk external I/O; it does not use those
legacy session globals.

**Session** (`session.f`) handles authentication — `SESS-LOGIN` calls `com.atproto.server.createSession` with a handle and app password, stores the returned access and refresh JWTs (512-byte buffers), and installs the bearer token on the HTTP client. `SESS-REFRESH` renews tokens before expiry.

**XRPC** (`xrpc.f`) wraps HTTP for AT Protocol procedure calls — it builds the correct URL, sets content-type headers, and dispatches GET (query) and POST (procedure) XRPC endpoints.

**DID** (`did.f`) validates and parses Decentralized Identifiers. **AT-URI** (`aturi.f`) handles `at://` URI parsing. **TID** (`tid.f`) generates timestamp-based identifiers for records. **Repo** (`repo.f`) provides create/read/update/delete operations against AT Protocol repositories.

**Feed model** (`feed-model.f`) transactionally decodes the bounded Bluesky
author-feed/timeline subset retained by Streams into caller-owned storage,
including exact post, root, and parent identities. Ordinary Streams statically
depends on that bounded model and an abstract app-local provider seam. It does
not load the concrete public author-feed provider, KDOS TLS adapter, public
trust contribution, or legacy session globals. `bluesky-public.f` is the
explicit opt-in composition, while trust is provisioned separately.

The explicit composition owns provider state per instance and accepts no
credential. It reaches the same `kdos-tls.f` connector used by Codex transports;
that adapter installs cooperative open, close, and cancellation callbacks.
Successful `Connection: close` exchanges poll graceful TLS/TCP teardown for a
bounded period and use the lower abort primitive only as fallback. The
deterministic connector, provider, and Streams/XIO profiles pass offline. The
focused public Streams component journey also passes over a real TAP path
through DNS, TCP, authenticated TLS 1.3, HTTP, provider admission, feed decode,
owner commit, and cleanup. A Desk-hosted live responsiveness/recovery journey
has not yet been qualified.

### utils/ — Data Formats and Common Utilities

**JSON** (`json.f`) is a full reader and builder. The reader walks a `( addr len )` cursor through JSON text, extracting values by key lookup (`JSON-KEY?`) or array indexing. The builder constructs JSON documents via a stack-based API (`JSON-OBJ-START`, `JSON-KEY`, `JSON-VAL-STR`, `JSON-OBJ-END`).

**String** (`string.f`) provides comparison, searching, trimming, splitting, case conversion, and number↔string conversion utilities — the "standard library" for Forth's native `( addr len )` strings.

**TOML** and **YAML** (`toml.f`, `yaml.f`) parse their respective configuration file formats into key-value pairs the caller can query.

**Datetime** (`datetime.f`) handles date/time parsing, formatting, and arithmetic.

**Table** (`table.f`) is a generic fixed-stride slot allocator used internally by the router, DOM, and other modules that need indexed collections without heap allocation.

**Link paths** (`fs/link-path.f`) give the path a document's link names, taken from the folder of the file that holds it, as Pad and the media widget's documents follow links; a link with a scheme such as `https:` names no file.

**Module source** (`fs/vfs-module-source.f`) lets KDOS's `LOAD` and `REQUIRE` read modules from a mounted VFS, an ext4 volume among them, through the loader's module-source record; see [vfs-module-source.md](docs/utils/fs/vfs-module-source.md).

**System volume** (`fs/system-volume.f`) mounts the ext4 volume on the machine's system storage unit read-only and provides the module source a boot selects, so that the system's modules load as individual files from that volume; see [system-volume.md](docs/utils/fs/system-volume.md).

---

## Usage

Load any module with a single `REQUIRE` — dependencies resolve automatically:

```forth
REQUIRE akashic/math/vec2.f        \ pulls in fp16.f, fp16-ext.f, trig.f
REQUIRE akashic/audio/synth.f      \ pulls in pcm.f, osc.f, env.f, filter.f, …
REQUIRE akashic/web/server.f       \ pulls in request.f, response.f, router.f, …
```

Every file guards against double-loading with `PROVIDED`:

```forth
\ At the top of vec2.f:
REQUIRE fp16-ext.f
REQUIRE trig.f
PROVIDED akashic-vec2
```

If `akashic-vec2` has already been provided, subsequent `REQUIRE` calls are no-ops.

---

## Conventions

### Naming

Every module claims a unique uppercase prefix. Public API words use the prefix directly; internal helpers add a leading underscore:

| Module | Public prefix | Internal prefix |
|--------|---------------|-----------------|
| vec2 | `V2-` | `_V2-` |
| HTTP client | `HTTP-` | `_HTTP-` |
| Web server | `SRV-` | `_SRV-` |
| Channels | `CHAN-` | `_CHAN-` |
| DOM | `DOM-` | `_DOM-` |
| Synth | `SYNTH-` | `_SY-` |
| FFT | `FFT-` | `_FFT-` |
| Compositing | `COMP-` | `_COMP-` |
| Rasterizer | `RAST-` | `_RST-` |
| SML | `SML-` | `_SML-` |
| UIDL | `UIDL-` | `_UDL-` |
| CBOR | `CBOR-` | `_CBOR-` |
| Session | `SESS-` | `_SES-` |

### Stack Effects

Every word has a stack-effect comment:

```forth
: V2-DOT  ( ax ay bx by -- dot )   …
: COMP-OVER  ( src dst -- result )  …
: CHAN-SEND  ( value channel -- )    …
```

### Error Handling

Modules that can fail follow a uniform pattern:

```forth
VARIABLE HTTP-ERR                   \ error code (0 = OK)
1 CONSTANT HTTP-E-DNS               \ numbered error constants
2 CONSTANT HTTP-E-CONNECT
: HTTP-FAIL       ( code -- )  HTTP-ERR ! ;
: HTTP-OK?        ( -- flag )  HTTP-ERR @ 0= ;
: HTTP-CLEAR-ERR  ( -- )       0 HTTP-ERR ! ;
```

### Descriptor Structs

Complex objects (surfaces, synth voices, channels, DOM nodes) use fixed-size descriptors with field accessor words that compute cell offsets:

```forth
\ Surface descriptor — 80 bytes (10 cells × 8 bytes):
\   +0  width   +8  height   +16 stride   +24 data-ptr   +32 clip-x  …

: S.WIDTH   ( surf -- addr )  ;          \ +0
: S.HEIGHT  ( surf -- addr )  8 + ;      \ +8
: S.DATA    ( surf -- addr )  24 + ;     \ +24
```

### Cursor-Based Parsing

All parsers (JSON, CSS, HTML, XML, URL, CBOR, TOML, YAML) operate on `( addr len )` pairs and advance through input using the standard `/STRING` idiom. No intermediate token lists are built — parsing is single-pass and streaming.

### Vectored I/O

Socket and I/O operations go through execution-token (`XT`) variables. The default XT points to the real KDOS system call; tests can substitute a mock:

```forth
VARIABLE SOCKET-SEND-XT
' REAL-SEND SOCKET-SEND-XT !       \ default: real socket send
' MOCK-SEND SOCKET-SEND-XT !       \ test: substitute mock
```

This pattern is used throughout `net/` and `web/` so the server and HTTP client can be exercised without real network access.

### Internal Layering

Source files are internally organized into numbered layers with comment banners:

```forth
\ =====================================================================
\  Layer 0 — Constants and Variables
\ =====================================================================

\ =====================================================================
\  Layer 1 — Internal Helpers
\ =====================================================================

\ =====================================================================
\  Layer 2 — Public API
\ =====================================================================
```

---

## Documentation

Documentation under [docs/](docs/) follows the source directory structure where
module references exist. Reference documents commonly include:

- A one-line summary and dependency tree
- A table of design principles
- Memory layout diagrams for descriptor structs
- Word-by-word API reference tables with stack effects and descriptions
- Constants and error code tables
- An internals section explaining non-obvious algorithms
- A cookbook section with usage examples

For example, `docs/audio/synth.md` documents biquad filter coefficient formulas, `docs/render/surface.md` diagrams the 80-byte surface descriptor, and `docs/concurrency/channel.md` walks through the `CHAN-SELECT` algorithm step by step.

---

## Assets

The [assets/fonts/](assets/fonts/) directory ships three freely licensed TrueType fonts used by the font and render pipelines:

| Font | License |
|------|---------|
| Roboto-Regular.ttf | Apache License 2.0 (Google) |
| DejaVuSans.ttf | Bitstream Vera License |
| DejaVuSansMono.ttf | Bitstream Vera License |

See [assets/fonts/README.md](assets/fonts/README.md) for full license details.

---

## Requirements

**KDOS / Megapad-64** with its 64-bit Forth environment. Akashic source is plain
Forth loaded at runtime via `REQUIRE`.

The test harness in `local_testing/` and the image tool in `toolchain/` run on
CPython 3.13. Where the system's Python is older, [uv](https://docs.astral.sh/uv/)
installs 3.13 without administrator rights (`uv python install 3.13`). The image
tool builds ext4 volumes with e2fsprogs 1.47.0 or later, and the tests pin 1.47.4.

---

## License

Code, Forth libraries, applets, tests, and tooling are licensed under the
[Apache License 2.0](LICENSES/Apache-2.0.txt) (`Apache-2.0`).
Documentation is licensed under
[Creative Commons Attribution 4.0 International](LICENSES/CC-BY-4.0.txt)
(`CC-BY-4.0`).

Third-party assets and test data carry their upstream licences in
[LICENSES/](LICENSES/) and [REUSE.toml](REUSE.toml), including the Unicode
15.1.0 tables (`Unicode-3.0`), Roboto (`Apache-2.0`) and DejaVu
(`Bitstream-Vera`) fonts in `assets/fonts/`, Mozilla NSS root certificates
(`MPL-2.0`) in `akashic/net/web-roots/`, the U.S. FDA public-domain photograph
in `assets/pictures/`, AT Protocol syntax vectors (`CC0-1.0`), and the Ecma
International Test262 suite (`BSD-3-Clause`).

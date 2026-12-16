<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Website publishing destination

`akashic/tui/applets/streams/site-publish.f` is Streams' static-site and feed
publishing destination (design decision C5 (a)). Together with
`akashic/tui/applets/streams/site-destination.f` (which holds the destination's
names, caller configuration struct, and entry table so `streams.f` and
`realize.f` do not pull the Markdown renderer or feed writers into boot), it
publishes an exact Library document version into a bound `site` place as static
HTML pages plus Atom 1.0 (`/feed.xml`) and JSON Feed 1.1 (`/feed.json`) feeds.

`site-publish.f` is declared as a later root in `streams.f`
(`LATER-ROOT _STM-SITE-DEST-ROOT /tui/applets/streams/site-publish.f`), so it
loads on first use (preview, approved publish, or cold `delivery.read`) without
inflating boot or loading `post-destination.f`.

## Names and configuration (`site-destination.f`)

| Word | Meaning |
| --- | --- |
| `SWDEST-PROFILE$` | `"org.akashic.streams/site.publish"`, recorded as the destination on Library drafts and deliveries |
| `SWDEST-LABEL$` | `"Website"`, shown in Pad's status bar and Desk's approval review |
| `SWDEST-ROLE$` | `"website"`, the resource binding role realized by `streams/realize.f` |
| `SWDEST-TEMPLATES-ROLE$` | `"templates"`, optional read-only place holding `/post.html` and `/index.html` overrides |
| `SWDEST-DESTINATION-ID` | 32-byte `SHA3-256("akashic.streams.site.publish")` |
| `SWDC-SIZE` / `SWDC-INIT` | Caller-owned configuration record (`SWDC.HOME`, `SWDC.SITE`, `SWDC.TEMPLATES`, `SWDC.LISTENER`, `SWDC.READ-ONLY`, `SWDC.TITLE-A/U`, `SWDC.CLOCK-XT/CTX`, `SWDC.RECORDER-XT/CTX`, `SWDC.SITE-ID`) |
| `SWDEST-ENTRIES` | Global cell holding the `SWDE-SIZE` entry table once `site-publish.f` loads, or `0` before |

## Rendering, slugs, templates, and feeds (`site-publish.f`)

- **Markdown rendering**: parses UTF-8 CommonMark through `markup/markdown.f`
  (`MD-READER`) and `media/document.f` (`DOC-OPEN`/`DOC-CONTENT`/`DOC-CONTAINERS`).
  A leading level-1 heading becomes the post title and is omitted from the HTML
  body so the page template's `<h1>{{title}}</h1>` is not duplicated; otherwise
  the first non-empty line is used. The first paragraph becomes the post summary.
  All text is HTML-escaped; link/image URLs are checked against safe schemes
  (`http:`, `https:`, `mailto:`, and relative paths), stripping unsafe schemes
  such as `javascript:`.
- **Slugs and republishing**: titles map to ASCII lowercase hyphenated slugs
  bounded by the site place's `PLACE-NAME-LIMIT`. Distinct documents whose
  titles collide get `-2`, `-3`, ... suffixes. Republishing an existing document
  keeps its slug and original `published` timestamp while advancing `updated`.
  Re-sending an exact `(resource, revision, digest)` version is idempotent and
  does not fire the recorder twice.
- **Templates**: if the optional `templates` place contains valid UTF-8
  `/post.html` or `/index.html`, those templates override the built-in defaults
  (which match `style.css` and `about.html`). Supported placeholders are
  `{{title}}`, `{{site_title}}`, `{{date}}`, `{{datetime}}`, `{{body}}`,
  `{{root}}`, `{{posts}}`, `{{feed_xml}}`, and `{{feed_json}}`. All expansion
  uses dynamically growing heap buffers with no fixed size cap.
- **Feeds and origin**: writes valid Atom 1.0 (`/feed.xml` via
  `syndication/atom-writer.f`) and JSON Feed 1.1 (`/feed.json` via
  `syndication/json-feed-writer.f`), both round-tripping through Akashic's own
  decoders. Feed and entry identifiers are origin-independent URNs
  (`urn:akashic:site:<hex>` and `urn:akashic:post:<hex>`), while live links use
  `HLSN-AUTHORITY$` from the open HTTP listener (`http://<authority>/...`, or
  relative paths when no listener is open).
- **Atomic writes and private manifest**: `/posts/<slug>.html`, `/index.html`,
  `/feed.xml`, and `/feed.json` are committed into `site` via `PLACE-VREPL!` +
  `VREPL-REPLACE`. The post and delivery manifest (`/site-posts.json`) is kept
  in Streams' `home` place, never in the public `site` place, so `site-route.f`
  never serves it.

## Qualification

`local_testing/test_streams_site_publish.py` qualifies:
1. Direct Markdown rendering, escaping, unsafe-URL stripping, slug deduplication,
   republish preservation, idempotent resend, custom templates, refusal codes,
   Atom/JSON Feed decoding (Python + Akashic decoders), origin migration across
   listener ports, manifest persistence in `home`, and HTTP/1.1 serving through
   `site-route.f`.
2. Streams' `LATER-ROOT` lazy load on first use from a system volume, preview
   naming the live listener URL, approved publish without loading
   `post-destination.f`, Library `library.document.record-delivery`,
   `delivery.read`, `New Website Post`, and Drafts view opening Website drafts
   in Pad with unbounded `0`/`0` limits.

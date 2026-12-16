<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Streams-specific qualification fixtures

These immutable payloads exist only for local Streams qualification
profiles. Tests may install them through `Profile.initial_files`; production
and standalone Streams profiles must never use them as startup data, demo
content, recovery data, or a runtime fallback. Reusable feed-codec fixtures
live separately under `local_testing/fixtures/syndication/`.

`desk-timeline.json` is the public author feed that Desk with Streams alone
installs for its Bluesky page: a post with a web link, a reply to it, and an
unrelated post.

Empty documents, body-overflow cases, encodings, redirects, content types,
HTTP failures, timeouts, and indeterminate sends are transport or bound
conditions and should be synthesized by the deterministic harness rather than
treated as alternate runtime content.

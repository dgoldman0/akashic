\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  atproto.f - Shared Streams AT Protocol registry values
\ =====================================================================
\  These values identify Streams-local protocol/media families.  They are
\  not wire media types and own no mutable state.
\ =====================================================================

PROVIDED akashic-streams-atproto

0x61747072 CONSTANT STREAMS-PROTOCOL-ATPROTO       \ "atpr"
0x62736B79 CONSTANT STREAMS-MEDIA-BSKY-FEED-JSON  \ "bsky"

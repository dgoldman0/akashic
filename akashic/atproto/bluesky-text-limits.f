\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  bluesky-text-limits.f - The bounds on a Bluesky post's text
\ =====================================================================
\  The app.bsky.feed.post lexicon bounds a post's text twice: by its
\  UTF-8 bytes, and by its characters as extended grapheme clusters.
\  The record's encoder (bluesky-text-record.f) holds a text to the bytes
\  and does not count characters; a caller that offers the text to a
\  person counts them.  The bounds stand apart from the encoder so that
\  code which only states them, such as the profile a destination
\  offers, needs none of the record's machinery.
\ =====================================================================

PROVIDED akashic-bsky-text-lim

3000 CONSTANT BSKY-TEXT-RECORD-TEXT-MAX
300 CONSTANT BSKY-TEXT-RECORD-GRAPHEME-MAX

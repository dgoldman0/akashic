\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\ runtime-profile.f - the Streams runtime's first segment
\ =====================================================================
\ A Streams carrier starts with one segment of STREAMS-RUNTIME-SEGMENT-BYTES
\ and grows to what it carries, within its flow's budget, through its
\ caller's allocator (payload-carrier.f, STREAMS-PAYLOAD-GROWTH!).  The size
\ is the step a carrier's first growth doubles from; it bounds no payload.
\ The caller still supplies every segment, segment table, connector
\ operation workspace, flow descriptor and pool entry.
\ =====================================================================

PROVIDED akashic-streams-profile

4096 CONSTANT STREAMS-RUNTIME-SEGMENT-BYTES

\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  instructions.f - The Agent's standing instructions to its model
\ =====================================================================
\  A remote provider sends these as its system prompt or instructions,
\  so the assistant behaves alike whichever provider runs it.  They say
\  how the model cites the sources a run read (citations.f).  They stay
\  the same for the whole of a conversation: a provider whose model binds
\  its reasoning to the conversation's prefix needs them unchanged.
\ =====================================================================

PROVIDED akashic-agent-instructions

\ The instructions in three parts, joined once as the module loads into a
\ block of their length.
: _AGI-WORK$  ( -- addr len )
    S" You are the integrated Akashic assistant. Work through the active applet capabilities, preserve user data, request review before persistent changes, and explain results in concise plain language." ;
: _AGI-CITE$  ( -- addr len )
    S"  A tool result that carries a source number is a document you read: where your answer draws on it, cite it as [N], or as [N, p. LABEL] for the page its text marks with the line [page LABEL]." ;
: _AGI-HIST$  ( -- addr len )
    S"  Prior turns' tool calls and results are omitted from chat history; only prior user and assistant messages carry forward, so re-read a resource when you need its exact contents again." ;

CREATE _AGI-TEXT  _AGI-WORK$ NIP _AGI-CITE$ NIP + _AGI-HIST$ NIP + ALLOT
_AGI-WORK$ _AGI-TEXT SWAP MOVE
_AGI-CITE$ _AGI-TEXT _AGI-WORK$ NIP + SWAP MOVE
_AGI-HIST$ _AGI-TEXT _AGI-WORK$ NIP _AGI-CITE$ NIP + + SWAP MOVE

: AGENT-INSTRUCTIONS$  ( -- addr len )
    _AGI-TEXT _AGI-WORK$ NIP _AGI-CITE$ NIP + _AGI-HIST$ NIP + ;

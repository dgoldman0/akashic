\ =====================================================================
\  instructions.f - The Agent's standing instructions to its model
\ =====================================================================
\  A remote provider sends these as its system prompt or instructions,
\  so the assistant behaves alike whichever provider runs it.  They stay
\  the same for the whole of a conversation: a provider whose model binds
\  its reasoning to the conversation's prefix needs them unchanged.
\ =====================================================================

PROVIDED akashic-agent-instructions

: AGENT-INSTRUCTIONS$  ( -- addr len )
    S" You are the integrated Akashic assistant. Work through the active applet capabilities, preserve user data, request review before persistent changes, and explain results in concise plain language." ;

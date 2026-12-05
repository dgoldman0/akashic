# AX.25 packet radio

The two modem attachments exchange the same sequence of octets, beginning with the destination address and ending with the information field. The caller owns the records and supplies their storage in bytes. Addresses and decoded payloads are borrowed for the lifetime of the frame.

## UI frame codec

Allocate `AX25-UI-SIZE` bytes for the frame description. Build each seven-octet path entry with `AX25-ADDRESS!`, supplying an uppercase callsign of one to six letters or digits, a four-bit SSID and the command/response or repeated bit. List destination, source and up to two repeaters in transmission order. `AX25-UI!` binds the path, address count, control, PID and payload. The encoder sets the address-extension bit on the final entry. It accepts UI control with either poll/final value, ordinary one-byte PIDs and extended PIDs expressed as `0xff00` through `0xffff`. The information field follows the standard 256-octet N1 profile. [AX.25 v2.2, sections 3.12 and 6.7](https://files.tapr.org/tech_docs/AX25/AX25.2.2.pdf)

`AX25-UI-ENCODE` returns the required length and status. A short destination returns −18 and preserves its contents. Invalid fields or overlapping output return −24. `AX25-UI-DECODE` validates the complete frame before replacing its output description. The path entries retain the wire address flags. `AX25-ADDRESS@` returns the unpadded callsign, SSID and high bit.

## KISS byte transport

`KISS-ENCODE` wraps frame octets for ports 0 through 15. It quotes the type octet and data, so port 12 and binary payloads travel intact. Size and error behavior follow the frame encoder. Start a cursor with `KISS-TX-START` and call `KISS-WRITE` on an open NIO port until completion or terminal status. A short write advances by the accepted byte count. A disconnected cursor retains its terminal status. The application can begin a new complete frame after reopening the transport.

Give `KISS-RX-INIT` separate packet storage and a nonempty transport read window. `KISS-READ` returns the NIO status. On success, `FRAME-BUFFER@` gives the borrowed packet bytes and `KISS.PORT @` gives the port number. Call `KISS-RELEASE` before requesting the next packet. Bytes past a delimiter stay in the window for the next read. A caller that already owns the input uses `KISS-FEED` and advances by the consumed count. Unsupported commands, broken escapes and oversized packets are discarded through their closing delimiter. The external TNC supplies the on-air frame check. [Original KISS protocol](https://www.ka9q.net/papers/kiss.html)

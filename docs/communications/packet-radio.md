# AX.25 packet radio

The two modem attachments exchange the same sequence of octets, beginning with the destination address and ending with the information field. The caller owns the records and supplies their storage in bytes. Addresses and decoded payloads are borrowed for the lifetime of the frame.

## UI frame codec

Allocate `AX25-UI-SIZE` bytes for the frame description. Build each seven-octet path entry with `AX25-ADDRESS!`, supplying an uppercase callsign of one to six letters or digits, a four-bit SSID and the command/response or repeated bit. List destination, source and up to eight repeaters in transmission order. APRS keeps this AX.25 v2.0 address field; AX.25 v2.2 allows two repeaters, so a v2.2 path also fits. `AX25-PATH-MAX` is the ten-address limit. `AX25-UI!` binds the path, address count, control, PID and payload. The encoder sets the address-extension bit on the final entry. It accepts UI control with either poll/final value, ordinary one-byte PIDs and extended PIDs expressed as `0xff00` through `0xffff`. The information field follows the standard 256-octet N1 profile. [AX.25 v2.2, sections 3.12 and 6.7](https://files.tapr.org/tech_docs/AX25/AX25.2.2.pdf)

`AX25-UI-ENCODE` returns the required length and status. A short destination returns −18 and preserves its contents. Invalid fields or overlapping output return −24. `AX25-UI-DECODE` validates the complete frame before replacing its output description. The path entries retain the wire address flags. `AX25-ADDRESS@` returns the unpadded callsign, SSID and high bit.

## KISS byte transport

`KISS-ENCODE` wraps frame octets for ports 0 through 15. It quotes the type octet and data, so port 12 and binary payloads travel intact. Size and error behavior follow the frame encoder. Start a cursor with `KISS-TX-START` and call `KISS-WRITE` on an open NIO port until completion or terminal status. A short write advances by the accepted byte count. A disconnected cursor retains its terminal status. The application can begin a new complete frame after reopening the transport.

Give `KISS-RX-INIT` separate packet storage and a nonempty transport read window. `KISS-READ` returns the NIO status. On success, `FRAME-BUFFER@` gives the borrowed packet bytes and `KISS.PORT @` gives the port number. Call `KISS-RELEASE` before requesting the next packet. Bytes past a delimiter stay in the window for the next read. A caller that already owns the input uses `KISS-FEED` and advances by the consumed count. Unsupported commands, broken escapes and oversized packets are discarded through their closing delimiter. `KISS-RX-DISCARDS ( rx -- malformed oversize )` counts them: frames with a broken escape or a type other than data, and frames longer than the packet storage. Bytes before the first delimiter are not a frame and are not counted. The external TNC supplies the on-air frame check. [Original KISS protocol](https://www.ka9q.net/papers/kiss.html)

## Native Bell 202 modem

A transmitter borrows an encoded packet until it finishes. Give `AFSK-TX-START` the packet address and byte count, the numbers of opening and closing flags, the sample rate, a peak PCM amplitude from 1 to 32767, and a record of `AFSK-TX-SIZE` bytes. `AFSK-TX-READ` fills a caller-owned window of mono signed 16-bit little-endian samples and returns the number written. A short result ends the transmission. Opening flags allow the receiver to acquire timing. Closing flags allow a detector with filter delay to observe the end of the packet. The qualification uses twelve opening and three closing flags for each ordinary frame.

The transmitter sends the low octet of the X-25 check first, sends the bits of each octet least significant first and inserts a zero after every fifth consecutive one in the frame and check. A zero changes the NRZI tone. The oscillator retains its phase across every transition between 1,200 and 2,200 Hz. A rational accumulator schedules the 1,200-baud clock. At 44,100 samples per second, a run of four symbols occupies 147 samples.

A receiver needs a record of `AFSK-RX-SIZE` bytes, packet storage and a separate aligned correlation ring. `AFSK-RX-RING-BYTES` sizes the ring from the sampling rate. `AFSK-RX-INIT` binds these regions to one receiver. Give `AFSK-RX-BLOCK` a Foundation sample block, an offset in frames and the receiver. It returns the number consumed and a status. The block carries the actual PCM, rate, clock and first frame index. An index discontinuity or a new clock clears the correlators, symbol clock and partial frame. An unsupported sample format returns −24.

The detector integrates the sine and cosine components at each candidate frequency over one rounded symbol window. Their squared magnitudes determine the tone. Each detected transition corrects one third of the difference between its observed and expected position in the symbol period. A magnitude comparison at each symbol center recovers the NRZI bit. The HDLC receiver holds back eight channel bits to recognize a delimiter before any part of it reaches the octet assembler. It keeps the final two octets out of the payload and validates the running X-25 residue at the closing flag. `HDLC-RX-FAILED@` counts candidates of at least `HDLC-FRAME-MIN` octets before the check, the shortest AX.25 frame, that fail the check or end off an octet boundary. `FRAME-BUFFER-OVERSIZE@` counts candidates longer than the packet storage. Shorter runs between flags and aborted runs are line noise and are not counted.

A complete frame stops consumption. Its payload remains available through `FRAME-BUFFER@`. To publish it, prepare a descriptor with `FRAME-INIT` using separately owned output storage and its capacity. For audio, call `FRAME-SAMPLE!` with `AFSK-RX-NEXT @ 1-` and `AFSK-RX-CLOCK @` to mark the sample that completed reception. `AX25-PORT-OFFER` validates the UI frame, copies the packet into that storage and offers the descriptor to a Foundation frame queue. Give the UI scratch record, descriptor, queue and receiver disjoint storage. On insufficient space, a full queue or a closed queue the caller retains ownership. After success, call `HDLC-RELEASE` and resume at the first unconsumed sample. The KISS path uses the same publication word and releases its own borrowed input with `KISS-RELEASE`.

## Conversion between sample rates

The modem accepts both reference rates directly. For a connection that changes rate, `RATE-BANK-BYTES` sizes an immutable coefficient bank from the tap and phase counts. `RATE-BANK-INIT` builds a Hann-windowed sinc whose cutoff is 90 percent of the smaller Nyquist frequency. It normalizes each phase to unity DC gain after quantization. Multiple streams with the same rates can share the bank. Each gets a history of `RATE-FIR-BYTES` bytes, initialized by `RATE-FIR-INIT`.

Submit signed samples with `RATE-FIR-PUT` and drain `RATE-FIR-NEXT` while it reports an available output. An undrained output prevents replacing its input. A rational accumulator counts output positions exactly. The final output count for N positive input frames is 1 + floor((N − 1) × output rate / input rate). A 64-tap bank has a nominal causal group delay of 31.5 input samples. Supply trailing silence when the end of the filtered signal matters, and reset the history on a discontinuity. The measured configuration uses 32 fractional phases and signed cell accumulation.

The 48-to-44.1 kHz conversion measured −0.004 dB at 2,200 Hz and −67.2 dB at 23,500 Hz, above the output Nyquist frequency. The 48-to-16 kHz conversion measured +0.004 dB at 2,200 Hz and −70.4 dB at 12,000 Hz. Each measurement used a 2,400-input-sample sine at a peak amplitude of 12,000 and excluded the first 96 output samples. The two reference-rate conversions also delivered complete packets in both directions.

## Storage

At 48 kHz the detector holds 40 four-component sample contributions in a 1,280-byte ring. The receiver record occupies 256 bytes and the transmitter record 144 bytes. With a 300-byte receive buffer and a 480-sample PCM window, the detector, packet and PCM storage occupy 2,796 bytes. Its sample-stream and sample-block descriptors add 208 bytes, bringing the total to 3,004 bytes before the frame queue and published packet storage. At 44.1 kHz the 37-sample ring occupies 1,184 bytes. The separate 64-tap, 32-phase converter uses 16,424 bytes of shareable coefficients and header, plus 536 bytes of private history and clock state per stream. The optional serial adapter uses the ordinary NIO record on a binary-dedicated guest console.

## Execution cost

At 48,000 samples per second, 48 PCM samples span one millisecond. A 100 MHz MP64 core has 100,000 cycles in that interval. The original packet-modem qualification measured each operation on one emulated core after 768 warm-up samples of the same AX.25 transmission. The guest compiled the modem libraries with the production JIT and read its cycle counter around each operation. The transmitter generated 48 samples. The receiver consumed a prepared block, and the converter consumed 48 input samples and drained the resulting outputs.

| Operation | Guest cycles for 48 samples | Cycles per sample | Time at 100 MHz |
| --- | ---: | ---: | ---: |
| Transmit at 48 kHz | 33,027 | 688.06 | 0.330 ms |
| Receive at 48 kHz | 128,549 | 2,678.10 | 1.285 ms |
| Convert 48 kHz to 44.1 kHz | 271,056 | 5,647.00 | 2.711 ms |

The transmitter used about a third of the block budget. Receiving the block took 28,549 cycles over budget. That excess represents 22.2% of the measured receive cost, before reserving time for other station work. The converter was timed separately and is optional when the modem and audio device use the same rate. These measurements cover one block. Sustained reception on live audio remains unqualified.

Fantasy Engine selector run `20261205-063126.634-b5fe` passed at the checked-in limits on Akashic `6635d730`, MegaPad `95d0c6a3` and Fantasy Engine `ac317547`. The unit took 2.4 seconds of host time and peaked at 218 MiB. [Guest counter readings](../../local_testing/evidence/packet-modem-cycles-20261205.json)

In receiver candidate `de685f84`, compiling the receiver's field offsets, reusing its phase and ring addresses, and precomputing the oscillator interpolation coefficients reduced the same receive block to 97,162 cycles. The table of coefficients costs 3,576 additional bytes shared across streams. The measured margin is 28.38 microseconds at 100 MHz. [Comparison and packet checks](../../local_testing/evidence/packet-receiver-efficiency-20261205.md)

On the original workload and implementation, the hosted semantic executor used 10,630 dispatcher steps for transmission, 41,678 for reception and 93,418 for conversion. These correspond to 221, 868 and 1,946 hosted operations per PCM sample, respectively. [Shared benchmark workload](../../local_testing/packet_modem_profile.py)

A separate computation compared the guest's scalar 64-tap dot product with two signed 32-lane tile dot products. Both produced the same signed result for the measured coefficient row and a circular history wrapping at sample 19. The scalar calculation took 1,780 hosted operations. Packing the two cell vectors, issuing both tile operations and combining the results took 2,798. The scalar implementation serves the present storage layout. Prepacked coefficient banks and a packed history would change that comparison.

### Sustained receive timing

On one instruction-emulated 100 MHz MP64 core, the candidate completed every 10 ms callback in clean and 18 dB noisy packet recordings at both reference rates. The 480-sample callback at 48 kHz took at most 971,903 cycles, leaving 280.97 microseconds of the 10 ms period. The 441-sample callback at 44.1 kHz took at most 895,956 cycles, leaving 1.04044 milliseconds. These intervals start with PCM ready in guest RAM and include sample publication, decoding, and delivery through the frame queue. Live audio capture, interrupts and competing station work require a device measurement.

At a 1 ms cadence, 2,525 of 10,360 blocks at 48 kHz exceeded their individual budgets. Carrying unfinished work forward produced 3,262 late callbacks and peak lateness of 158.20 microseconds. At 44.1 kHz only the 22 callbacks delivering a frame exceeded budget across the two recordings. All eight runs recovered all eleven packets at the reference sample indices. Each recording covered 5.18 seconds at 48 kHz or 5.19 seconds at 44.1 kHz, including a frame with a 256-byte information field.

Fantasy Engine commit `f10cca4` contains the receiver workload, the per-callback cycle trace and the complete results in the qualification record, now maintained at `dev/radio/qualification.md`. Selector run `20261205-071922.896-4798` measured Akashic `de685f84` with MegaPad `95d0c6a3`. The 10 ms cadence set the block size for live-input qualification.

### Clocked software input

The hosted station now takes device-clocked samples through `AUDIO-IN-READ`. In the one-minute 48 kHz loopback it delivered all 20 numbered packets and completed all 6,000 blocks before their 10 ms deadlines. The ten-minute run delivered all 200 packets without a sample gap. Five of its 60,000 blocks finished late, with a worst completion time of 10.928 ms. Neither a packet delivery nor a station mailbox exchange took place in those five blocks. A separate interruption during a maximum-length packet produced an explicit 2,880-sample gap. The receiver discarded that partial frame and delivered the next one.

On the 100 MHz instruction emulator, one 480-sample block ending in maximum-payload delivery took 969,956 guest cycles including the input-queue transaction. Taking and publishing the block added 3,757 cycles over publishing PCM already in guest memory. The timed software graph and the instruction counter measure different costs. Fantasy Engine commit `7be5413` holds the per-block host traces, packet comparisons, and guest readings. Live analog reception and physical device timing remain open. [Input reader](../audio/input.md)

The instrumented ten-minute repeat delivered the same 200 packets from the same captured PCM. All 60,000 blocks met the 10 ms deadline. The slowest took 9.310 ms, including 5.872 ms before guest service and 3.438 ms in service. The servicing thread used 3.408 ms of CPU time in that block. The original five late blocks did not recur, so their detailed cause remains undetermined. Fantasy Engine commit `e06aa37` retains the seven timing values per block and the sampled scheduler settings.

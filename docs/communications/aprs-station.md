<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Addressed APRS messaging

A station can queue text while its modem is disconnected. When a frame port becomes available, it sends an AX.25 unnumbered information frame and records each handoff. A numbered APRS acknowledgement from the addressed station completes the exchange. The same station accepts frames from the Bell 202 software modem, a KISS terminal node controller or the packet monitor’s retained observations. A composition explicitly chooses which frames to feed into the station. Opening a recording for inspection has no transmission side effect.

## The message on the wire

The AX.25 source identifies the sender, including its station suffix. The AX.25 destination can be `APRS`. The intended recipient appears inside the information field, padded to nine bytes. For example, N0CALL-14 can send `:NOCALL   :Testing{003` and NOCALL can answer `:N0CALL-14:ack003`. The station matches the source and case-sensitive message number and checks the incoming addressee against its own callsign. Two stations may use the same number independently. [APRS Protocol Reference 1.0.1, chapter 14](https://www.aprs.org/doc/APRS101.PDF#page=81)

`net/aprs/message.f` provides `APRS-MESSAGE-DECODE`, which returns a view of the supplied information bytes, and `APRS-MESSAGE-ENCODE`, which writes into a caller-sized buffer. The view contains the addressee, text, optional number and kind. The codec supports up to 67 printable text characters and one to five alphanumeric characters in a number. It recognizes the `ack` and `rej` forms. An unnumbered text with precisely the spelling of a protocol receipt is ambiguous on the wire and its encoder returns an error. An explicit number makes that text representable. A short output reports the required length and preserves the caller’s buffer.

## Durable delivery

`net/delivery/mailbox.f` takes an open Akashic persistence store, its authority workspace, a volume allowance in bytes and caller-owned `DELIVERY-SIZE` bytes of aligned memory. The store owns four caller-selected filesystem paths for pages, segments and two alternating publication roots. Its segment record allowance must accommodate the application’s largest envelope. Each operation runs on a serialized mailbox descriptor. An application can bind an opaque owner identity to prevent another endpoint from adopting the mailbox. [Transactional storage](../persistence/storage.md)

A new inbox or outbox item gets a positive local identity. Its checked segment retains the original envelope. A copy-on-write B+tree indexes local identities, mailbox order, incoming and outgoing peer correlations, retry times, expiry times and individual attempts. Each mutation publishes the changed keys and application root together. Both mailbox cursors seek directly after the previous local identity. Separate deadline indexes let an offline station expire a short-lived message even while earlier messages await a modem.

| Guest operation | Result available to a caller |
| --- | --- |
| `DELIVERY-NEXT-IN` and `DELIVERY-NEXT-OUT` | Pass zero to start or the previous identity to continue. A zero result ends the mailbox. |
| `DELIVERY-PAYLOAD` and `DELIVERY-STATUS` | The stored envelope, state, number of attempts, state time or next deadline, and expiry. Copy the borrowed envelope before the next store operation. For an inbox entry, the two times are its acceptance time and the end of its duplicate window. |
| `DELIVERY-ATTEMPT` | The start, local confirmation time and outcome of one numbered handoff. An unknown outcome has no confirmation time. |
| `DELIVERY-DUE` and `DELIVERY-EXPIRING` | The earliest eligible local identity at the supplied time for an online or offline station. |
| `DELIVERY-USAGE` | Committed page bytes, committed segment bytes, the allowance for two root slots, and the configured byte limit. |
| `DELIVERY-REUSE@` | Index pages retired by earlier commits that a root slot can still reach, and pages ready for reuse. Both lie inside the page bytes that usage reports. |
| `DELIVERY-REMOVE` | Removes an inbox entry, or a sent message once it finished, with its list entry and attempts. A message still in delivery is refused with a conflict. |
| `DELIVERY-REMOVED` | How many entries were removed and the segment bytes their records still hold. |
| `DELIVERY-RETENTION!` | Sets the caller's retention policy: the age in seconds after which a finished sent message goes, or -1 to keep them, and how many received messages stay, or 0 for no limit. An opened mailbox keeps everything until its caller sets a policy. |
| `DELIVERY-PRUNE` | One retention commit at the supplied time. It removes an ended correlation lease, or else the oldest finished sent message past its age, or else the oldest received message beyond the limit, and counts 1. When nothing is due it counts 0 and writes nothing. |
| `DELIVERY-MAINTAIN` | One maintenance commit of 1 to `DELIVERY-STEPS-MAX` reclamation steps while retired pages wait, and no commit when none do. It returns the pages still retired. |

The sender commits a claimed attempt as **unknown** before the frame leaves the mailbox. A confirmed local handoff changes that attempt to **submitted**. A definite local refusal has its own status. An interrupted or partially written transport keeps the unknown outcome. After restart the original retry deadline and on-air number still apply. A peer receipt can settle a previously submitted or still-unknown attempt. A repeated receipt leaves the original settlement time in place.

The first numbered arrival commits an inbox entry before the station offers an acknowledgement. Within the configured window, another copy with the same sender, number and information field receives another acknowledgement. A different repeater path still identifies the same message. If the sender reuses a live number for different content, the receiver withholds the acknowledgement and counts the frame as a discard with the conflict status. Unnumbered text creates an entry on each arrival. If storage fails or publication returns an error, the receiver withholds the acknowledgement. A later retry can recover an entry that became durable just before the error.

The station uses nonnegative Unix seconds for durable deadlines. The caller supplies the retry interval and expiry when queuing a message. The receiver measures its duplicate window from first acceptance. The sender reserves an outgoing number for that peer through expiry plus one retry interval, including after acknowledgement. A deployment should choose retention to cover its peers’ retry lifetimes. Removing an entry keeps its correlation lease until the lease ends, so a peer's retry inside the duplicate window is still recognized and an outgoing number stays reserved. `DELIVERY-PRUNE` drops a lease once it ends.

Each commit retires the index pages it replaces and runs one reclamation step, and the mailbox reuses a page once neither root slot can reach it, so the page file follows the live index rather than every past version of it. Small commits retire pages faster than one step a commit reclaims them, so a long-running station adds maintenance commits with `DELIVERY-MAINTAIN` while it is idle. After a cold open, the mailbox audits both root slots before its first write reuses a page. A removed entry leaves its record in the segment file, and `DELIVERY-REMOVED` reports that space. Compacting the segment file remains open.

## Attach a station

`radio/station.f` combines the delivery mailbox with the codecs and a whole-frame port. Allocate `STATION-SIZE` bytes and call `STATION-OPEN` with the AX.25 path, address count, logical port identifier, observation source identifier, initialized output FIFO, duplicate retention in seconds and open delivery descriptor. The path starts with the AX.25 destination and local source. The station copies it and binds the source callsign to the durable mailbox. Return any armed output slot before reinitializing a station.

1. Queue addressed text with `STATION-QUEUE-TEXT`. It assigns a five-character base-36 number and skips numbers reserved for that peer. `STATION-QUEUE` accepts an explicitly chosen number. Both return the durable local identity.
2. Lend the station one frame descriptor and its payload storage using `STATION-OUTPUT!`, including the monotonic arrival timestamp to stamp on the offered frame. Call `STATION-SERVICE` with the current Unix time to process one eligible item. A successful offer transfers ownership to the output FIFO. The station requires another slot for the next offer. With no slot or a closed port it services expiry.
3. Feed each incoming frame descriptor and current Unix time to `STATION-RECEIVE`. Its result contains the local identity and status. An already-committed arrival can return its identity along with an output-port error. A peer retry can then request its acknowledgement again. Unaddressed frames and other APRS data types return zero identity and leave the original bytes with the frame owner. So do frames the station cannot use: other AX.25 frame types, malformed APRS messages and conflicting reuse of a message number. `STATION-DISCARDS ( st -- count last-reason )` reports how many arrived and the status of the last one.
4. A transport with its own write boundary can use `STATION-PREPARE` and `STATION-HANDOFF`. Prepare returns the local identity, attempt number and borrowed bytes. Confirm after the sink accepts the complete frame. A failure of uncertain extent leaves the attempt open. Callers must copy borrowed output before reusing the station.
5. Pace the mailbox's upkeep with `STATION-TIDY! ( every steps st -- ior )`. At most once every EVERY seconds, `STATION-TIDY ( now st -- ior )` runs one retention commit and one maintenance commit of STEPS steps. Zero seconds, the state after `STATION-OPEN`, turns upkeep off. The KISS and audio links call `STATION-TIDY` from their polls when they have nothing else to do.

## Operate a station on KDOS

Load `radio/kiss-station.f` for a station on an Akashic byte port. Load `radio/station-console.f` for a dedicated station volume and the inbox, outbox and message displays. A station accepts any mounted writable Akashic filesystem and a storage allowance in bytes. This example opens the boot unit as an MP64FS volume and lends the driver a 256 KiB arena. It uses the reported disk geometry for the allowance. On a shared volume, supply the portion assigned to the station. Give one station exclusive use of the four mailbox files while it is open.

```forth
REQUIRE radio/kiss-station.f
REQUIRE radio/station-console.f
REQUIRE utils/fs/drivers/vfs-mp64fs.f
/BLOCK-DEVICE ALLOCATE THROW CONSTANT station-bd
/VOLUME ALLOCATE THROW CONSTANT station-volume
station-bd /BLOCK-DEVICE 0 FILL
station-volume /VOLUME 0 FILL
station-bd BD-OPEN THROW
station-bd station-volume VOL-RAW THROW
262144 A-XMEM ARENA-NEW THROW station-volume VMP-NEW THROW CONSTANT station-vfs
: station-bytes ( -- bytes ) station-volume VOL.SECTORS station-volume VOL.SECTOR-SIZE * ;
GUARD station-guard
station-vfs station-bytes station-guard -1 SMB-OPEN THROW CONSTANT my-box
CREATE my-path 2 AX25-ADDRESS-SIZE * ALLOT
S" APRS" 0 -1 my-path AX25-ADDRESS! THROW
S" N0CALL" 14 0 my-path AX25-ADDRESS-SIZE + AX25-ADDRESS! THROW
my-path 2 0 0 600 my-box SMB-DELIVERY 6 KST-NEW THROW CONSTANT my-link
```

The last flag to `SMB-OPEN` permits provisioning the mailbox files. Use zero to require an existing published mailbox. The file names are `/mail.pages`, `/mail.segment`, `/mail.a` and `/mail.b`. Opening the volume preserves previously published messages and their attempts. Binding a different callsign to an owned mailbox returns a conflict. `KST-NEW` takes the AX.25 route and address count, a KISS logical port from 0 to 15, a source identifier, the duplicate-retention interval in seconds, the mailbox and a channel lock number. Here the station is N0CALL-14 on logical port 0, with a 600-second duplicate window.

Queue a message with the guest clock set. `STATION-QUEUE-TEXT` takes the creation and expiry instants in Unix seconds and a retry interval in seconds. It returns a durable local number.

```forth
: queue-example ( -- id )
    DT-CLOCK-VALID? 0= IF -24 THROW THEN
    S" NOCALL" S" Testing" DT-NOW-S DUP 600 + 30
    my-link KST-STATION STATION-QUEUE-TEXT THROW ;
queue-example .
my-box SMB-OUTBOX. THROW
1 my-box SMB-SHOW THROW
my-box SMB-USAGE.
```

`SMB-INBOX.` and `SMB-OUTBOX.` print one row per message. `SMB-SHOW` reads an individual envelope, prints the sender, addressee, text, message number and exact frame bytes, and lists the recorded attempts. `SMB-USAGE.` reports page bytes, segment bytes, reserved root bytes and the volume allowance, then the retired and reusable index pages and the count and segment bytes of removed entries. `SMB-REMOVE ( id box -- status )` removes one entry.

`SMB-POLICY ( age box station -- ior )` sets the recommended policy for a station: a finished sent message goes AGE seconds after its last transition, received mail stays until the operator removes it, and a full volume refuses new mail by withholding the acknowledgement. Upkeep then runs at most once a second with eight reclamation steps. Here sent mail goes after a day.

```forth
86400 my-box my-link KST-STATION SMB-POLICY THROW
```

For equipment that speaks KISS over a serial line, load `net/transports/serial-console.f`. Dedicate that UART to the modem while attached. Direct operator text to a separate terminal or disconnect the modem before printing on the same line. A different open `NET-IO-PORT` can be attached through the same station interface.

```forth
REQUIRE net/transports/serial-console.f
NET-IO-PORT-SIZE ALLOCATE THROW CONSTANT modem-port
modem-port SERIAL-CONSOLE-BIND THROW
modem-port NIO-OPEN THROW
modem-port my-link KST-ATTACH THROW
```

Schedule `0 my-link KST-POLL` to receive addressed messages and expire overdue mail. Supply a true flag when transmission is enabled. One poll can receive one frame and advance one write. It returns a byte-port status and a separate station or storage error. Poll again when the port reports pending. A frame the station cannot use does not fail the poll: `my-link KST-STATION STATION-DISCARDS` counts it, and `my-link KST-RX-DISCARDS` counts KISS frames the decoder dropped as malformed or oversized. On end of stream, cancellation or transport failure, detach the affected port. Offline polling continues to expire overdue mail. An invalid guest wall clock returns an error before doing durable work. For a controlled clock, `KST-POLL-AT` accepts the Unix time and the monotonic arrival timestamp in nanoseconds. A durable attempt becomes submitted only after the port accepts its last byte. A disconnect mid-frame leaves the attempt unknown. A retry starts at a new KISS frame delimiter. Only the addressed peer's receipt acknowledges the message.

Detach with `0 my-link KST-ATTACH THROW`. The caller closes its transport with `modem-port NIO-CLOSE` and releases its aligned record with `modem-port FREE`. Release the link with `my-link KST-FREE`, then the station volume with `my-box SMB-FREE`, before unmounting the filesystem.

## Operate the audio station on KDOS

Load `radio/audio-station.f` to use the ordinary MegaPad audio input and
managed PCM playback device. The caller supplies a mounted mailbox and
lends the station exclusive use of an idle packet monitor. The monitor
sets the rate, per-direction history, largest accepted frame and working
block size. The following words use the same route and open mailbox as
the serial example. A key ends the cooperative service loop.

~~~forth
REQUIRE radio/audio-station.f
48000 AX25-UI-MAX-BYTES 96000 480 PMON-NEW THROW CONSTANT air-monitor
my-path 2 0 0 600 my-box SMB-DELIVERY 6 air-monitor AST-NEW THROW CONSTANT air-link
: operating? ( context -- flag ) DROP KEY? 0= ;
: operate ( -- ) -1 ['] operating? 0 air-link AST-RUN THROW ;
~~~

Queue mail through `air-link AST-STATION`. Each poll drains one captured
block, handles every recovered message, and renders at most one block of
outgoing audio. The link retains replies in arrival order while alternating
them with due outgoing mail. Its idle check uses the mailbox's published
generation and the guest clock, so new mail can wake it within the same
second. The sender assembles one continuous waveform per packet and
submits it through the audio driver's guarded, non-replacing playback
operation. A busy player retains its current waveform. A capture-only
output keeps queued messages eligible until a managed sink is available.
The device's acceptance confirms local handoff. A matching peer receipt
settles the message.

`AST-POLL` returns transport status and a separate error. `AST-POLL-AT`
takes explicit Unix seconds and a monotonic stamp in nanoseconds.
`AST-MODEM!` sets the leading and trailing flag counts, amplitude and
generated-sample clock on an idle link. The initial settings are twelve
opening flags, three closing flags, peak 12,000 and clock 1. Receive-only
operation takes zero in place of the transmit flag. `air-link AST-STATION
STATION-DISCARDS` reports the count and last reason for frames the
station could not use, and `air-link AST-MONITOR PMON-RX-DISCARDS` the
frames the receiver lost to a failed check or to their length. Output-driver failures return minus 256 minus the driver's
status. Call `AST-FREE` before releasing the monitor or mailbox.

While an output device is busy, a locally claimed message can expire or receive its peer’s acknowledgement. The station checks the claim at its deadline and when the mailbox generation changes. If no audio has been submitted and no serial byte has left, it drops the pending waveform or serial frame and records the attempt as locally refused. A serial write that has already emitted a prefix completes the same frame. A failed write of uncertain extent keeps its original unknown outcome.

## Qualification

The standalone disk test builds a 4 MiB MP64FS image with the Akashic sources for the station, monitor, recording codec, serial transport and filesystem. MegaPad’s simulator boots the image. The KDOS boot script mounts the volume, creates the mailbox, queues and displays an addressed message, reads four signed PCM samples from a WAV file and checks the two endpoints of that sample range. The script saves those samples with three pending sample positions, releases the monitor, and reopens the archive from the mounted disk to check both intervals. It then attaches the serial port and sends the queued frame. The check compares its complete KISS transmission with independently specified bytes. The operation runs from the image’s boot script. [Standalone disk regression](../../local_testing/test_radio_station_boot.py)

Two independently initialized guests exchanged the published text and acknowledgement through their KISS codecs. The sender queued the text offline, the first acknowledgement was discarded, and both guests reopened from the four persisted files. The receiver retained one message. The sender retained two attempts, the first with unknown outcome and the second with a confirmed local handoff, followed by the matching peer acknowledgement. The same text and reply crossed the two native software modems at 48,000 samples per second using the packet monitor’s frame descriptors.

Separate operator runs reopened real MP64FS station images. Filling the receiver image’s free sectors prevented an acknowledgement and left its inbox empty. After space was released, a retry committed the message and produced its reply. A fault injected immediately after inbox-root publication also withheld the first acknowledgement. After restart, the existing entry supplied the next reply. These checks exercise software links and filesystem recovery. The physical audio and radio-frequency paths remain open qualifications.

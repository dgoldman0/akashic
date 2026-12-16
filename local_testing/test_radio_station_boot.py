# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Cold-load the Akashic radio sources from a standalone KDOS boot disk."""
import io
import signal
import struct
import wave

from akashic_path import AKASHIC_ROOT
from toolchain.image.build import ImageSpec, build
from simulator.image_bootstrap import prepare_image_bootstrap
from simulator.platform import create_address_space
from simulator.runtime import MegaForthRuntime
from simulator.storage import HostedStorageService


ROOTS = ("radio/audio-station.f", "radio/monitor-record.f", "radio/monitor-file.f", "radio/kiss-station.f", "radio/station-console.f",
         "net/transports/serial-console.f", "utils/fs/drivers/vfs-mp64fs.f")

ACTIONS = """\
/BLOCK-DEVICE ALLOCATE THROW CONSTANT radio-bd
/VOLUME ALLOCATE THROW CONSTANT radio-volume
radio-bd /BLOCK-DEVICE 0 FILL
radio-volume /VOLUME 0 FILL
radio-bd BD-OPEN THROW
radio-bd radio-volume VOL-RAW THROW
262144 A-XMEM ARENA-NEW THROW radio-volume VMP-NEW THROW CONSTANT radio-vfs
GUARD radio-guard
radio-vfs radio-volume VOL.SECTORS radio-volume VOL.SECTOR-SIZE *
radio-guard -1 SMB-OPEN THROW CONSTANT radio-box
CREATE radio-route 2 AX25-ADDRESS-SIZE * ALLOT
S" APRS" 0 -1 radio-route AX25-ADDRESS! THROW
S" N0CALL" 14 0 radio-route AX25-ADDRESS-SIZE + AX25-ADDRESS! THROW
radio-route 2 0 0 600 radio-box SMB-DELIVERY 6 KST-NEW THROW CONSTANT radio-link
: radio-queue ( -- id )
    S" NOCALL" S" Cold boot" S" A1" 10 610 30 radio-link KST-STATION STATION-QUEUE THROW ;
radio-queue radio-box SMB-SHOW THROW
8000 AX25-UI-MAX-BYTES 32 17 PMON-NEW THROW CONSTANT radio-monitor
S" /radio.wav" radio-vfs 91 radio-monitor PMON-INSPECT-FILE THROW
: radio-file-check ( -- )
    0 4 91 radio-monitor PMON-RX-HISTORY HISTORY-SPAN HISTORY-DATA <> IF -24 THROW THEN
    4 <> IF -24 THROW THEN DUP W@ 32768 <> IF -24 THROW THEN 6 + W@ 32767 <> IF -24 THROW THEN ;
radio-file-check
S" /" radio-vfs 4 3 radio-monitor PWATCH-NEW THROW CONSTANT radio-watch
0 7 92 radio-watch PWATCH-RANGE THROW
S" /radio.wav" radio-vfs 92 radio-watch PWATCH-FILE THROW
radio-watch PWATCH-FREE
radio-monitor PMON-FREE
S" /window-92-0-7.pktclip" radio-vfs PCLIP-OPEN THROW CONSTANT radio-clip
: radio-clip-check ( -- )
    radio-clip PCLIP-SPANS 2 <> IF -24 THROW THEN
    0 radio-clip PCLIP-SPAN HISTORY-DATA <> IF -24 THROW THEN 4 <> SWAP 0<> OR IF -24 THROW THEN
    1 radio-clip PCLIP-SPAN HISTORY-PENDING <> IF -24 THROW THEN 3 <> SWAP 4 <> OR IF -24 THROW THEN ;
radio-clip-check
radio-clip PCLIP-CLOSE
NET-IO-PORT-SIZE ALLOCATE THROW CONSTANT radio-serial
radio-serial SERIAL-CONSOLE-BIND THROW
radio-serial NIO-OPEN THROW
radio-serial radio-link KST-ATTACH THROW
-1 radio-link KST-POLL THROW NIO-S-OK <> THROW
0 radio-link KST-ATTACH THROW
radio-serial NIO-CLOSE
radio-serial FREE
radio-link KST-FREE
8000 AX25-UI-MAX-BYTES 8000 160 PMON-NEW THROW CONSTANT air-monitor
radio-route 2 0 0 600 radio-box SMB-DELIVERY 6 air-monitor AST-NEW THROW CONSTANT air-link
: air-pending ( generation -- continue? ) AUDIO-OUT-GENERATION = ;
: air-run ( -- )
    AUDIO-OUT-SINK? 0= IF -21 THROW THEN
    -1 ['] air-pending AUDIO-OUT-GENERATION air-link AST-RUN THROW ;
DT-NOW-MS 30000 + EPOCH!
air-run
air-link AST-FREE air-monitor PMON-FREE
radio-box SMB-FREE
CR ." RADIO DISK COMPLETE" CR TX-FLUSH
"""


def test_disk_boot_loads_sources_and_runs_the_radio_operator(tmp_path):
    def timed_out(signum, frame):
        raise TimeoutError("standalone radio image exceeded 60 seconds")

    previous = signal.signal(signal.SIGALRM, timed_out)
    signal.alarm(60)
    try:
        pcm = io.BytesIO()
        with wave.open(pcm, "wb") as writer:
            writer.setparams((1, 2, 8000, 0, "NONE", "not compressed"))
            writer.writeframes(struct.pack("<4h", -32768, -1, 0, 32767))
        autoexec = "ENTER-USERLAND\n" + "".join(f"REQUIRE {root}\n" for root in ROOTS) + ACTIONS
        profile = ImageSpec(roots=ROOTS, resources=(), autoexec=autoexec, include_large_sample=False,
                            initial_files=(("radio.wav", pcm.getvalue()),))
        image = build(profile, tmp_path / "radio.img", name="radio-station", backend="emulator")
        memory = create_address_space(external_size=32 << 20, hbw_size=1 << 20, initial_epoch_ms=11_000)
        submitted = []
        device = memory.mmio.audio
        device.on_submit = lambda pcm, rate, channels: submitted.append((bytes(pcm), rate, channels))
        device.on_playing = lambda: False
        device.on_stop = lambda: None
        storage = HostedStorageService(image_path=image)
        runtime = MegaForthRuntime(memory=memory, storage=storage, execution_backend="native")
        try:
            # The autoexec's allowance, about 1.3 times the 43.07 million steps measured.
            boot = prepare_image_bootstrap(memory=memory, storage=storage, runtime=runtime,
                                           session=False, semantic_step_budget=56_000_000)
        except (KeyboardInterrupt, SystemExit):
            raise
        except BaseException as exc:
            uart = bytes(runtime.uart_output[-1600:])
            location = {}
            for name in (b"EVAL-LINE", b"EVAL-THROW", b"LD-CUR", b"LD-LEN"):
                word = runtime.find(name)
                if word is not None and word.body_address is not None:
                    location[name] = memory.read64(word.body_address)
            line = memory.read_bytes(location.get(b"LD-CUR", 0), min(location.get(b"LD-LEN", 0), 250))
            raise AssertionError(f"Radio boot failed at {line!r}, {location}, UART {uart!r}") from exc
        uart = boot.runtime.drain_uart_output()
        assert b"N0CALL-14 > NOCALL Cold boot {A1" in uart, uart[-1500:]
        frame = bytes.fromhex("82a0a4a64040e09c60868298987d03f0") + b":NOCALL   :Cold boot{A1"
        assert b"\xc0\x00" + frame + b"\xc0" in uart, uart[-1500:]
        assert b"RADIO DISK COMPLETE" in uart, uart[-1500:]
        (audio, rate, channels), = submitted
        assert (rate, channels) == (8000, 1) and len(audio) > 1000 and any(audio)
        assert not boot.runtime.main_context.data.depth()
        print(f"Radio boot script completed in {boot.autoexec_semantic_steps:,} guest operations.")
    finally:
        signal.alarm(0)
        signal.signal(signal.SIGALRM, previous)

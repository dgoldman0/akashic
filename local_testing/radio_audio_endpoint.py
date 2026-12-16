# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""A guest audio station. Test equipment sees only its audio device ports."""
from radio_mail_volume import MailVolume
from radio_station_endpoint import ax25_call


class AudioEndpoint(MailVolume):
    def __init__(self, call, ssid=0, *, rate=8000, block=160, **kwargs):
        super().__init__(roots=("radio/audio-station.f",), **kwargs)
        g = self.g
        self.rate, self.block = rate, block
        self.monitor, err = g.call("PMON-NEW", rate, g.call("AX25-UI-MAX-BYTES"),
                                   rate*3, block, results=2)
        assert err == 0
        path = ax25_call(b"APRS", high=True) + ax25_call(call, ssid, last=True)
        self.link, err = self.durable_call("AST-NEW", g.put(path), 2, 3, 7, 600, self.d, 6,
                                           self.monitor, results=2)
        assert err == 0
        self.station = g.call("AST-STATION", self.link)
        self.output = g.machine.memory.mmio.audio
        self.input = g.machine.memory.mmio.audio_input
        self.clock = self.input.attach(rate, 1, rate*3)
        self.first = 0

    def queue(self, peer=b"NOCALL", body=b"Testing", number=b"003", now=10, expires=200):
        return self.durable_call("STATION-QUEUE", *self.span(peer), *self.span(body),
                                 *self.span(number), now, expires, 30, self.station, results=2)

    def tick(self, now, transmit=True):
        return self.durable_call("AST-POLL-AT", now, now*1_000_000_000, int(transmit),
                                 self.link, results=2)

    def offer(self, pcm):
        assert self.input.offer(self.clock, self.first, pcm, self.first*1_000_000_000//self.rate)
        self.first += len(pcm)//2

    def close(self):
        self.g.call("AST-FREE", self.link, results=0)
        self.g.call("PMON-FREE", self.monitor, results=0)
        self.input.detach(self.clock)


class Playback:
    def __init__(self, station):
        self.frames = []
        self.busy = False
        self.accept = True
        station.output.on_submit = self.submit
        station.output.on_playing = lambda: self.busy
        station.output.on_stop = self.stop

    def submit(self, pcm, rate, channels):
        assert channels == 1
        if self.accept:
            self.frames.append(bytes(pcm))
            self.busy = True
        return self.accept

    def stop(self):
        raise AssertionError("station interrupted an owned playback")

# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Exercise the station volume, recovery under storage pressure and uncertain sends."""
import pytest

from radio_station_disk import DiskStation, MP64FS, SECTOR_SIZE, make_disk
from radio_station_transport import short_port


def test_provision_open_and_recover_interrupted_transmission(tmp_path):
    image = tmp_path / "sender.img"
    make_disk(image, 1)
    with pytest.raises(ValueError, match="SMB-OPEN 1"):
        DiskStation(image, b"A")
    station = DiskStation(image, b"A", create=True, extra_roots=("net/transports/memory-duplex.f",))
    g = station.g
    assert station.durable_call("STATION-QUEUE-TEXT", *station.span(b"B"), *station.span(b"test"),
                                17, 117, 30, station.station, results=2) == (1, 0)
    peer = short_port(g, station.link)
    assert station.tick(18) == (b"", 4, 0)
    data = g.reserve(3)
    assert g.call("NIO-RECV", data, 3, peer, results=2) == (3, 0)
    assert g.read(data, 3)[:2] == b"\xc0\x00"
    reopened = DiskStation(image, b"A")
    assert reopened.durable_call("DELIVERY-ATTEMPT", 1, 1, reopened.mail, results=4) == (18, 0, 1, 0)
    assert reopened.g.call("KST-ATTACH", 0, reopened.link) == 0
    assert reopened.tick(118) == (b"", 4, 0)
    rows = reopened.console("SMB-SHOW", 1)
    assert rows[0].split() == ["1", "expired", "attempts", "1", "time", "118", "expires", "117"]
    assert rows[1].strip() == "A > B test {00001"
    assert rows[-1].split() == ["attempt", "1", "unknown", "started", "18"]
    with pytest.raises(ValueError, match="KST-NEW 7"):
        DiskStation(image, b"OTHER")
    assert reopened.g.call("KST-FREE", reopened.link, results=0) == ()
    assert reopened.g.call("SMB-FREE", reopened.box, results=0) == ()


def test_full_station_volume_withholds_ack_until_space_returns(tmp_path):
    image = tmp_path / "receiver.img"
    make_disk(image, 1)
    DiskStation(image, create=True)
    fs = MP64FS(bytearray(image.read_bytes()))
    fillers = []
    while run := fs.largest_free_run():
        name = f"occupied-{len(fillers)}"
        fs.inject_file(name, bytes(run * SECTOR_SIZE))
        fillers.append(name)
    image.write_bytes(fs.img)
    request = b"\xc0\x00" + bytes.fromhex("82a0a4a64040e09c60868298987903f0") + b":NOCALL   :Testing{003\xc0"
    full = DiskStation(image)
    wire, _, err = full.tick(10, request)
    assert wire == b"" and err != 0
    fs = MP64FS(bytearray(image.read_bytes()))
    for name in fillers:
        fs.delete_file(name)
    image.write_bytes(fs.img)
    restored = DiskStation(image)
    assert restored.console("SMB-INBOX.") == []
    response, status, err = restored.tick(11, request)
    assert (status, err) == (0, 0) and response.endswith(b":N0CALL-12:ack003\xc0")
    assert restored.console("SMB-INBOX.")[0].split()[:4] == ["1", "received", "attempts", "0"]


def test_console_policy_removes_finished_mail_and_reports_the_space(tmp_path):
    image = tmp_path / "station.img"
    make_disk(image, 1)
    station = DiskStation(image, b"A", create=True)
    assert station.durable_call("SMB-POLICY", 30, station.box, station.station) == 0
    assert station.durable_call("STATION-QUEUE-TEXT", *station.span(b"B"), *station.span(b"test"),
                                17, 117, 30, station.station, results=2) == (1, 0)
    request = b"\xc0\x00" + bytes.fromhex("82a0a4a64040e09c60868298987903f0") + b":A        :Testing{003\xc0"
    assert station.tick(18, request)[2] == 0
    assert station.tick(118)[2] == 0
    assert [row.split()[:2] for row in station.console("SMB-OUTBOX.")] == [["1", "expired"]]
    # Received mail stays; sent mail goes thirty seconds after it finished.
    assert station.tick(147)[1:] == (4, 0)
    assert len(station.console("SMB-OUTBOX.")) == 1
    assert station.tick(148)[1:] == (4, 0)
    assert station.console("SMB-OUTBOX.") == []
    assert [row.split()[:2] for row in station.console("SMB-INBOX.")] == [["2", "received"]]
    assert station.console("SMB-REMOVE", 2) == []
    assert station.console("SMB-INBOX.") == []
    usage = station.console("SMB-USAGE.")[1].split()
    assert usage[:2] == ["retired", "pages"] and usage[6:8] == ["removed", "2"]
    reopened = DiskStation(image, b"A")
    assert reopened.console("SMB-USAGE.")[1].split()[6:8] == ["removed", "2"]

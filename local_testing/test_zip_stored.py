# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Check stored ZIP against the Python standard library in both directions."""
import io
import struct
import zipfile

from packet_radio_guest import Guest


def make_volume(g):
    arena, err = g.call("ARENA-NEW", 2 << 20, g.call("A-XMEM"), results=2)
    assert err == 0
    vfs, err = g.call("VFS-NEW", arena, g.call("VFS-RAM-BINDING"), 0, results=2)
    assert err == 0
    return vfs


def test_guest_stored_archive_reads_and_writes_binary_members():
    g = Guest("media/zip-stored-reader.f", "media/zip-stored-writer.f")
    vfs = make_volume(g)
    name = g.put(b"/clip"), 5
    assert g.call("VFS-CREATE", *name, vfs)
    fd = g.call("VFS-OPEN", *name, vfs)
    w = g.record("ZIPW-SIZE")
    g.call("ZIPW-INIT", fd, w, results=0)
    files = [(b"a" * 60, b"abc\x00\xff"), (b"empty", b"")]
    for member, data in files:
        g.call("ZIPW-BEGIN", g.put(member), len(member), w, results=0)
        g.call("ZIPW-WRITE", g.put(data), len(data), w, results=0)
        g.call("ZIPW-END", w, results=0)
    g.call("ZIPW-FINISH", w, results=0)
    g.call("ZIPW-FREE", w, results=0)
    length = g.call("VFS-SIZE", fd)
    addr = g.reserve(length)
    g.call("VFS-REWIND", fd, results=0)
    assert g.call("VFS-READ-EXACT", addr, length, fd) == 0
    assert g.call("VFS-CLOSE?", fd) == 0
    with zipfile.ZipFile(io.BytesIO(g.read(addr, length))) as archive:
        assert [(n.encode(), archive.read(n)) for n in archive.namelist()] == files
    reference = io.BytesIO()
    with zipfile.ZipFile(reference, "w") as archive:
        for member, data in files:
            archive.writestr(member.decode(), data)
        archive.comment = b"comment with a PK marker"
    raw = reference.getvalue()
    source, reader = g.record("MEDSRC-SIZE"), g.record("ZIPR-SIZE")
    g.call("MEDSRC-MEMORY", g.put(raw), len(raw), source, results=0)
    assert g.call("ZIPR-OPEN", source, reader) == 0
    for member, data in files:
        assert g.call("ZIPR-NEXT", reader, results=2) == (-1, 0)
        assert g.read(*g.call("ZIPR-NAME$", reader, results=2)) == member
        start = g.call("ZIPR-OFFSET@", reader)
        assert raw[start:start+g.call("ZIPR-SIZE@", reader)] == data
    assert g.call("ZIPR-NEXT", reader, results=2) == (0, 0)
    g.call("ZIPR-FREE", reader, results=0)


def test_zip64_readback_with_real_extended_fields_on_small_members(monkeypatch):
    # The standard library emits the same extended sizes and directory it
    # uses on multi-gigabyte files; the fixture still fits in a few sectors.
    monkeypatch.setattr(zipfile, "ZIP64_LIMIT", 32)
    monkeypatch.setattr(zipfile, "ZIP_FILECOUNT_LIMIT", 1)
    out = io.BytesIO()
    with zipfile.ZipFile(out, "w") as writer:
        writer.writestr("first", bytes(range(67)))
        writer.writestr("second", b"abc")
        writer.comment = b"extended archive"
    raw = out.getvalue()
    assert b"PK\x06\x06" in raw and b"PK\x06\x07" in raw
    g = Guest("media/zip-stored-reader.f")
    src, z = g.record("MEDSRC-SIZE"), g.record("ZIPR-SIZE")
    g.call("MEDSRC-MEMORY", g.put(raw), len(raw), src, results=0)
    assert g.call("ZIPR-OPEN", src, z) == 0
    for name, data in [(b"first", bytes(range(67))), (b"second", b"abc")]:
        assert g.call("ZIPR-NEXT", z, results=2) == (-1, 0)
        assert g.read(*g.call("ZIPR-NAME$", z, results=2)) == name
        assert g.call("ZIPR-SIZE@", z) == len(data)
        offset = g.call("ZIPR-OFFSET@", z)
        assert raw[offset:offset+len(data)] == data
    assert g.call("ZIPR-NEXT", z, results=2) == (0, 0)
    g.call("ZIPR-FREE", z, results=0)


def test_streamed_members_validate_both_sizes_and_descriptor_crc():
    class Pipe(io.BytesIO):
        def seek(self, *args):
            raise io.UnsupportedOperation("pipe")

    g = Guest("media/zip-stored-reader.f")
    for wide in (False, True):
        out = Pipe()
        with zipfile.ZipFile(out, "w") as archive:
            with archive.open("samples", "w", force_zip64=wide) as member:
                member.write(b"\xff\x01\x02")
        raw = out.getvalue()
        desc = raw.index(b"PK\x07\x08")
        for damaged in (False, True):
            data = bytearray(raw)
            if damaged:
                data[desc+5] ^= 1
            src, z = g.record("MEDSRC-SIZE"), g.record("ZIPR-SIZE")
            g.call("MEDSRC-MEMORY", g.put(data), len(data), src, results=0)
            assert g.call("ZIPR-OPEN", src, z) == 0
            assert g.call("ZIPR-NEXT", z, results=2) == ((0, -24) if damaged else (-1, 0))
            g.call("ZIPR-FREE", z, results=0)


def test_writer_emits_real_64bit_size_and_directory_fields_without_a_large_file():
    g = Guest("media/zip-stored-writer.f")
    v = make_volume(g)
    name = g.put(b"/wide"), 5
    assert g.call("VFS-CREATE", *name, v)
    fd = g.call("VFS-OPEN", *name, v)
    z = g.record("ZIPW-SIZE")
    g.call("ZIPW-INIT", fd, z, results=0)
    g.call("ZIPW-BEGIN", g.put(b"r"), 1, z, results=0)
    # Exercise the header encoder at both format boundaries. The file has
    # header bytes only; no multi-gigabyte payload is allocated or claimed.
    size = (1 << 32) + 17
    g.call("!", size, g.call("_ZW.SIZE", z), results=0)
    g.call("ZIPW-END", z, results=0)
    g.call("!", 65535, g.call("_ZW.COUNT", z), results=0)
    g.call("ZIPW-FINISH", z, results=0)
    n = g.call("VFS-SIZE", fd)
    dst = g.reserve(n)
    g.call("VFS-REWIND", fd, results=0)
    assert g.call("VFS-READ-EXACT", dst, n, fd) == 0
    raw = g.read(dst, n)
    assert struct.unpack_from("<II", raw, 18) == (0xffffffff, 0xffffffff)
    assert struct.unpack_from("<HHQQ", raw, 31) == (1, 16, size, size)
    central = raw.index(b"PK\x01\x02")
    assert struct.unpack_from("<HHQQ", raw, central+47) == (1, 16, size, size)
    footer = raw.index(b"PK\x06\x06")
    assert struct.unpack_from("<QQQQ", raw, footer+24) == (65535, 65535, footer-central, central)
    assert struct.unpack_from("<Q", raw, footer+64) == (footer,)
    g.call("ZIPW-FREE", z, results=0)
    assert g.call("VFS-CLOSE?", fd) == 0

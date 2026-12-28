# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Deployment-linker regressions for bootable Akashic images."""

from __future__ import annotations

import json
import os
import re
import struct
import subprocess
import sys
import tomllib
from dataclasses import replace
from pathlib import Path, PurePosixPath
from types import ModuleType, SimpleNamespace
from unittest.mock import patch

import pytest


LOCAL_TESTING = Path(__file__).resolve().parent
if str(LOCAL_TESTING) not in sys.path:
    sys.path.insert(0, str(LOCAL_TESTING))

import akashic_tui  # noqa: E402
import sample_documents  # noqa: E402
from akashic_tui import (  # noqa: E402
    APP_SHELL_MODULE,
    COLD_SOURCE_CHUNK_TEMPLATE,
    COLD_SOURCE_CODEC_LZSS,
    COLD_SOURCE_CODEC_STORED,
    COLD_SOURCE_HEADER,
    COLD_SOURCE_HEADER_BYTES,
    COLD_SOURCE_LOADER_PATH,
    COLD_SOURCE_MAGIC,
    COLD_SOURCE_RAW_MAX_BYTES,
    COLD_SOURCE_VERSION,
    DESKTOP_APT1_COLLECTION_CONTROLS,
    DESKTOP_APT1_COLLECTION_ITEM_HEADER_BYTES,
    DESKTOP_APT1_COLLECTION_NATIVE_BYTES,
    DESKTOP_APT1_COLLECTION_TABSET_FIXED_BYTES,
    DESKTOP_APT1_COLLECTION_TAB_MIN_BYTES,
    DESKTOP_APT1_CONTENT_ITEMS,
    DESKTOP_APT1_CONTROL_FRAME_FIXED_BYTES,
    DESKTOP_APT1_CONTROL_PAYLOAD_FIXED_BYTES,
    DESKTOP_APT1_CONTROL_VARIABLE_BYTES,
    DESKTOP_APT1_DATA_GRAPHICS_DESCRIPTORS,
    DESKTOP_APT1_DATA_GRAPHICS_HEADER_BYTES,
    DESKTOP_APT1_DATA_GRAPHICS_NATIVE_BYTES,
    DESKTOP_APT1_DATA_GRAPHICS_STATUS_RECORD_BYTES,
    DESKTOP_APT1_SERIES_HEADER_BYTES,
    DESKTOP_APT1_MAX_SERIES,
    DESKTOP_APT1_SERIES_MAX_CHUNKS,
    DESKTOP_APT1_SERIES_OPERATIONS,
    DESKTOP_APT1_SERIES_WIRE_BYTES,
    DESKTOP_APT1_MAX_HISTORY_PER_SERIES,
    DESKTOP_APT1_TOTAL_SAMPLE_SLOTS,
    DESKTOP_APT1_MAX_SAMPLES_PER_APPEND,
    DESKTOP_APT1_EXT_MEM_MIB,
    DESKTOP_APT1_XMEM_RESERVE_BYTES,
    DESKTOP_APT1_FRAME_HEADER_BYTES,
    DESKTOP_APT1_GUEST_TX_BYTES,
    DESKTOP_APT1_RICH_TERMINAL,
    DESKTOP_APT1_RICH_TERMINAL_BASE,
    DESKTOP_APT1_SHELL_WIRE_BYTES,
    DESKTOP_APT1_STATUS_FIELD_HEADER_BYTES,
    DESKTOP_APT1_FIELD_HEADER_BYTES,
    DESKTOP_APT1_FIELD_CHOICE_HEADER_BYTES,
    DESKTOP_APT1_FIELD_NATIVE_BYTES,
    DESKTOP_APT1_MAX_FIELDS,
    DESKTOP_APT1_FIELD_CHOICES,
    DESKTOP_APT1_STATUS_FIELD_NATIVE_BYTES,
    DESKTOP_APT1_MAX_STATUS_FIELDS,
    DESKTOP_APT1_STATUS_FIELD_PAYLOAD_FIXED_BYTES,
    DESKTOP_APT1_STATUS_FIELD_FRAME_FIXED_BYTES,
    DESKTOP_APT1_MAX_STATUS_FIELD_PAYLOAD_BYTES,
    DESKTOP_APT1_STATUS_FIELD_WIRE_BYTES,
    DESKTOP_APT1_HIDDEN_START_BYTES,
    DESKTOP_APT1_INSTRUMENT_FORMATTED_BYTES,
    DESKTOP_APT1_INSTRUMENT_FRAME_FIXED_BYTES,
    DESKTOP_APT1_INSTRUMENT_REGIONS,
    DESKTOP_APT1_INSTRUMENT_WIRE_BYTES,
    DESKTOP_APT1_MAX_CELLS,
    DESKTOP_APT1_MAX_COLS,
    DESKTOP_APT1_MAX_COLLECTION_CONTENT_BYTES,
    DESKTOP_APT1_MAX_COLLECTION_PAYLOAD_BYTES,
    DESKTOP_APT1_MAX_CONTROLS,
    DESKTOP_APT1_MAX_COUPLED_TRANSACTION_BYTES,
    DESKTOP_APT1_MAX_GLYPH_RUN_BYTES,
    DESKTOP_APT1_MAX_INSTRUMENT_PAYLOAD_BYTES,
    DESKTOP_APT1_MAX_INSTRUMENTS,
    DESKTOP_APT1_MAX_OBJECTS,
    DESKTOP_APT1_MAX_OPERATIONS,
    DESKTOP_APT1_MAX_PAYLOAD_BYTES,
    DESKTOP_APT1_MAX_REGIONS,
    DESKTOP_APT1_MAX_ROWS,
    DESKTOP_APT1_MAX_ROW_PAYLOAD_BYTES,
    DESKTOP_APT1_READOUT_PAYLOAD_FIXED_BYTES,
    DESKTOP_APT1_REGION_FRAME_BYTES,
    DESKTOP_APT1_REGION_WIRE_BYTES,
    DESKTOP_APT1_TOTAL_UTF8_BYTES,
    DESKTOP_APT1_UIDL_AGGREGATE_RECORDS,
    DESKTOP_APT1_UIDL_AGGREGATE_TEXT_BYTES,
    DESKTOP_APT1_UIDL_BINDINGS,
    DESKTOP_APT1_UIDL_RECORDS,
    DESKTOP_APT1_UIDL_TEXT_BYTES,
    DESKTOP_ACCEPTANCE_COLS,
    DESKTOP_ACCEPTANCE_ROWS,
    DEVELOPMENT_PRACTICE,
    practice_without_preset,
    DEFAULT_EXT_MEM_MIB,
    DEFAULT_RAM_KIB,
    DEFAULT_SMOKE_MAX_STEPS,
    DEFAULT_SMOKE_TIMEOUT,
    DEFAULT_VRAM_MIB,
    FORTH_LINE_COALESCE_BARRIERS,
    LINK_CHUNK_BYTES,
    MEGAPAD_EVALUATE_SOURCE_MAX_BYTES,
    MEGAPAD_NETWORKING_BOOT_LINE,
    MEGAPAD_NETWORKING_LINK_LINE,
    MEGAPAD_RICH_TERMINAL_BOOT_LINE,
    MEGAPAD_RICH_TERMINAL_CONSUMERS,
    MEGAPAD_RICH_TERMINAL_MODULE,
    MEGAPAD_ROOT,
    MACHINE_BACKENDS,
    MP64FS_VFS_PLATFORM_BOOT_LINE,
    PLACES_BOOT_ENTRY,
    PLACES_BOOT_LINES,
    MP64FS_VFS_PLATFORM_MODULE,
    PROFILES,
    REQUIRE_RE,
    SOURCE_ROOT,
    _coalesce_audited_forth_lines,
    _cold_source_lzss_decode,
    _cold_source_lzss_encode,
    _forth_line_tokens,
    _has_forth_error,
    _linked_autoexec,
    _linked_chunks,
    _minify_forth,
    _matched_failure_markers,
    _pack_cold_source,
    _container_linked_chunks,
    _parser,
    _profile_backend,
    _profile_ext_mem_mib,
    _rich_terminal_server_arguments,
    _rich_terminal_smoke_ready,
    _session_server_command,
    _simulator_session_autoexec,
    _smoke_limits,
    _requires_megapad_networking,
    _requires_megapad_rich_terminal,
    _unpack_cold_source,
    _validate_image_paths,
    _validate_module_ids,
    _with_megapad_networking,
    _with_megapad_rich_terminal,
    _with_mp64fs_vfs_platform,
    _with_rich_desktop_boot_progress,
    accept_physical_desktop,
    build_image,
    dependency_closure,
    dependency_order,
    default_image_path,
    desktop_apt1_collection_control_capacity,
    serve,
    smoke,
)
from diskutil import (  # noqa: E402
    FTYPE_DATA,
    FTYPE_FORTH,
    MP64FS,
    PARENT_ROOT,
    pack_forth_source,
)
from toolchain.image.closure import (  # noqa: E402
    PROVIDED_RE,
    dependency_markers,
    module_key,
)
from toolchain.image.build import MODULE_DATA_FILES  # noqa: E402
from rich_terminal import TerminalState  # noqa: E402
from rich_terminal.retained_model import (  # noqa: E402
    RetainedFeature,
)
from shared.session_options import link_pace  # noqa: E402


# The global TLS root set, which net/web-roots.f reads from its image's origin.
(WEB_ROOTS_BUNDLE,) = MODULE_DATA_FILES["net/web-roots.f"]

LIBRARY_RENDERER_FREE_PROFILES = (
    "library-projection-owner-contracts",
)

LIBRARY_RENDERER_FREE_APPLET_MODULES = frozenset(
    {
        "tui/applets/library/model.f",
        "tui/applets/library/index-keys.f",
        "tui/applets/library/document-values.f",
        "tui/applets/library/collection-values.f",
        "tui/applets/library/persistence-adapter.f",
        "tui/applets/library/repository.f",
        "tui/applets/library/query.f",
        "tui/applets/library/service.f",
        "tui/applets/library/projection-adapter.f",
    }
)
LIBRARY_APPLET_BOUND_MODULES = frozenset(
    {
        "tui/applets/library/capability-work.f",
        "tui/applets/library/capabilities.f",
        "tui/applets/library/controller.f",
        "tui/applets/library/view.f",
        "tui/applets/library/library.f",
    }
)


def _assert_library_renderer_free_closure(closure: set[str]) -> None:
    tui_modules = {
        module for module in closure if module.startswith("tui/")
    }
    assert tui_modules <= LIBRARY_RENDERER_FREE_APPLET_MODULES
    assert tui_modules.isdisjoint(LIBRARY_APPLET_BOUND_MODULES)


def test_link_unit_lexer_omits_parser_payload_tokens() -> None:
    assert _forth_line_tokens(
        ': audit S" ; target_id_le=" _APPEND ;'
    ) == (":", "audit", 'S"', "_APPEND", ";")
    assert _forth_line_tokens(": quoted [CHAR] ; DROP ;") == (
        ":",
        "quoted",
        "[CHAR]",
        "DROP",
        ";",
    )
    assert _forth_line_tokens(": commented ( ; ) DROP ;") == (
        ":",
        "commented",
        "(",
        "DROP",
        ";",
    )


def test_cold_source_container_is_deterministic_exact_and_crc_checked() -> None:
    source = b"123456789" + (b" overlap-safe source" * 64)
    compressed = _pack_cold_source(source, codec=COLD_SOURCE_CODEC_LZSS)
    stored = _pack_cold_source(source, codec=COLD_SOURCE_CODEC_STORED)
    assert compressed == _pack_cold_source(
        source, codec=COLD_SOURCE_CODEC_LZSS
    )
    assert stored == _pack_cold_source(
        source, codec=COLD_SOURCE_CODEC_STORED
    )
    assert _unpack_cold_source(compressed) == source
    assert _unpack_cold_source(stored) == source

    (
        magic,
        version,
        codec,
        header_bytes,
        raw_bytes,
        payload_bytes,
        raw_crc32,
        reserved,
    ) = COLD_SOURCE_HEADER.unpack_from(stored)
    assert magic == COLD_SOURCE_MAGIC == b"AKSRC001"
    assert version == COLD_SOURCE_VERSION == 1
    assert codec == COLD_SOURCE_CODEC_STORED == 1
    assert header_bytes == COLD_SOURCE_HEADER_BYTES == 40
    assert raw_bytes == len(source) <= COLD_SOURCE_RAW_MAX_BYTES
    assert payload_bytes == raw_bytes == len(stored) - COLD_SOURCE_HEADER_BYTES
    assert reserved == 0
    assert _unpack_cold_source(_pack_cold_source(b"123456789")) == b"123456789"
    assert COLD_SOURCE_HEADER.unpack_from(
        _pack_cold_source(b"123456789")
    )[6] == 0xCBF43926
    assert raw_crc32 != 0

    corrupt = bytearray(stored)
    corrupt[32] ^= 0x01
    with pytest.raises(ValueError, match="CRC mismatch"):
        _unpack_cold_source(bytes(corrupt))


def test_cold_source_container_rejects_every_fixed_header_violation() -> None:
    source = b": COLD-HEADER-TEST 1 ;\n"
    valid = _pack_cold_source(source)

    def changed(offset: int, fmt: str, value: int) -> bytes:
        packed = bytearray(valid)
        struct.pack_into(fmt, packed, offset, value)
        return bytes(packed)

    malformed = (
        (bytes([valid[0] ^ 1]) + valid[1:], "magic"),
        (changed(8, "<H", 2), "version"),
        (changed(10, "<H", 2), "codec"),
        (changed(12, "<I", COLD_SOURCE_HEADER_BYTES + 1), "header size"),
        (changed(16, "<Q", 0), "raw size"),
        (
            changed(16, "<Q", COLD_SOURCE_RAW_MAX_BYTES + 1),
            "raw size",
        ),
        (changed(24, "<Q", len(valid)), "payload size"),
        (changed(36, "<I", 1), "flags"),
    )
    for packed, message in malformed:
        with pytest.raises(ValueError, match=message):
            _unpack_cold_source(packed)

    stored_mismatch = bytearray(
        _pack_cold_source(source, codec=COLD_SOURCE_CODEC_STORED)
    )
    struct.pack_into("<Q", stored_mismatch, 16, len(source) + 1)
    with pytest.raises(ValueError, match="Stored.*size mismatch"):
        _unpack_cold_source(bytes(stored_mismatch))
    with pytest.raises(ValueError, match="Unsupported cold source codec"):
        _pack_cold_source(source, codec=True)


def test_cold_source_lzss_enforces_canonical_and_bounded_streams() -> None:
    assert _cold_source_lzss_encode(b"ABCDEFGH") == b"\xffABCDEFGH"
    assert _cold_source_lzss_encode(b"ABCABC") == b"\x07ABC\x20\x00"
    assert _cold_source_lzss_encode(b"A" * 19) == b"\x01A\x0f\x00"
    source = b"A" * 257
    payload = _cold_source_lzss_encode(source)
    assert _cold_source_lzss_decode(payload, len(source)) == source

    # A single literal consumes bit zero; all seven unused control bits must
    # be zero so the same raw source has one canonical token stream shape.
    with pytest.raises(ValueError, match="Non-canonical"):
        _cold_source_lzss_decode(b"\x03A", 1)
    with pytest.raises(ValueError, match="distance"):
        _cold_source_lzss_decode(b"\x00\x00\x00", 3)
    with pytest.raises(ValueError, match="Truncated"):
        _cold_source_lzss_decode(b"\x01", 1)
    with pytest.raises(ValueError, match="Trailing"):
        _cold_source_lzss_decode(b"\x01A\x00", 1)


def test_cold_source_autoexec_is_opt_in_and_preserves_source_order() -> None:
    autoexec = (
        "ENTER-USERLAND\n"
        "REQUIRE one.f\n"
        "REQUIRE local_testing/fixture.f\n"
    )
    ordinary = _linked_autoexec(
        autoexec,
        (".akashic/link-00.f",),
        ("one.f",),
    )
    assert f"REQUIRE {COLD_SOURCE_LOADER_PATH}" not in ordinary
    assert "REQUIRE .akashic/link-00.f" in ordinary

    chunk = COLD_SOURCE_CHUNK_TEMPLATE.format(index=0)
    packed = _linked_autoexec(
        autoexec,
        (chunk,),
        ("one.f",),
        cold_source_codec=COLD_SOURCE_CODEC_STORED,
    )
    assert packed.count(f"REQUIRE {COLD_SOURCE_LOADER_PATH}") == 1
    assert "COLD SOURCE LOAD FAIL status=" in packed
    assert f"_BOOT-COLD-SOURCE {chunk}" in packed
    assert packed.index(f"REQUIRE {COLD_SOURCE_LOADER_PATH}") < packed.index(
        f"_BOOT-COLD-SOURCE {chunk}"
    ) < packed.index("REQUIRE local_testing/fixture.f")
    assert (
        PROFILES["desktop-library-burrow-capstone"].cold_source_codec
        == COLD_SOURCE_CODEC_STORED
    )
    assert PROFILES["desktop-library-burrow"].cold_source_codec is None
    assert PROFILES["desktop"].cold_source_codec == COLD_SOURCE_CODEC_STORED
    with pytest.raises(RuntimeError, match="no linked REQUIRE"):
        _linked_autoexec(
            "ENTER-USERLAND\nREQUIRE local_testing/fixture.f\n",
            (chunk,),
            ("one.f",),
            cold_source_codec=COLD_SOURCE_CODEC_STORED,
        )


def test_cp5_cold_source_image_roundtrips_the_real_linked_closure(
    tmp_path: Path,
) -> None:
    profile_name = "desktop-library-burrow-capstone"
    profile = PROFILES[profile_name]
    profile_modules = dependency_order(profile.roots)
    composition_roots = profile.roots
    if APP_SHELL_MODULE in profile_modules:
        composition_roots = (MP64FS_VFS_PLATFORM_MODULE,) + profile.roots
    modules = dependency_order(composition_roots)
    linked = _linked_chunks(
        modules,
        profile.link_chunk_bytes,
        profile.audited_link_line_bytes,
    )
    packed = _container_linked_chunks(
        linked, codec=profile.cold_source_codec
    )
    image = build_image(profile_name, tmp_path / "cp5-cold-source.img")
    filesystem = MP64FS(bytearray(image.read_bytes()))

    loader = filesystem.find_file(COLD_SOURCE_LOADER_PATH)
    assert loader is not None
    _, loader_entry = loader
    assert loader_entry.ftype == FTYPE_FORTH
    assert loader_entry.ext1_count == 0
    assert filesystem.read_file(COLD_SOURCE_LOADER_PATH) == (
        LOCAL_TESTING / "cold-source-loader.f"
    ).read_bytes()

    packed_names = tuple(
        COLD_SOURCE_CHUNK_TEMPLATE.format(index=index)
        for index in range(len(linked))
    )
    root_names = {
        entry.name for entry in filesystem.list_files(parent=PARENT_ROOT)
    }
    assert set(packed_names) <= root_names
    assert not any(name.startswith("link-") for name in root_names)
    for name, raw in zip(packed_names, linked.values(), strict=True):
        found = filesystem.find_file(name)
        assert found is not None
        _, entry = found
        assert entry.ftype == FTYPE_DATA
        assert entry.ext1_count == 0
        container = filesystem.read_file(name)
        assert container == packed[name]
        assert _unpack_cold_source(container) == raw

    leaf_names = tuple(
        path for path, _ in profile.cold_source_initial_files
    )
    assert set(leaf_names) <= root_names
    for path, raw in profile.cold_source_initial_files:
        found = filesystem.find_file(path)
        assert found is not None
        _, entry = found
        assert entry.ftype == FTYPE_DATA
        assert entry.ext1_count == 0
        assert _unpack_cold_source(filesystem.read_file(path)) == raw

    loader_source = (LOCAL_TESTING / "cold-source-loader.f").read_text(
        encoding="utf-8"
    )
    executable_tokens = {
        token
        for line in loader_source.splitlines()
        for token in line.split("\\", 1)[0].split()
    }
    assert "PROVIDED akashic-cold-source-loader" in loader_source
    assert "COLD-SOURCE-LOAD" in executable_tokens
    assert "(FCLOSE-NOFS)" in executable_tokens
    assert "FCLOSE" not in executable_tokens
    assert "CRC32-IEEE-BUF" in executable_tokens
    assert "SOURCE-EVALUATE-CHECKED" in executable_tokens

    autoexec = filesystem.read_file("autoexec.f").decode("utf-8")
    assert autoexec.count(f"REQUIRE {COLD_SOURCE_LOADER_PATH}") == 1
    assert "REQUIRE .akashic/link-" not in autoexec
    assert autoexec.index("ENTER-USERLAND") < autoexec.index(
        f"REQUIRE {COLD_SOURCE_LOADER_PATH}"
    ) < autoexec.index(f"_BOOT-COLD-SOURCE {packed_names[0]}")
    positions = [
        autoexec.index(f"_BOOT-COLD-SOURCE {name}") for name in packed_names
    ]
    assert positions == sorted(positions)
    leaf_positions = [
        autoexec.index(f"_BOOT-COLD-SOURCE {name}") for name in leaf_names
    ]
    assert leaf_positions == sorted(leaf_positions)
    assert positions[-1] < leaf_positions[0]
    assert profile.initial_files == ()
    assert filesystem.info()["free_sectors"] * 512 >= 1 << 20


def test_injected_forth_provided_keys_share_module_collision_validation() -> None:
    prefix = "abcdefghijklmnopqrstuvw"
    with pytest.raises(RuntimeError, match="KDOS PROVIDED key collision"):
        _validate_module_ids(
            (),
            (
                ("first.f.src", f"PROVIDED {prefix}-first\n".encode()),
                ("second.f", f"PROVIDED {prefix}-second\n".encode()),
            ),
        )

    profile = PROFILES["desktop-library-burrow-capstone"]
    _validate_module_ids(
        dependency_order(profile.roots),
        profile.initial_files + profile.cold_source_initial_files,
    )


def test_image_paths_reject_file_directory_aliases() -> None:
    with pytest.raises(RuntimeError, match="both files and directories"):
        _validate_image_paths(
            {"collision", "collision/child.f"},
            ["collision"],
            sample_names=frozenset(),
        )


@pytest.mark.parametrize(
    "message",
    (
        "Module not found: tui",
        "Path component not found: tui",
    ),
)
def test_smoke_rejects_module_loader_failures(message: str) -> None:
    assert _has_forth_error(message) == [message]


@pytest.mark.parametrize(
    "message",
    (
        "*** BUS FAULT @ 0001F000 SEP=03 T=00 ERR=01",
        "*** PRIVILEGE FAULT @ 00000040 PC=00012345 CORE=00",
        "*** ALIGNMENT FAULT @ 00012341 PC=00012345 CORE=00",
        "*** ILLEGAL INSTRUCTION PC=00012345 CORE=00",
        "*** DIVIDE BY ZERO PC=00012345 CORE=00",
    ),
)
def test_smoke_rejects_machine_faults(message: str) -> None:
    assert _has_forth_error(f"ok\n{message}\nok") == [message]


def test_app_shell_is_vfs_abstract_and_mp64fs_is_platform_composition() -> None:
    shell = (SOURCE_ROOT / APP_SHELL_MODULE).read_text(encoding="utf-8")
    platform = (SOURCE_ROOT / MP64FS_VFS_PLATFORM_MODULE).read_text(
        encoding="utf-8"
    )

    assert "REQUIRE ../utils/fs/vfs.f" in shell
    assert "vfs-mp64fs.f" not in shell
    assert "_ASHELL-VFS" not in shell
    assert "REQUIRE ../../utils/fs/drivers/vfs-mp64fs.f" in platform
    assert "131072 CONSTANT _MP64VFS-ARENA-SIZE" in platform
    assert platform.rstrip().endswith("MP64VFS-ENSURE")


def test_mp64fs_platform_boot_load_is_early_and_idempotent() -> None:
    autoexec = "ENTER-USERLAND\nREQUIRE tui/applets/pad/pad.f\n"
    integrated = _with_mp64fs_vfs_platform(autoexec)
    # The places declaration follows the module that reports the volume.
    assert integrated == (
        "ENTER-USERLAND\n"
        f"{MP64FS_VFS_PLATFORM_BOOT_LINE}\n"
        + "".join(f"{line}\n" for line in PLACES_BOOT_LINES)
        + "REQUIRE tui/applets/pad/pad.f\n"
    )
    assert _with_mp64fs_vfs_platform(integrated) == integrated

    networked = (
        "ENTER-USERLAND\n"
        f"{MEGAPAD_NETWORKING_BOOT_LINE}\n"
        "REQUIRE tui/applets/desk/desk.f\n"
    )
    integrated = _with_mp64fs_vfs_platform(networked)
    assert integrated.index(MEGAPAD_NETWORKING_BOOT_LINE) < integrated.index(
        MP64FS_VFS_PLATFORM_BOOT_LINE
    ) < integrated.index("REQUIRE tui/applets/desk/desk.f")


def test_crc_contract_profile_uses_reflected_checked_megapad_surface() -> None:
    source = (SOURCE_ROOT / "math/crc.f").read_text(encoding="utf-8")
    profile = PROFILES["crc-contracts"]
    fixture = profile.autoexec
    executable = "\n".join(
        line.split("\\", 1)[0] for line in source.splitlines()
    )

    assert profile.roots == ("math/crc.f",)
    assert profile.ready_markers == ("CRC CONTRACTS PASS",)
    assert profile.stable_markers == profile.ready_markers
    for removed in (
        "CRC-POLY!",
        "CRC-POLY-CRC32",
        "CRC-POLY-CRC32C",
        "CRC-POLY-CRC64",
    ):
        assert removed not in source
        assert removed not in fixture
    for declaration in (
        "4 CONSTANT CRC-MODE-CRC32",
        "5 CONSTANT CRC-MODE-CRC32C",
        "2 CONSTANT CRC-MODE-CRC64",
        ": CRC32C-RAW  ( seed data len -- raw )",
        ": CRC32C-RAW?  ( seed data len -- raw status )",
    ):
        assert declaration in source
    for primitive in (
        "CRC-MODE!",
        "CRC-RESET",
        "CRC-INIT!",
        "CRC-FEED",
        "CRC-FEED-BYTE",
        "CRC-RAW-FINAL@",
    ):
        calls = [
            line
            for line in executable.splitlines()
            if re.search(
                rf"(?<![A-Z0-9_-]){re.escape(primitive)}"
                r"(?![A-Z0-9_-])",
                line,
            )
        ]
        assert calls
        assert all("_CRC-CHECK-STATUS" in line for line in calls)

    assert "S\" 123456789\" CRC32 0xCBF43926" in fixture
    assert "S\" 123456789\" CRC32C 0xE3069283" in fixture
    assert "CRC32C-RAW" in fixture
    assert "CRC32C-RAW?" in fixture
    assert "0x1CF96D7C = _crc-assert" in fixture
    assert "['] _crc-call-one-shot-during-direct CATCH 2 =" in fixture


def test_sha3_contract_profile_uses_checked_megapad_surface() -> None:
    source = (SOURCE_ROOT / "math/sha3.f").read_text(encoding="utf-8")
    context = (SOURCE_ROOT / "math/sha3-context.f").read_text(encoding="utf-8")
    vfs_snapshot = (
        SOURCE_ROOT / "utils/fs/vfs-fixed-snapshot.f"
    ).read_text(encoding="utf-8")
    spool = (
        SOURCE_ROOT / "tui/applets/streams/operational-spool.f"
    ).read_text(encoding="utf-8")
    profile = PROFILES["sha3-checked-contracts"]
    fixture = profile.initial_files[0][1].decode("utf-8")

    assert profile.roots == ("math/sha3.f",)
    assert profile.ready_markers == ("SHA3 CHECKED CONTRACTS PASS",)
    assert profile.stable_markers == profile.ready_markers
    assert tuple(path for path, _ in profile.initial_files) == (
        "local_testing/sha3-checked-test.f",
    )
    for removed in (
        "SHA3-MODE!",
        "SHA3-INIT",
        "SHA3-SQUEEZE",
        "SHA3-DOUT@",
        "_SHA3-IPAD",
        "_SHA3-OPAD",
        "_SHA3-INNER",
    ):
        assert removed not in source

    for checked_call in (
        "SHA3 _SHA3-CHECK-STATUS",
        "SHA3-512 _SHA3-CHECK-STATUS",
        "HMAC _SHA3-CHECK-STATUS",
        "SHA3-256-MODE SHA3-BEGIN _SHA3-CHECK-STATUS",
        "SHA3-512-MODE SHA3-BEGIN _SHA3-CHECK-STATUS",
        "SHAKE128-MODE SHA3-BEGIN _SHA3-CHECK-STATUS",
        "SHAKE256-MODE SHA3-BEGIN _SHA3-CHECK-STATUS",
        "SHA3-UPDATE _SHA3-CHECK-STATUS",
        "SHA3-FINAL _SHA3-CHECK-STATUS",
        "32 MIN SHAKE-READ",
        "SHA3-CLEAR",
    ):
        assert checked_call in source
    for family in ("SHAKE-128", "SHAKE-256"):
        for suffix in ("BEGIN", "ADD", "END"):
            assert f": {family}-{suffix}" in source

    compare_256 = source.split(": SHA3-256-COMPARE", 1)[1].split(
        ": SHA3-512-COMPARE", 1
    )[0]
    compare_512 = source.split(": SHA3-512-COMPARE", 1)[1].split(
        "CREATE _SHA3-COMPARE-DIGEST", 1
    )[0]
    assert all(word not in compare_256 for word in (">R", "R>"))
    assert all(word not in compare_512 for word in (">R", "R>"))
    assert "CREATE _SHA3-PRIVATE-BEGIN 0 ALLOT" in source
    assert "CREATE _SHA3-PRIVATE-END 0 ALLOT" in source
    assert "2DUP _SHA3-PRIVATE-BEGIN" in vfs_snapshot
    assert "_SHA3-PRIVATE-END" in vfs_snapshot

    for software_round_word in (
        "_SHA3C-THETA",
        "_SHA3C-RHO-PI-STEP",
        "_SHA3C-CHI",
        "_SHA3C-RC",
    ):
        assert software_round_word not in context
    assert "DUP _SHA3C.STATE KECCAK-F1600" in context
    assert "5 CONSTANT SHA3-CONTEXT-S-HARDWARE" in context
    assert "SHA3-256-CONTEXT-SIZE 0 FILL" in context
    assert "SHA3-CONTEXT-S-HARDWARE OF STREAMS-SPOOL-S-FAULT" in spool
    assert "SHA3-CONTEXT-S-HARDWARE OF PERSIST-S-FAULT" in spool

    for length in ("0", "1", "31", "32", "33", "63", "64", "65"):
        assert f"{length} _s3-check-shake128" in fixture
        assert f"{length} _s3-check-shake256" in fixture
    assert "_s3-data 7 + 162 SHAKE-128-ADD" in fixture
    assert "_s3-data 5 + 132 SHAKE-256-ADD" in fixture
    assert "['] _s3-call-one-shot-during-direct CATCH 2 =" in fixture
    assert "['] _s3-call-cross-shake-end CATCH -258 =" in fixture


def test_every_app_shell_profile_composes_the_platform_provider() -> None:
    # Every app profile is linked, since each applet's closure outgrows the
    # MP64FS directory; test_unlinked_app_shell_profile_packages_and_loads_
    # platform_provider covers the unlinked composition with the app shell
    # alone.
    app_shell_profiles = 0
    linked_profiles = 0
    for profile in PROFILES.values():
        base_modules = (
            dependency_order(profile.roots)
            if profile.linked
            else dependency_closure(profile.roots)
        )
        if APP_SHELL_MODULE not in base_modules:
            continue
        app_shell_profiles += 1
        linked_profiles += int(profile.linked)
        autoexec = _with_mp64fs_vfs_platform(profile.autoexec)
        assert autoexec.count(MP64FS_VFS_PLATFORM_BOOT_LINE) == 1
        assert autoexec.count(PLACES_BOOT_ENTRY) == 2

        composition_roots = (MP64FS_VFS_PLATFORM_MODULE,) + tuple(
            root
            for root in profile.roots
            if root != MP64FS_VFS_PLATFORM_MODULE
        )
        modules = (
            dependency_order(composition_roots)
            if profile.linked
            else dependency_closure(composition_roots)
        )
        assert MP64FS_VFS_PLATFORM_MODULE in modules
        if profile.linked:
            assert modules.index(MP64FS_VFS_PLATFORM_MODULE) < modules.index(
                APP_SHELL_MODULE
            )

    assert app_shell_profiles > 0
    assert linked_profiles == app_shell_profiles


@pytest.mark.parametrize("profile_name", LIBRARY_RENDERER_FREE_PROFILES)
def test_library_renderer_free_profiles_use_linked_loader(
    profile_name: str,
) -> None:
    profile = PROFILES[profile_name]
    assert profile.linked is True
    assert profile.link_chunk_bytes == LINK_CHUNK_BYTES
    _assert_library_renderer_free_closure(set(dependency_closure(profile.roots)))


def test_profile_failure_markers_are_checked_across_raw_and_screen_text() -> None:
    profile = PROFILES["library-projection-owner-contracts"]
    assert _matched_failure_markers(
        profile,
        "old raw output: LIBRARY PROJECTION OWNER ASSERT 9",
        "LIBRARY PROJECTION OWNER PASS 99",
    ) == ("LIBRARY PROJECTION OWNER ASSERT",)


def test_every_desk_profile_names_the_development_practice_with_its_lenses() -> None:
    """A profile that runs Desk names the development Practice's rules,
    which the build enrolls into its home since its boot writes none,
    followed by its lenses, each naming a component, and the residents of
    those lenses' components that it runs, such as Library's, and nothing
    else; Desk with the Agent's rules leave out Practice Library Burrow,
    whose Library and burrow it does not hold; the recovery and fallback
    profiles name none, so their homes hold no valid head; no profile that
    runs no Desk names one; and no boot queues an applet, since the
    Practice's lenses say what opens."""

    runs = ("DESK-RUN", "DESK-LIBRARY-BURROW-RUN")
    damaged = {"desktop-recovery", "desktop-fallback"}
    three = {"desktop-apt1-agent": practice_without_preset(
        DEVELOPMENT_PRACTICE, "practice-library-burrow")}
    for name, profile in PROFILES.items():
        assert "DESK-QUEUE-LAUNCH" not in profile.autoexec, name
        assert "PRACTICE-ENROLL" not in profile.autoexec, name
        assert "practice-development" not in profile.autoexec, name
        desk = any(word in profile.autoexec for word in runs)
        if not desk or name in damaged:
            assert profile.practice is None, name
            continue
        rules = three.get(name, DEVELOPMENT_PRACTICE)
        assert profile.practice.startswith(rules), name
        lenses = tomllib.loads(
            profile.practice[len(rules):].decode("utf-8")
        )
        assert set(lenses) == {"practice"}, name
        assert set(lenses["practice"]) <= {"entry", "offer", "resident"}, name
        rows = [
            row for kind in ("entry", "offer") for row in lenses["practice"].get(kind, ())
        ]
        assert rows and all(set(row) <= {"component", "binding"} for row in rows), name
        # Only Library's lens opens on a binding: the collection Desk with
        # Library binds.
        bound = {row["component"]: row["binding"] for row in rows if "binding" in row}
        assert bound == ({"org.akashic.library.applet": "corpus"}
                         if name == "desktop-apt1-library" else {}), name
        components = {row["component"] for row in rows}
        assert all(
            set(row) == {"component", "roles"} and row["component"] in components
            for row in lenses["practice"].get("resident", ())
        ), name


def test_agent_provider_ui_command_profile_uses_public_applet_seams() -> None:
    profile = PROFILES["agent-provider-ui-commands"]
    assert profile.roots == (
        "tui/applets/agent/agent.f",
        "runtime/practice-enroll.f",
    )
    assert profile.resources == ()
    assert tuple(path for path, _ in profile.initial_files) == (
        "local_testing/l7-agent-actions.f",
    )
    closure = set(dependency_closure(profile.roots))
    assert {
        "tui/applets/agent/service.f",
        "tui/applets/agent/runtime.f",
        "tui/applets/agent/widgets/agent-auth.f",
        "tui/applets/agent/widgets/agent-settings.f",
        "runtime/practice-enroll.f",
    } <= closure
    assert not any(module.startswith("tui/applets/desk/") for module in closure)
    assert all(not module.startswith("agent/") for module in closure)
    assert "tui/widgets/agent-auth.f" not in closure
    assert "tui/widgets/agent-settings.f" not in closure


def test_library_projection_owner_profile_packages_renderer_free_contract() -> None:
    profile = PROFILES["library-projection-owner-contracts"]
    assert profile.roots == (
        "tui/applets/library/projection-adapter.f",
        "interop/resource-client.f",
    )
    assert profile.resources == ()
    assert profile.ready_markers == ("LIBRARY PROJECTION OWNER PASS",)
    assert profile.stable_markers == profile.ready_markers
    assert profile.total_sectors == 8192
    assert profile.default_ext_mem_mib == 256
    assert profile.include_large_sample is False
    assert profile.linked is True
    assert {
        "LIBRARY PROJECTION OWNER FAIL",
        "LIBRARY PROJECTION OWNER ASSERT",
        "LIBRARY PROJECTION OWNER STACK",
        "EVALUATE depth limit exceeded",
        "dictionary full",
        "exception",
    } <= set(profile.failure_markers)
    assert tuple(path for path, _ in profile.initial_files) == (
        "local_testing/library-projection.f",
    )
    assert "REQUIRE tui/applets/library/projection-adapter.f" in profile.autoexec
    assert "REQUIRE interop/resource-client.f" in profile.autoexec
    assert "REQUIRE tui/applets/library/service.f" in profile.autoexec
    assert "REQUIRE concurrency/guard.f" in profile.autoexec
    assert "REQUIRE interop/request-bus.f" in profile.autoexec
    assert "REQUIRE interop/resource-acquisition.f" in profile.autoexec
    assert profile.autoexec.index("REQUIRE concurrency/guard.f") < (
        profile.autoexec.index("REQUIRE interop/request-bus.f")
    )
    assert profile.autoexec.index("REQUIRE interop/request-bus.f") < (
        profile.autoexec.index("REQUIRE interop/resource-acquisition.f")
    )
    assert profile.autoexec.index("REQUIRE interop/resource-acquisition.f") < (
        profile.autoexec.index("REQUIRE interop/resource-client.f")
    )
    assert profile.autoexec.index("REQUIRE interop/resource-client.f") < (
        profile.autoexec.index("REQUIRE tui/applets/library/service.f")
    )
    assert profile.autoexec.index("REQUIRE tui/applets/library/service.f") < (
        profile.autoexec.index("REQUIRE tui/applets/library/projection-adapter.f")
    )
    assert "REQUIRE local_testing/library-projection.f" in profile.autoexec
    fixture = profile.initial_files[0][1].decode("utf-8")
    assert ": _lpo-run" in fixture
    assert "_lpo-run\n" in fixture

    closure = set(dependency_closure(profile.roots))
    assert {
        "tui/applets/library/model.f",
        "tui/applets/library/index-keys.f",
        "tui/applets/library/document-values.f",
        "tui/applets/library/collection-values.f",
        "tui/applets/library/persistence-adapter.f",
        "tui/applets/library/repository.f",
        "tui/applets/library/query.f",
        "tui/applets/library/service.f",
        "tui/applets/library/projection-adapter.f",
        "interop/resource-acquisition.f",
        "interop/resource-client.f",
        "interop/resource-contract.f",
        "interop/request-bus.f",
        "runtime/resource-registry.f",
    } <= closure
    production_closure = set(
        dependency_closure(("tui/applets/library/projection-adapter.f",))
    )
    assert "tui/applets/library/projection-adapter.f" in production_closure
    assert "interop/resource-client.f" not in production_closure
    assert production_closure <= closure
    _assert_library_renderer_free_closure(closure)


def test_library_applet_profiles_package_the_library_owned_applet() -> None:
    root = "tui/applets/library/library.f"
    resource = "tui/applets/library/library.uidl"
    interactive = PROFILES["library"]
    contracts = PROFILES["library-applet-contracts"]
    functional = PROFILES["library-applet-functional-contracts"]

    for profile in (interactive, contracts, functional):
        assert profile.roots == (root,)
        assert profile.resources == (resource,)
        assert profile.linked is True
        assert profile.link_chunk_bytes == LINK_CHUNK_BYTES
        assert profile.include_large_sample is False
    assert interactive.total_sectors == 8192
    assert contracts.total_sectors == 8192
    assert functional.total_sectors == 16384

    assert "LIBRARY-APPLET-RUN" in interactive.autoexec
    assert contracts.ready_markers == ("LIBRARY APPLET CONTRACTS PASS",)
    assert contracts.stable_markers == contracts.ready_markers
    assert {
        "LIBRARY APPLET CONTRACTS FAIL",
        "LIBRARY APPLET ASSERT",
        "LIBRARY APPLET STACK",
        "EVALUATE depth limit exceeded",
        "dictionary full",
        "exception",
    } <= set(contracts.failure_markers)
    assert "LIBRARY-APPLET-ENTRY" in contracts.autoexec
    assert "LIBRARY-APPLET-RUN" not in contracts.autoexec
    assert functional.ready_markers == (
        "LIBRARY APPLET FUNCTIONAL PASS",
    )
    assert functional.stable_markers == functional.ready_markers
    assert tuple(path for path, _ in functional.initial_files) == (
        "local_testing/library-app-func.f",
    )
    assert {
        "LIBRARY APPLET FUNCTIONAL FAIL",
        "LIBRARY APPLET FUNCTIONAL ASSERT",
        "LIBRARY APPLET FUNCTIONAL STACK",
        "EVALUATE depth limit exceeded",
        "dictionary full",
        "exception",
    } <= set(functional.failure_markers)
    assert "REQUIRE local_testing/library-app-func.f" in (
        functional.autoexec
    )

    closure = set(dependency_closure((root,)))
    expected_library_modules = {
        "tui/applets/library/model.f",
        "tui/applets/library/index-keys.f",
        "tui/applets/library/document-values.f",
        "tui/applets/library/collection-values.f",
        "tui/applets/library/persistence-adapter.f",
        "tui/applets/library/repository.f",
        "tui/applets/library/query.f",
        "tui/applets/library/service.f",
        "tui/applets/library/capability-work.f",
        "tui/applets/library/capabilities.f",
        "tui/applets/library/controller.f",
        # The pack size Desk's system settings may ask for, which the
        # controller gives its repository before each open.
        "tui/applets/library/pack-size-setting.f",
        "tui/applets/library/view.f",
        # Inside Desk the applet publishes its documents' owner over this
        # projection of its service, with its describe word.
        "tui/applets/library/projection-adapter.f",
        "tui/applets/library/owner-publish.f",
        "tui/applets/library/describe.f",
        # The lens, the resident and the realize word open the store
        # through one owner runtime; the resident holds it while Desk runs
        # when the Practice names it.
        "tui/applets/library/owner-runtime.f",
        "tui/applets/library/resident.f",
        root,
    }
    assert expected_library_modules | {
        "tui/app-desc.f",
        "tui/app-shell.f",
    } <= closure
    assert {
        module
        for module in closure
        if module.startswith("tui/applets/")
    } == expected_library_modules
    assert all(not module.startswith("agent/") for module in closure)
    assert all(not module.startswith("practice/") for module in closure)
    assert all(not module.startswith("streams/") for module in closure)

    # This direct test assembly exercises the Library-owned, Desk-hosted applet;
    # it is not a standalone product. Desktop composition remains explicit.
    assert root not in PROFILES["desktop"].roots
    assert resource not in PROFILES["desktop"].resources


def test_library_applet_functional_fixture_covers_cold_and_blocked_open() -> None:
    source = (
        LOCAL_TESTING / "library-applet-functional.f"
    ).read_text(encoding="utf-8")

    assert all(
        word in source
        for word in (
            "LIBRARY-APPLET-ENTRY",
            "LIBRARY-APPLET-INIT-CB",
            "ASHELL-RUN",
            "_LAPP-CONFIGURE-CREATE",
            "_LAPP-DISPATCH-PENDING-CREATE",
            "_LAPP-CREATE-PREPARED",
            "_LAPP-RESET-PAGE",
            "_LAPP-PREVIEW-BYTES",
            "_LAPP-DO-ARCHIVE",
            "_LAPP-DO-SHOW-ARCHIVED",
            "LIBRARY-REPOSITORY-INSPECT",
            "LIBRARY-REPOSITORY-HEALTH-CORRUPT",
            "LIBRARY-REPOSITORY-HEALTH-FUTURE",
            "_LIBREPO-FUTURE-ROOT-RECORD?",
        )
    )
    assert not re.findall(r"\bLIBRARY-VFS-STORE-[A-Z0-9-]+\b", source)
    assert not re.findall(r"\bLIBRARY-VFS-STORE\.[A-Z0-9-]+\b", source)
    assert not re.findall(
        r"\b_LIB(?:MU|VFS)-[A-Z0-9-]+\b",
        source,
    )

    cold = source.split(": _laf-cold-shell-init", 1)[1].split(
        ": _laf-assert-blocked-ui", 1
    )[0]
    blocked_ui = source.split(": _laf-assert-blocked-ui", 1)[1].split(
        ": _laf-refuse-blocked-writes", 1
    )[0]
    refusal = source.split(": _laf-refuse-blocked-writes", 1)[1].split(
        ": _laf-blocked-shell-init", 1
    )[0]
    corrupt_init = source.split(": _laf-blocked-shell-init", 1)[1].split(
        ": _laf-future-shell-init", 1
    )[0]
    future_init = source.split(": _laf-future-shell-init", 1)[1].split(
        ": _laf-outer-stack", 1
    )[0]
    corrupt_roots = source.split(": _laf-corrupt-roots", 1)[1].split(
        ": _laf-future-roots", 1
    )[0]
    future_roots = source.split(": _laf-future-roots", 1)[1].split(
        ": _laf-restore-roots", 1
    )[0]
    runner = source.split(": _laf-run", 1)[1]

    assert "LIBRARY-APPLET-INIT-CB" in cold
    assert "_LAPP-ROW-COUNT @ 2 =" in cold
    assert "_LAPP-SELECTED @ 0=" in cold
    assert "_laf-preview-body?" in cold

    assert "Corrupt - writes blocked" in blocked_ui
    assert "_LAPP-READY? 0=" in blocked_ui
    assert "_LAPP-ROW-COUNT @ 0=" in blocked_ui
    assert "_LAPP-STATUS-U @ 0>" in blocked_ui
    assert "_LAPP-ENSURE-PROVISIONED" in refusal
    assert "_LAPP-DISPATCH-PENDING-CREATE" in refusal
    assert "_laf-inspection-before LRI.SEAL" in refusal
    assert "_laf-inspection-after LRI.SEAL" in refusal

    assert "LIBRARY-APPLET-INIT-CB" in corrupt_init
    assert "_laf-assert-blocked-ui" in corrupt_init
    assert (
        "LIBRARY-REPOSITORY-HEALTH-CORRUPT "
        "_laf-refuse-blocked-writes"
    ) in corrupt_init
    assert "LIBRARY-APPLET-INIT-CB" in future_init
    assert "_laf-assert-blocked-ui" in future_init
    assert (
        "LIBRARY-REPOSITORY-HEALTH-FUTURE "
        "_laf-refuse-blocked-writes"
    ) in future_init

    assert "_LIBREPO-ROOT-0$" in corrupt_roots
    assert "_LIBREPO-ROOT-1$" in corrupt_roots
    assert corrupt_roots.count("_laf-copy-corrupt") == 2
    assert future_roots.count("_laf-copy-future") == 2
    assert future_roots.count("_LIBREPO-FUTURE-ROOT-RECORD?") == 2
    assert runner.count("_laf-desc ASHELL-RUN") == 5
    assert runner.count("['] _laf-cold-shell-init") == 2
    assert "_laf-ran @ 5 =" in runner
    assert "_laf-restore-roots" in runner
    assert "_LAPP-LAST-STATUS !" not in source


def test_library_dependency_chain_and_ui_storage_boundary() -> None:
    sources = {
        name: (SOURCE_ROOT / f"tui/applets/library/{name}").read_text(
            encoding="utf-8"
        )
        for name in (
            "library.f",
            "view.f",
            "controller.f",
            "service.f",
            "query.f",
            "repository.f",
            "persistence-adapter.f",
            "index-keys.f",
            "document-values.f",
            "collection-values.f",
            "capability-work.f",
            "capabilities.f",
        )
    }
    direct_requires = {
        name: set(REQUIRE_RE.findall(source))
        for name, source in sources.items()
    }

    assert direct_requires["library.f"] == {
        "view.f",
        "capabilities.f",
        "projection-adapter.f",
        # Its descriptor names its resident.
        "resident.f",
        "../../../interop/endpoint.f",
        "../../../interop/qualified-locator.f",
        # Its close asks through the shared dialog.
        "../../widgets/dialog.f",
    }
    assert direct_requires["view.f"] == {"controller.f"}
    # The controller publishes the documents' owner with its service's
    # lifetime, so it holds the projection root and the owner directory.
    assert {
        "service.f",
        "capability-work.f",
        "projection-adapter.f",
        "../../../interop/resource-owners.f",
    } <= direct_requires["controller.f"]
    assert not (
        {"query.f", "repository.f", "capabilities.f"}
        & direct_requires["controller.f"]
    )
    assert direct_requires["capabilities.f"] == {
        "capability-work.f",
        "controller.f",
        # Library's resident answers its operations too.
        "resident.f",
        "../../../interop/request-bus.f",
        "../../../interop/schema-common.f",
        "../../../interop/profiles/library-read-v1.f",
        # Its read and create name exact versions in the shared form.
        "../../../interop/exact-version.f",
        # Its resource.open on a collection, by owner and kind.
        "../../../interop/intent.f",
        "../../../interop/qualified-locator.f",
        # Its change feed follows the change-feed contract.
        "../../../interop/change-feed.f",
    }
    assert direct_requires["capability-work.f"] == {
        "service.f",
        "collection-values.f",
        "../../../interop/construction.f",
        # The requests its change feed holds, in a record table.
        "../../../utils/record-table.f",
    }
    assert direct_requires["service.f"] == {
        "repository.f",
        "query.f",
        "document-values.f",
        "collection-values.f",
    }
    assert direct_requires["query.f"] == {"persistence-adapter.f"}
    # The repository lays its files out under the folder its holder binds.
    assert direct_requires["repository.f"] == {
        "persistence-adapter.f",
        "../../../persistence/compaction.f",
        "../../../math/sha3.f",
        "../../../utils/fs/place-folder.f",
        "../../../utils/fs/vfs-reclaim.f",
    }
    assert direct_requires["persistence-adapter.f"] == {
        "../../../persistence/store.f",
        "../../../persistence/btree.f",
        "../../../persistence/blob.f",
        "../../../persistence/reclaim.f",
        "../../../persistence/object-store.f",
        "index-keys.f",
        "document-values.f",
        "collection-values.f",
    }
    assert direct_requires["collection-values.f"] == {"model.f"}
    for name in (
        "library.f",
        "view.f",
        "controller.f",
        "service.f",
        "query.f",
        "index-keys.f",
        "document-values.f",
        "collection-values.f",
        "capability-work.f",
        "capabilities.f",
    ):
        assert not any(
            requirement.startswith("../../../utils/fs/")
            for requirement in direct_requires[name]
        )

    ui_sources = "\n".join(
        sources[name] for name in ("library.f", "view.f", "controller.f")
    )
    assert not re.findall(r"(?<![A-Z0-9_-])VFS-[A-Z0-9-]+\b", ui_sources)
    assert "VFSNAP-" not in ui_sources
    assert "_LIBVFS-" not in ui_sources
    assert all(
        word not in ui_sources
        for word in (" DESK-", " PAD-", " FEXP-", " STREAMS-")
    )
    all_library_sources = "\n".join(sources.values())
    all_library_requires = set().union(*direct_requires.values())
    assert "record-codec.f" not in all_library_requires
    assert "store-format.f" not in all_library_requires
    assert "L12-DELETION" not in all_library_sources
    assert "_LIBVFS-" not in all_library_sources
    assert "DRW-TEXT-UNTRUSTED" not in sources["library.f"]
    assert "DRW-TEXT-UNTRUSTED" not in sources["controller.f"]
    assert "DRW-TEXT-UNTRUSTED" in sources["view.f"]

    capability_providers = {
        name: PROVIDED_RE.findall(sources[name])
        for name in ("capability-work.f", "capabilities.f")
    }
    assert capability_providers == {
        "capability-work.f": ["akashic-lib-cap-work"],
        "capabilities.f": ["akashic-lib-caps"],
    }
    capability_keys = {
        provider
        for providers in capability_providers.values()
        for provider in providers
    }
    assert len(capability_keys) == 2
    assert all(len(key.encode("ascii")) <= 23 for key in capability_keys)


def test_library_applet_uidl_actions_have_exact_controller_bindings() -> None:
    source = (SOURCE_ROOT / "tui/applets/library/library.f").read_text(
        encoding="utf-8"
    )
    uidl = (SOURCE_ROOT / "tui/applets/library/library.uidl").read_text(
        encoding="utf-8"
    )
    declared_actions = set(re.findall(r"\bdo=([A-Za-z0-9-]+)", uidl))
    bound_actions = set(
        re.findall(
            r'S" ([a-z0-9-]+)" \[\'\] _LAPP-[A-Z0-9-]+ UTUI-DO!',
            source,
        )
    )

    assert declared_actions == bound_actions
    assert {"library-body", "sbar-view", "sbar-page", "sbar-state"} <= set(
        re.findall(r"\bid=([A-Za-z0-9-]+)", uidl)
    )


def test_library_applet_functional_image_links_controller_and_keeps_uidl(
    tmp_path: Path,
) -> None:
    image = build_image(
        "library-applet-functional-contracts",
        tmp_path / "akashic-library-applet-functional-contracts.img",
    )
    assert image.stat().st_size == 16384 * 512

    filesystem = MP64FS(bytearray(image.read_bytes()))
    library_parent = filesystem.resolve_path("/tui/applets/library")
    assert filesystem.find_file("library.f", parent=library_parent) is None
    assert filesystem.read_file("library.uidl", parent=library_parent) == (
        SOURCE_ROOT / "tui/applets/library/library.uidl"
    ).read_bytes()
    linked_parent = filesystem.resolve_path("/.akashic")
    linked_entries = sorted(
        (
            entry
            for entry in filesystem.list_files(parent=linked_parent)
            if entry.name.startswith("link-")
        ),
        key=lambda entry: entry.name,
    )
    assert linked_entries
    linked_source = b"".join(
        filesystem.read_file(entry.name, parent=linked_parent)
        for entry in linked_entries
    ).decode("utf-8")
    assert "PROVIDED akashic-tui-mp64fs-vfs" in linked_source
    assert linked_source.index("PROVIDED akashic-tui-mp64fs-vfs") < (
        linked_source.index("PROVIDED akashic-tui-app-shell")
    )
    fixture_parent = filesystem.resolve_path("/local_testing")
    assert filesystem.read_file(
        "library-app-func.f", parent=fixture_parent
    ) == _minify_forth((
        LOCAL_TESTING / "library-applet-functional.f"
    ).read_text(encoding="utf-8")).encode("utf-8")
    autoexec = filesystem.read_file("autoexec.f").decode("utf-8")
    assert "REQUIRE tui/applets/library/library.f" not in autoexec
    assert MP64FS_VFS_PLATFORM_BOOT_LINE not in autoexec
    assert "REQUIRE .akashic/link-" in autoexec
    assert autoexec.index("ENTER-USERLAND") < autoexec.index(
        "REQUIRE .akashic/link-"
    ) < autoexec.index("REQUIRE local_testing/library-app-func.f")
    assert "REQUIRE local_testing/library-app-func.f" in autoexec
    assert filesystem.info()["free_sectors"] > 0


def test_unlinked_app_shell_profile_packages_and_loads_platform_provider(
    tmp_path: Path,
) -> None:
    # Every applet's closure has outgrown the MP64FS directory's 128
    # entries, so each applet profile links its modules; the app shell
    # alone still packages one file per module.
    profile = replace(
        PROFILES["grid-contracts"],
        linked=False,
        roots=(APP_SHELL_MODULE,),
        autoexec=f"ENTER-USERLAND\nREQUIRE {APP_SHELL_MODULE}\n",
    )
    with patch.dict(PROFILES, {"app-shell-unlinked": profile}):
        image = build_image(
            "app-shell-unlinked",
            tmp_path / "akashic-app-shell-unlinked.img",
        )
    filesystem = MP64FS(bytearray(image.read_bytes()))
    platform_parent = filesystem.resolve_path("/tui/platform")
    assert filesystem.read_file("mp64fs-vfs.f", parent=platform_parent) == (
        SOURCE_ROOT / MP64FS_VFS_PLATFORM_MODULE
    ).read_bytes()
    autoexec = filesystem.read_file("autoexec.f").decode("utf-8")
    assert autoexec.count(MP64FS_VFS_PLATFORM_BOOT_LINE) == 1
    assert autoexec.index("ENTER-USERLAND") < autoexec.index(
        MP64FS_VFS_PLATFORM_BOOT_LINE
    ) < autoexec.index(f"REQUIRE {APP_SHELL_MODULE}")


@pytest.mark.parametrize("profile_name", ("grid-eval", "grid-contracts"))
def test_grid_contract_profiles_link_their_modules(
    tmp_path: Path,
    profile_name: str,
) -> None:
    """Grid's closure needs more files than the directory's 128 entries,
    so its contract profiles load linked chunks after userland."""

    assert PROFILES[profile_name].linked
    image = build_image(profile_name, tmp_path / f"akashic-{profile_name}.img")
    filesystem = MP64FS(bytearray(image.read_bytes()))
    autoexec = filesystem.read_file("autoexec.f").decode("utf-8")
    assert MP64FS_VFS_PLATFORM_BOOT_LINE not in autoexec
    assert "REQUIRE tui/applets/grid/grid.f" not in autoexec
    assert autoexec.index("ENTER-USERLAND") < autoexec.index(
        "REQUIRE .akashic/link-"
    )
    assert filesystem.info()["free_sectors"] > 0


def test_vfs_ram_capacity_profile_packages_its_exact_contract_leaf() -> None:
    profile = PROFILES["vfs-ram-capacity-contracts"]
    assert profile.roots == ("utils/fs/vfs.f",)
    assert profile.ready_markers == ("VFS RAM CAPACITY PASS",)
    assert profile.stable_markers == profile.ready_markers
    assert {
        "VFS RAM CAPACITY FAIL",
        "VFS RAM CAPACITY ASSERT",
        "VFS RAM CAPACITY STACK",
        "dictionary full",
        "exception",
    } <= set(profile.failure_markers)
    assert tuple(path for path, _ in profile.initial_files) == (
        "local_testing/vfs-ram-capacity.f",
    )
    closure = set(dependency_closure(profile.roots))
    assert "utils/fs/vfs.f" in closure
    assert all(not module.startswith("library/") for module in closure)

    linked_autoexec = _linked_autoexec(
        profile.autoexec,
        (".akashic/link-00.f",),
        ("utils/fs/vfs.f",),
    )
    assert linked_autoexec.index("ENTER-USERLAND") < linked_autoexec.index(
        "REQUIRE .akashic/link-00.f"
    ) < linked_autoexec.index("REQUIRE local_testing/vfs-ram-capacity.f")


def test_ext4_binding_has_a_bounded_headless_dependency_closure() -> None:
    order = dependency_order(("utils/fs/drivers/vfs-ext4.f",))
    assert order == (
        "concurrency/event.f",
        "concurrency/semaphore.f",
        "concurrency/guard.f",
        "text/utf8.f",
        "utils/uint-range.f",
        "utils/memory-span.f",
        "utils/fs/vfs.f",
        "utils/byte-fill.f",
        "utils/bitset.f",
        "math/crc.f",
        "utils/fs/drivers/ext4/vfs-ext4-admission.f",
        "utils/fs/drivers/ext4/vfs-ext4-descriptor.f",
        "utils/fs/drivers/ext4/vfs-ext4-bitmap.f",
        "utils/fs/drivers/ext4/vfs-ext4-inode.f",
        "utils/fs/drivers/ext4/vfs-ext4-xattr.f",
        "utils/fs/drivers/ext4/vfs-ext4-orphan.f",
        "utils/fs/drivers/ext4/vfs-ext4-backups.f",
        "utils/fs/drivers/ext4/vfs-ext4-dirhash.f",
        "utils/fs/drivers/ext4/vfs-ext4-dirent.f",
        "utils/fs/drivers/ext4/vfs-ext4-jbd2-codec.f",
        "utils/fs/drivers/ext4/vfs-ext4-jbd2-map.f",
        "utils/fs/drivers/ext4/vfs-ext4-jbd2-revoke.f",
        "utils/fs/drivers/vfs-ext4.f",
    )
    assert tuple(dependency_closure(("utils/fs/drivers/vfs-ext4.f",))) == (
        "concurrency/event.f",
        "concurrency/guard.f",
        "concurrency/semaphore.f",
        "math/crc.f",
        "text/utf8.f",
        "utils/bitset.f",
        "utils/byte-fill.f",
        "utils/fs/drivers/ext4/vfs-ext4-admission.f",
        "utils/fs/drivers/ext4/vfs-ext4-backups.f",
        "utils/fs/drivers/ext4/vfs-ext4-bitmap.f",
        "utils/fs/drivers/ext4/vfs-ext4-descriptor.f",
        "utils/fs/drivers/ext4/vfs-ext4-dirent.f",
        "utils/fs/drivers/ext4/vfs-ext4-dirhash.f",
        "utils/fs/drivers/ext4/vfs-ext4-inode.f",
        "utils/fs/drivers/ext4/vfs-ext4-jbd2-codec.f",
        "utils/fs/drivers/ext4/vfs-ext4-jbd2-map.f",
        "utils/fs/drivers/ext4/vfs-ext4-jbd2-revoke.f",
        "utils/fs/drivers/ext4/vfs-ext4-orphan.f",
        "utils/fs/drivers/ext4/vfs-ext4-xattr.f",
        "utils/fs/drivers/vfs-ext4.f",
        "utils/fs/vfs.f",
        "utils/memory-span.f",
        "utils/uint-range.f",
    )

    identities: list[str] = []
    for module in order:
        matches = PROVIDED_RE.findall(
            (SOURCE_ROOT / module).read_text(encoding="utf-8")
        )
        assert len(matches) == 1, module
        identities.append(matches[0])
    assert len({module_key(identity) for identity in identities}) == len(
        identities
    )


def test_supported_desktop_smoke_defaults_cover_linked_network_boot() -> None:
    args = _parser().parse_args(["smoke", "--profile", "desktop"])
    assert args.max_steps is None
    assert args.timeout is None
    assert _smoke_limits(args.profile, args.max_steps, args.timeout) == (
        15_000_000_000,
        420.0,
    )
    assert DEFAULT_SMOKE_MAX_STEPS == 9_000_000_000
    assert DEFAULT_SMOKE_TIMEOUT == 120.0
    explicit = _parser().parse_args(
        [
            "smoke",
            "--profile",
            "desktop",
            "--max-steps",
            "123",
            "--timeout",
            "4.5",
        ]
    )
    assert _smoke_limits(
        explicit.profile, explicit.max_steps, explicit.timeout
    ) == (123, 4.5)


def test_live_streams_pump_does_not_idle_between_connector_steps() -> None:
    autoexec = PROFILES["streams-live-public"].autoexec
    loop = autoexec.split("MS@ 75000 + _slp-deadline !", 1)[1].split(
        "UNTIL", 1
    )[0]
    executable_lines = [
        code
        for line in loop.splitlines()
        if (code := line.split("\\", 1)[0].strip())
    ]
    assert "NET-IDLE" not in executable_lines
    service_index = executable_lines.index("_slp-service XIO-TICK")
    assert executable_lines[service_index:service_index + 3] == [
        "_slp-service XIO-TICK",
        "_slp-inst @ STREAMS-TICK-CB",
        "YIELD?",
    ]


def test_full_line_comments_follow_megapad_prefix_rule() -> None:
    assert _minify_forth("\\TOKEN DROP\n") == ""
    assert _minify_forth("  \\TOKEN DROP\n") == ""
    assert _minify_forth("S\\TOKEN DROP\n") == "S\\TOKEN DROP\n"


def test_only_ascii_space_is_a_megapad_source_delimiter() -> None:
    assert _minify_forth("\t\\ comment\n") == "\t\\ comment\n"
    assert _minify_forth(" \t\\ comment\n") == "\t\\ comment\n"
    assert _minify_forth("\N{NO-BREAK SPACE}42\n") == "\N{NO-BREAK SPACE}42\n"


def test_dependency_markers_require_ascii_space_separation() -> None:
    assert REQUIRE_RE.match("REQUIRE module.f")
    assert PROVIDED_RE.match("PROVIDED module-id")
    assert REQUIRE_RE.match("REQUIRE\tmodule.f") is None
    assert PROVIDED_RE.match("PROVIDED\tmodule-id") is None


def test_inline_comments_and_parser_word_input_remain_intact() -> None:
    sources = (
        "1 2 + \\ comment\n",
        ": \\ 42 ;\n",
        "CREATE \\ 8 ALLOT\n",
        "1 1 1 BUFFER \\ 8 ALLOT\n",
        "DNS-LOOKUP \\ DROP\n",
        "[CHAR] \\ EMIT ;\n",
        'S" a \\ path" DROP  \\ comment\n',
    )
    for source in sources:
        assert _minify_forth(source) == source


def test_only_flat_colon_header_stack_effect_is_removed() -> None:
    assert _minify_forth(": INC ( n -- n+1 ) 1+ ;\n") == (
        ": INC 1+ ;\n"
    )
    assert _minify_forth(": INC ( n -- n+1 )1+ ;\n") == (
        ": INC 1+ ;\n"
    )
    assert _minify_forth("64 CONSTANT XT \\ ( x -- y )\n") == (
        "64 CONSTANT XT \\ ( x -- y )\n"
    )
    assert _minify_forth("( x -- y )\n") == "( x -- y )\n"
    nested = ": INC ( n ( nested ) -- n+1 ) 1+ ;\n"
    assert _minify_forth(nested) == nested


def test_stack_looking_strings_and_unterminated_strings_are_preserved() -> None:
    source = 'S" literal ( x -- y ) text" DROP  \\ comment\n'
    assert _minify_forth(source) == source
    source = '0 ABORT" literal ( x -- y ) text" \\ comment\n'
    assert _minify_forth(source) == source
    source = 'S" unterminated   \n'
    assert _minify_forth(source) == source
    source = '." unterminated   \n'
    assert _minify_forth(source) == source
    source = '0 ABORT" unterminated   \n'
    assert _minify_forth(source) == source


def test_indentation_removal_does_not_touch_string_spaces() -> None:
    source = '    S"   retained text" DROP  \\ comment\n'
    assert _minify_forth(source) == (
        'S"   retained text" DROP  \\ comment\n'
    )


def test_conditional_control_tokens_are_never_compacted_out() -> None:
    for token in ("[IF]", "[ELSE]", "[THEN]", "[then]"):
        comment = f"  \\ skipped {token} marker\n"
        assert _minify_forth(comment) == comment.lstrip(" ")
        stack_effect = f": WORD ( -- {token} ) ;\n"
        assert _minify_forth(stack_effect) == stack_effect


def test_audited_line_coalescer_preserves_order_and_byte_ceiling() -> None:
    source = b"one two\nthree four\nfive six\nseven eight\n"
    coalesced = _coalesce_audited_forth_lines(source, 20)
    lines = coalesced.splitlines()

    assert coalesced == b"one two three four\nfive six seven eight\n"
    assert all(len(line) <= 20 for line in lines)
    assert b" ".join(lines).split() == source.split()
    assert coalesced.endswith(b"\n")
    with pytest.raises(RuntimeError, match="exceeds 20 bytes"):
        _coalesce_audited_forth_lines(b"x" * 21 + b"\n", 20)
    with pytest.raises(ValueError, match="between 1 and 255"):
        _coalesce_audited_forth_lines(
            source,
            MEGAPAD_EVALUATE_SOURCE_MAX_BYTES + 1,
        )


def test_audited_line_coalescer_isolates_module_and_comment_barriers() -> None:
    source = (
        b"before\n"
        b"PROVIDED exact-module\n"
        b"middle\n"
        b"1 DROP \\ keep the physical end of line\n"
        b"after\n"
    )
    assert _coalesce_audited_forth_lines(source, 240).splitlines() == [
        b"before",
        b"PROVIDED exact-module",
        b"middle",
        b"1 DROP \\ keep the physical end of line",
        b"after",
    ]


def test_audited_line_coalescer_removes_only_split_colon_stack_effects() -> None:
    source = (
        b": EXACT-WORD\n"
        b"( value -- value )\n"
        b"DUP ;\n"
        b"( ordinary parenthesized input ) DROP\n"
    )
    assert _coalesce_audited_forth_lines(source, 240).splitlines() == [
        b": EXACT-WORD DUP ;",
        b"( ordinary parenthesized input ) DROP",
    ]
    for non_comment in (
        b"(value -- value )",
        b"(\tvalue -- value )",
        b"( -- value )\t",
    ):
        source = b": EXACT-WORD\n" + non_comment + b"\nDUP ;\n"
        assert non_comment in _coalesce_audited_forth_lines(source, 240)


@pytest.mark.parametrize(
    "parser_line",
    (
        b"( parenthesized parser input ) DROP",
        b'S" string parser input" 2DROP',
        b'C" counted parser input" DROP',
        b'." output parser input"',
        b'0 ABORT" abort parser input"',
        b".( immediate output parser input )",
    ),
)
def test_audited_line_coalescer_isolates_delimiter_parsers(
    parser_line: bytes,
) -> None:
    source = b"before\n" + parser_line + b"\nafter\n"
    assert _coalesce_audited_forth_lines(source, 240).splitlines() == [
        b"before",
        parser_line,
        b"after",
    ]


@pytest.mark.parametrize(
    "conditional",
    ("[IF]", "[ELSE]", "[THEN]"),
)
def test_audited_line_coalescer_isolates_conditional_tokens(
    conditional: str,
) -> None:
    assert conditional in FORTH_LINE_COALESCE_BARRIERS
    source = f"before\n1 {conditional} DROP\nafter\n".encode("ascii")
    assert _coalesce_audited_forth_lines(source, 240).splitlines() == [
        b"before",
        f"1 {conditional} DROP".encode("ascii"),
        b"after",
    ]


def test_only_the_job_service_gate_opts_into_audited_line_coalescing() -> None:
    gate = PROFILES["sandbox-job-service-gate"]
    assert (
        gate.audited_link_line_bytes
        == MEGAPAD_EVALUATE_SOURCE_MAX_BYTES
    )
    assert (
        gate.audited_initial_forth_line_bytes
        == MEGAPAD_EVALUATE_SOURCE_MAX_BYTES
    )
    assert all(
        profile.audited_link_line_bytes is None
        for name, profile in PROFILES.items()
        if name != "sandbox-job-service-gate"
    )
    assert all(
        profile.audited_initial_forth_line_bytes is None
        for name, profile in PROFILES.items()
        if name != "sandbox-job-service-gate"
    )


def test_ordinary_streams_excludes_public_network_composition() -> None:
    closure = dependency_closure(("tui/applets/streams/streams.f",))
    modules = set(closure)
    assert "tui/applets/streams/public-provider.f" in modules
    assert "tui/applets/streams/bluesky-public.f" not in modules
    assert "atproto/public-author-feed.f" not in modules
    assert "net/web-roots.f" not in modules
    assert "net/transports/kdos-tls.f" not in modules
    assert not _requires_megapad_networking(closure)
    # Streams posts through the exchange the signed-in account lends it,
    # which drives KDOS TLS, from its Bluesky destination: a later root,
    # which a system with the destination carries beside the boot's modules
    # and which then needs MegaPad's networking module, with no trust roots
    # of its own.
    later = akashic_tui.later_roots(("tui/applets/streams/streams.f",))
    assert later == (
        "tui/applets/streams/post-destination.f",
        "tui/applets/streams/site-publish.f",
    )
    carried = dependency_closure(("tui/applets/streams/streams.f", *later))
    assert "atproto/xrpc-exchange.f" in carried
    assert "net/transports/kdos-tls.f" in carried
    assert "net/web-roots.f" not in carried
    assert _requires_megapad_networking(carried)


def test_readable_text_and_media_types_stay_reusable_boundaries() -> None:
    for reusable_root in ("markup/readable-text.f", "net/media-type.f"):
        reusable = set(dependency_closure((reusable_root,)))
        assert all(not module.startswith("tui/") for module in reusable)
        assert all(not module.startswith("agent/") for module in reusable)
        assert all(not module.startswith("practice/") for module in reusable)
        assert all("vfs" not in module for module in reusable)
        assert not _requires_megapad_networking(tuple(reusable))


def test_http_resource_stays_transport_and_application_neutral() -> None:
    closure = dependency_closure(("net/http-resource.f",))
    modules = set(closure)
    assert {
        "net/external-io.f",
        "net/http-buffered.f",
        "net/http-resource.f",
        "net/http-target.f",
        "net/media-type.f",
    } <= modules
    assert "net/transports/kdos-tls.f" not in modules
    assert "net/tls-trust-registry.f" not in modules
    assert all(not module.startswith("tui/") for module in modules)
    assert all(not module.startswith("agent/") for module in modules)
    assert all(not module.startswith("practice/") for module in modules)
    assert not _requires_megapad_networking(closure)


def test_explicit_bluesky_composition_still_does_not_supply_trust() -> None:
    closure = dependency_closure(("tui/applets/streams/bluesky-public.f",))
    modules = set(closure)
    assert "tui/applets/streams/streams.f" in modules
    assert "atproto/public-author-feed.f" in modules
    assert "net/transports/kdos-tls.f" in modules
    assert "net/web-roots.f" not in modules
    assert _requires_megapad_networking(closure)


def test_focused_desktop_streams_uses_online_composition() -> None:
    profile = PROFILES["desktop-streams"]
    assert "tui/applets/streams/streams-online.f" in profile.roots
    assert "_boot-streams-desc STREAMS-ONLINE-ENTRY" in profile.autoexec
    assert "_boot-streams-desc STREAMS-ENTRY\n" not in profile.autoexec


def test_desk_library_burrow_profile_is_product_composed() -> None:
    profile = PROFILES["desktop-library-burrow"]
    rabbit = "tui/applets/streams/rabbit-capabilities.f"
    streams = "tui/applets/streams/streams.f"

    assert profile.roots == (
        "tui/applets/desk/desk.f",
        "tui/applets/library/library.f",
        rabbit,
        streams,
        "tui/applets/agent/agent.f",
        "tui/applets/agent/providers/devtools/scripted.f",
    )
    # The development Practice's rules, which the build enrolls, with
    # Library, Streams and the Agent as its entry lenses, in that order.
    assert profile.practice == DEVELOPMENT_PRACTICE + (
        b'\n[[practice.entry]]\ncomponent = "org.akashic.library.applet"\n'
        b'\n[[practice.entry]]\ncomponent = "org.akashic.streams"\n'
        b'\n[[practice.entry]]\ncomponent = "org.akashic.agent"\n'
    )
    assert profile.resources == (
        "tui/applets/desk/desk.toml",
        "tui/applets/library/library.uidl",
        "tui/applets/streams/streams.uidl",
        "tui/applets/agent/agent.uidl",
    )
    assert profile.linked is True
    assert profile.include_large_sample is False
    assert profile.total_sectors == PROFILES["desktop"].total_sectors == 65536
    assert tuple(path for path, _ in profile.initial_files) == (
        "local_testing/streams-burrow-prov.f",
        "local_testing/desk-library-burrow.f",
    )
    assert profile.autoexec.index(f"REQUIRE {rabbit}") < (
        profile.autoexec.index(f"REQUIRE {streams}")
    )
    assert profile.autoexec.index("DESK-LIBRARY-BURROW-CONFIGURE") < (
        profile.autoexec.index("DESK-LIBRARY-BURROW-RUN")
    )
    assert "DESK-QUEUE-LAUNCH" not in profile.autoexec
    assert "Rabbit" not in PROFILES["desktop"].autoexec

    closure = set(dependency_closure(profile.roots))
    assert {
        "tui/applets/desk/desk.f",
        "tui/applets/library/library.f",
        rabbit,
        streams,
        "tui/applets/agent/agent.f",
    } <= closure


def test_streams_vertical_binds_its_reviewed_feed_host() -> None:
    profile = PROFILES["desktop-streams-vertical"]
    reviewed_host = "foo-dogsquared.github.io"
    assert profile.requires_network
    # The vertical supplies no trust of its own and leaves the registry open:
    # Desk registers the global root set from its origin and freezes it.
    assert "MTRUST-REGISTER" not in profile.autoexec
    assert "MTRUST-FREEZE" not in profile.autoexec
    assert "net/web-roots.f" in dependency_closure(profile.roots)
    assert "STREAMS-ONLINE-ENTRY-WITH-BINDING" in profile.autoexec
    assert "' _dsv-bind _dsv-binding STREAMS-FEED-BINDING-BIND + !" in (
        profile.autoexec
    )
    assert reviewed_host in profile.autoexec
    for module in (
        "tui/applets/streams/streams.f",
        "tui/applets/streams/streams-online.f",
        "net/transports/kdos-tls-lease.f",
        "atproto/public-author-feed.f",
    ):
        assert reviewed_host not in (SOURCE_ROOT / module).read_text(
            encoding="utf-8"
        )


def test_networking_boot_load_follows_userland_entry() -> None:
    autoexec = "\\ test autoexec\nENTER-USERLAND\nREQUIRE app.f\n"
    integrated = _with_megapad_networking(autoexec)
    assert integrated == (
        "\\ test autoexec\n"
        "ENTER-USERLAND\n"
        f"{MEGAPAD_NETWORKING_BOOT_LINE}\n"
        "REQUIRE app.f\n"
    )
    assert _with_megapad_networking(integrated) == integrated


def test_a_machine_with_a_network_card_brings_its_link_up_after_the_load() -> None:
    autoexec = "\\ test autoexec\nENTER-USERLAND\nREQUIRE app.f\n"
    integrated = _with_megapad_networking(autoexec, link=True)
    assert integrated == (
        "\\ test autoexec\n"
        "ENTER-USERLAND\n"
        f"{MEGAPAD_NETWORKING_BOOT_LINE}\n"
        f"{MEGAPAD_NETWORKING_LINK_LINE}\n"
        "REQUIRE app.f\n"
    )
    assert _with_megapad_networking(integrated, link=True) == integrated
    assert _with_megapad_networking(integrated) == integrated


def test_networking_link_takes_dhcp_only_from_a_card_whose_link_is_up() -> None:
    # networking.f leaves the gateway unset, so a machine with a network card
    # configures its link as MegaPad's autoexec does; without a card, or
    # with its link down, it sends nothing.
    assert len(MEGAPAD_NETWORKING_LINK_LINE) <= 255
    assert MEGAPAD_NETWORKING_LINK_LINE.split() == [
        ":", "_boot-net-link", "(", "--", ")",
        "NET-STATUS", "DUP", "128", "AND", "0=", "IF", "DROP", "EXIT", "THEN",
        "4", "AND", "IF", "DHCP-START", "DROP", "THEN", ";",
        "_boot-net-link",
    ]
    autoexec = (MEGAPAD_ROOT / "autoexec.f").read_text(encoding="utf-8")
    assert "NET-STATUS DUP 128 AND 0= IF" in autoexec
    assert "4 AND 0= IF EXIT THEN" in autoexec
    assert "DHCP-START IF" in autoexec


def test_existing_networking_boot_load_is_idempotent() -> None:
    autoexec = (
        "ENTER-USERLAND\n"
        f"{MEGAPAD_NETWORKING_BOOT_LINE}\n"
        "REQUIRE app.f\n"
    )
    assert _with_megapad_networking(autoexec) == autoexec
    assert _with_megapad_networking(autoexec, link=True) == (
        "ENTER-USERLAND\n"
        f"{MEGAPAD_NETWORKING_BOOT_LINE}\n"
        f"{MEGAPAD_NETWORKING_LINK_LINE}\n"
        "REQUIRE app.f\n"
    )


def test_existing_networking_boot_load_uses_forth_token_rules() -> None:
    autoexec = (
        "enter-userland \\ enter first\n"
        "require  networking.f \\ canonical userland load\n"
        "REQUIRE app.f\n"
    )
    assert _with_megapad_networking(autoexec) == autoexec
    assert _with_megapad_networking(autoexec, link=True) == autoexec.replace(
        "load\n", f"load\n{MEGAPAD_NETWORKING_LINK_LINE}\n", 1
    )


@pytest.mark.parametrize(
    "autoexec",
    (
        (
            "ENTER-USERLAND\n"
            f"{MEGAPAD_NETWORKING_BOOT_LINE}\n"
            "REQUIRE app.f\n"
            f"{MEGAPAD_NETWORKING_LINK_LINE}\n"
        ),
        (
            "ENTER-USERLAND\n"
            f"{MEGAPAD_NETWORKING_BOOT_LINE}\n"
            f"{MEGAPAD_NETWORKING_LINK_LINE}\n"
            f"{MEGAPAD_NETWORKING_LINK_LINE}\n"
        ),
    ),
)
def test_networking_link_rejects_unsafe_placement(autoexec: str) -> None:
    for link in (False, True):
        with pytest.raises(RuntimeError, match="configure the link at most once"):
            _with_megapad_networking(autoexec, link=link)


@pytest.mark.parametrize(
    "autoexec",
    (
        "FSLOAD networking.f\nENTER-USERLAND\nREQUIRE app.f\n",
        "ENTER-USERLAND\nREQUIRE app.f\nFSLOAD networking.f\n",
        "ENTER-USERLAND\nfsload  networking.f \\ unsafe\n",
        "ENTER-USERLAND\n0 IF FSLOAD networking.f THEN\n",
        (
            "ENTER-USERLAND\n"
            "FSLOAD networking.f\n"
            "FSLOAD networking.f\n"
        ),
    ),
)
def test_networking_boot_load_rejects_legacy_fsload(autoexec: str) -> None:
    with pytest.raises(RuntimeError, match="FSLOAD networking.f is unsafe"):
        _with_megapad_networking(autoexec)


@pytest.mark.parametrize(
    "autoexec",
    (
        "REQUIRE networking.f\nENTER-USERLAND\nREQUIRE app.f\n",
        "ENTER-USERLAND\nREQUIRE app.f\nREQUIRE networking.f\n",
        "ENTER-USERLAND\nREQUIRE networking.f DROP\n",
        "ENTER-USERLAND\nREQUIRE NETWORKING.F\n",
        (
            "ENTER-USERLAND\n"
            "REQUIRE networking.f\n"
            "REQUIRE networking.f\n"
        ),
    ),
)
def test_networking_boot_load_rejects_unsafe_placement(autoexec: str) -> None:
    with pytest.raises(RuntimeError, match="exactly once"):
        _with_megapad_networking(autoexec)


def test_direct_web_response_requires_native_networking() -> None:
    closure = dependency_closure(("web/response.f",))
    assert _requires_megapad_networking(closure)


def test_rich_terminal_boot_load_follows_networking_and_owns_capacities() -> None:
    autoexec = (
        "ENTER-USERLAND\n"
        f"{MEGAPAD_NETWORKING_BOOT_LINE}\n"
        f"{MEGAPAD_NETWORKING_LINK_LINE}\n"
        "REQUIRE coldsrc.f\n"
    )
    integrated = _with_megapad_rich_terminal(
        autoexec, DESKTOP_APT1_RICH_TERMINAL
    )
    expected_prefix = (
        "ENTER-USERLAND\n"
        f"{MEGAPAD_NETWORKING_BOOT_LINE}\n"
        f"{MEGAPAD_NETWORKING_LINK_LINE}\n"
        f"{MEGAPAD_RICH_TERMINAL_BOOT_LINE}\n"
        "8192 CONSTANT APT1-DESK-RX-CAPACITY\n"
        "917648 CONSTANT APT1-DESK-TX-CAPACITY\n"
        "393216 CONSTANT APT1-DESK-COLLECTION-NATIVE-CAPACITY\n"
        "917504 CONSTANT APT1-DESK-DATA-GRAPHICS-NATIVE-CAPACITY\n"
        "393216 CONSTANT APT1-DESK-STATUS-FIELDS-NATIVE-CAPACITY\n"
        "393216 CONSTANT APT1-DESK-FIELDS-NATIVE-CAPACITY\n"
    )
    assert integrated.startswith(expected_prefix)
    assert integrated.endswith("REQUIRE coldsrc.f\n")
    for line in expected_prefix.splitlines()[2:]:
        assert integrated.count(line) == 1
    assert (
        _with_megapad_rich_terminal(
            integrated, DESKTOP_APT1_RICH_TERMINAL
        )
        == integrated
    )

    changed = integrated.replace(
        "8192 CONSTANT APT1-DESK-RX-CAPACITY",
        "8191 CONSTANT APT1-DESK-RX-CAPACITY",
    )
    with pytest.raises(RuntimeError, match="exactly once after networking"):
        _with_megapad_rich_terminal(changed, DESKTOP_APT1_RICH_TERMINAL)


def test_rich_desktop_boot_progress_brackets_each_cold_source_chunk() -> None:
    chunks = ("source-00.src", "source-01.src", "source-02.src")
    autoexec = (
        "ENTER-USERLAND\n"
        f"{MEGAPAD_NETWORKING_BOOT_LINE}\n"
        f"{MEGAPAD_RICH_TERMINAL_BOOT_LINE}\n"
        "8192 CONSTANT APT1-DESK-RX-CAPACITY\n"
        "917648 CONSTANT APT1-DESK-TX-CAPACITY\n"
        "393216 CONSTANT APT1-DESK-COLLECTION-NATIVE-CAPACITY\n"
        "917504 CONSTANT APT1-DESK-DATA-GRAPHICS-NATIVE-CAPACITY\n"
        "393216 CONSTANT APT1-DESK-STATUS-FIELDS-NATIVE-CAPACITY\n"
        "393216 CONSTANT APT1-DESK-FIELDS-NATIVE-CAPACITY\n"
        f"REQUIRE {COLD_SOURCE_LOADER_PATH}\n"
        "VARIABLE _BOOT-COLD-SOURCE-STATUS\n"
        + "".join(f"_BOOT-COLD-SOURCE {name}\n" for name in chunks)
        + '." [akashic] configuring Desk" CR TX-FLUSH\n'
    )

    instrumented = _with_rich_desktop_boot_progress(
        autoexec,
        DESKTOP_APT1_RICH_TERMINAL_BASE,
        chunks,
    )

    assert instrumented.index(
        '[akashic boot] loading networking and rich-terminal modules'
    ) < instrumented.index("ENTER-USERLAND")
    assert instrumented.index("APT1-DESK-FIELDS-NATIVE-CAPACITY") < instrumented.index(
        "[akashic boot] system modules ready"
    ) < instrumented.index(f"REQUIRE {COLD_SOURCE_LOADER_PATH}")
    assert instrumented.index(
        "APT1-DESK-STATUS-FIELDS-NATIVE-CAPACITY"
    ) < instrumented.index("[akashic boot] system modules ready")
    assert instrumented.index(f"REQUIRE {COLD_SOURCE_LOADER_PATH}") < (
        instrumented.index("[akashic boot] checked source loader ready")
    )
    for number, chunk in enumerate(chunks, start=1):
        marker = f"[akashic boot] framework source {number:02d}/03"
        assert instrumented.count(marker) == 1
        assert instrumented.index(marker) < instrumented.index(
            f"_BOOT-COLD-SOURCE {chunk}"
        )
    assert instrumented.index(
        f"_BOOT-COLD-SOURCE {chunks[-1]}"
    ) < instrumented.index("[akashic boot] framework ready")
    boot_lines = [
        line
        for line in instrumented.splitlines()
        if "[akashic boot]" in line
    ]
    assert len(boot_lines) == len(chunks) + 4
    assert all(line.endswith("CR TX-FLUSH") for line in boot_lines)

    # With a system volume the chunks are the volume's driver, and the
    # framework is ready after the last REQUIRE of a module the volume holds.
    entry = akashic_tui.SYSTEM_VOLUME_BOOT_ENTRY
    volume_autoexec = autoexec + (
        f"{entry}\n"
        "REQUIRE one.f\n"
        "REQUIRE local_testing/fixture.f\n"
        "REQUIRE two.f\n"
        ": after ;\n"
    )
    volume = _with_rich_desktop_boot_progress(
        volume_autoexec,
        DESKTOP_APT1_RICH_TERMINAL_BASE,
        chunks,
        volume_modules=("one.f", "two.f"),
    ).splitlines()
    assert "framework source" not in "\n".join(volume)
    assert volume[volume.index(f"_BOOT-COLD-SOURCE {chunks[0]}") - 1].startswith(
        '." [akashic boot] volume driver source 01/03"'
    )
    assert volume[volume.index(f"_BOOT-COLD-SOURCE {chunks[-1]}") + 1].startswith(
        '." [akashic boot] volume driver ready"'
    )
    assert volume[volume.index(entry) + 1].startswith(
        '." [akashic boot] system volume mounted"'
    )
    assert volume[volume.index("REQUIRE two.f") + 1].startswith(
        '." [akashic boot] framework ready"'
    )
    assert sum("[akashic boot] framework ready" in line for line in volume) == 1
    # The volume is mounted once, after its driver and before its modules.
    for broken in (
        autoexec + "REQUIRE one.f\n",
        autoexec + f"REQUIRE one.f\n{entry}\n",
        autoexec + f"{entry}\n{entry}\nREQUIRE one.f\n",
        autoexec + f"{entry}\n",
    ):
        with pytest.raises(RuntimeError, match="system volume mounted once"):
            _with_rich_desktop_boot_progress(
                broken,
                DESKTOP_APT1_RICH_TERMINAL_BASE,
                chunks,
                volume_modules=("one.f",),
            )


@pytest.mark.parametrize(
    ("field", "value", "error"),
    (
        ("guest_rx_bytes", 4_167, ValueError),
        ("guest_tx_bytes", 3_251, ValueError),
        ("guest_tx_bytes", DESKTOP_APT1_GUEST_TX_BYTES - 1, ValueError),
        ("guest_collection_native_bytes", 0, ValueError),
        (
            "guest_collection_native_bytes",
            DESKTOP_APT1_COLLECTION_NATIVE_BYTES - 1,
            ValueError,
        ),
        (
            "guest_collection_native_bytes",
            DESKTOP_APT1_DATA_GRAPHICS_NATIVE_BYTES + 32,
            ValueError,
        ),
        ("guest_data_graphics_native_bytes", 0, ValueError),
        ("guest_data_graphics_native_bytes", 232, ValueError),
        (
            "guest_data_graphics_native_bytes",
            DESKTOP_APT1_DATA_GRAPHICS_NATIVE_BYTES - 1,
            ValueError,
        ),
        (
            "guest_data_graphics_native_bytes",
            DESKTOP_APT1_DATA_GRAPHICS_NATIVE_BYTES + 8,
            ValueError,
        ),
        ("guest_status_field_native_bytes", 0, ValueError),
        ("guest_status_field_native_bytes", 64, ValueError),
        ("guest_status_field_native_bytes", 73, ValueError),
        ("guest_status_field_native_bytes", 0x100000000, ValueError),
        ("guest_status_field_native_bytes", DESKTOP_APT1_MAX_PAYLOAD_BYTES, ValueError),
        ("guest_status_field_native_bytes", True, TypeError),
        ("guest_status_field_native_bytes", "393216", TypeError),
        ("guest_field_native_bytes", 0, ValueError),
        ("guest_field_native_bytes", 184, ValueError),
        ("guest_field_native_bytes", 193, ValueError),
        ("guest_field_native_bytes", 0x100000000, ValueError),
        ("guest_field_native_bytes", True, TypeError),
        ("guest_field_native_bytes", "393216", TypeError),
        ("guest_rx_bytes", True, TypeError),
        ("guest_tx_bytes", "8192", TypeError),
        ("guest_collection_native_bytes", True, TypeError),
        ("guest_collection_native_bytes", "393216", TypeError),
        ("guest_data_graphics_native_bytes", True, TypeError),
        ("guest_data_graphics_native_bytes", "917504", TypeError),
    ),
)
def test_rich_terminal_profile_rejects_invalid_guest_frame_storage(
    field: str,
    value: object,
    error: type[Exception],
) -> None:
    with pytest.raises(error):
        replace(DESKTOP_APT1_RICH_TERMINAL, **{field: value})


def test_desktop_apt1_profile_has_complete_additive_rich_closure() -> None:
    baseline = PROFILES["desktop"]
    profile = PROFILES["desktop-apt1"]
    assert baseline.rich_terminal is None
    assert not baseline.rich_boot_progress
    assert profile.rich_terminal is DESKTOP_APT1_RICH_TERMINAL
    assert profile.total_sectors == 65536
    assert profile.cold_source_codec == COLD_SOURCE_CODEC_STORED
    assert profile.rich_boot_progress
    expected_roots = tuple(
        "tui/desk-apt1.f"
        if root == "tui/applets/desk/desk.f"
        else root
        for root in baseline.roots
    )
    assert profile.roots == expected_roots
    assert profile.rich_terminal is not None
    assert profile.rich_terminal.retained_policy is not None
    assert "--retained-terminal-policy" in (
        _rich_terminal_server_arguments(profile)
    )

    rich_modules = {
        "tui/desk-apt1.f",
        "tui/app-shell-apt1.f",
        "tui/screen-backend-apt1.f",
        "tui/rich-terminal/apt1-engine.f",
        "tui/rich-terminal/engine.f",
        "tui/rich-terminal/fdc1.f",
        "tui/rich-terminal/dlg1.f",
        "tui/field-content.f",
        "tui/dialog-content.f",
        "tui/uidl-field-snapshot.f",
        "tui/rich-terminal/engine-apt1.f",
        "tui/rich-terminal/screen-adapter-apt1.f",
        "tui/rich-terminal/hybrid-screen-producer.f",
        "tui/rich-terminal/family-batch.f",
        "tui/rich-terminal/provider-family.f",
        "tui/rich-terminal/region-catalog.f",
        "tui/rich-terminal/shell-family-emit.f",
        "tui/rich-terminal/shell-membership.f",
        "tui/rich-terminal/shell-planner.f",
        "tui/rich-terminal/shell-screen-producer.f",
        "tui/shell-snapshot.f",
        "tui/rich-terminal/phase-profile.f",
        "tui/rich-terminal/frame-shadow.f",
        "tui/rich-terminal/frame-refresh.f",
        "tui/check-mode.f",
        "tui/rich-terminal/stx1-roles.f",
        "tui/rich-terminal/residual-glyph-planner.f",
        "tui/rich-terminal/uidl-claim-ledger.f",
        "tui/rich-terminal/uidl-control-planner.f",
        "tui/rich-terminal/uidl-hybrid-adapter.f",
        "tui/rich-terminal/uidl-instrument-planner.f",
        "tui/rich-terminal/uidl-semantic-content-stx1.f",
        "tui/rich-terminal/uidl-semantic-items-itm1.f",
        "tui/rich-terminal/uidl-semantic-documents-doc1.f",
        "tui/uidl-collection-snapshot.f",
        "tui/uidl-data-graphics-snapshot.f",
        "tui/uidl-status-field-snapshot.f",
        "tui/uidl-menu-snapshot.f",
        "tui/uidl-picture-snapshot.f",
        "tui/uidl-chrome-snapshot.f",
        "tui/uidl-dialog-snapshot.f",
        "tui/uidl-root-facts.f",
        "tui/desk-system-settings.f",
        "tui/platform/settings-disk.f",
        # The composition gives the Library the pack size the system
        # settings ask for, so the shared settings reader imports no applet.
        "tui/applets/library/pack-size-setting.f",
    }
    retired_prototypes = {
        "tui/rich-terminal/uidl-projector.f",
        "tui/rich-terminal/uidl-driver.f",
        "tui/rich-terminal/screen-plane.f",
    }
    for module in retired_prototypes:
        assert not (SOURCE_ROOT / module).exists(), module
    # Both images mount the boot disk through the platform module, which
    # their composition loads first.
    platform = (MP64FS_VFS_PLATFORM_MODULE,)
    baseline_closure = set(dependency_order(platform + baseline.roots))
    rich_closure = set(dependency_order(platform + profile.roots))
    assert rich_modules.isdisjoint(baseline_closure)
    assert rich_modules <= rich_closure
    assert rich_closure - baseline_closure == rich_modules
    # Caller memory the engine and screen producer grow into is the same
    # utility the CELL picture preview takes its copies from.
    assert "utils/memory-source.f" in baseline_closure
    assert retired_prototypes.isdisjoint(rich_closure)
    rich_source = "\n".join(
        (SOURCE_ROOT / module).read_text(encoding="utf-8")
        for module in sorted(rich_closure)
    )
    for provider in (
        "akashic-tui-rterm-uidl-projector",
        "akashic-tui-rterm-uidl1",
        "akashic-tui-rich-screen-plane",
    ):
        assert f"PROVIDED {provider}" not in rich_source
    assert "RTERM-S-" not in rich_source
    assert "PROVIDED akashic-tui-rte" in rich_source
    assert "CONSTANT RTE-S-OK" in rich_source
    assert "CONSTANT RTE-S-SOURCE" in rich_source
    _validate_module_ids(dependency_order(profile.roots))
    assert MEGAPAD_RICH_TERMINAL_MODULE not in baseline_closure
    assert MEGAPAD_RICH_TERMINAL_MODULE not in rich_closure


def test_desktop_apt1_parenthetical_comments_close_on_physical_lines() -> None:
    profile = PROFILES["desktop-apt1"]
    modules = dependency_order(profile.roots)

    for module in modules:
        source = (SOURCE_ROOT / module).read_text(encoding="utf-8")
        for line_number, line in enumerate(source.splitlines(), start=1):
            if "(" not in _forth_line_tokens(line):
                continue
            opening = line.find("(")
            assert opening >= 0 and ")" in line[opening + 1 :], (
                "cold-linked parenthetical comments must close on their "
                f"physical line: {module}:{line_number}"
            )

    linked = _linked_chunks(
        modules,
        profile.link_chunk_bytes,
        profile.audited_link_line_bytes,
    )
    assert all(
        len(line) <= MEGAPAD_EVALUATE_SOURCE_MAX_BYTES
        for source in linked.values()
        for line in source.splitlines()
    )


def test_desktop_apt1_inherits_canonical_pad_and_daybook_lenses() -> None:
    pad_install = """CREATE _boot-pad-desc APP-DESC ALLOT
_boot-pad-desc PAD-ENTRY
_boot-pad-desc ACAT-F-ENABLED ACAT-F-BUILTIN OR DESK-QUEUE-BUILTIN"""
    daybook_install = """CREATE _boot-daybook-desc APP-DESC ALLOT
_boot-daybook-desc DAYBOOK-ENTRY
_boot-daybook-desc ACAT-F-ENABLED ACAT-F-BUILTIN OR DESK-QUEUE-BUILTIN"""

    baseline = PROFILES["desktop"].autoexec
    apt1 = PROFILES["desktop-apt1"].autoexec
    for autoexec in (baseline, apt1):
        assert autoexec.count(pad_install) == 1
        assert autoexec.count(daybook_install) == 1
    # Both Desks' Practice opens the Desktop's applets in tiles, in order,
    # Pad and Daybook among them, and offers Streams.
    for name in ("desktop", "desktop-apt1"):
        lenses = tomllib.loads(
            PROFILES[name].practice[len(DEVELOPMENT_PRACTICE):].decode("utf-8")
        )["practice"]
        assert [row["component"] for row in lenses["entry"]] == [
            "org.akashic.pad", "org.akashic.fexplorer", "org.akashic.daybook",
            "org.akashic.grid", "org.akashic.agent",
        ], name
        assert [row["component"] for row in lenses["offer"]] == ["org.akashic.streams"], name
    assert "[akashic boot]" not in baseline
    assert '[akashic boot] configuring Desk" CR TX-FLUSH' in apt1
    assert '[akashic boot] app descriptors ready" CR TX-FLUSH' in apt1
    assert '[akashic boot] entering Desk" CR TX-FLUSH' in apt1


def test_desktop_apt1_exposes_one_guarded_semantic_session_entry() -> None:
    baseline = PROFILES["desktop"]
    profile = PROFILES["desktop-apt1"]

    assert baseline.session_entry is None
    assert profile.session_entry == "_boot-desktop-session-entry"
    autoexec = profile.autoexec
    assert autoexec.count(": _boot-desktop-session-entry  ( -- )") == 1
    assert autoexec.count("['] _boot-run-desktop CATCH ?DUP IF") == 1
    assert autoexec.rstrip().endswith(profile.session_entry)

    simulated = _simulator_session_autoexec(
        autoexec, profile.session_entry
    )
    ordinary_lines = autoexec.splitlines()
    simulated_lines = simulated.splitlines()
    assert simulated_lines[:-1] == ordinary_lines[:-1]
    assert ordinary_lines[-1] == profile.session_entry
    assert simulated_lines[-1] == (
        "' _boot-desktop-session-entry IS _SIMULATOR-SESSION-ENTRY"
    )


def test_semantic_backends_require_an_opted_in_profile_and_distinct_image() -> None:
    assert MACHINE_BACKENDS == ("emulator", "simulator", "hybrid")
    for backend in ("simulator", "hybrid"):
        assert _profile_backend("desktop-apt1", backend) == (
            PROFILES["desktop-apt1"],
            backend,
        )
        with pytest.raises(RuntimeError, match="no semantic session entry"):
            _profile_backend("desktop", backend)
    with pytest.raises(ValueError, match="backend must be one of"):
        _profile_backend("desktop-apt1", "hardware")

    assert default_image_path("desktop-apt1") != default_image_path(
        "desktop-apt1", backend="simulator"
    )
    assert default_image_path(
        "desktop-apt1", backend="simulator"
    ).name == "akashic-desktop-apt1-simulator.img"
    assert default_image_path(
        "desktop-apt1", backend="hybrid"
    ).name == "akashic-desktop-apt1-hybrid.img"


def test_desktop_apt1_simulator_image_defers_only_the_final_entry(
    tmp_path: Path,
) -> None:
    image = build_image(
        "desktop-apt1",
        tmp_path / "akashic-desktop-apt1-simulator.img",
        backend="simulator",
    )
    filesystem = MP64FS(bytearray(image.read_bytes()))
    autoexec = filesystem.read_file("autoexec.f").decode("utf-8")
    nonempty = [line for line in autoexec.splitlines() if line.strip()]

    assert nonempty[-1] == (
        "' _boot-desktop-session-entry IS _SIMULATOR-SESSION-ENTRY"
    )
    assert autoexec.count(": _boot-desktop-session-entry\n") == 1
    assert "_boot-desktop-session-entry" not in nonempty
    assert "CREATE _boot-pad-desc APP-DESC ALLOT" in autoexec
    assert "CREATE _boot-daybook-desc APP-DESC ALLOT" in autoexec


def test_session_server_command_is_the_serve_policy_source() -> None:
    profile_name = "desktop-apt1"
    image = Path("desktop-apt1.img")
    socket_path = "/tmp/desktop-apt1.sock"
    baseline_autoexec = PROFILES["desktop"].autoexec
    expected = [
        sys.executable,
        str(MEGAPAD_ROOT / "megapad.py"),
        "--mode",
        "emulator",
        "--bios",
        str(MEGAPAD_ROOT / "bios.asm"),
        "--storage",
        str(image),
        # The Desktop's settings disk, built beside its image.
        "--settings-storage",
        "desktop-apt1-settings.img",
        "--socket",
        socket_path,
        "--cols",
        "100",
        "--rows",
        "32",
        "--batch-steps",
        "500000",
        "--ext-mem-mib",
        str(DESKTOP_APT1_EXT_MEM_MIB),
        "--cores",
        "1",
        "--clusters",
        "0",
        *_rich_terminal_server_arguments(PROFILES[profile_name]),
    ]
    assert _session_server_command(
        profile_name,
        image,
        socket_path=socket_path,
        cols=100,
        rows=32,
    ) == expected

    with patch(
        "akashic_tui._session_server_command", return_value=expected
    ) as command_builder, patch("akashic_tui.os.execv") as execv:
        serve(
            profile_name,
            image,
            socket_path=socket_path,
            cols=100,
            rows=32,
        )
    command_builder.assert_called_once_with(
        profile_name,
        image,
        socket_path=socket_path,
        cols=100,
        rows=32,
        ext_mem_mib=DESKTOP_APT1_EXT_MEM_MIB,
        nic=None,
        local_access=False,
        debug_access=False,
        audio=False,
        backend="emulator",
        semantic_step_budget=None,
        full_cores=None,
        clusters=None,
        terminal_link_pace=None,
    )
    execv.assert_called_once_with(sys.executable, expected)
    assert PROFILES["desktop"].autoexec == baseline_autoexec


def test_simulator_server_command_uses_only_semantic_machine_arguments() -> None:
    profile = PROFILES["desktop-apt1"]
    image = Path("desktop-apt1-simulator.img")
    parsed = _parser().parse_args(
        [
            "serve",
            "--profile",
            "desktop-apt1",
            "--backend",
            "simulator",
            "--semantic-step-budget",
            "123456",
        ]
    )
    assert parsed.backend == "simulator"
    assert parsed.semantic_step_budget == 123_456
    command = _session_server_command(
        "desktop-apt1",
        image,
        socket_path="/tmp/desktop-simulator.sock",
        cols=280,
        rows=84,
        backend="simulator",
        semantic_step_budget=123_456,
    )

    assert command == [
        sys.executable,
        str(MEGAPAD_ROOT / "megapad.py"),
        "--mode",
        "simulator",
        "--storage",
        str(image),
        "--settings-storage",
        str(image.with_name(f"{image.stem}-settings{image.suffix}")),
        "--socket",
        "/tmp/desktop-simulator.sock",
        "--ram-kib",
        str(DEFAULT_RAM_KIB),
        "--ext-mem-mib",
        str(DESKTOP_APT1_EXT_MEM_MIB),
        "--vram-mib",
        str(DEFAULT_VRAM_MIB),
        "--cols",
        "280",
        "--rows",
        "84",
        "--cores",
        "1",
        *_rich_terminal_server_arguments(profile),
        "--semantic-step-budget",
        "123456",
    ]
    for forbidden in (
        "--bios",
        "--batch-steps",
        "--clusters",
        "--lanes",
        "--audio",
        "--virtual-clock",
        "--host-profile",
    ):
        assert forbidden not in command

    with patch(
        "akashic_tui._session_server_command", return_value=command
    ) as command_builder, patch("akashic_tui.os.execv") as execv:
        serve(
            "desktop-apt1",
            image,
            socket_path="/tmp/desktop-simulator.sock",
            cols=280,
            rows=84,
            backend="simulator",
            semantic_step_budget=123_456,
        )
    command_builder.assert_called_once_with(
        "desktop-apt1",
        image,
        socket_path="/tmp/desktop-simulator.sock",
        cols=280,
        rows=84,
        ext_mem_mib=DESKTOP_APT1_EXT_MEM_MIB,
        nic=None,
        local_access=False,
        debug_access=False,
        audio=False,
        backend="simulator",
        semantic_step_budget=123_456,
        full_cores=None,
        clusters=None,
        terminal_link_pace=None,
    )
    execv.assert_called_once_with(sys.executable, command)

    # Network and debugging options reach MegaPad's server as given; it
    # reads the network SPEC and refuses one its backend cannot attach.
    for backend in ("simulator", "hybrid", "emulator"):
        plain = _session_server_command(
            "desktop-apt1", image, socket_path="/tmp/unused.sock",
            cols=100, rows=32, backend=backend,
        )
        passed = _session_server_command(
            "desktop-apt1", image, socket_path="/tmp/unused.sock",
            cols=100, rows=32, backend=backend,
            nic="slirp", local_access=True, debug_access=True,
        )
        assert passed == plain + ["--nic", "slirp", "--local-access", "--debug-access"]
    live = next(name for name, profile in PROFILES.items() if profile.requires_network)
    with pytest.raises(SystemExit, match="requires --nic SPEC"):
        _session_server_command(
            live, image, socket_path="/tmp/unused.sock", cols=100, rows=32,
        )
    assert "--nic" in _session_server_command(
        live, image, socket_path="/tmp/unused.sock", cols=100, rows=32,
        nic="tap:mp64tap0",
    )
    with pytest.raises(SystemExit, match="does not expose an audio sink"):
        _session_server_command(
            "desktop-apt1",
            image,
            socket_path="/tmp/unused.sock",
            cols=100,
            rows=32,
            backend="simulator",
            audio=True,
        )
    with pytest.raises(ValueError, match="only with the semantic backends"):
        _session_server_command(
            "desktop-apt1",
            image,
            socket_path="/tmp/unused.sock",
            cols=100,
            rows=32,
            semantic_step_budget=1,
        )



def test_machine_shape_comes_from_the_profile_or_the_command_line() -> None:
    assert (PROFILES["desktop"].full_cores, PROFILES["desktop"].clusters) == (1, 0)
    assert PROFILES["audio-contracts"].full_cores == 2
    assert PROFILES["agent-security"].full_cores == 2
    assert PROFILES["agent-control-plane"].full_cores == 1
    for command in ("smoke", "serve", "accept"):
        parsed = _parser().parse_args([command, "--cores", "4", "--clusters", "2"])
        assert (parsed.cores, parsed.clusters) == (4, 2)
        defaults = _parser().parse_args([command])
        assert (defaults.cores, defaults.clusters) == (None, None)
    for bad in (["smoke", "--cores", "0"], ["serve", "--clusters", "-1"]):
        with pytest.raises(SystemExit):
            _parser().parse_args(bad)

    image = Path("desktop-sandbox.img")
    arguments = dict(socket_path="/tmp/shape.sock", cols=100, rows=32)
    command = _session_server_command(
        "desktop-sandbox", image, full_cores=4, clusters=1, **arguments
    )
    assert command[command.index("--cores") + 1] == "4"
    assert command[command.index("--clusters") + 1] == "1"
    profile_default = _session_server_command("audio-contracts", image, **arguments)
    assert profile_default[profile_default.index("--cores") + 1] == "2"
    # The simulator runs one to four full cores and no cluster; the hybrid
    # backend runs one full core.
    simulated = _session_server_command(
        "desktop-apt1", image, backend="simulator", full_cores=4, **arguments
    )
    assert simulated[simulated.index("--cores") + 1] == "4"
    for shape, refusal in (
        (dict(full_cores=5), "1 to 4 full cores"),
        (dict(clusters=1), "no micro-core cluster"),
    ):
        with pytest.raises(SystemExit, match=refusal):
            _session_server_command(
                "desktop-apt1", image, backend="simulator", **shape, **arguments
            )
    with pytest.raises(SystemExit, match="one full core"):
        _session_server_command(
            "desktop-apt1", image, backend="hybrid", full_cores=4, **arguments
        )

    captured = {}

    class _Stop(Exception):
        pass

    def _from_bios(*_args, **kwargs):
        captured.update(kwargs)
        raise _Stop

    with patch("akashic_tui.MachineSession.from_bios", side_effect=_from_bios):
        with pytest.raises(_Stop):
            smoke(
                "desktop-sandbox",
                image,
                cols=100,
                rows=32,
                max_steps=1,
                timeout=1.0,
                full_cores=4,
                clusters=1,
            )
    assert (captured["num_cores"], captured["num_clusters"]) == (4, 1)


def test_hybrid_server_command_is_the_simulator_command_in_hybrid_mode() -> None:
    arguments = dict(socket_path="/tmp/desktop.sock", cols=280, rows=84,
                     semantic_step_budget=123_456)
    image = Path("desktop-apt1.img")
    simulator = _session_server_command("desktop-apt1", image, backend="simulator", **arguments)
    hybrid = _session_server_command("desktop-apt1", image, backend="hybrid", **arguments)
    assert hybrid[:4] == [sys.executable, str(MEGAPAD_ROOT / "megapad.py"), "--mode", "hybrid"]
    # Only the simulator takes a full-core count; the hybrid backend has one.
    cores = simulator.index("--cores")
    assert simulator[cores:cores + 2] == ["--cores", "1"]
    assert "--cores" not in hybrid
    assert hybrid[4:] == simulator[4:cores] + simulator[cores + 2:]


def test_a_sample_day_profile_starts_its_servers_clock_on_the_sample_day() -> None:
    """A profile whose applet shows "today" from the sample files starts a
    server's wall clock where its smoke's starts, at noon UTC on the sample
    day, on every backend, and the clock then runs in real time.  With a
    network card, and for a profile that does not ask, the server keeps the
    host's time."""

    arguments = dict(socket_path="/tmp/desktop.sock", cols=280, rows=84)
    image = Path("desktop-apt1.img")
    clock = ["--epoch-ms", str(akashic_tui.SAMPLE_CLOCK_MS)]
    assert PROFILES["desktop-apt1-daybook"].sample_date_clock
    assert not PROFILES["desktop-apt1"].sample_date_clock
    for backend in ("simulator", "hybrid", "emulator"):
        daybook = _session_server_command(
            "desktop-apt1-daybook", image, backend=backend, **arguments)
        at = daybook.index("--epoch-ms")
        assert daybook[at:at + 2] == clock
        assert daybook.count("--epoch-ms") == 1
        for name, options in (
            ("desktop-apt1", {}),
            ("desktop-apt1-daybook", {"nic": "slirp"}),
        ):
            assert "--epoch-ms" not in _session_server_command(
                name, image, backend=backend, **arguments, **options)


def test_only_the_simulator_server_writes_a_screen_profile(tmp_path) -> None:
    arguments = dict(socket_path="/tmp/desktop.sock", cols=280, rows=84)
    image = Path("desktop-apt1.img")
    plain = _session_server_command("desktop-apt1", image, backend="simulator", **arguments)
    profiled = _session_server_command("desktop-apt1", image, backend="simulator",
                                       profile_dir=tmp_path / "screen-profile", **arguments)
    assert profiled == plain + ["--profile-dir", str(tmp_path / "screen-profile")]
    for backend in ("hybrid", "emulator"):
        with pytest.raises(SystemExit, match="simulator backend"):
            _session_server_command("desktop-apt1", image, backend=backend,
                                    profile_dir=tmp_path, **arguments)
    parsed = _parser().parse_args(["accept", "--profile", "desktop-apt1", "--screen-profile"])
    assert parsed.screen_profile


def test_only_the_photo_check_carries_the_photograph() -> None:
    photo = akashic_tui.SAMPLE_PHOTO
    assert photo[:4] == b"qoif"
    assert (int.from_bytes(photo[4:8], "big"), int.from_bytes(photo[8:12], "big")) == (
        akashic_tui.SAMPLE_PHOTO_SIZE)
    # The photograph is a sample of the check's own, so it goes where the
    # image's samples go.
    def files(name):
        return dict(PROFILES[name].sample_files)
    assert files("desktop-apt1-photo")[akashic_tui.SAMPLE_PHOTO_NAME] == photo
    for name in ("desktop-apt1", "desktop-apt1-fexp"):
        assert akashic_tui.SAMPLE_PHOTO_NAME not in files(name)
    assert replace(PROFILES["desktop-apt1-photo"],
                   sample_files=PROFILES["desktop-apt1-fexp"].sample_files) == (
        PROFILES["desktop-apt1-fexp"])


def test_a_paced_terminal_link_reaches_only_a_rich_terminal_server() -> None:
    pace = link_pace("100000:1000")
    arguments = dict(socket_path="/tmp/desktop.sock", cols=280, rows=84)
    image = Path("desktop-apt1.img")
    for backend in ("simulator", "hybrid", "emulator"):
        plain = _session_server_command("desktop-apt1", image, backend=backend, **arguments)
        paced = _session_server_command("desktop-apt1", image, backend=backend,
                                        terminal_link_pace=pace, **arguments)
        assert paced == plain + ["--terminal-link-pace", "100000:1000"]
    with pytest.raises(SystemExit, match="rich terminal"):
        _session_server_command("desktop", image, backend="emulator",
                                terminal_link_pace=pace, **arguments)
    for command in ("serve", "accept"):
        assert _parser().parse_args([command]).terminal_link_pace is None
        assert _parser().parse_args(
            [command, "--terminal-link-pace", "100000:1000"]
        ).terminal_link_pace == pace
        for bad in ("100000", "0:1000", "100000:x"):
            with pytest.raises(SystemExit):
                _parser().parse_args([command, "--terminal-link-pace", bad])
    with pytest.raises(SystemExit):
        _parser().parse_args(["smoke", "--terminal-link-pace", "100000:1000"])


def test_the_desktops_build_the_shipping_form_unless_asked_for_the_linked_one() -> None:
    """The rich Desktop and Desk with one applet build the shipping form by
    default: token modules on the system volume, and the user volume.
    --linked builds the linked form, to which each of the three options
    still adds its part.  Every other profile builds what its options ask
    for, as it did."""

    shipping = akashic_tui.SHIPPING_FORM_PROFILES
    build_form = akashic_tui.build_form
    assert shipping == {"desktop-apt1", *akashic_tui.DESKTOP_APT1_APPLET_PROFILES,
                        *akashic_tui.COMMAND_JOURNEY_PROFILES}
    for name in shipping:
        # The user volume needs Desk's app shell.
        assert akashic_tui.APP_SHELL_MODULE in dependency_order(PROFILES[name].roots)
        assert build_form(name) == (True, True, True)
        assert build_form(name, linked=True) == (False, False, False)
        assert build_form(name, linked=True, user_volume=True) == (False, False, True)
        assert build_form(
            name, linked=True, system_volume=True, token_modules=True
        ) == (True, True, False)
    for name in ("desktop", "pad", "fexplorer", "agent-widgets"):
        assert build_form(name) == build_form(name, linked=True) == (False, False, False)
        assert build_form(name, user_volume=True) == (False, False, True)
        assert build_form(name, system_volume=True, token_modules=True) == (
            True, True, False)

    # The command line builds the form build_form gives.
    for command in ("build", "smoke", "serve", "accept"):
        assert _parser().parse_args([command]).linked is False
        assert _parser().parse_args([command, "--linked"]).linked is True
    built = []

    def build(profile, _output, _checkpoint, **options):
        built.append((profile, options["system_volume"], options["token_modules"],
                      options["user_volume"]))
        return Path("unused.img")

    for argv in (
        ["build", "--profile", "desktop-apt1"],
        ["build", "--profile", "desktop-apt1-pad", "--linked"],
        ["build", "--profile", "desktop-apt1", "--linked", "--user-volume"],
        ["build", "--profile", "pad"],
        ["build", "--profile", "pad", "--user-volume"],
    ):
        with patch("akashic_tui.build_image", side_effect=build), patch.object(
            sys, "argv", ["akashic_tui.py", *argv]
        ):
            assert akashic_tui.main() == 0
    assert built == [
        ("desktop-apt1", True, True, True),
        ("desktop-apt1-pad", False, False, False),
        ("desktop-apt1", False, False, True),
        ("pad", False, False, False),
        ("pad", False, False, True),
    ]


def test_accept_parser_is_desktop_apt1_only_and_carries_viewer_options(
    tmp_path: Path,
) -> None:
    defaults = _parser().parse_args(["accept"])
    assert defaults.ext_mem_mib is None
    assert defaults.backend == "emulator"
    assert _profile_ext_mem_mib(
        defaults.profile, defaults.ext_mem_mib
    ) == DESKTOP_APT1_EXT_MEM_MIB == 384
    assert PROFILES["desktop"].default_ext_mem_mib == DEFAULT_EXT_MEM_MIB == 128
    assert PROFILES["desktop-apt1"].default_ext_mem_mib == 384
    assert _profile_ext_mem_mib("desktop-apt1", 320) == 320
    with pytest.raises(ValueError, match="general XMEM reserve"):
        _profile_ext_mem_mib("desktop-apt1", 256)
    assert defaults.timeout == 900.0
    assert defaults.phase_profile is False
    assert defaults.phase_profile_max_events == 4096
    assert not hasattr(defaults, "cols")
    assert not hasattr(defaults, "rows")

    artifact_root = tmp_path / "physical-evidence"
    font = tmp_path / "font.ttf"
    args = _parser().parse_args(
        [
            "accept",
            "--profile",
            "desktop-apt1",
            "--backend",
            "simulator",
            "--socket",
            "/tmp/physical.sock",
            "--artifact-root",
            str(artifact_root),
            "--timeout",
            "37.5",
            "--font",
            str(font),
            "--font-size",
            "21",
            "--action-delay",
            "0.8",
            "--hold-seconds",
            "12",
            "--phase-profile",
            "--phase-profile-max-events",
            "1234",
        ]
    )
    assert args.command == "accept"
    assert args.profile == "desktop-apt1"
    assert args.backend == "simulator"
    assert args.socket == "/tmp/physical.sock"
    assert args.artifact_root == artifact_root
    assert args.timeout == 37.5
    assert args.font == font
    assert args.font_size == 21
    assert args.action_delay == 0.8
    assert args.hold_seconds == 12.0
    assert args.phase_profile is True
    assert args.phase_profile_max_events == 1234

    with pytest.raises(SystemExit):
        _parser().parse_args(["accept", "--profile", "desktop"])
    with pytest.raises(SystemExit):
        _parser().parse_args(["accept", "--cols", "300"])


def test_physical_acceptance_boundary_rejects_noncanonical_geometry(
    tmp_path: Path,
) -> None:
    with pytest.raises(ValueError, match="canonical 280x84 geometry"):
        accept_physical_desktop(
            tmp_path / "unused.img",
            socket_path="/tmp/not-opened.sock",
            cols=100,
            rows=32,
            ext_mem_mib=128,
            artifact_root=tmp_path / "evidence",
            timeout=1.0,
            font_path=None,
            font_size=18,
            action_delay=0.0,
            hold_seconds=0.0,
            phase_profile=False,
            phase_profile_max_events=4096,
        )


def test_desktop_apt1_build_is_an_external_additive_composition(
    tmp_path: Path,
) -> None:
    baseline = PROFILES["desktop"]
    profile = PROFILES["desktop-apt1"]
    assert baseline.rich_terminal is None
    assert "tui/applets/desk/desk.f" in baseline.roots
    assert "tui/desk-apt1.f" not in baseline.roots
    assert profile.rich_terminal is DESKTOP_APT1_RICH_TERMINAL
    assert "tui/desk-apt1.f" in profile.roots

    closure = dependency_order(profile.roots)
    assert _requires_megapad_rich_terminal(closure)
    assert MEGAPAD_RICH_TERMINAL_MODULE not in closure
    assert "tui/screen-backend-apt1.f" in closure
    assert "tui/app-shell-apt1.f" in closure

    image = build_image(
        "desktop-apt1", tmp_path / "akashic-desktop-apt1.img"
    )
    filesystem = MP64FS(bytearray(image.read_bytes()))
    assert filesystem.read_file(MEGAPAD_RICH_TERMINAL_MODULE) == (
        pack_forth_source(
            (MEGAPAD_ROOT / MEGAPAD_RICH_TERMINAL_MODULE).read_bytes()
        )
    )
    assert filesystem.info()["free_sectors"] * 512 >= profile.minimum_free_bytes

    autoexec = filesystem.read_file("autoexec.f").decode("utf-8")
    ordered_boot = (
        autoexec.index(MEGAPAD_NETWORKING_BOOT_LINE),
        autoexec.index(MEGAPAD_RICH_TERMINAL_BOOT_LINE),
        autoexec.index("8192 CONSTANT APT1-DESK-RX-CAPACITY"),
        autoexec.index("917648 CONSTANT APT1-DESK-TX-CAPACITY"),
        autoexec.index(
            "393216 CONSTANT APT1-DESK-COLLECTION-NATIVE-CAPACITY"
        ),
        autoexec.index(
            "917504 CONSTANT APT1-DESK-DATA-GRAPHICS-NATIVE-CAPACITY"
        ),
        autoexec.index(
            "393216 CONSTANT APT1-DESK-STATUS-FIELDS-NATIVE-CAPACITY"
        ),
        autoexec.index(f"REQUIRE {COLD_SOURCE_LOADER_PATH}"),
    )
    assert ordered_boot == tuple(sorted(ordered_boot))
    assert "APT1-DESK-RTAPT-OWNER-RECORDS" not in autoexec
    assert "APT1-DESK-RTAPT-OP-RECORDS" not in autoexec
    assert "APT1-DESK-RTAPT-COPY-BYTES" not in autoexec
    assert "APT1-DESK-RTERM-BINDING-RECORDS" not in autoexec
    assert "BEGIN IDLE AGAIN" in autoexec
    assert "PT-STREAM-OWNED? IF DROP _boot-rich-quarantine THEN" in autoexec
    assert "PT-STREAM-OWNED? IF BYE" not in autoexec

    packed_names = sorted(
        entry.name
        for entry in filesystem.list_files()
        if re.fullmatch(r"source-[0-9]{2}\.src", entry.name)
    )
    assert packed_names
    for name in packed_names:
        container = filesystem.read_file(name)
        header = COLD_SOURCE_HEADER.unpack_from(container)
        assert header[2] == COLD_SOURCE_CODEC_STORED
        assert header[4] == header[5]
        assert container[COLD_SOURCE_HEADER_BYTES:] == _unpack_cold_source(
            container
        )
    width = max(2, len(str(len(packed_names))))
    for number, name in enumerate(packed_names, start=1):
        marker = (
            "[akashic boot] framework source "
            f"{number:0{width}d}/{len(packed_names):0{width}d}"
        )
        assert autoexec.count(marker) == 1
        assert autoexec.index(marker) < autoexec.index(
            f"_BOOT-COLD-SOURCE {name}"
        )
    desktop_milestones = (
        autoexec.index("[akashic boot] framework ready"),
        autoexec.index("[akashic boot] configuring Desk"),
        autoexec.index("[akashic boot] app descriptors ready"),
        autoexec.index("[akashic boot] entering Desk"),
        autoexec.index("APT1-DESK-RUN"),
    )
    assert desktop_milestones == tuple(sorted(desktop_milestones))
    linked_source = b"".join(
        _unpack_cold_source(filesystem.read_file(name))
        for name in packed_names
    ).decode("utf-8")
    assert "PROVIDED akashic-tui-desk-apt1" in linked_source
    assert "PROVIDED akashic-tui-screen-backend-apt1" in linked_source
    assert "PROVIDED rich-terminal.f" not in linked_source


def _pinned_ext4_tools() -> Path:
    """The pinned e2fsprogs a system volume is built with; skips without."""
    value = os.environ.get("AKASHIC_E2FSPROGS_TOOL_DIR")
    if not value:
        pytest.skip("set AKASHIC_E2FSPROGS_TOOL_DIR to build a system volume")
    return Path(value).resolve()


def _system_volume_files(
    image: Path, modules: tuple[str, ...], tool_dir: Path, scratch: Path
) -> dict[str, bytes]:
    """Each module's bytes as the volume holds them, read back by debugfs."""
    scratch.mkdir()
    script = scratch / "dump.debugfs"
    script.write_text(
        "".join(
            f"dump /{module} {scratch / f'file-{index}'}\n"
            for index, module in enumerate(modules)
        )
    )
    environment = {"LC_ALL": "C", "TZ": "UTC", "PATH": f"{tool_dir}:/usr/bin:/bin"}
    dumped = subprocess.run(
        [str(tool_dir / "debugfs"), "-f", str(script), str(image)],
        env=environment, text=True, capture_output=True, check=False,
    )
    assert dumped.returncode == 0, dumped.stderr
    checked = subprocess.run(
        [str(tool_dir / "e2fsck"), "-f", "-n", str(image)],
        env=environment, text=True, capture_output=True, check=False,
    )
    assert checked.returncode == 0, checked.stdout + checked.stderr
    return {
        module: (scratch / f"file-{index}").read_bytes()
        for index, module in enumerate(modules)
    }


def test_system_volume_geometry_follows_its_content() -> None:
    geometry = akashic_tui.system_volume_geometry
    journal = 4 << 20
    mib = 1 << 20

    for block in (1024, 2048, 4096):
        group = 8 * block * block
        table = group // 16384 * 256
        # A group's inodes are the profile's for a full group, which the
        # driver's admission requires, and there are at least two groups:
        # the second holds the journal check's witness.
        size, groups, inodes = geometry((1,), 0, block)
        assert (groups, inodes) == (2, 2 * (group // 16384))
        # The volume reaches into its second group, past that group's table.
        assert group + table < size <= 2 * group
        assert size % mib == 0

    # 1 KiB blocks: 8 MiB groups with 512 inodes and a 128 KiB table each.
    # Files round up to whole blocks and each directory takes one; the
    # journal and an eighth come on top, then the groups' inode tables.
    sizes = (1024, 1025, 12 * mib)
    content = (1 + 2 + 12 * mib // 1024 + 3) * 1024 + journal
    needed = content + content // 8
    size, groups, inodes = geometry(sizes, 3, 1024)
    assert groups == -(-needed // (8 * mib - 128 * 1024)) == 3
    assert inodes == 3 * 512
    assert size == -(-(needed + 3 * 128 * 1024) // mib) * mib == 19 * mib
    # Every file needs an inode, so many small files add groups.
    size, groups, inodes = geometry((0,) * 2000, 0, 1024)
    assert groups == -(-(2000 + 16) // 512) == 4
    assert inodes == 2048
    assert 3 * 8 * mib < size <= 4 * 8 * mib


def test_system_volume_autoexec_mounts_then_keeps_the_profile_requires() -> None:
    autoexec = (
        "\\ a comment\n"
        "ENTER-USERLAND\n"
        "REQUIRE one.f\n"
        "REQUIRE two.f\n"
        "REQUIRE local_testing/fixture.f\n"
        ": run  ( -- ) ;\n"
    )
    entry = akashic_tui.SYSTEM_VOLUME_BOOT_ENTRY
    chunk = COLD_SOURCE_CHUNK_TEMPLATE.format(index=0)
    packed = _linked_autoexec(
        autoexec,
        (chunk,),
        ("one.f", "two.f"),
        cold_source_codec=COLD_SOURCE_CODEC_STORED,
        system_volume=True,
    )
    order = [
        packed.index(piece)
        for piece in (
            "ENTER-USERLAND\n",
            f"REQUIRE {COLD_SOURCE_LOADER_PATH}\n",
            f"_BOOT-COLD-SOURCE {chunk}\n",
            f": {entry}\n",
            "SYSVOL-MOUNT ?DUP IF\n",
            "SYSVOL-SOURCE MODULE-SOURCE! ;\n",
            f"\n{entry}\n",
            "REQUIRE one.f\n",
            "REQUIRE two.f\n",
            "REQUIRE local_testing/fixture.f\n",
        )
    ]
    assert order == sorted(order)
    assert packed.count("REQUIRE one.f\n") == packed.count("REQUIRE two.f\n") == 1
    assert "SYSTEM VOLUME FAIL mount ior=" in packed
    assert "SYSTEM VOLUME FAIL arena ior=" in packed
    assert f"{akashic_tui.SYSTEM_VOLUME_ARENA_BYTES} A-XMEM ARENA-NEW" in packed

    # A profile that is not linked has no chunks.  The mounting module is a
    # file on the boot volume, and the autoexec is otherwise as written.
    plain = _linked_autoexec(
        autoexec, (), ("one.f", "two.f"), system_volume=True
    )
    lines = plain.splitlines()
    mounted = lines.index(entry)
    assert lines[:2] == ["\\ a comment", "ENTER-USERLAND"]
    assert lines[2] == f"REQUIRE {akashic_tui.SYSTEM_VOLUME_MODULE}"
    assert lines[mounted + 1 :] == autoexec.splitlines()[2:]
    assert COLD_SOURCE_LOADER_PATH not in plain

    with pytest.raises(RuntimeError, match="no linked REQUIRE"):
        _linked_autoexec(
            "ENTER-USERLAND\nREQUIRE local_testing/fixture.f\n",
            (),
            ("one.f",),
            system_volume=True,
        )


def test_desktop_apt1_system_volume_build_moves_the_modules_to_ext4(
    tmp_path: Path,
) -> None:
    tool_dir = _pinned_ext4_tools()
    profile = PROFILES["desktop-apt1"]
    modules = dependency_order((MP64FS_VFS_PLATFORM_MODULE, *profile.roots))
    boot_modules = dependency_order((akashic_tui.SYSTEM_VOLUME_MODULE,))
    assert len(boot_modules) < 30 < len(modules)
    # The later roots the boot's modules declare: Desk's account part and
    # Streams' Bluesky destination, which load the first time they are
    # used, and what they need beyond the boot's modules.
    declared = akashic_tui.later_roots((MP64FS_VFS_PLATFORM_MODULE, *profile.roots))
    assert declared == (
        "tui/applets/desk/desk-account.f",
        "tui/applets/streams/post-destination.f",
        "tui/applets/streams/site-publish.f",
    )
    later = tuple(
        module
        for module in dependency_order(
            (MP64FS_VFS_PLATFORM_MODULE, *profile.roots, *declared)
        )
        if module not in set(modules)
    )
    assert "tui/applets/desk/desk-account.f" in later
    assert "atproto/account.f" in later
    assert "tui/applets/streams/post-destination.f" in later
    assert "atproto/xrpc-exchange.f" in later

    target = tmp_path / "akashic-desktop-apt1.img"
    image = build_image("desktop-apt1", target, system_volume=True)
    system = akashic_tui.system_image_path(image)
    assert system == tmp_path / "akashic-desktop-apt1-system.img"
    assert akashic_tui._system_image_for(image) == system

    # The boot volume: the system modules, and in chunks only what mounts
    # the system volume.
    filesystem = MP64FS(bytearray(image.read_bytes()))
    assert filesystem.read_file(MEGAPAD_RICH_TERMINAL_MODULE)
    packed_names = sorted(
        entry.name
        for entry in filesystem.list_files()
        if re.fullmatch(r"source-[0-9]{2}\.src", entry.name)
    )
    linked_source = b"".join(
        _unpack_cold_source(filesystem.read_file(name)) for name in packed_names
    ).decode("utf-8")
    assert "PROVIDED akashic-system-volume" in linked_source
    assert "PROVIDED akashic-vfs-ext4" in linked_source
    assert "PROVIDED akashic-tui-desk-apt1" not in linked_source
    assert "PROVIDED akashic-tui-screen-backend-apt1" not in linked_source
    boot_entries = sorted(
        entry.name
        for entry in filesystem.list_files()
        if entry.name not in packed_names
    )

    # autoexec.f: the driver's chunks, the mount, then the profile's own
    # REQUIREs, which KDOS now resolves on the system volume.
    autoexec = filesystem.read_file("autoexec.f").decode("utf-8")
    width = max(2, len(str(len(packed_names))))
    milestones = [
        autoexec.index("[akashic boot] system modules ready"),
        autoexec.index("[akashic boot] checked source loader ready"),
        *(
            autoexec.index(
                "[akashic boot] volume driver source "
                f"{number:0{width}d}/{len(packed_names):0{width}d}"
            )
            for number in range(1, len(packed_names) + 1)
        ),
        autoexec.index(f"_BOOT-COLD-SOURCE {packed_names[-1]}"),
        autoexec.index("[akashic boot] volume driver ready"),
        autoexec.index(f"\n{akashic_tui.SYSTEM_VOLUME_BOOT_ENTRY}\n"),
        autoexec.index("[akashic boot] system volume mounted"),
        autoexec.index(f"REQUIRE {MP64FS_VFS_PLATFORM_MODULE}\n"),
        *(autoexec.index(f"REQUIRE {root}\n") for root in profile.roots),
        autoexec.index("[akashic boot] framework ready"),
        autoexec.index("[akashic boot] app descriptors ready"),
        autoexec.index("[akashic boot] entering Desk"),
        autoexec.index("APT1-DESK-RUN"),
    ]
    assert milestones == sorted(milestones)
    assert "[akashic boot] framework source" not in autoexec
    assert autoexec.count("[akashic boot] framework ready") == 1
    # The boot loads none of the later roots' modules, which their
    # components name for themselves.
    assert all(f"REQUIRE {module}\n" not in autoexec for module in later)

    # The system volume: every module of the closure and of the later
    # roots, byte for byte, at its module path, and a size that follows
    # from them.
    held = _system_volume_files(
        system, modules + later, tool_dir, tmp_path / "dump"
    )
    for module in modules + later:
        assert held[module] == (SOURCE_ROOT / module).read_bytes(), module
    assert system.stat().st_size == akashic_tui.system_volume_geometry(
        tuple(
            (SOURCE_ROOT / module).stat().st_size for module in modules + later
        ),
        len(akashic_tui._directories(set(modules + later))),
        akashic_tui.SYSTEM_VOLUME_BLOCK_BYTES,
    )[0]

    # The same modules give the same volume.
    again = build_image(
        "desktop-apt1", tmp_path / "again" / "desktop.img", system_volume=True
    )
    assert akashic_tui.system_image_path(again).read_bytes() == system.read_bytes()

    # A launch attaches it as the third storage unit, after the settings
    # disk, on either kind of machine.
    settings = akashic_tui.settings_image_path(image)
    for backend in ("emulator", "simulator"):
        command = _session_server_command(
            "desktop-apt1", image, socket_path="/tmp/desktop-apt1.sock",
            cols=100, rows=32, backend=backend,
        )
        storage = command.index("--storage")
        assert command[storage : storage + 6] == [
            "--storage", str(image),
            "--settings-storage", str(settings),
            "--system-storage", str(system),
        ]

    # A build without the option takes the volume away again.
    build_image("desktop-apt1", target)
    assert not system.exists()
    assert akashic_tui._system_image_for(image) is None
    command = _session_server_command(
        "desktop-apt1", image, socket_path="/tmp/desktop-apt1.sock",
        cols=100, rows=32,
    )
    assert "--system-storage" not in command
    rebuilt = MP64FS(bytearray(image.read_bytes()))
    assert b"SYSVOL-MOUNT" not in rebuilt.read_file("autoexec.f")
    assert b"[akashic boot] framework source 01/" in rebuilt.read_file("autoexec.f")
    # Its chunks apart, the boot volume held the same entries either way,
    # and with the option the Desktop's sample documents beside them.
    chunks = [
        entry.name
        for entry in rebuilt.list_files()
        if re.fullmatch(r"source-[0-9]{2}\.src", entry.name)
    ]
    assert len(chunks) > len(packed_names)
    assert boot_entries == sorted(
        [entry.name for entry in rebuilt.list_files() if entry.name not in chunks]
        + list(sample_documents.SAMPLES)
    )


def _user_documents(image: Path, tool_dir: Path) -> list[str]:
    """The names the user volume's documents folder holds, as debugfs
    lists them."""
    environment = {"LC_ALL": "C", "TZ": "UTC", "PATH": f"{tool_dir}:/usr/bin:/bin"}
    folder = akashic_tui.USER_VOLUME_DOCUMENTS[1]
    listed = subprocess.run(
        [str(tool_dir / "debugfs"), "-R", f"ls -p {folder}", str(image)],
        env=environment, text=True, capture_output=True, check=False,
    )
    assert listed.returncode == 0, listed.stderr
    # Each line is /inode/mode/uid/gid/name/size/.
    names = [line.split("/")[5] for line in listed.stdout.splitlines()
             if line.startswith("/")]
    assert names, listed.stderr
    return [name for name in names if name not in (".", "..")]


def test_the_list_file_explorer_opens_on_scrolls_by_its_own_documents(
    tmp_path: Path,
) -> None:
    """The physical journey turns the wheel one detent over File Explorer's
    detail table.  The list File Explorer opens on must then hold a detent
    more than the table shows, with the journey's pointer file shown before
    and after the turn.  A linked Desktop's source chunks supply those rows
    in its root.  A Desktop built with the system volume keeps few chunks
    there, and one built with the user volume opens on its documents place,
    so both carry the sample documents, and the files each list is built
    with meet the step by themselves: chunks apart, and with a detent to
    spare on either side for the files Desk and its applets create as they
    start.
    """

    from rich_terminal_desktop_acceptance import (
        POINTER_LIST_FILE,
        POINTER_WHEEL_ROWS,
    )

    tool_dir = _pinned_ext4_tools()
    documents = sample_documents.SAMPLES
    rows = sample_documents.DESKTOP_TABLE_ROWS
    spare = POINTER_WHEEL_ROWS

    def build(profile: str, where: str, **options) -> tuple[Path, list]:
        image = build_image(profile, tmp_path / where / "akashic.img", **options)
        return image, MP64FS(bytearray(image.read_bytes())).list_files()

    def holds_the_step(names) -> None:
        # File Explorer lists a folder by name, ignoring case.
        listing = sorted(names, key=str.lower)
        assert len(listing) >= rows + POINTER_WHEEL_ROWS + spare
        place = listing.index(POINTER_LIST_FILE)
        assert POINTER_WHEEL_ROWS + spare <= place <= rows - 1 - spare
        assert set(documents) <= set(listing)

    # With the system volume, the boot volume's root without its chunks.
    _image, entries = build("desktop-apt1", "volume", system_volume=True)
    holds_the_step(
        entry.name
        for entry in entries
        if entry.parent == PARENT_ROOT
        and not re.fullmatch(r"source-[0-9]{2}\.src", entry.name)
    )

    # With the user volume, the documents place.  It holds every sample, the
    # large one included, while the boot volume holds none of them.
    image, entries = build("desktop-apt1", "user", user_volume=True)
    held = _user_documents(akashic_tui.user_image_path(image), tool_dir)
    holds_the_step(held)
    assert set(akashic_tui.SAMPLE_FILES) <= set(held)
    assert not (set(akashic_tui.SAMPLE_FILES) | set(documents)) & {
        entry.name for entry in entries
    }

    # The documents are text a person wrote: short, plain, and named as
    # files are.  None repeats a name the journeys give a file of their own.
    for name, content in documents.items():
        assert re.fullmatch(r"[a-z]+(-[a-z]+)*\.(md|txt)", name), name
        text = content.decode("ascii")
        assert text.endswith("\n") and 0 < len(content) <= 512, name
        assert max(map(len, text.splitlines())) <= 72, name
    assert not set(documents) & {
        "notes.txt", "renamed.txt", "large-copy.txt", "smoke.txt", "journey.txt",
    }

    # A linked Desktop carries none of them: its chunks make its root long,
    # and its boot volume's directory keeps the room it had.
    _image, entries = build("desktop-apt1", "linked")
    linked = {entry.name for entry in entries}
    assert POINTER_LIST_FILE in linked and not set(documents) & linked

    # Desk with File Explorer alone carries none in any form: its checks find
    # their rows in the first view of a short list.
    for where, options in (("alone", {}), ("alone-volume", {"system_volume": True})):
        _image, entries = build("desktop-apt1-fexp", where, **options)
        alone = {entry.name for entry in entries}
        assert POINTER_LIST_FILE in alone and not set(documents) & alone
    image, _entries = build("desktop-apt1-fexp", "alone-user", user_volume=True)
    alone = set(_user_documents(akashic_tui.user_image_path(image), tool_dir))
    assert POINTER_LIST_FILE in alone and not set(documents) & alone


def test_a_user_volume_build_puts_samples_in_documents_and_shipped_files_on_the_origin(
    tmp_path: Path,
) -> None:
    """A profile's own samples go where the image's samples go: the picture
    of the damaged-picture check stands in the boot volume's root of a build
    without the user volume and in the documents place of one with it.  A
    profile's initial files are files it ships for its own code to read:
    with both volumes the system volume is the origin, and they stand there,
    at their paths, where the Streams check reads its feeds through its
    origin, and nowhere on the boot volume.  A module it ships, such as the
    recorded feed's binding, stands there in its token form.  So do the data
    files of the modules in its closure, the global root set among them."""

    tool_dir = _pinned_ext4_tools()
    picture = akashic_tui.SAMPLE_DAMAGED_NAME
    image = build_image("desktop-apt1-damaged", tmp_path / "boot" / "akashic.img")
    assert picture in {
        entry.name for entry in MP64FS(bytearray(image.read_bytes())).list_files()
    }
    image = build_image(
        "desktop-apt1-damaged", tmp_path / "user" / "akashic.img", user_volume=True
    )
    assert picture not in {
        entry.name for entry in MP64FS(bytearray(image.read_bytes())).list_files()
    }
    assert picture in _user_documents(akashic_tui.user_image_path(image), tool_dir)

    shipped = PROFILES["desktop-apt1-streams"].initial_files
    data = tuple((path, content) for path, content in shipped
                 if not path.endswith(".f"))
    modules = tuple(path for path, _ in shipped if path.endswith(".f"))
    assert data and modules
    image = build_image(
        "desktop-apt1-streams", tmp_path / "both" / "akashic.img",
        system_volume=True, user_volume=True,
    )
    boot = MP64FS(bytearray(image.read_bytes()))
    boot_names = {entry.name for entry in boot.list_files()}
    for path, _ in shipped:
        assert PurePosixPath(path).name not in boot_names
    assert PurePosixPath(WEB_ROOTS_BUNDLE).name not in boot_names
    held = _system_volume_files(
        akashic_tui.system_image_path(image),
        (*(path for path, _ in shipped), WEB_ROOTS_BUNDLE),
        tool_dir, tmp_path / "dump",
    )
    for path, content in data:
        assert held[path] == content
    for path in modules:
        assert held[path]
    # The data file of a module in the closure stands there too: Desk reads
    # the global root set from its origin.
    assert held[WEB_ROOTS_BUNDLE] == (SOURCE_ROOT / WEB_ROOTS_BUNDLE).read_bytes()


def test_desktop_apt1_requires_nest_within_the_loader_depth() -> None:
    """Plain files load as their REQUIRE lines nest, and KDOS keeps a fixed
    number of loader frames.  Linked chunks never nested, so only a
    system-volume boot meets the limit."""
    limit = int(
        re.search(
            r"^(\d+) CONSTANT _LD-MAXLVL$",
            (MEGAPAD_ROOT / "kdos.f").read_text(encoding="utf-8"),
            re.MULTILINE,
        ).group(1)
    )
    profile = PROFILES["desktop-apt1"]
    loaded = set(dependency_order((akashic_tui.SYSTEM_VOLUME_MODULE,)))
    deepest = 0

    def load(module: str, depth: int) -> None:
        nonlocal deepest
        if module in loaded:
            return
        loaded.add(module)
        deepest = max(deepest, depth)
        text = (SOURCE_ROOT / module).read_text(encoding="utf-8")
        for marker in dependency_markers(text, module):
            load(marker.normalized, depth + 1)

    # autoexec.f is itself a load, and its REQUIREs nest inside it.
    for root in (MP64FS_VFS_PLATFORM_MODULE, *profile.roots):
        load(root, 2)
    assert 2 < deepest <= limit


def test_system_volume_build_asks_for_its_tools_first(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    # Without the pinned tools named, a build takes this computer's own
    # e2fsprogs, and one that finds none is refused.
    import toolchain.image.build as image_build

    monkeypatch.delenv("AKASHIC_E2FSPROGS_TOOL_DIR", raising=False)
    monkeypatch.setenv("PATH", str(tmp_path / "no-tools"))
    monkeypatch.setattr(image_build, "HOST_TOOL_FOLDERS", ())
    target = tmp_path / "desktop.img"
    with pytest.raises(RuntimeError, match="needs e2fsprogs 1.47.0 or later"):
        build_image("desktop-apt1", target, system_volume=True)
    # Nothing was written: no boot image waits for a volume that is absent.
    assert not target.exists()
    assert not akashic_tui.system_image_path(target).exists()


def test_system_volume_serves_a_profile_that_is_not_linked(
    tmp_path: Path,
) -> None:
    tool_dir = _pinned_ext4_tools()
    profile = PROFILES["agent-widgets"]
    assert not profile.linked
    modules = dependency_closure(profile.roots)
    boot_modules = dependency_closure((akashic_tui.SYSTEM_VOLUME_MODULE,))

    image = build_image(
        "agent-widgets", tmp_path / "agent-widgets.img", system_volume=True
    )
    filesystem = MP64FS(bytearray(image.read_bytes()))
    # The boot volume holds the mounting module's closure as plain files.
    for module in boot_modules:
        parent, _, name = module.rpartition("/")
        assert filesystem.read_file(
            name, parent=filesystem.resolve_path("/" + parent)
        ) == (SOURCE_ROOT / module).read_bytes(), module
    assert not any(
        entry.name == "prompt.f" for entry in filesystem.list_files()
    )
    lines = filesystem.read_file("autoexec.f").decode("utf-8").splitlines()
    entry = lines.index(akashic_tui.SYSTEM_VOLUME_BOOT_ENTRY)
    assert lines.index("ENTER-USERLAND") < lines.index(
        f"REQUIRE {akashic_tui.SYSTEM_VOLUME_MODULE}"
    ) < entry < lines.index("REQUIRE tui/widgets/prompt.f")

    held = _system_volume_files(
        akashic_tui.system_image_path(image), tuple(sorted(modules)),
        tool_dir, tmp_path / "dump",
    )
    for module in modules:
        assert held[module] == (SOURCE_ROOT / module).read_bytes(), module


def test_rich_terminal_consumers_select_boot_module_not_source_dependency() -> None:
    profile = PROFILES["desktop-apt1"]
    closure = dependency_order(profile.roots)

    assert _requires_megapad_rich_terminal(closure)
    assert MEGAPAD_RICH_TERMINAL_MODULE not in closure
    assert "tui/rich-terminal/screen-adapter-apt1.f" in (
        MEGAPAD_RICH_TERMINAL_CONSUMERS
    )
    for retired in (
        "tui/rich-terminal/uidl-projector.f",
        "tui/rich-terminal/uidl-driver.f",
        "tui/rich-terminal/screen-plane.f",
    ):
        assert retired not in MEGAPAD_RICH_TERMINAL_CONSUMERS
    assert MEGAPAD_RICH_TERMINAL_CONSUMERS <= set(closure)
    for module in MEGAPAD_RICH_TERMINAL_CONSUMERS:
        source = (SOURCE_ROOT / module).read_text(encoding="utf-8")
        assert not re.search(
            r"^\s*REQUIRE\s+\S*rich-terminal\.f\s*$",
            source,
            re.MULTILINE,
        )


def test_desktop_apt1_server_command_transfers_the_host_policy() -> None:
    baseline = PROFILES["desktop"]
    profile = PROFILES["desktop-apt1"]
    assert _rich_terminal_server_arguments(baseline) == []
    server_arguments = _rich_terminal_server_arguments(profile)
    assert server_arguments[0] == "--rich-terminal-policy"
    assert json.loads(server_arguments[1]) == (
        profile.rich_terminal.host_policy.to_dict()
    )
    command = _session_server_command(
        "desktop-apt1",
        Path("desktop-apt1.img"),
        socket_path="/tmp/desktop-apt1.sock",
        cols=100,
        rows=32,
    )
    assert command[-len(server_arguments) :] == server_arguments


def test_desktop_apt1_collection_controls_follow_canonical_abi_density() -> None:
    assert DESKTOP_APT1_COLLECTION_TABSET_FIXED_BYTES == 80
    assert DESKTOP_APT1_COLLECTION_TAB_MIN_BYTES == 48
    assert desktop_apt1_collection_control_capacity(0) == 0
    assert desktop_apt1_collection_control_capacity(72) == 0
    assert desktop_apt1_collection_control_capacity(80) == 1
    assert desktop_apt1_collection_control_capacity(120) == 1
    assert desktop_apt1_collection_control_capacity(128) == 2
    assert desktop_apt1_collection_control_capacity(176) == 3
    assert desktop_apt1_collection_control_capacity(0x100000000) == 0
    with pytest.raises(TypeError, match="must be an integer"):
        desktop_apt1_collection_control_capacity(True)


def test_rich_terminal_launchers_carry_explicit_retained_policy() -> None:
    profile = PROFILES["desktop-apt1"]
    assert profile.rich_terminal is not None
    rich = profile.rich_terminal
    host = rich.host_policy
    retained = rich.retained_policy
    assert retained is not None
    assert host.max_cols == DESKTOP_APT1_MAX_COLS == 400
    assert host.max_rows == DESKTOP_APT1_MAX_ROWS == 200
    assert DESKTOP_APT1_MAX_CELLS == (
        DESKTOP_APT1_MAX_COLS * DESKTOP_APT1_MAX_ROWS
    )
    assert DESKTOP_APT1_UIDL_BINDINGS == 32
    assert DESKTOP_APT1_UIDL_RECORDS == 256
    assert DESKTOP_APT1_UIDL_TEXT_BYTES == 12_288
    assert DESKTOP_APT1_UIDL_AGGREGATE_RECORDS == (
        DESKTOP_APT1_UIDL_BINDINGS * DESKTOP_APT1_UIDL_RECORDS
    )
    assert DESKTOP_APT1_UIDL_AGGREGATE_TEXT_BYTES == (
        DESKTOP_APT1_UIDL_BINDINGS * DESKTOP_APT1_UIDL_TEXT_BYTES
    )
    assert (
        DESKTOP_APT1_COLLECTION_NATIVE_BYTES
        == DESKTOP_APT1_UIDL_AGGREGATE_TEXT_BYTES
        == rich.guest_collection_native_bytes
    )
    assert DESKTOP_APT1_FIELD_HEADER_BYTES == 224
    assert DESKTOP_APT1_FIELD_CHOICE_HEADER_BYTES == 24
    assert DESKTOP_APT1_FIELD_NATIVE_BYTES == rich.guest_field_native_bytes == 393_216
    assert DESKTOP_APT1_MAX_FIELDS == (
        DESKTOP_APT1_FIELD_NATIVE_BYTES // DESKTOP_APT1_FIELD_HEADER_BYTES
    ) == 1_755
    assert DESKTOP_APT1_FIELD_CHOICES == 16_384
    assert DESKTOP_APT1_STATUS_FIELD_HEADER_BYTES == 72
    assert DESKTOP_APT1_STATUS_FIELD_NATIVE_BYTES == (
        DESKTOP_APT1_UIDL_AGGREGATE_TEXT_BYTES
    ) == rich.guest_status_field_native_bytes
    assert DESKTOP_APT1_MAX_STATUS_FIELDS == (
        DESKTOP_APT1_STATUS_FIELD_NATIVE_BYTES // DESKTOP_APT1_STATUS_FIELD_HEADER_BYTES
    ) == 5_461
    assert DESKTOP_APT1_STATUS_FIELD_PAYLOAD_FIXED_BYTES == 96
    assert DESKTOP_APT1_STATUS_FIELD_FRAME_FIXED_BYTES == 136
    assert DESKTOP_APT1_MAX_STATUS_FIELD_PAYLOAD_BYTES == (
        DESKTOP_APT1_STATUS_FIELD_PAYLOAD_FIXED_BYTES + DESKTOP_APT1_STATUS_FIELD_NATIVE_BYTES
    ) == 393_312
    assert DESKTOP_APT1_STATUS_FIELD_WIRE_BYTES == (
        DESKTOP_APT1_STATUS_FIELD_FRAME_FIXED_BYTES * DESKTOP_APT1_MAX_STATUS_FIELDS
        + DESKTOP_APT1_STATUS_FIELD_NATIVE_BYTES
    ) == 1_135_912
    assert DESKTOP_APT1_DATA_GRAPHICS_HEADER_BYTES == 112
    assert DESKTOP_APT1_DATA_GRAPHICS_STATUS_RECORD_BYTES == 128
    assert (
        DESKTOP_APT1_DATA_GRAPHICS_NATIVE_BYTES
        == DESKTOP_APT1_UIDL_AGGREGATE_RECORDS
        * DESKTOP_APT1_DATA_GRAPHICS_HEADER_BYTES
        == rich.guest_data_graphics_native_bytes
    )
    assert DESKTOP_APT1_DATA_GRAPHICS_DESCRIPTORS == min(
        DESKTOP_APT1_DATA_GRAPHICS_NATIVE_BYTES
        // DESKTOP_APT1_DATA_GRAPHICS_HEADER_BYTES,
        DESKTOP_APT1_UIDL_AGGREGATE_RECORDS,
    )
    assert DESKTOP_APT1_MAX_INSTRUMENTS == (
        DESKTOP_APT1_DATA_GRAPHICS_NATIVE_BYTES
        // DESKTOP_APT1_DATA_GRAPHICS_STATUS_RECORD_BYTES
    )
    assert DESKTOP_APT1_INSTRUMENT_REGIONS == min(
        DESKTOP_APT1_DATA_GRAPHICS_DESCRIPTORS,
        DESKTOP_APT1_MAX_INSTRUMENTS,
    )
    assert DESKTOP_APT1_MAX_REGIONS == (
        1 + DESKTOP_APT1_INSTRUMENT_REGIONS
    )
    assert DESKTOP_APT1_COLLECTION_CONTROLS == (
        1
        + (
            DESKTOP_APT1_COLLECTION_NATIVE_BYTES
            - DESKTOP_APT1_COLLECTION_TABSET_FIXED_BYTES
        )
        // DESKTOP_APT1_COLLECTION_TAB_MIN_BYTES
    )
    assert DESKTOP_APT1_CONTENT_ITEMS == (
        DESKTOP_APT1_COLLECTION_NATIVE_BYTES
        // DESKTOP_APT1_COLLECTION_ITEM_HEADER_BYTES
        + DESKTOP_APT1_FIELD_CHOICES
    )
    assert DESKTOP_APT1_MAX_CONTROLS == (
        DESKTOP_APT1_UIDL_AGGREGATE_RECORDS
        + DESKTOP_APT1_COLLECTION_CONTROLS
        + DESKTOP_APT1_MAX_FIELDS
    )
    assert DESKTOP_APT1_MAX_OBJECTS == (
        DESKTOP_APT1_MAX_CELLS
        + DESKTOP_APT1_MAX_CONTROLS
        + DESKTOP_APT1_CONTENT_ITEMS
        + DESKTOP_APT1_MAX_INSTRUMENTS
        + DESKTOP_APT1_MAX_STATUS_FIELDS
    )
    assert DESKTOP_APT1_MAX_OPERATIONS == (
        DESKTOP_APT1_MAX_CELLS
        + DESKTOP_APT1_MAX_CONTROLS
        + DESKTOP_APT1_MAX_INSTRUMENTS
        + DESKTOP_APT1_MAX_STATUS_FIELDS
        + DESKTOP_APT1_MAX_REGIONS
        + DESKTOP_APT1_SERIES_OPERATIONS
    )
    assert DESKTOP_APT1_MAX_GLYPH_RUN_BYTES == 4 * DESKTOP_APT1_MAX_COLS
    assert DESKTOP_APT1_INSTRUMENT_FORMATTED_BYTES == (
        DESKTOP_APT1_MAX_GLYPH_RUN_BYTES
        * DESKTOP_APT1_MAX_INSTRUMENTS
    )
    assert DESKTOP_APT1_TOTAL_UTF8_BYTES == (
        4 * DESKTOP_APT1_MAX_CELLS
        + DESKTOP_APT1_UIDL_AGGREGATE_TEXT_BYTES
        + DESKTOP_APT1_COLLECTION_NATIVE_BYTES
        + DESKTOP_APT1_INSTRUMENT_FORMATTED_BYTES
        + DESKTOP_APT1_STATUS_FIELD_NATIVE_BYTES
        + DESKTOP_APT1_FIELD_NATIVE_BYTES
    )
    assert DESKTOP_APT1_MAX_ROW_PAYLOAD_BYTES == (
        12 + 8 * DESKTOP_APT1_MAX_COLS
    )
    assert DESKTOP_APT1_CONTROL_PAYLOAD_FIXED_BYTES == (
        DESKTOP_APT1_CONTROL_FRAME_FIXED_BYTES
        - DESKTOP_APT1_FRAME_HEADER_BYTES
    )
    assert DESKTOP_APT1_MAX_COLLECTION_PAYLOAD_BYTES == (
        DESKTOP_APT1_CONTROL_PAYLOAD_FIXED_BYTES
        + max(
            DESKTOP_APT1_UIDL_TEXT_BYTES,
            DESKTOP_APT1_COLLECTION_NATIVE_BYTES,
            DESKTOP_APT1_FIELD_NATIVE_BYTES,
        )
    )
    assert DESKTOP_APT1_READOUT_PAYLOAD_FIXED_BYTES == 104
    assert DESKTOP_APT1_MAX_INSTRUMENT_PAYLOAD_BYTES == (
        DESKTOP_APT1_READOUT_PAYLOAD_FIXED_BYTES
        + DESKTOP_APT1_DATA_GRAPHICS_NATIVE_BYTES
    )
    assert rich.guest_tx_bytes == DESKTOP_APT1_GUEST_TX_BYTES
    assert DESKTOP_APT1_MAX_PAYLOAD_BYTES == max(
        DESKTOP_APT1_MAX_ROW_PAYLOAD_BYTES,
        DESKTOP_APT1_MAX_COLLECTION_PAYLOAD_BYTES,
        DESKTOP_APT1_MAX_INSTRUMENT_PAYLOAD_BYTES,
        DESKTOP_APT1_MAX_STATUS_FIELD_PAYLOAD_BYTES,
    )
    assert DESKTOP_APT1_MAX_COLLECTION_CONTENT_BYTES == (
        DESKTOP_APT1_COLLECTION_NATIVE_BYTES
    )
    assert DESKTOP_APT1_GUEST_TX_BYTES == (
        DESKTOP_APT1_FRAME_HEADER_BYTES + DESKTOP_APT1_MAX_PAYLOAD_BYTES
    )
    assert DESKTOP_APT1_CONTROL_VARIABLE_BYTES == (
        DESKTOP_APT1_UIDL_AGGREGATE_TEXT_BYTES
        + DESKTOP_APT1_COLLECTION_NATIVE_BYTES
        + DESKTOP_APT1_FIELD_NATIVE_BYTES
    )
    assert DESKTOP_APT1_INSTRUMENT_FRAME_FIXED_BYTES == 152
    assert DESKTOP_APT1_INSTRUMENT_WIRE_BYTES == (
        DESKTOP_APT1_INSTRUMENT_FRAME_FIXED_BYTES
        * DESKTOP_APT1_MAX_INSTRUMENTS
        + DESKTOP_APT1_DATA_GRAPHICS_NATIVE_BYTES
    )
    assert DESKTOP_APT1_REGION_FRAME_BYTES == 104
    assert DESKTOP_APT1_REGION_WIRE_BYTES == (
        DESKTOP_APT1_REGION_FRAME_BYTES * DESKTOP_APT1_MAX_REGIONS
    )
    assert DESKTOP_APT1_HIDDEN_START_BYTES == (
        160
        + DESKTOP_APT1_REGION_WIRE_BYTES
        + 124 * DESKTOP_APT1_MAX_CELLS
        + DESKTOP_APT1_CONTROL_FRAME_FIXED_BYTES
        * DESKTOP_APT1_MAX_CONTROLS
        + DESKTOP_APT1_CONTROL_VARIABLE_BYTES
        + DESKTOP_APT1_INSTRUMENT_WIRE_BYTES
        + DESKTOP_APT1_STATUS_FIELD_WIRE_BYTES
        + DESKTOP_APT1_SERIES_WIRE_BYTES
    )
    assert DESKTOP_APT1_MAX_COUPLED_TRANSACTION_BYTES == (
        DESKTOP_APT1_HIDDEN_START_BYTES
        + 56
        + DESKTOP_APT1_MAX_ROWS
        * (40 + DESKTOP_APT1_MAX_ROW_PAYLOAD_BYTES)
    )
    assert DESKTOP_APT1_MAX_CELLS == 80_000
    assert DESKTOP_APT1_UIDL_AGGREGATE_RECORDS == 8_192
    assert DESKTOP_APT1_UIDL_AGGREGATE_TEXT_BYTES == 393_216
    assert DESKTOP_APT1_COLLECTION_NATIVE_BYTES == 393_216
    assert DESKTOP_APT1_DATA_GRAPHICS_NATIVE_BYTES == 917_504
    assert DESKTOP_APT1_DATA_GRAPHICS_DESCRIPTORS == 8_192
    assert DESKTOP_APT1_MAX_INSTRUMENTS == 7_168
    assert DESKTOP_APT1_INSTRUMENT_REGIONS == 7_168
    assert DESKTOP_APT1_MAX_REGIONS == 7_169
    assert DESKTOP_APT1_COLLECTION_CONTROLS == 8_191
    assert DESKTOP_APT1_CONTENT_ITEMS == 22_528
    assert DESKTOP_APT1_MAX_CONTROLS == 18_138
    assert DESKTOP_APT1_MAX_OBJECTS == 133_295
    assert DESKTOP_APT1_MAX_OPERATIONS == 245_367
    assert DESKTOP_APT1_MAX_GLYPH_RUN_BYTES == 1_600
    assert DESKTOP_APT1_INSTRUMENT_FORMATTED_BYTES == 11_468_800
    assert DESKTOP_APT1_TOTAL_UTF8_BYTES == 13_361_664
    assert DESKTOP_APT1_MAX_ROW_PAYLOAD_BYTES == 3_212
    assert DESKTOP_APT1_CONTROL_PAYLOAD_FIXED_BYTES == 80
    assert DESKTOP_APT1_MAX_COLLECTION_PAYLOAD_BYTES == 393_296
    assert DESKTOP_APT1_MAX_INSTRUMENT_PAYLOAD_BYTES == 917_608
    assert DESKTOP_APT1_MAX_PAYLOAD_BYTES == 917_608
    assert DESKTOP_APT1_MAX_COLLECTION_CONTENT_BYTES == 393_216
    assert DESKTOP_APT1_GUEST_TX_BYTES == 917_648
    assert DESKTOP_APT1_INSTRUMENT_WIRE_BYTES == 2_007_040
    assert DESKTOP_APT1_REGION_WIRE_BYTES == 745_576
    assert DESKTOP_APT1_HIDDEN_START_BYTES == 28_276_880
    assert DESKTOP_APT1_MAX_COUPLED_TRANSACTION_BYTES == 28_927_336
    # The Desktop's terminal is this shell-free base plus the shell's quotas,
    # which test_rich_shell_composition.py checks one by one.
    assert DESKTOP_APT1_RICH_TERMINAL_BASE.retained_policy.to_dict() == {
        "features": int(
            RetainedFeature.CORE
            | RetainedFeature.INSTRUMENT
            | RetainedFeature.CONTROLS
            | RetainedFeature.CONTROL_COLLECTIONS
            | RetainedFeature.CONTROL_ITEMS
            | RetainedFeature.CONTROL_DOCUMENTS
            | RetainedFeature.GRID_CELLS
            | RetainedFeature.STATUS_FIELDS
            | RetainedFeature.FIELDS
            | RetainedFeature.DIALOGS
            | RetainedFeature.SERIES
            | RetainedFeature.VECTOR
            | RetainedFeature.RGBA_IMAGE
            | RetainedFeature.CHROME
            | RetainedFeature.LAYOUT_METRICS
        ),
        "max_owner_records": 1,
        "max_live_owners": 1,
        "max_regions": DESKTOP_APT1_MAX_REGIONS,
        # Pictures up to 4096 a side, as many bytes as one of them, and
        # chunks as long as a frame's payload after the chunk prefix.
        "max_resources": 16,
        "max_objects": DESKTOP_APT1_MAX_OBJECTS,
        "max_series": DESKTOP_APT1_MAX_SERIES,
        "max_operations_per_transaction": DESKTOP_APT1_MAX_OPERATIONS,
        "max_resource_chunk_bytes": DESKTOP_APT1_MAX_PAYLOAD_BYTES - 32,
        "max_retained_transaction_bytes": (
            DESKTOP_APT1_MAX_COUPLED_TRANSACTION_BYTES
        ),
        "total_resource_bytes": 4_096 * 4_096 * 4,
        "image_formats": 0b1111,
        "max_image_width": 4_096,
        "max_image_height": 4_096,
        # Sixteen native bytes a point, so the DATA_GRAPHICS bank bounds
        # one line's points and every line's.
        "max_path_points": DESKTOP_APT1_DATA_GRAPHICS_NATIVE_BYTES // 16,
        "max_glyph_run_bytes": DESKTOP_APT1_MAX_GLYPH_RUN_BYTES,
        "max_samples_per_append": DESKTOP_APT1_MAX_SAMPLES_PER_APPEND,
        "max_history_per_series": DESKTOP_APT1_MAX_HISTORY_PER_SERIES,
        "minimum_presentation_interval_us": 0,
        "total_sample_slots": DESKTOP_APT1_TOTAL_SAMPLE_SLOTS,
        "total_utf8_bytes": DESKTOP_APT1_TOTAL_UTF8_BYTES,
        "total_path_points": DESKTOP_APT1_DATA_GRAPHICS_NATIVE_BYTES // 16,
        "client_to_terminal_max_payload": DESKTOP_APT1_MAX_PAYLOAD_BYTES,
        "terminal_to_client_max_payload": 64,
        "base_max_transaction_bytes": (
            DESKTOP_APT1_MAX_COUPLED_TRANSACTION_BYTES
        ),
    }

    assert retained.features & (RetainedFeature.PANES | RetainedFeature.TASKBARS)
    coupled = DESKTOP_APT1_MAX_COUPLED_TRANSACTION_BYTES + DESKTOP_APT1_SHELL_WIRE_BYTES
    assert retained.max_retained_transaction_bytes == retained.base_max_transaction_bytes
    assert retained.max_retained_transaction_bytes == coupled == 29_019_472

    arguments = _rich_terminal_server_arguments(profile)
    assert arguments[2] == "--retained-terminal-policy"
    assert json.loads(arguments[3]) == retained.to_dict()
    configuration = rich.configuration(100, 32)
    publication_bytes = coupled + 4_096
    assert configuration.retained_policy == retained
    assert configuration.terminal_config.max_payload == 917_608
    assert configuration.terminal_config.max_transaction_bytes == coupled
    assert configuration.terminal_config.terminal_receive_credit == coupled
    assert configuration.terminal_config.max_feed_bytes == publication_bytes
    assert configuration.host_limits.retained_publication_bytes == (
        publication_bytes
    )
    assert configuration.host_limits.egress.high_bytes == 2 * publication_bytes
    assert configuration.host_limits.egress.low_bytes == publication_bytes


def test_desktop_series_storage_and_qualification_limits_are_independent() -> None:
    native = DESKTOP_APT1_DATA_GRAPHICS_NATIVE_BYTES
    assert native == 917_504
    assert DESKTOP_APT1_SERIES_HEADER_BYTES == 72
    assert DESKTOP_APT1_MAX_SERIES == native // 72 == 12_743
    assert DESKTOP_APT1_SERIES_MAX_CHUNKS == native // 8 == 114_688
    operations = native // 72 + native // 8
    assert DESKTOP_APT1_SERIES_OPERATIONS == operations == 127_431
    assert DESKTOP_APT1_SERIES_WIRE_BYTES == 80 * operations + native == 11_111_984

    policy = DESKTOP_APT1_RICH_TERMINAL.retained_policy
    assert policy is not None and policy.features & RetainedFeature.SERIES
    assert (policy.max_series, policy.max_samples_per_append,
            policy.max_history_per_series, policy.total_sample_slots) == (
                DESKTOP_APT1_MAX_SERIES, DESKTOP_APT1_MAX_SAMPLES_PER_APPEND,
                DESKTOP_APT1_MAX_HISTORY_PER_SERIES, DESKTOP_APT1_TOTAL_SAMPLE_SLOTS)
    assert DESKTOP_APT1_MAX_HISTORY_PER_SERIES == 32_768
    assert DESKTOP_APT1_TOTAL_SAMPLE_SLOTS == 65_536 != native // 8
    assert DESKTOP_APT1_MAX_SAMPLES_PER_APPEND == 4_096
    qualified = policy
    # The complete Sound Lab snapshot fits unchanged; history reservations
    # and the host display cadence do not derive from its current byte count.
    assert 112 + 72 + 16_000 * 8 + 144 <= native
    assert 16_000 <= qualified.max_history_per_series <= qualified.total_sample_slots
    chunks = (16_000 + qualified.max_samples_per_append - 1) // qualified.max_samples_per_append
    assert chunks == 4
    assert 40 + qualified.max_samples_per_append * 16 <= qualified.client_to_terminal_max_payload
    assert 160 + 104 + 152 + 80 * (1 + chunks) + 16_000 * 8 <= qualified.max_retained_transaction_bytes
    source = (SOURCE_ROOT / "tui/desk-apt1.f").read_text()
    # Desk sizes no engine bank for series: the engine and the screen
    # producer grow from Desk's memory source to what each frame needs.
    for retired in ("_A1D-RTAPT-SERIES-OPS", "_A1D-RTAPT-SERIES-COPY-U",
                    "_A1D-RTAPT-INSTRUMENTS"):
        assert retired not in source
    assert "_A1D-MEMORY _A1D-RTAPT-ENGINE RTAPT-MEMORY!" in source
    assert "_A1D-MEMORY _A1D-SCREEN RTHP-MEMORY!" in source
    assert "_A1D-SCREEN-FIRST-SERIES-ID _A1D-SCREEN RTHP-INIT" in source


def test_desktop_general_xmem_partition_is_explicit_and_boot_ordered() -> None:
    from akashic_tui import _with_userland_xmem_reserve

    profile = PROFILES["desktop-apt1"]
    assert profile.default_ext_mem_mib == 384
    assert profile.general_xmem_reserve_bytes == DESKTOP_APT1_XMEM_RESERVE_BYTES == 256 << 20
    assert PROFILES["desktop"].general_xmem_reserve_bytes == 0
    source = "ENTER-USERLAND\nREQUIRE networking.f\n"
    assert _with_userland_xmem_reserve(source, 0) == source
    integrated = _with_userland_xmem_reserve(source, DESKTOP_APT1_XMEM_RESERVE_BYTES)
    assert integrated == "268435456 U-XMEM-RESERVE !\n" + source
    assert _with_userland_xmem_reserve(integrated, DESKTOP_APT1_XMEM_RESERVE_BYTES) == integrated
    for malformed in ("REQUIRE networking.f\n", "ENTER-USERLAND\nENTER-USERLAND\n",
                      source + "268435456 U-XMEM-RESERVE !\n",
                      "16 U-XMEM-RESERVE !\n" + source):
        with pytest.raises(RuntimeError):
            _with_userland_xmem_reserve(malformed, DESKTOP_APT1_XMEM_RESERVE_BYTES)
    for value in (-1, 1, 15, 17, 0x100000000):
        with pytest.raises(ValueError):
            replace(profile, general_xmem_reserve_bytes=value)
    for value in (True, "256"):
        with pytest.raises(TypeError):
            replace(profile, general_xmem_reserve_bytes=value)
    with pytest.raises(ValueError, match="leave dictionary"):
        replace(profile, default_ext_mem_mib=256)


def test_retained_smoke_refuses_before_constructing_a_machine(
    capsys: pytest.CaptureFixture[str],
) -> None:
    with patch("akashic_tui.MachineSession.from_bios") as from_bios:
        assert not smoke(
            "desktop-apt1",
            Path("unused.img"),
            cols=100,
            rows=32,
            max_steps=1,
            timeout=1.0,
        )
    from_bios.assert_not_called()
    output = capsys.readouterr().out
    assert "retained output requires the physical acceptance viewer" in output
    assert "use the accept command" in output


def test_simulator_refuses_the_emulator_cycle_smoke_loop(
    capsys: pytest.CaptureFixture[str],
) -> None:
    with patch("akashic_tui.MachineSession.from_bios") as from_bios:
        assert not smoke(
            "desktop-apt1",
            Path("unused.img"),
            cols=100,
            rows=32,
            max_steps=1,
            timeout=1.0,
            backend="simulator",
        )
    from_bios.assert_not_called()
    output = capsys.readouterr().out
    assert "cycle-budget smoke loop is emulator-only" in output
    assert "semantic serve or accept" in output


@pytest.mark.parametrize("runner_fails", (False, True))
def test_physical_acceptance_uses_server_policy_and_always_reaps_server(
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    tmp_path: Path,
    runner_fails: bool,
) -> None:
    class AcceptanceError(RuntimeError):
        pass

    runner_calls = []

    def run_acceptance(*args, **kwargs):
        runner_calls.append((args, kwargs))
        if runner_fails:
            raise AcceptanceError("viewer journey failed")
        return SimpleNamespace(manifest_path=tmp_path / "manifest.json")

    acceptance_module = ModuleType("rich_terminal_desktop_acceptance")
    acceptance_module.PhysicalDesktopAcceptanceError = AcceptanceError
    acceptance_module.run_physical_desktop_acceptance = run_acceptance
    monkeypatch.setitem(
        sys.modules,
        "rich_terminal_desktop_acceptance",
        acceptance_module,
    )

    server_events = []

    class Server:
        pid = 4242

        def poll(self):
            server_events.append("poll")
            return None

        def terminate(self):
            server_events.append("terminate")

        def wait(self, *, timeout):
            server_events.append(("wait", timeout))
            return 0

    image = tmp_path / "desktop-apt1.img"
    socket_path = "/tmp/desktop-accept.sock"
    command = ["session-server", "--desktop-apt1"]
    command_calls = []

    def server_command(*args, **kwargs):
        command_calls.append((args, kwargs))
        return command

    popen_calls = []
    monkeypatch.setattr("akashic_tui._session_server_command", server_command)
    monkeypatch.setattr(
        "akashic_tui.subprocess.Popen",
        lambda actual: popen_calls.append(actual) or Server(),
    )

    accepted = accept_physical_desktop(
        image,
        socket_path=socket_path,
        cols=DESKTOP_ACCEPTANCE_COLS,
        rows=DESKTOP_ACCEPTANCE_ROWS,
        ext_mem_mib=128,
        artifact_root=tmp_path / "evidence",
        timeout=45.0,
        font_path=tmp_path / "font.ttf",
        font_size=19,
        action_delay=0.6,
        hold_seconds=8.0,
        backend="simulator",
        phase_profile=True,
        phase_profile_max_events=1234,
        safe_mode="boot",
        user_volume=True,
    )

    assert accepted is not runner_fails
    assert command_calls == [
        (
            ("desktop-apt1", image),
            {
                "socket_path": socket_path,
                "cols": DESKTOP_ACCEPTANCE_COLS,
                "rows": DESKTOP_ACCEPTANCE_ROWS,
                "ext_mem_mib": 128,
                # The journey reads the guest's state.
                "debug_access": True,
                "backend": "simulator",
                "full_cores": None,
                "clusters": None,
                "terminal_link_pace": None,
                "profile_dir": None,
            },
        )
    ]
    assert popen_calls == [command]
    assert runner_calls == [
        (
            (socket_path, tmp_path / "evidence"),
            {
                "expected_server_pid": 4242,
                "cols": DESKTOP_ACCEPTANCE_COLS,
                "rows": DESKTOP_ACCEPTANCE_ROWS,
                "ready_markers": PROFILES["desktop-apt1"].ready_markers,
                "timeout": 45.0,
                "font_path": tmp_path / "font.ttf",
                "font_size": 19,
                "action_delay": 0.6,
                "hold_seconds": 8.0,
                "phase_profile": True,
                "phase_profile_max_events": 1234,
                # The canonical journey, not one for Desk with one applet.
                "journey": None,
                # The first release's Desktop does not compose Sound Lab.
                "soundlab": False,
                # The image boots in safe mode, so the run requires its notice.
                "safe_mode": "boot",
                # The image has the user volume, so the canonical journey
                # works in its places.
                "user_volume": True,
            },
        )
    ]
    assert server_events == ["poll", "terminate", ("wait", 10.0)]
    output = capsys.readouterr().out
    assert ("Physical desktop acceptance: FAIL" in output) is runner_fails
    assert ("Physical desktop acceptance: PASS" in output) is not runner_fails
    if runner_fails:
        assert "viewer journey failed" in output
    else:
        assert str(tmp_path / "manifest.json") in output


def test_physical_acceptance_drives_a_session_another_program_serves(
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    tmp_path: Path,
) -> None:
    runner_calls = []

    def run_acceptance(*args, **kwargs):
        runner_calls.append((args, kwargs))
        return SimpleNamespace(manifest_path=tmp_path / "manifest.json")

    acceptance_module = ModuleType("rich_terminal_desktop_acceptance")
    acceptance_module.PhysicalDesktopAcceptanceError = RuntimeError
    acceptance_module.run_physical_desktop_acceptance = run_acceptance
    monkeypatch.setitem(sys.modules, "rich_terminal_desktop_acceptance", acceptance_module)

    def refuse(*_args, **_kwargs):
        raise AssertionError("an attached journey starts no server")

    monkeypatch.setattr("akashic_tui._session_server_command", refuse)
    monkeypatch.setattr("akashic_tui.subprocess.Popen", refuse)
    assert accept_physical_desktop(
        None,
        socket_path="/run/user/1000/fantasy-engine/desktop.sock",
        cols=DESKTOP_ACCEPTANCE_COLS,
        rows=DESKTOP_ACCEPTANCE_ROWS,
        ext_mem_mib=128,
        artifact_root=tmp_path / "evidence",
        timeout=45.0,
        font_path=None,
        font_size=18,
        action_delay=0.75,
        hold_seconds=0.0,
        user_volume=True,
        attach=True,
    )
    [(args, kwargs)] = runner_calls
    assert args == ("/run/user/1000/fantasy-engine/desktop.sock", tmp_path / "evidence")
    assert kwargs["expected_server_pid"] is None
    assert kwargs["user_volume"] is True
    assert "Physical desktop acceptance: PASS" in capsys.readouterr().out


def test_attach_refuses_the_options_of_the_build_and_the_server(
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
) -> None:
    def refuse(*_args, **_kwargs):
        raise AssertionError("an attached journey builds nothing")

    monkeypatch.setattr("akashic_tui.build_image", refuse)
    for option in (
        ["--cores", "2"],
        ["--screen-profile"],
        ["--terminal-link-pace", "115200:16667"],
        ["--shadow-check"],
        ["--output", "desktop.img"],
    ):
        monkeypatch.setattr(sys, "argv", ["akashic_tui.py", "accept", "--attach", *option])
        with pytest.raises(SystemExit) as stopped:
            akashic_tui.main()
        assert stopped.value.code == 2
        assert f"{option[0]} belong to the build or the server" in capsys.readouterr().err


def test_serve_and_smoke_take_the_network_and_debugging_options() -> None:
    serve_args = _parser().parse_args(
        ["serve", "--nic", "slirp", "--local-access", "--debug-access"]
    )
    assert (serve_args.nic, serve_args.local_access, serve_args.debug_access) == (
        "slirp", True, True,
    )
    smoke_args = _parser().parse_args(["smoke", "--nic", "tap:mp64tap0"])
    assert (smoke_args.nic, smoke_args.local_access) == ("tap:mp64tap0", False)
    accept_args = _parser().parse_args(["accept", "--attach"])
    assert accept_args.attach
    for refused in (["accept", "--nic", "slirp"], ["smoke", "--debug-access"]):
        with pytest.raises(SystemExit):
            _parser().parse_args(refused)


def test_smoke_attaches_the_network_megapad_names(
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
) -> None:
    captured = {}

    class _Stop(Exception):
        pass

    def _from_bios(*_args, **kwargs):
        captured.update(kwargs)
        raise _Stop

    image = Path("desktop-sandbox.img")
    arguments = dict(cols=100, rows=32, max_steps=1, timeout=1.0)
    with patch("akashic_tui.MachineSession.from_bios", side_effect=_from_bios):
        with pytest.raises(_Stop):
            smoke("desktop-sandbox", image, nic="slirp", local_access=True, **arguments)
    assert captured["nic_backend"].name == "slirp, local access"
    assert captured["realtime_clock"] is True
    assert "[shared] network: slirp, local access" in capsys.readouterr().out

    monkeypatch.setattr("nic_backends.tap_available", lambda _name: False)
    with patch("akashic_tui.MachineSession.from_bios") as from_bios:
        assert not smoke("desktop-sandbox", image, nic="tap:missing", **arguments)
        assert not smoke("desktop-sandbox", image, local_access=True, **arguments)
    from_bios.assert_not_called()
    output = capsys.readouterr().out
    assert "TAP device 'missing' does not exist" in output
    assert "--local-access needs --nic slirp" in output


def test_desktop_apt1_smoke_rejects_fallback_and_terminal_loss() -> None:
    baseline = PROFILES["desktop"]
    profile = PROFILES["desktop-apt1"]
    assert _rich_terminal_smoke_ready(baseline, SimpleNamespace())

    def terminal(
        state: TerminalState,
        *,
        failure: str | None = None,
        lost: bool = False,
    ) -> SimpleNamespace:
        return SimpleNamespace(
            rich_terminal_state=state,
            rich_terminal_failure=failure,
            rich_terminal_lost=lost,
            retained_display_required=True,
            _output_revision_ready=lambda: True,
        )

    assert _rich_terminal_smoke_ready(
        profile, terminal(TerminalState.ACTIVE)
    )
    for rejected in (
        terminal(TerminalState.ANSI),
        terminal(TerminalState.PROBING),
        terminal(TerminalState.FAILED),
        terminal(TerminalState.ACTIVE, failure="host failure"),
        terminal(TerminalState.ACTIVE, lost=True),
    ):
        assert not _rich_terminal_smoke_ready(profile, rejected)


def test_retained_smoke_delegates_to_runtime_physical_gate() -> None:
    configured = SimpleNamespace(
        rich_terminal=SimpleNamespace(retained_policy=object()),
    )
    calls = []

    def session(*, retained_required: bool, ready: bool) -> SimpleNamespace:
        def output_revision_ready() -> bool:
            calls.append(ready)
            return ready

        return SimpleNamespace(
            rich_terminal_state=TerminalState.ACTIVE,
            rich_terminal_failure=None,
            rich_terminal_lost=False,
            retained_display_required=retained_required,
            _output_revision_ready=output_revision_ready,
        )

    assert not _rich_terminal_smoke_ready(
        configured,
        session(retained_required=False, ready=True),
    )
    assert calls == []
    assert not _rich_terminal_smoke_ready(
        configured,
        session(retained_required=True, ready=False),
    )
    assert _rich_terminal_smoke_ready(
        configured,
        session(retained_required=True, ready=True),
    )
    assert calls == [False, True]


def test_abstract_http_profile_omits_native_networking(
    tmp_path: Path,
) -> None:
    image = build_image("http-request", tmp_path / "akashic-http-request.img")
    filesystem = MP64FS(bytearray(image.read_bytes()))
    names = {entry.name for entry in filesystem.list_files()}
    assert "networking.f" not in names
    autoexec = filesystem.read_file("autoexec.f").decode("utf-8")
    assert MEGAPAD_NETWORKING_BOOT_LINE not in autoexec
    assert "FSLOAD networking.f" not in autoexec


def test_complete_desktop_uses_stored_checked_source_on_32_mib_mp64fs(
    tmp_path: Path,
) -> None:
    image = build_image("desktop", tmp_path / "akashic-desktop.img")
    assert image.stat().st_size == 65536 * 512
    filesystem = MP64FS(bytearray(image.read_bytes()))
    info = filesystem.info()
    assert info["total_sectors"] == 65536
    assert info["free_sectors"] * 512 >= 1 << 20
    # Desk reads the global root set from its origin, here the boot volume,
    # at the path the data-file map gives it.
    bundle = PurePosixPath(WEB_ROOTS_BUNDLE)
    assert filesystem.read_file(
        bundle.name, parent=filesystem.resolve_path(str(bundle.parent))
    ) == (SOURCE_ROOT / WEB_ROOTS_BUNDLE).read_bytes()
    assert filesystem.read_file("networking.f") == pack_forth_source(
        (MEGAPAD_ROOT / "networking.f").read_bytes()
    )
    autoexec = filesystem.read_file("autoexec.f").decode("utf-8")
    assert "ENTER-USERLAND\nREQUIRE networking.f\n" in autoexec
    # Built for a machine without a network card, it leaves the link alone.
    assert MEGAPAD_NETWORKING_LINK_LINE not in autoexec
    assert "FSLOAD networking.f" not in autoexec
    first_chunk = COLD_SOURCE_CHUNK_TEMPLATE.format(index=0)
    assert autoexec.index("REQUIRE networking.f") < autoexec.index(
        f"REQUIRE {COLD_SOURCE_LOADER_PATH}"
    )
    assert autoexec.index(f"_BOOT-COLD-SOURCE {first_chunk}") < autoexec.index(
        "DESK-RUN"
    )

    packed_names = sorted(
        entry.name
        for entry in filesystem.list_files()
        if re.fullmatch(r"source-[0-9]{2}\.src", entry.name)
    )
    assert packed_names and packed_names[0] == first_chunk
    for name in packed_names:
        container = filesystem.read_file(name)
        header = COLD_SOURCE_HEADER.unpack_from(container)
        assert header[2] == COLD_SOURCE_CODEC_STORED
        assert header[4] == header[5]
        assert container[COLD_SOURCE_HEADER_BYTES:] == _unpack_cold_source(
            container
        )
    linked_source = b"".join(
        _unpack_cold_source(filesystem.read_file(name))
        for name in packed_names
    ).decode("utf-8")
    assert linked_source.index("PROVIDED akashic-tui-mp64fs-vfs") < (
        linked_source.index("PROVIDED akashic-tui-app-shell")
    )


def test_codex_desktop_profiles_inherit_capacity_and_build(
    tmp_path: Path,
) -> None:
    for profile_name in ("desktop-codex", "desktop-codex-live"):
        profile = PROFILES[profile_name]
        assert profile.total_sectors == PROFILES["desktop"].total_sectors
        assert profile.cold_source_codec == COLD_SOURCE_CODEC_STORED
        image = build_image(profile_name, tmp_path / f"{profile_name}.img")
        assert image.stat().st_size == 65536 * 512
        filesystem = MP64FS(bytearray(image.read_bytes()))
        assert filesystem.info()["free_sectors"] * 512 >= 1 << 20

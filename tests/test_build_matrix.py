"""Focused tests for the test-runner build matrix and shared fixture cache."""

from __future__ import annotations

import os
import subprocess
import sys
from pathlib import Path

import pytest
from helpers import SLOW_TIMEOUT

ROOT = Path(__file__).resolve().parent.parent

BINARY_NODE = "tests/test_type.py::TestTypeLinks::test_l_selects_every_kind_of_symlink"
BUILD_CFG_NODE = (
    "tests/test_config.py::TestTypeFilterAcrossBuilds::test_empty_config_keeps_all_types"
)
VARIANT_NODE = (
    "tests/test_depth.py::TestDepthPruning::test_range_build_prunes_a_split_directory"
)
SIMD_NODE = "tests/test_color.py::TestSimdScan"
BUILDS = ("parallel", "serial", "unknown", "range")


def run_pytest(
    args: list[str],
    zfind: Path,
    env_extra: dict[str, str] | None = None,
) -> subprocess.CompletedProcess[str]:
    env = os.environ.copy()
    env.pop("ZFIND_BUILDS", None)
    env["ZFIND"] = str(zfind)
    if env_extra:
        env.update(env_extra)
    return subprocess.run(
        [sys.executable, "-m", "pytest", "-o", "addopts=", *args],
        cwd=ROOT,
        env=env,
        capture_output=True,
        text=True,
        timeout=SLOW_TIMEOUT,
    )


def collected_items(proc: subprocess.CompletedProcess[str]) -> list[str]:
    return [
        line
        for line in proc.stdout.splitlines()
        if line.startswith("tests/") and "::" in line
    ]


def item_suffix(item: str) -> str:
    assert item.endswith("]") and "[" in item, item
    return item[item.rindex("[") + 1 : -1]


def assert_build_ids(items: list[str], expected: set[str]) -> None:
    others = [
        item for item in items if not item.startswith(SIMD_NODE + "::")
    ]
    assert len(others) == 2 * len(expected) + 1, others
    for node in (BINARY_NODE, BUILD_CFG_NODE):
        suffixes = {
            item_suffix(item)
            for item in others
            if item.startswith(node + "[")
        }
        assert suffixes == expected, (node, suffixes)
    assert others.count(VARIANT_NODE) == 1, others


def assert_simd_items(items: list[str]) -> None:
    import test_color

    simd = [item for item in items if item.startswith(SIMD_NODE + "::")]
    ids = [item_suffix(item) for item in simd]
    expected_highlight = {
        f"pat{pat_len}-{mode}"
        for pat_len in test_color.SIMD_PATTERNS
        for mode in ("smart", "sensitive")
    }
    assert {pid for pid in ids if pid.startswith("pat")} == expected_highlight, ids
    assert len(simd) == 20, ids


# -----------------------------------------------------------------------------
# --builds / ZFIND_BUILDS
# -----------------------------------------------------------------------------

def test_default_collection_keeps_all_four_builds(zfind_path: Path):
    proc = run_pytest(
        [
            "--collect-only", "-q",
            BINARY_NODE, BUILD_CFG_NODE, VARIANT_NODE, SIMD_NODE,
        ],
        zfind_path,
    )
    assert proc.returncode == 0, proc.stdout + proc.stderr
    items = collected_items(proc)
    assert_build_ids(items, set(BUILDS))
    assert_simd_items(items)
    assert len(items) == 2 * len(BUILDS) + 1 + 20, items


def test_builds_flag_restricts_and_overrides_zfind_builds_env(zfind_path: Path):
    proc = run_pytest(
        [
            "--builds=parallel,serial", "--collect-only", "-q",
            BINARY_NODE, BUILD_CFG_NODE, VARIANT_NODE,
        ],
        zfind_path,
        env_extra={"ZFIND_BUILDS": "unknown"},
    )
    assert proc.returncode == 0, proc.stdout + proc.stderr
    assert_build_ids(collected_items(proc), {"parallel", "serial"})


def test_zfind_builds_env_restricts_collection(zfind_path: Path):
    proc = run_pytest(
        ["--collect-only", "-q", BINARY_NODE, BUILD_CFG_NODE, VARIANT_NODE],
        zfind_path,
        env_extra={"ZFIND_BUILDS": "unknown"},
    )
    assert proc.returncode == 0, proc.stdout + proc.stderr
    assert_build_ids(collected_items(proc), {"unknown"})


@pytest.mark.parametrize(("raw", "expected"), [
    pytest.param("parallel", ["parallel"], id="single"),
    pytest.param("parallel,serial", ["parallel", "serial"], id="comma-list"),
])
def test_parse_builds_accepts_known_names(raw: str, expected: list[str]):
    import conftest

    assert conftest._parse_builds(raw) == expected


@pytest.mark.parametrize(("raw", "needle"), [
    pytest.param("", "empty", id="cli-empty"),
    pytest.param("parallel,", "empty build name", id="cli-trailing-empty-token"),
    pytest.param("bogus", "unknown build 'bogus'", id="cli-unknown"),
    pytest.param("parallel,bogus", "unknown build 'bogus'", id="env-unknown"),
    pytest.param("parallel,parallel", "duplicate build 'parallel'", id="cli-duplicate"),
])
def test_parse_builds_rejects_invalid_names(raw: str, needle: str):
    import conftest

    with pytest.raises(pytest.UsageError) as excinfo:
        conftest._parse_builds(raw)
    assert needle in str(excinfo.value)


@pytest.mark.parametrize(("args", "env_extra", "needle"), [
    pytest.param(["--builds=bogus"], None, "unknown build 'bogus'", id="cli-unknown"),
    pytest.param([], {"ZFIND_BUILDS": "parallel,parallel"},
                 "duplicate build 'parallel'", id="env-duplicate"),
])
def test_invalid_build_lists_fail_at_startup(
    zfind_path: Path,
    args: list[str],
    env_extra: dict[str, str] | None,
    needle: str,
):
    proc = run_pytest(
        [*args, "--collect-only", "-q", BINARY_NODE], zfind_path, env_extra=env_extra
    )
    output = proc.stdout + proc.stderr
    assert proc.returncode == 4, output
    assert needle in output, output
    assert collected_items(proc) == [], output


# -----------------------------------------------------------------------------
# flat_131072 cache
# -----------------------------------------------------------------------------

def call_flat_fixture(tmp_path_factory: pytest.TempPathFactory) -> Path:
    import test_separator

    return test_separator.flat_131072.__wrapped__(tmp_path_factory)


def flat_names(count: int) -> list[str]:
    return [f"f{i:06d}" for i in range(count)]


def test_flat_131072_is_cached_and_reused(
    tmp_path_factory: pytest.TempPathFactory,
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
):
    import helpers

    assert helpers.FLAT_ENTRIES == 131072
    # Real 131,072-entry creation is exercised by test_separator.py when the
    # shared cache is cold; pin the cache state machine cheaply here.
    monkeypatch.setattr(helpers, "FLAT_ENTRIES", 8)
    data = tmp_path / "testdata"
    data.mkdir()
    monkeypatch.setenv("ZFIND_TESTDATA", str(data))

    tree = call_flat_fixture(tmp_path_factory)
    assert tree == data / "flat-131072"
    marker = data / "flat-131072.complete"
    assert tree.is_dir() and not tree.is_symlink()
    assert marker.is_file()
    assert sorted(path.name for path in tree.iterdir()) == flat_names(8)
    assert sorted(path.name for path in data.iterdir()) == [
        "flat-131072", "flat-131072.complete",
    ]

    tree_before = tree.stat()
    marker_before = marker.stat()
    again = call_flat_fixture(tmp_path_factory)
    assert again == tree
    tree_after = tree.stat()
    marker_after = marker.stat()
    assert (tree_after.st_ino, tree_after.st_mtime_ns) == (
        tree_before.st_ino, tree_before.st_mtime_ns,
    )
    assert (marker_after.st_ino, marker_after.st_mtime_ns) == (
        marker_before.st_ino, marker_before.st_mtime_ns,
    )
    assert sorted(path.name for path in data.iterdir()) == [
        "flat-131072", "flat-131072.complete",
    ]


def test_flat_131072_incomplete_directory_without_marker_is_regenerated(
    tmp_path_factory: pytest.TempPathFactory,
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
):
    import helpers

    monkeypatch.setattr(helpers, "FLAT_ENTRIES", 8)
    data = tmp_path / "testdata"
    data.mkdir()
    tree = data / "flat-131072"
    tree.mkdir()
    for name in ("bogus-a", "bogus-b"):
        (tree / name).write_bytes(b"")
    monkeypatch.setenv("ZFIND_TESTDATA", str(data))

    result = call_flat_fixture(tmp_path_factory)
    assert result == tree
    assert sorted(path.name for path in tree.iterdir()) == flat_names(8)
    assert (data / "flat-131072.complete").is_file()
    assert sorted(path.name for path in data.iterdir()) == [
        "flat-131072", "flat-131072.complete",
    ]


def test_flat_131072_stale_marker_with_wrong_count_is_regenerated(
    tmp_path_factory: pytest.TempPathFactory,
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
):
    import helpers

    monkeypatch.setattr(helpers, "FLAT_ENTRIES", 8)
    data = tmp_path / "testdata"
    data.mkdir()
    tree = data / "flat-131072"
    tree.mkdir()
    for name in flat_names(5):
        (tree / name).write_bytes(b"")
    marker = data / "flat-131072.complete"
    marker.write_text("stale")
    monkeypatch.setenv("ZFIND_TESTDATA", str(data))

    result = call_flat_fixture(tmp_path_factory)
    assert result == tree
    assert sorted(path.name for path in tree.iterdir()) == flat_names(8)
    assert marker.is_file()
    assert sorted(path.name for path in data.iterdir()) == [
        "flat-131072", "flat-131072.complete",
    ]


def test_flat_131072_read_only_cache_hit_performs_no_writes(
    tmp_path_factory: pytest.TempPathFactory,
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
):
    import helpers

    monkeypatch.setattr(helpers, "FLAT_ENTRIES", 8)
    data = tmp_path / "testdata"
    data.mkdir()
    monkeypatch.setenv("ZFIND_TESTDATA", str(data))
    tree = call_flat_fixture(tmp_path_factory)
    assert tree == data / "flat-131072"

    data.chmod(0o555)
    try:
        again = call_flat_fixture(tmp_path_factory)
        assert again == tree
        assert sum(1 for _ in os.scandir(tree)) == 8
        assert (data / "flat-131072.complete").is_file()
    finally:
        data.chmod(0o755)


@pytest.mark.skipif(os.geteuid() == 0, reason="root ignores directory permissions")
def test_flat_131072_read_only_miss_falls_back_to_tmp_path_factory(
    tmp_path_factory: pytest.TempPathFactory,
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
):
    import helpers

    assert helpers.FLAT_ENTRIES == 131072
    monkeypatch.setattr(helpers, "FLAT_ENTRIES", 8)
    data = tmp_path / "read-only-testdata"
    data.mkdir()
    data.chmod(0o555)
    monkeypatch.setenv("ZFIND_TESTDATA", str(data))
    try:
        tree = call_flat_fixture(tmp_path_factory)
        assert tree != data / "flat-131072"
        assert tree.is_dir() and not tree.is_symlink()
        assert sum(1 for _ in os.scandir(tree)) == 8
        assert list(data.iterdir()) == []
    finally:
        data.chmod(0o755)


def test_flat_131072_marker_directory_is_repaired(
    tmp_path_factory: pytest.TempPathFactory,
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
):
    import helpers

    monkeypatch.setattr(helpers, "FLAT_ENTRIES", 8)
    data = tmp_path / "testdata"
    data.mkdir()
    monkeypatch.setenv("ZFIND_TESTDATA", str(data))
    marker = data / "flat-131072.complete"
    marker.mkdir()

    result = call_flat_fixture(tmp_path_factory)
    assert result == data / "flat-131072"
    assert marker.is_file()
    assert sorted(path.name for path in result.iterdir()) == flat_names(8)


@pytest.mark.skipif(os.geteuid() == 0, reason="root ignores directory permissions")
def test_flat_131072_unreadable_cache_hit_falls_back(
    tmp_path_factory: pytest.TempPathFactory,
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
):
    import helpers

    monkeypatch.setattr(helpers, "FLAT_ENTRIES", 8)
    data = tmp_path / "testdata"
    data.mkdir()
    monkeypatch.setenv("ZFIND_TESTDATA", str(data))
    tree = call_flat_fixture(tmp_path_factory)
    assert tree == data / "flat-131072"

    # The marker and directory still look like a hit, but scandir cannot read
    # the tree: the probe must fall through to the miss path and fall back.
    tree.chmod(0o000)
    try:
        again = call_flat_fixture(tmp_path_factory)
        assert again != tree
        assert again.is_dir() and not again.is_symlink()
        assert sum(1 for _ in os.scandir(again)) == 8
    finally:
        tree.chmod(0o755)


def test_flat_131072_interrupted_population_leaves_no_staging_dir(
    tmp_path_factory: pytest.TempPathFactory,
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
):
    import helpers

    monkeypatch.setattr(helpers, "FLAT_ENTRIES", 8)
    data = tmp_path / "testdata"
    data.mkdir()
    monkeypatch.setenv("ZFIND_TESTDATA", str(data))

    def interrupt(tree: Path) -> None:
        raise KeyboardInterrupt

    monkeypatch.setattr(helpers, "_populate_flat_131072", interrupt)
    with pytest.raises(KeyboardInterrupt):
        call_flat_fixture(tmp_path_factory)

    # No staging directory and no completion marker survive the interrupt.
    assert [path.name for path in data.iterdir()] == []


# -----------------------------------------------------------------------------
# TestSimdScan batching
# -----------------------------------------------------------------------------

def test_simd_batched_cases_cover_every_name_and_pattern_pair():
    import test_color

    for pat_len in test_color.SIMD_PATTERNS:
        cases = test_color.simd_cases_for(pat_len)
        covered = {(name_len, pat_len) for name_len, _ in cases}
        expected = {
            (name_len, pat_len)
            for name_len in test_color.SIMD_NAME_LENGTHS
            if pat_len <= name_len
        }
        assert covered == expected, pat_len
        for name_len in test_color.SIMD_NAME_LENGTHS:
            if pat_len > name_len:
                continue
            offsets = [offset for nl, offset in cases if nl == name_len]
            assert offsets == test_color.simd_offsets(name_len, pat_len)
        names = [
            test_color.simd_name(name_len, pat_len, offset)
            for name_len, offset in cases
        ]
        assert len(names) == len(set(names)), pat_len

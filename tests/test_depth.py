"""Tests for --depth traversal-range filtering (issue #51).

Depth is the number of directory edges below the selected starting directory:
the root is depth 0 and is never printed, its children are depth 1. Bounds are
inclusive; a lower bound only filters output, an upper bound prunes traversal.
"""

from __future__ import annotations

import shutil
import subprocess
from pathlib import Path

import pytest
from helpers import SLOW_TIMEOUT, Result, entries, run_in
from test_config import ConfigRunner

STRACE = shutil.which("strace")
requires_strace = pytest.mark.skipif(STRACE is None, reason="requires strace")

# The issue's example tree, listed with `--path tree` from its parent:
#   tree/a/b/c, tree/top
FULL = [b"tree/a/", b"tree/a/b/", b"tree/a/b/c", b"tree/top"]
DEPTH_1 = [b"tree/a/", b"tree/top"]
DEPTH_2 = [b"tree/a/", b"tree/a/b/", b"tree/top"]
ONLY_2 = [b"tree/a/b/"]
FROM_2 = [b"tree/a/b/", b"tree/a/b/c"]
FROM_3 = [b"tree/a/b/c"]

# A one-name-per-level chain, listed with `--path chain` from its parent.
CHAIN = [
    b"chain/c1/",
    b"chain/c1/c2/",
    b"chain/c1/c2/c3/",
    b"chain/c1/c2/c3/c4/",
    b"chain/c1/c2/c3/c4/c5/",
    b"chain/c1/c2/c3/c4/c5/leaf",
    b"chain/top",
]
# --depth=4.. is an output filter: chain/top is at depth 1, so it is hidden.
CHAIN_FROM_4 = CHAIN[3:6]

# 16 entries is RANGE_MIN in the range build, so `wide/` is split into ranges.
WIDE_DIRS = [b"wide/e%02d/" % index for index in range(16)]
WIDE_FILES = [b"wide/e%02d/f.txt" % index for index in range(16)]
WIDE_TWO = [name for pair in zip(WIDE_DIRS, WIDE_FILES) for name in pair]

UINT64_MAX = (1 << 64) - 1
UINT64_OVERFLOW = UINT64_MAX + 1


def listing(binary: Path, cwd: Path, *args: str) -> list[bytes]:
    """Run zfind and return its newline-separated entries."""
    res = run_in(binary, cwd, *args)
    assert res.status == 0, f"zfind failed: {res}"
    assert res.err == b"", f"zfind wrote stderr: {res}"
    return entries(res.out)


def assert_depth_error(res: Result) -> None:
    """A usage error that names the depth value, without printing anything.

    The issue requires dedicated diagnostics but does not fix their wording, so
    this checks the shape: one `zfind:` line that names depth.
    """
    assert res.status == 1, f"Expected exit 1: {res}"
    assert res.out == b"", f"Expected no output: {res}"
    assert res.err.startswith(b"zfind: "), f"Expected a zfind diagnostic: {res}"
    assert b"depth" in res.err, f"Expected the diagnostic to name depth: {res}"
    assert res.err.endswith(b"\n"), f"Expected one line: {res}"
    assert res.err.count(b"\n") == 1, f"Expected one line: {res}"


def run_traced(
    binary: Path, cwd: Path, trace: Path, *args: str, syscalls: str
) -> tuple[Result, bytes]:
    """Run zfind under strace, returning its result and the raw trace."""
    assert STRACE is not None
    done = subprocess.run(
        [
            STRACE, "-f", "-o", str(trace), "-e", f"trace={syscalls}",
            str(binary), *args,
        ],
        cwd=cwd,
        timeout=SLOW_TIMEOUT,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    result = Result(
        out=done.stdout or b"", err=done.stderr or b"", status=done.returncode
    )
    return result, trace.read_bytes()


@pytest.fixture(scope="module")
def issue_tree(tmp_path_factory: pytest.TempPathFactory) -> Path:
    """The issue's example tree; the fixture returns the directory holding it."""
    parent = tmp_path_factory.mktemp("depth-issue")
    (parent / "tree" / "a" / "b").mkdir(parents=True)
    (parent / "tree" / "a" / "b" / "c").write_bytes(b"")
    (parent / "tree" / "top").write_bytes(b"")
    return parent


@pytest.fixture(scope="module")
def chain_tree(tmp_path_factory: pytest.TempPathFactory) -> Path:
    """chain/c1/c2/c3/c4/c5/leaf plus chain/top, one directory per level."""
    parent = tmp_path_factory.mktemp("depth-chain")
    (parent / "chain" / "c1" / "c2" / "c3" / "c4" / "c5").mkdir(parents=True)
    (parent / "chain" / "c1" / "c2" / "c3" / "c4" / "c5" / "leaf").write_bytes(b"")
    (parent / "chain" / "top").write_bytes(b"")
    return parent


@pytest.fixture
def prune_tree(tmp_path: Path) -> Path:
    """tree/boundary/{deep.txt,inner/leaf.txt} and tree/top.txt.

    The tree is a subdirectory so a trace file written next to it cannot appear
    in the search.
    """
    root = tmp_path / "tree"
    (root / "boundary" / "inner").mkdir(parents=True)
    (root / "boundary" / "deep.txt").write_bytes(b"")
    (root / "boundary" / "inner" / "leaf.txt").write_bytes(b"")
    (root / "top.txt").write_bytes(b"")
    return root


@pytest.fixture(scope="module")
def wide_tree(tmp_path_factory: pytest.TempPathFactory) -> Path:
    """wide/ with exactly 16 child directories, each holding one file."""
    parent = tmp_path_factory.mktemp("depth-wide")
    wide = parent / "wide"
    wide.mkdir()
    for index in range(16):
        child = wide / f"e{index:02d}"
        child.mkdir()
        (child / "f.txt").write_bytes(b"")
    return parent


@pytest.fixture
def depth_cfg(zfind_path: Path, issue_tree: Path, tmp_path: Path) -> ConfigRunner:
    """The example tree and an empty HOME config directory for one build."""
    home = tmp_path / "home"
    (home / ".config" / "zfind").mkdir(parents=True)
    return ConfigRunner(zfind_path, issue_tree, home)


# -----------------------------------------------------------------------------
# Range forms
# -----------------------------------------------------------------------------

class TestDepthRanges:
    @pytest.mark.parametrize(("value", "expected"), [
        pytest.param("..0", [], id="max-zero"),
        pytest.param("..1", DEPTH_1, id="max-only"),
        pytest.param("..2", DEPTH_2, id="max-two"),
        pytest.param("1..2", DEPTH_2, id="min-and-max"),
        pytest.param("1..1", DEPTH_1, id="equal-endpoints-one"),
        pytest.param("2..2", ONLY_2, id="equal-endpoints-two"),
        pytest.param("2..", FROM_2, id="min-only"),
        pytest.param("3..", FROM_3, id="min-only-deeper"),
        pytest.param("0..", FULL, id="min-zero-is-everything"),
        pytest.param("all", FULL, id="all"),
    ])
    def test_range_selects_the_inclusive_depths(
        self, binary: Path, issue_tree: Path, value: str, expected: list[bytes]
    ):
        assert listing(binary, issue_tree, "--depth=" + value, "--path", "tree") == expected

    @pytest.mark.parametrize("value", ["..2", "1..2", "2..2", "2..", "all", "..0"])
    def test_space_and_equals_forms_agree(
        self, zfind_path: Path, issue_tree: Path, value: str
    ):
        spaced = run_in(zfind_path, issue_tree, "--depth", value, "--path", "tree")
        equals = run_in(zfind_path, issue_tree, "--depth=" + value, "--path", "tree")
        assert spaced.status == 0, f"--depth {value} failed: {spaced}"
        assert spaced.err == b"", f"--depth {value} wrote stderr: {spaced}"
        assert spaced == equals, f"--depth {value} differs by form: {spaced} vs {equals}"

    def test_no_depth_is_unlimited(self, binary: Path, issue_tree: Path):
        assert listing(binary, issue_tree, "--path", "tree") == FULL

    def test_depth_zero_exits_zero_without_output(self, binary: Path, issue_tree: Path):
        assert run_in(binary, issue_tree, "--depth=..0", "--path", "tree") == Result(
            out=b"", err=b"", status=0
        )

    def test_equal_zero_endpoints_print_nothing(self, binary: Path, issue_tree: Path):
        # 0..0 is a valid inclusive range over the never-printed root only.
        assert run_in(binary, issue_tree, "--depth=0..0", "--path", "tree") == Result(
            out=b"", err=b"", status=0
        )

    def test_min_bound_does_not_prune_traversal(
        self, binary: Path, chain_tree: Path
    ):
        # Depths 1-3 must be walked to reach depth 4 and below.
        assert listing(binary, chain_tree, "--depth=4..", "--path", "chain") == CHAIN_FROM_4

    def test_upper_bound_hides_a_matching_file_below_it(
        self, binary: Path, issue_tree: Path
    ):
        # tree/a/b/c exists; only the depth bound hides it.
        assert listing(binary, issue_tree, "--depth=..2", "--path", "tree", "c") == []
        assert listing(binary, issue_tree, "--depth=3..", "--path", "tree", "c") == FROM_3

    def test_limit_applies_to_the_depth_filtered_stream(
        self, binary: Path, issue_tree: Path
    ):
        assert listing(
            binary, issue_tree, "--depth=..2", "--limit", "2", "--path", "tree"
        ) == DEPTH_2[:2]

    def test_a_bare_directory_token_stays_a_pattern(
        self, zfind_path: Path, issue_tree: Path
    ):
        # `tree` names the cwd entry, not the starting directory; --depth must
        # not change that classification.
        assert listing(zfind_path, issue_tree, "--depth=..1", "tree") == [b"tree/"]
        assert listing(zfind_path, issue_tree, "--depth=..1", "--path", "tree") == DEPTH_1

    def test_a_positional_starting_path_keeps_its_spelling(
        self, zfind_path: Path, issue_tree: Path
    ):
        assert listing(zfind_path, issue_tree, "--depth=..1", "./tree") == [
            b"./tree/a/",
            b"./tree/top",
        ]

    @pytest.mark.parametrize(("args", "expected"), [
        pytest.param(("--type", "d"), [b"tree/a/"], id="directories"),
        pytest.param(("--type", "f"), [b"tree/top"], id="files"),
    ])
    def test_entry_filters_still_apply_at_the_boundary(
        self, binary: Path, issue_tree: Path, args: tuple[str, ...], expected: list[bytes]
    ):
        assert listing(
            binary, issue_tree, "--depth=..1", "--path", "tree", *args
        ) == expected

    def test_hidden_filter_still_applies_at_the_boundary(
        self, binary: Path, tmp_path: Path
    ):
        (tmp_path / ".hidden").mkdir()
        (tmp_path / ".hidden" / "inside").write_bytes(b"")
        (tmp_path / "visible").mkdir()

        assert listing(binary, tmp_path, "--depth=..1") == [b".hidden/", b"visible/"]
        assert listing(binary, tmp_path, "--depth=..1", "--no-hidden") == [b"visible/"]


# A bare value N is a shortcut for ..N, so it supplies the upper bound only.
# Expected entries for the chain tree, whose deepest level is 6.
BARE_DEPTHS = [
    pytest.param("0", [], id="zero"),
    pytest.param("1", [b"chain/c1/", b"chain/top"], id="one"),
    pytest.param(
        "2", [b"chain/c1/", b"chain/c1/c2/", b"chain/top"], id="two"
    ),
    pytest.param(
        "4",
        [
            b"chain/c1/",
            b"chain/c1/c2/",
            b"chain/c1/c2/c3/",
            b"chain/c1/c2/c3/c4/",
            b"chain/top",
        ],
        id="four",
    ),
]


class TestBareDepthShortcut:
    @pytest.mark.parametrize(("value", "expected"), BARE_DEPTHS)
    def test_a_bare_number_is_the_upper_bound_only(
        self,
        binary: Path,
        chain_tree: Path,
        value: str,
        expected: list[bytes],
    ):
        """N and ..N produce the same bytes, stderr and status, and no minimum."""
        reference = run_in(binary, chain_tree, "--depth=.." + value, "--path", "chain")
        assert reference.status == 0, f"--depth=..{value} failed: {reference}"
        assert reference.err == b"", f"--depth=..{value} wrote stderr: {reference}"
        # The reference must really prune at the bound, not print everything.
        assert entries(reference.out) == expected

        assert run_in(
            binary, chain_tree, "--depth=" + value, "--path", "chain"
        ) == reference
        assert run_in(
            binary, chain_tree, "--depth", value, "--path", "chain"
        ) == reference

    def test_leading_zeros_are_a_bare_maximum(self, binary: Path, chain_tree: Path):
        # 007 is 7, which is past the chain's deepest level: everything.
        unbounded = run_in(binary, chain_tree, "--path", "chain")
        reference = run_in(binary, chain_tree, "--depth=..7", "--path", "chain")
        assert reference == unbounded
        assert run_in(binary, chain_tree, "--depth=007", "--path", "chain") == reference
        assert run_in(binary, chain_tree, "--depth", "007", "--path", "chain") == reference


class TestDepthZero:
    def test_depth_zero_validates_an_explicit_path(
        self, binary: Path, issue_tree: Path
    ):
        # Depth zero must not bypass the starting-path check.
        assert run_in(binary, issue_tree, "--depth=..0", "--path", "missing") == Result(
            out=b"", err=b"zfind: starting path 'missing' does not exist\n", status=1
        )

    @pytest.mark.parametrize("form", [
        pytest.param(("--depth=0",), id="equals"),
        pytest.param(("--depth", "0"), id="space"),
    ])
    def test_bare_depth_zero_validates_an_explicit_path(
        self, binary: Path, issue_tree: Path, form: tuple[str, ...]
    ):
        # 0 means ..0: PATH is still validated, and a valid PATH prints nothing.
        assert run_in(binary, issue_tree, *form, "--path", "missing") == Result(
            out=b"", err=b"zfind: starting path 'missing' does not exist\n", status=1
        )
        assert run_in(binary, issue_tree, *form, "--path", "tree") == Result(
            out=b"", err=b"", status=0
        )

    @requires_strace
    def test_depth_zero_does_not_enumerate_the_root(
        self, binary: Path, issue_tree: Path, tmp_path: Path
    ):
        res, trace = run_traced(
            binary, issue_tree, tmp_path / "trace", "--depth=..0", "--path", "tree",
            syscalls="getdents64",
        )
        assert res == Result(out=b"", err=b"", status=0)
        assert b"getdents64(" not in trace, (
            f"--depth=..0 enumerated the root:\n{trace.decode(errors='replace')}"
        )


# -----------------------------------------------------------------------------
# Invalid values
# -----------------------------------------------------------------------------

INVALID_DEPTH_VALUES = [
    pytest.param("", id="empty"),
    pytest.param("..", id="both-endpoints-empty"),
    pytest.param("2.3", id="single-dot"),
    pytest.param("2...3", id="three-dots"),
    pytest.param("1....2", id="four-dots"),
    pytest.param("1..2..3", id="two-ranges"),
    pytest.param("1..2.3", id="trailing-single-dot"),
    pytest.param("-1", id="negative-bare"),
    pytest.param("..-1", id="negative-max"),
    pytest.param("-1..2", id="negative-min"),
    pytest.param("1..-2", id="negative-max-in-range"),
    pytest.param("+1..2", id="explicit-plus-min"),
    pytest.param("..+1", id="explicit-plus-max"),
    pytest.param("a..b", id="letters"),
    pytest.param("1..a", id="letter-max"),
    pytest.param("a..", id="letter-min"),
    pytest.param("..a", id="letter-only-max"),
    pytest.param("1 ..2", id="inner-space"),
    pytest.param(" 1..2", id="leading-space"),
    pytest.param("1..2 ", id="trailing-space"),
    pytest.param("1\t..2", id="inner-tab"),
    pytest.param("All", id="capitalized-all"),
    pytest.param("ALL", id="uppercase-all"),
    pytest.param("all ", id="all-trailing-space"),
    pytest.param("all..", id="all-as-min"),
    pytest.param("..all", id="all-as-max"),
    pytest.param("2..1", id="reversed"),
    pytest.param("3..2", id="reversed-far"),
    pytest.param("1..0", id="reversed-to-zero"),
    pytest.param(str(UINT64_OVERFLOW), id="overflow-bare"),
    pytest.param(".." + str(UINT64_OVERFLOW), id="overflow-max"),
    pytest.param(str(UINT64_OVERFLOW) + "..", id="overflow-min"),
    pytest.param(str(UINT64_OVERFLOW) + ".." + str(UINT64_MAX), id="overflow-min-range"),
    pytest.param("0.." + str(UINT64_OVERFLOW), id="overflow-max-range"),
]


class TestDepthValidation:
    @pytest.mark.parametrize("value", INVALID_DEPTH_VALUES)
    def test_invalid_ranges_are_usage_errors(
        self, zfind_path: Path, issue_tree: Path, value: str
    ):
        assert_depth_error(
            run_in(zfind_path, issue_tree, "--depth=" + value, "--path", "tree")
        )

    def test_missing_value_is_a_usage_error(self, zfind_path: Path, issue_tree: Path):
        assert_depth_error(run_in(zfind_path, issue_tree, "--depth", "--path", "tree"))

    @pytest.mark.parametrize("args", [
        pytest.param(("--depth", "--config", "cfg"), id="config-with-path"),
        pytest.param(("--depth", "--config"), id="config-without-path"),
        pytest.param(("--depth", "--no-config"), id="no-config"),
        pytest.param(("--depth", "--path", "tree"), id="path"),
        pytest.param(("--depth", "--limit", "1"), id="limit"),
        pytest.param(("--depth", "--type", "f"), id="type"),
    ])
    def test_a_following_option_is_consumed_as_the_value(
        self, zfind_path: Path, issue_tree: Path, args: tuple[str, ...]
    ):
        # Value options consume their next token greedily: --config is the
        # depth value here, not a config file to load.
        assert_depth_error(run_in(zfind_path, issue_tree, *args))

    @pytest.mark.parametrize(("value", "expected"), [
        pytest.param(".." + str(UINT64_MAX), FULL, id="max-uint64"),
        pytest.param("0.." + str(UINT64_MAX), FULL, id="min-zero-max-uint64"),
        pytest.param(str(UINT64_MAX) + "..", [], id="min-uint64"),
        pytest.param(str(UINT64_MAX) + ".." + str(UINT64_MAX), [], id="equal-uint64"),
    ])
    def test_endpoints_through_uint64_max_are_accepted(
        self, zfind_path: Path, issue_tree: Path, value: str, expected: list[bytes]
    ):
        assert listing(zfind_path, issue_tree, "--depth=" + value, "--path", "tree") == expected

    def test_last_value_wins(self, zfind_path: Path, issue_tree: Path):
        assert listing(
            zfind_path, issue_tree, "--depth=..1", "--depth=all", "--path", "tree"
        ) == FULL
        assert listing(
            zfind_path, issue_tree, "--depth=all", "--depth=..1", "--path", "tree"
        ) == DEPTH_1


# -----------------------------------------------------------------------------
# Configuration precedence
# -----------------------------------------------------------------------------

class TestDepthConfig:
    def test_config_depth_applies(self, depth_cfg: ConfigRunner):
        depth_cfg.write("--depth=..1\n")
        assert entries(depth_cfg("--path", "tree").out) == DEPTH_1

    def test_config_depth_space_form_applies(self, depth_cfg: ConfigRunner):
        depth_cfg.write("--depth ..1\n")
        assert entries(depth_cfg("--path", "tree").out) == DEPTH_1

    def test_config_bare_depth_applies_as_a_maximum(self, depth_cfg: ConfigRunner):
        # A bare number in the config file is ..N, not a minimum.
        depth_cfg.write("--depth 2\n")
        assert entries(depth_cfg("--path", "tree").out) == DEPTH_2
        depth_cfg.write("--depth=2\n")
        assert entries(depth_cfg("--path", "tree").out) == DEPTH_2
        # A command-line `all` still cancels the configured maximum.
        assert entries(depth_cfg("--path", "tree", "--depth=all").out) == FULL

    def test_cli_all_cancels_a_configured_bound(self, depth_cfg: ConfigRunner):
        depth_cfg.write("--depth=..1\n")
        assert entries(depth_cfg("--path", "tree", "--depth=all").out) == FULL

    def test_cli_bound_replaces_a_configured_bound(self, depth_cfg: ConfigRunner):
        depth_cfg.write("--depth=..1\n")
        assert entries(depth_cfg("--path", "tree", "--depth=2..").out) == FROM_2
        depth_cfg.write("--depth=2..\n")
        assert entries(depth_cfg("--path", "tree", "--depth=..1").out) == DEPTH_1

    def test_no_config_ignores_a_configured_bound(self, depth_cfg: ConfigRunner):
        depth_cfg.write("--depth=..1\n")
        assert entries(depth_cfg("--path", "tree").out) == DEPTH_1
        assert entries(depth_cfg("--no-config", "--path", "tree").out) == FULL


# -----------------------------------------------------------------------------
# Traversal pruning
# -----------------------------------------------------------------------------

class TestDepthPruning:
    @requires_strace
    def test_a_directory_at_the_upper_bound_is_not_entered(
        self, binary: Path, prune_tree: Path, tmp_path: Path
    ):
        """A boundary directory is printed, but never opened.

        An unopened directory is silent, so permissions cannot show the
        difference; the openat trace can. The name may be opened by fd or by
        full relative path, so the pattern omits the opening quote.
        """
        bounded, trace = run_traced(
            binary, prune_tree, tmp_path / "bounded", "--depth=..1",
            syscalls="openat",
        )
        assert bounded.status == 0, f"Bounded run failed: {bounded}"
        assert bounded.err == b"", f"Bounded run wrote stderr: {bounded}"
        assert entries(bounded.out) == [b"boundary/", b"top.txt"]
        assert b'boundary", O_RDONLY|O_DIRECTORY' not in trace, (
            f"--depth=..1 opened the boundary directory:\n"
            f"{trace.decode(errors='replace')}"
        )

        # Control: without the bound the same probe does observe the open.
        full, full_trace = run_traced(
            binary, prune_tree, tmp_path / "full", syscalls="openat"
        )
        assert full.status == 0, f"Unbounded run failed: {full}"
        assert entries(full.out) == [
            b"boundary/",
            b"boundary/deep.txt",
            b"boundary/inner/",
            b"boundary/inner/leaf.txt",
            b"top.txt",
        ]
        assert b'boundary", O_RDONLY|O_DIRECTORY' in full_trace, (
            "the openat probe did not observe the control walk:\n"
            f"{full_trace.decode(errors='replace')}"
        )

    @requires_strace
    def test_a_directory_at_an_equal_bound_is_not_entered(
        self, binary: Path, prune_tree: Path, tmp_path: Path
    ):
        bounded, trace = run_traced(
            binary, prune_tree, tmp_path / "bounded", "--depth=2..2",
            syscalls="openat",
        )
        assert bounded.status == 0, f"Bounded run failed: {bounded}"
        assert bounded.err == b"", f"Bounded run wrote stderr: {bounded}"
        assert entries(bounded.out) == [b"boundary/deep.txt", b"boundary/inner/"]
        assert b'inner", O_RDONLY|O_DIRECTORY' not in trace, (
            f"--depth=2..2 opened the boundary directory:\n"
            f"{trace.decode(errors='replace')}"
        )

        full, full_trace = run_traced(
            binary, prune_tree, tmp_path / "full", syscalls="openat"
        )
        assert b'inner", O_RDONLY|O_DIRECTORY' in full_trace, (
            "the openat probe did not observe the control walk:\n"
            f"{full_trace.decode(errors='replace')}"
        )

    @pytest.mark.parametrize(("args", "expected"), [
        pytest.param(("--depth=..1",), [b"wide/"], id="max-one"),
        pytest.param(("--depth=1..1",), [b"wide/"], id="equal-one"),
        pytest.param(("--depth=..2",), [b"wide/"] + WIDE_DIRS, id="max-two"),
        pytest.param(("--depth=2..2",), WIDE_DIRS, id="equal-two"),
        pytest.param(("--depth=2..",), WIDE_TWO, id="min-two"),
    ])
    def test_split_directory_respects_the_bounds(
        self,
        binary: Path,
        wide_tree: Path,
        args: tuple[str, ...],
        expected: list[bytes],
    ):
        """16 entries is RANGE_MIN in the range build and forces the wide
        prepass in the unknown build, so the depth must survive both group
        paths, not only the inline walk.
        """
        # Searching the cwd lists wide/ at depth 1, so it is never the root.
        assert listing(binary, wide_tree, *args) == expected

    def test_range_build_prunes_a_split_directory(
        self, range_zfind_path: Path, wide_tree: Path
    ):
        # RANGE_MIN is 16 in the range build, so wide/ is split into ranges.
        assert listing(
            range_zfind_path, wide_tree, "--depth=..1"
        ) == [b"wide/"]
        assert listing(
            range_zfind_path, wide_tree, "--depth=2..2"
        ) == WIDE_DIRS

    @pytest.mark.parametrize("args", [
        pytest.param((), id="unbounded"),
        pytest.param(("--depth=..1",), id="max-one"),
        pytest.param(("--depth=..2",), id="max-two"),
        pytest.param(("--depth=2..2",), id="equal-two"),
        pytest.param(("--depth=2..",), id="min-two"),
        pytest.param(("--depth=3..",), id="min-three"),
    ])
    def test_hook_builds_match_the_plain_build_byte_for_byte(
        self,
        zfind_path: Path,
        unknown_zfind_path: Path,
        range_zfind_path: Path,
        wide_tree: Path,
        args: tuple[str, ...],
    ):
        expected = run_in(zfind_path, wide_tree, *args, "--path", "wide")
        assert expected.status == 0, f"plain build failed: {expected}"
        for variant in (unknown_zfind_path, range_zfind_path):
            got = run_in(variant, wide_tree, *args, "--path", "wide")
            assert got == expected, f"{variant} diverged on {args}: {got}"


# -----------------------------------------------------------------------------
# Help
# -----------------------------------------------------------------------------

class TestDepthHelp:
    def test_help_lists_depth_and_every_line_fits(
        self, zfind_path: Path, tmp_path: Path
    ):
        res = run_in(zfind_path, tmp_path, "--help")
        assert res.status == 0, f"--help failed: {res}"
        assert res.err == b"", f"--help wrote stderr: {res}"
        assert b"--depth" in res.out, "help does not mention --depth"
        too_long = [line for line in res.out.splitlines() if len(line) > 80]
        assert not too_long, f"help lines over 80 columns: {too_long!r}"

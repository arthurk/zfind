"""Tests for --stats (issue #67): traversal and filtering counters on stderr.

The block is a fixed set of counters in a fixed order. Every encountered entry
gets exactly one disposition, so a complete traversal satisfies
encountered = emitted + the eight filtered counters. A run stopped by a numeric
--limit prints only emitted and completion.

The parallel and serial walkers report the same numbers. The two lstat-only
builds (unknown, range) report 0 for "symlinks not followed" because that
counter reads d_type; their identity still holds, and an entry that fails
several filters may land in a different counter (the parse prefilter sees only
UNKNOWN types), so multi-filter attribution is pinned on the d_type walker.
"""

from __future__ import annotations

import os
import shlex
import subprocess
from pathlib import Path
from typing import Mapping, Optional

import pytest
from helpers import SPAWN_TIMEOUT, Result, entries, run_in

STATS_HEADER = b"zfind: stats\n"
STOPPED = "stopped (result limit reached)"

# The counters that close the identity, in the block's fixed order after emitted.
FILTER_KEYS = [
    b"filtered pattern",
    b"filtered type",
    b"filtered gitignore",
    b"filtered hidden",
    b"filtered exclude-name",
    b"filtered metadata",
    b"filtered depth",
    b"filtered path-too-long",
]

# Builds that resolve every entry's type with lstat instead of d_type, so the
# parse loop never sees DT_LNK and "symlinks not followed" stays 0.
UNKNOWN_TYPE_BUILDS = frozenset(("unknown", "range"))

PATH_LIMIT = 4096
CHAIN_DEPTH = 20
CHAIN_COMPONENT = 250  # ~17 components are PATH_MAX; the last few must overflow

# The note line for --stats in a --show-config dump.
STATS_NOTE = b"# --stats (command line only, not allowed in a config file)"

DEV_FULL = Path("/dev/full")

TINY_DEFAULT = b"a\nb\nca\ncb\ndir/\ndir/c\ndir/d\ne\n"


# -----------------------------------------------------------------------------
# Block helpers
# -----------------------------------------------------------------------------


def full_block(
    encountered: int = 0,
    emitted: int = 0,
    pattern: int = 0,
    type_: int = 0,
    gitignore: int = 0,
    hidden: int = 0,
    exclude_name: int = 0,
    metadata: int = 0,
    depth: int = 0,
    too_long: int = 0,
    symlinks: int = 0,
    unreadable: int = 0,
    completion: str = "complete",
) -> bytes:
    """The exact bytes of a complete-traversal block, every line included."""
    pairs = [
        (b"encountered", encountered),
        (b"emitted", emitted),
        (b"filtered pattern", pattern),
        (b"filtered type", type_),
        (b"filtered gitignore", gitignore),
        (b"filtered hidden", hidden),
        (b"filtered exclude-name", exclude_name),
        (b"filtered metadata", metadata),
        (b"filtered depth", depth),
        (b"filtered path-too-long", too_long),
        (b"symlinks not followed", symlinks),
        (b"unreadable dirs", unreadable),
    ]
    body = b"".join(
        b"  " + key + b": " + str(value).encode() + b"\n" for key, value in pairs
    )
    return STATS_HEADER + body + b"  completion: " + completion.encode() + b"\n"


def stopped_block(emitted: int) -> bytes:
    """The exact bytes of the three-line block of a limit-stopped run."""
    return (
        STATS_HEADER
        + b"  emitted: " + str(emitted).encode() + b"\n"
        + b"  completion: " + STOPPED.encode() + b"\n"
    )


def stats_values(err: bytes) -> dict[bytes, bytes]:
    """Split a block into key -> value, checking the header and the indent."""
    lines = err.splitlines()
    assert lines[:1] == [b"zfind: stats"], err
    values: dict[bytes, bytes] = {}
    for line in lines[1:]:
        assert line.startswith(b"  "), line
        key, sep, value = line[2:].partition(b": ")
        assert sep, line
        assert key not in values, line
        values[key] = value
    return values


def assert_identity(err: bytes) -> None:
    """encountered == emitted + every filtered counter."""
    values = stats_values(err)
    total = int(values[b"emitted"]) + sum(int(values[key]) for key in FILTER_KEYS)
    assert int(values[b"encountered"]) == total, values


def assert_full_block(res: Result, **counters) -> dict[bytes, bytes]:
    """A status-0 run whose stderr is exactly this complete block."""
    assert res.status == 0, res
    assert res.err == full_block(**counters), res.err
    values = stats_values(res.err)
    assert_identity(res.err)
    return values


def assert_stopped_block(res: Result, emitted: int) -> None:
    assert res.status == 0, res
    assert res.err == stopped_block(emitted), res.err


def build_kind(request: pytest.FixtureRequest) -> str:
    """The name of the build the binary fixture selected for this test."""
    return request.node.callspec.params["binary"]


def run_zfind(
    binary: Path,
    cwd: Path,
    *args: str,
    env: Optional[Mapping[str, str]] = None,
    stderr: object = subprocess.PIPE,
) -> Result:
    """Run zfind with this cwd, optionally a fixed environment and stderr sink."""
    done = subprocess.run(
        [str(binary), *args],
        cwd=cwd,
        env=dict(env) if env is not None else None,
        timeout=SPAWN_TIMEOUT,
        stdout=subprocess.PIPE,
        stderr=stderr,
    )
    return Result(out=done.stdout or b"", err=done.stderr or b"", status=done.returncode)


def run_with_stderr_closed(binary: Path, cwd: Path, *args: str) -> Result:
    """Run `zfind ... 2>&-`: the stats write must not fail the run."""
    command = " ".join(shlex.quote(part) for part in (str(binary), *args)) + " 2>&-"
    done = subprocess.run(
        ["/bin/sh", "-c", command],
        cwd=cwd,
        timeout=SPAWN_TIMEOUT,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    return Result(out=done.stdout or b"", err=done.stderr or b"", status=done.returncode)


# -----------------------------------------------------------------------------
# Fixture trees
# -----------------------------------------------------------------------------


def make_chain(root: Path) -> None:
    """A relative path several components past PATH_MAX, built with dir_fd.

    Each component is 250 bytes, so the 17th directory's display path is
    already well over PATH_MAX while the 16th is still comfortably under it.
    The directory fd keeps every absolute path used for creation short.
    """
    fd = os.open(root, os.O_RDONLY | os.O_DIRECTORY)
    try:
        for index in range(CHAIN_DEPTH):
            name = "d%03d" % index + "x" * (CHAIN_COMPONENT - 4)
            os.mkdir(name, dir_fd=fd)
            child = os.open(name, os.O_RDONLY | os.O_DIRECTORY, dir_fd=fd)
            os.close(fd)
            fd = child
        leaf = os.open("leaf.txt", os.O_WRONLY | os.O_CREAT, 0o644, dir_fd=fd)
        os.close(leaf)
    finally:
        os.close(fd)


def make_mixed(root: Path) -> None:
    """One tree with an entry for every disposition except depth and length."""
    (root / ".git").mkdir()
    (root / ".git" / "config").write_bytes(b"")
    (root / ".gitignore").write_bytes(b"keep-ignored\n")
    (root / "keep-ignored").write_bytes(b"")
    (root / "nomatch").write_bytes(b"")
    (root / "keep").write_bytes(b"")
    (root / "keepsub").mkdir()
    (root / "keepsub" / ".hidden").write_bytes(b"")
    (root / "keepsub" / "keep").write_bytes(b"")
    (root / "prunedkeep").mkdir()
    (root / "prunedkeep" / "inside").write_bytes(b"")
    (root / "keepdir2").mkdir()


MIXED_ARGS = (
    "--gitignore",
    "--no-hidden",
    "--exclude-name=prunedkeep",
    "--exclude-type=d",
    "keep",
)


# -----------------------------------------------------------------------------
# Shape: two-space indent, fixed order, exact completion strings
# -----------------------------------------------------------------------------


class TestStatsBlock:
    def test_complete_traversal_block_is_exact(self, binary: Path, testdata: Path):
        res = run_in(binary, testdata / "tiny", "--stats")
        assert res.out == TINY_DEFAULT
        assert_full_block(res, encountered=8, emitted=8)

    def test_no_results_is_the_same_block_with_zero_emitted(
        self, binary: Path, testdata: Path
    ):
        res = run_in(binary, testdata / "tiny", "--stats", "non_existent_match")
        assert res.out == b""
        assert_full_block(res, encountered=8, emitted=0, pattern=8)

    def test_every_line_is_printed_even_when_zero(
        self, binary: Path, testdata: Path
    ):
        values = assert_full_block(
            run_in(binary, testdata / "tiny", "--stats"), encountered=8, emitted=8
        )
        assert len(values) == 13, values
        assert values[b"completion"] == b"complete"
        for key in FILTER_KEYS:
            assert values[key] == b"0", (key, values)

    def test_emitted_counts_records_not_physical_lines(
        self, binary: Path, testdata: Path
    ):
        """The weird tree has a name with a newline; both still count once."""
        res = run_in(binary, testdata / "weird", "--stats")
        assert res.status == 0, res
        assert b"x\ny" in res.out
        assert_full_block(res, encountered=14, emitted=14)

    def test_repeated_stats_is_idempotent(self, binary: Path, testdata: Path):
        once = run_in(binary, testdata / "tiny", "--stats")
        twice = run_in(binary, testdata / "tiny", "--stats", "--stats")
        assert twice == once
        assert twice.err.count(STATS_HEADER) == 1


# -----------------------------------------------------------------------------
# Streams: stdout byte-identical, the block on stderr
# -----------------------------------------------------------------------------


class TestStatsStreams:
    @pytest.mark.parametrize(
        ("tree", "args"),
        [
            pytest.param("tiny", (), id="default"),
            pytest.param("tiny", ("--separator=\\0",), id="nul-separator"),
            pytest.param("tiny", ("--jsonl",), id="jsonl"),
            pytest.param("tiny", ("c",), id="pattern"),
            pytest.param("weird", ("--quote=always",), id="quote-always"),
            pytest.param("tiny", ("--color=always",), id="color-always"),
        ],
    )
    def test_stdout_is_byte_identical(
        self, binary: Path, testdata: Path, tree: str, args: tuple[str, ...]
    ):
        tree_path = testdata / tree
        plain = run_in(binary, tree_path, *args)
        res = run_in(binary, tree_path, "--stats", *args)
        assert plain.status == res.status == 0
        assert plain.err == b"", plain
        assert res.out == plain.out
        assert res.err.startswith(STATS_HEADER)

    def test_jsonl_keeps_the_block_out_of_the_machine_stream(
        self, binary: Path, testdata: Path
    ):
        res = run_in(binary, testdata / "tiny", "--stats", "--jsonl")
        assert res.out == b"".join(
            b'{"path":"%s","type":"%s"}\n' % (name, kind)
            for name, kind in [
                (b"a", b"file"), (b"b", b"file"), (b"ca", b"file"),
                (b"cb", b"file"), (b"dir", b"dir"), (b"dir/c", b"file"),
                (b"dir/d", b"file"), (b"e", b"file"),
            ]
        )
        assert_full_block(res, encountered=8, emitted=8)

    def test_stderr_to_devnull_leaves_stdout_unchanged(
        self, binary: Path, testdata: Path
    ):
        tree = testdata / "tiny"
        plain = run_in(binary, tree)
        res = run_zfind(binary, tree, "--stats", stderr=subprocess.DEVNULL)
        assert res.status == 0
        assert res.err == b""
        assert res.out == plain.out

    def test_closed_stderr_is_best_effort(self, binary: Path, testdata: Path):
        """`zfind --stats 2>&-` must not turn a successful search into exit 1."""
        tree = testdata / "tiny"
        plain = run_in(binary, tree)
        res = run_with_stderr_closed(binary, tree, "--stats")
        assert res.status == 0, res
        assert res.err == b""
        assert res.out == plain.out


# -----------------------------------------------------------------------------
# Dispositions: one counter per reason
# -----------------------------------------------------------------------------


class TestStatsDispositions:
    def test_pattern_rejection_still_walks_a_directory(
        self, binary: Path, tmp_path: Path
    ):
        tree = tmp_path / "tree"
        (tree / "hitdir").mkdir(parents=True)
        (tree / "missdir").mkdir()
        for name in ("hit", "miss", "hitdir/inside", "missdir/hit2"):
            (tree / name).write_bytes(b"")

        res = run_in(binary, tree, "--stats", "hit")
        assert entries(res.out) == [b"hit", b"hitdir/", b"missdir/hit2"]
        # missdir is rejected by the pattern but still walked, so hit2 is seen.
        assert_full_block(res, encountered=6, emitted=3, pattern=3)

    @pytest.mark.parametrize(
        "args",
        [("--type", "f"), ("--exclude-type", "d")],
        ids=["type-file", "exclude-type-dir"],
    )
    def test_type_rejection_does_not_prune_directories(
        self, binary: Path, testdata: Path, args: tuple[str, ...]
    ):
        res = run_in(binary, testdata / "tiny", "--stats", *args)
        assert entries(res.out) == [b"a", b"b", b"ca", b"cb", b"dir/c", b"dir/d", b"e"]
        assert_full_block(res, encountered=8, emitted=7, type_=1)

    def test_gitignore_rejection(self, binary: Path, tmp_path: Path):
        tree = tmp_path / "repo"
        (tree / ".git").mkdir(parents=True)
        (tree / ".git" / "config").write_bytes(b"")
        (tree / ".gitignore").write_bytes(b"ignored\n")
        (tree / "ignored").write_bytes(b"")
        (tree / "visible").write_bytes(b"")

        res = run_in(binary, tree, "--stats", "--gitignore")
        assert entries(res.out) == [b".gitignore", b"visible"]
        # .git is metadata and is never opened, so .git/config is not counted.
        assert_full_block(res, encountered=4, emitted=2, gitignore=1, metadata=1)

    def test_a_file_failing_the_pattern_before_an_ignore_rule(
        self, binary: Path, tmp_path: Path
    ):
        """Edge: for files the parse prefilter checks the pattern first."""
        tree = tmp_path / "repo"
        (tree / ".git").mkdir(parents=True)
        (tree / ".gitignore").write_bytes(b"ignored\n")
        (tree / "ignored").write_bytes(b"")
        (tree / "visible").write_bytes(b"")

        res = run_in(binary, tree, "--stats", "--gitignore", "zzz")
        assert res.out == b""
        assert_full_block(res, encountered=4, pattern=3, metadata=1)

    def test_hidden_rejection(self, binary: Path, tmp_path: Path):
        tree = tmp_path / "tree"
        (tree / ".dotdir").mkdir(parents=True)
        (tree / "sub").mkdir()
        for name in (
            "visible", ".dotfile", ".dotdir/inside", ".dotdir/.deep",
            "sub/visible2", "sub/.dot2",
        ):
            (tree / name).write_bytes(b"")

        res = run_in(binary, tree, "--stats", "--no-hidden")
        assert entries(res.out) == [b"sub/", b"sub/visible2", b"visible"]
        # .dotdir is rejected before it is opened: its two children are uncounted.
        assert_full_block(res, encountered=6, emitted=3, hidden=3)

    def test_exclude_name_prunes_by_name_whatever_the_type(
        self, binary: Path, tmp_path: Path
    ):
        tree = tmp_path / "tree"
        (tree / "prune_d").mkdir(parents=True)
        for name in ("prune", "keep", "prune_d/inside"):
            (tree / name).write_bytes(b"")

        res = run_in(
            binary, tree, "--stats",
            "--exclude-name=prune", "--exclude-name=prune_d",
        )
        assert entries(res.out) == [b"keep"]
        # A regular file and a directory are both pruned by name; prune_d is
        # rejected before it is opened, so its child is never encountered.
        assert_full_block(res, encountered=3, emitted=1, exclude_name=2)

    def test_metadata_gate_runs_before_the_hidden_gate(
        self, binary: Path, tmp_path: Path
    ):
        tree = tmp_path / "repo"
        (tree / ".git").mkdir(parents=True)
        (tree / ".git" / "config").write_bytes(b"")
        (tree / ".gitignore").write_bytes(b"")
        (tree / "visible").write_bytes(b"")

        # No --gitignore: there is no active repository, so .git is just hidden.
        res = run_in(binary, tree, "--stats", "--no-hidden")
        assert entries(res.out) == [b"visible"]
        assert_full_block(res, encountered=3, emitted=1, hidden=2)

        # --gitignore: the metadata gate sees .git before the hidden gate does.
        res = run_in(binary, tree, "--stats", "--gitignore", "--no-hidden")
        assert entries(res.out) == [b"visible"]
        assert_full_block(res, encountered=3, emitted=1, hidden=1, metadata=1)

    def test_depth_lower_bound_counts_matched_entries(
        self, binary: Path, testdata: Path
    ):
        res = run_in(binary, testdata / "tiny", "--stats", "--depth=2..")
        assert entries(res.out) == [b"dir/c", b"dir/d"]
        assert_full_block(res, encountered=8, emitted=2, depth=6)

    def test_depth_upper_bound_is_a_traversal_bound(
        self, binary: Path, tmp_path: Path
    ):
        tree = tmp_path / "tree"
        (tree / "d" / "e").mkdir(parents=True)
        (tree / "a").write_bytes(b"")
        (tree / "d" / "f").write_bytes(b"")
        (tree / "d" / "e" / "g").write_bytes(b"")

        bounded = run_in(binary, tree, "--stats", "--depth=..2")
        assert entries(bounded.out) == [b"a", b"d/", b"d/e/", b"d/f"]
        # e is at the upper bound: printed, never opened, so g is never read.
        assert_full_block(bounded, encountered=4, emitted=4)

        full = run_in(binary, tree, "--stats")
        assert entries(full.out) == [b"a", b"d/", b"d/e/", b"d/e/g", b"d/f"]
        assert_full_block(full, encountered=5, emitted=5)

    def test_display_path_overflow_counts_each_dropped_entry(
        self, binary: Path, tmp_path: Path
    ):
        tree = tmp_path / "tree"
        tree.mkdir()
        make_chain(tree)

        plain = run_in(binary, tree)
        assert plain.status == 0, plain
        assert plain.err == b""
        listing = entries(plain.out)
        # The 16th directory still fits; the 17th is the first over PATH_MAX.
        assert len(listing) == 16, listing
        assert len(listing[0]) < PATH_LIMIT

        res = run_in(binary, tree, "--stats")
        assert res.out == plain.out
        # The 17th name is read, then dropped when its display path overflows;
        # its children are never read.
        assert_full_block(res, encountered=17, emitted=16, too_long=1)

    def test_symlinks_reports_walker_policy(
        self, binary: Path, request: pytest.FixtureRequest, tmp_path: Path
    ):
        tree = tmp_path / "tree"
        tree.mkdir()
        (tree / "keep").write_bytes(b"")
        (tree / "other").write_bytes(b"")
        (tree / "lnk").symlink_to("keep")
        (tree / "dangling").symlink_to("missing")

        symlinks = 0 if build_kind(request) in UNKNOWN_TYPE_BUILDS else 2
        res = run_in(binary, tree, "--stats")
        assert entries(res.out) == [b"dangling", b"keep", b"lnk", b"other"]
        assert_full_block(res, encountered=4, emitted=4, symlinks=symlinks)

        # A symlink that also fails the pattern counts in both places.
        res = run_in(binary, tree, "--stats", "keep")
        assert entries(res.out) == [b"keep"]
        assert_full_block(res, encountered=4, emitted=1, pattern=3, symlinks=symlinks)

    @pytest.mark.skipif(os.geteuid() == 0, reason="root reads a mode-000 directory")
    def test_unreadable_child_directory_is_informational(
        self, binary: Path, tmp_path: Path
    ):
        tree = tmp_path / "tree"
        tree.mkdir()
        (tree / "ok").write_bytes(b"")
        (tree / "okdir").mkdir()
        locked = tree / "locked"
        locked.mkdir()
        (locked / "secret").write_bytes(b"")
        locked.chmod(0)
        try:
            plain = run_in(binary, tree)
            res = run_in(binary, tree, "--stats")
        finally:
            locked.chmod(0o755)

        assert entries(res.out) == [b"locked/", b"ok", b"okdir/"]
        assert res.out == plain.out
        assert_full_block(res, encountered=3, emitted=3, unreadable=1)


# -----------------------------------------------------------------------------
# Identity and build parity
# -----------------------------------------------------------------------------


class TestStatsIdentity:
    def test_mixed_tree_closes_the_identity(self, binary: Path, tmp_path: Path):
        tree = tmp_path / "tree"
        tree.mkdir()
        make_mixed(tree)

        res = run_in(binary, tree, "--stats", *MIXED_ARGS)
        assert entries(res.out) == [b"keep", b"keepsub/keep"]
        values = assert_full_block(
            res,
            encountered=10,
            emitted=2,
            pattern=1,
            type_=2,
            gitignore=1,
            hidden=2,
            exclude_name=1,
            metadata=1,
        )
        emit_count = int(values[b"emitted"])
        assert len(entries(res.out)) == emit_count

    def test_parallel_and_serial_print_the_same_block(
        self, zfind_path: Path, serial_zfind_path: Path, tmp_path: Path
    ):
        tree = tmp_path / "tree"
        tree.mkdir()
        make_mixed(tree)

        parallel = run_in(zfind_path, tree, "--stats", *MIXED_ARGS)
        serial = run_in(serial_zfind_path, tree, "--stats", *MIXED_ARGS)
        assert parallel.status == serial.status == 0
        assert parallel.out == serial.out
        assert serial.err == parallel.err
        assert_full_block(
            parallel,
            encountered=10,
            emitted=2,
            pattern=1,
            type_=2,
            gitignore=1,
            hidden=2,
            exclude_name=1,
            metadata=1,
        )


# -----------------------------------------------------------------------------
# --limit and --depth=..0: the short blocks
# -----------------------------------------------------------------------------


class TestStatsLimit:
    @pytest.fixture
    def many_files(self, tmp_path: Path) -> Path:
        tree = tmp_path / "tree"
        tree.mkdir()
        for index in range(120):
            (tree / f"f{index:03d}").write_bytes(b"")
        return tree

    def test_reached_limit_prints_three_lines(self, binary: Path, many_files: Path):
        plain = run_in(binary, many_files, "--limit", "100")
        res = run_in(binary, many_files, "--stats", "--limit", "100")
        assert len(entries(res.out)) == 100
        assert res.out == plain.out
        assert_stopped_block(res, 100)

    def test_limit_one_prints_three_lines(self, binary: Path, many_files: Path):
        res = run_in(binary, many_files, "--stats", "--limit", "1")
        assert entries(res.out) == [b"f000"]
        assert_stopped_block(res, 1)

    def test_limit_equal_to_the_result_count_is_stopped(
        self, binary: Path, testdata: Path
    ):
        """The writer exits inside the Nth frame, so the limit is reached."""
        res = run_in(binary, testdata / "tiny", "--stats", "--limit", "8")
        assert entries(res.out) == entries(TINY_DEFAULT)
        assert_stopped_block(res, 8)

    def test_unreached_limit_prints_the_full_block(
        self, binary: Path, testdata: Path
    ):
        res = run_in(binary, testdata / "tiny", "--stats", "--limit", "100")
        assert entries(res.out) == entries(TINY_DEFAULT)
        assert_full_block(res, encountered=8, emitted=8)

    def test_limit_zero_prints_the_stopped_block(
        self, binary: Path, testdata: Path
    ):
        res = run_in(binary, testdata / "tiny", "--stats", "--limit", "0")
        assert res.out == b""
        assert_stopped_block(res, 0)

    def test_limit_wins_over_depth_zero(self, binary: Path, testdata: Path):
        res = run_in(
            binary, testdata / "tiny", "--stats", "--limit", "0", "--depth=..0"
        )
        assert res.out == b""
        assert_stopped_block(res, 0)

    def test_limit_with_a_nul_separator_keeps_stdout(
        self, binary: Path, many_files: Path
    ):
        plain = run_in(binary, many_files, "--separator=\\0", "--limit", "100")
        res = run_in(
            binary, many_files, "--stats", "--separator=\\0", "--limit", "100"
        )
        assert res.out == plain.out
        assert_stopped_block(res, 100)

    def test_a_stopped_run_omits_the_traversal_counters(
        self, binary: Path, tmp_path: Path
    ):
        """With filters active the block is still only the three stopped lines."""
        tree = tmp_path / "tree"
        tree.mkdir()
        for index in range(20):
            (tree / f"f{index:03d}").write_bytes(b"")
        (tree / ".hidden").write_bytes(b"")
        res = run_in(binary, tree, "--stats", "--no-hidden", "--limit", "5")
        assert entries(res.out) == [b"f000", b"f001", b"f002", b"f003", b"f004"]
        assert_stopped_block(res, 5)


class TestStatsDepthZero:
    def test_depth_zero_prints_the_full_zero_block(
        self, binary: Path, testdata: Path
    ):
        res = run_in(binary, testdata / "tiny", "--stats", "--depth=..0")
        assert res.out == b""
        assert_full_block(res)
        assert stats_values(res.err)[b"completion"] == b"complete"

    def test_depth_zero_still_validates_the_start_path(
        self, binary: Path, tmp_path: Path
    ):
        missing = tmp_path / "missing"
        res = run_in(binary, tmp_path, "--stats", "--depth=..0", "--path", str(missing))
        assert res.status == 1
        assert res.err == f"zfind: starting path '{missing}' does not exist\n".encode()
        assert b"zfind: stats" not in res.err


# -----------------------------------------------------------------------------
# CLI: --show-config, config file, --help, fatal errors
# -----------------------------------------------------------------------------


class TestStatsConfig:
    def test_show_config_prints_the_note_when_set(
        self, binary: Path, tmp_path: Path
    ):
        res = run_zfind(binary, tmp_path, "--show-config", "--stats")
        assert res.status == 0, res
        assert res.err == b""
        assert b"zfind: stats" not in res.out
        assert res.out.count(STATS_NOTE) == 1
        assert STATS_NOTE in res.out.splitlines()

    def test_show_config_has_no_note_without_stats(
        self, binary: Path, tmp_path: Path
    ):
        res = run_zfind(binary, tmp_path, "--show-config")
        assert res.status == 0, res
        assert res.err == b""
        assert b"--stats" not in res.out

    def test_stats_is_rejected_in_a_config_file(
        self, binary: Path, tmp_path: Path
    ):
        home = tmp_path / "home"
        cfg_dir = home / ".config" / "zfind"
        cfg_dir.mkdir(parents=True)
        cfg_file = cfg_dir / "config"
        cfg_file.write_bytes(b"--stats\n")

        res = run_zfind(
            binary, tmp_path, "--path", str(tmp_path), env={"HOME": str(home)}
        )
        assert res == Result(
            out=b"",
            err=(
                f"zfind: {cfg_file}:1: option not allowed in a config file\n".encode()
            ),
            status=1,
        )


class TestStatsCli:
    def test_help_lists_stats_and_prints_no_block(
        self, binary: Path, testdata: Path
    ):
        res = run_in(binary, testdata / "tiny", "--stats", "--help")
        assert res.status == 0, res
        assert b"--stats" in res.out
        assert res.err == b""

    @pytest.mark.parametrize(
        "arg", ["--stats=1", "--stats=", "--no-stats"], ids=["value", "empty", "negation"]
    )
    def test_only_the_bare_flag_is_accepted(
        self, binary: Path, testdata: Path, arg: str
    ):
        res = run_in(binary, testdata / "tiny", arg)
        assert res == Result(out=b"", err=b"zfind: unknown option\n", status=1)

    def test_a_missing_start_path_prints_no_stats(
        self, binary: Path, tmp_path: Path
    ):
        missing = tmp_path / "missing"
        res = run_in(binary, tmp_path, "--stats", "--path", str(missing))
        assert res.status == 1
        assert res.err == f"zfind: starting path '{missing}' does not exist\n".encode()

    @pytest.mark.skipif(os.geteuid() == 0, reason="root can open a mode-000 directory")
    def test_an_unreadable_start_path_prints_no_stats(
        self, binary: Path, tmp_path: Path
    ):
        closed = tmp_path / "closed"
        closed.mkdir()
        closed.chmod(0)
        try:
            res = run_in(binary, tmp_path, "--stats", "--path", str(closed))
        finally:
            closed.chmod(0o755)
        assert res.status == 1
        assert res.err == f"zfind: cannot open starting path '{closed}' (EACCES)\n".encode()

    @pytest.mark.skipif(not DEV_FULL.exists(), reason="Requires /dev/full (Unix only)")
    def test_a_stdout_write_error_prints_no_stats(
        self, binary: Path, testdata: Path
    ):
        with open(DEV_FULL, "wb") as full:
            done = subprocess.run(
                [str(binary), "--stats"],
                cwd=testdata / "tiny",
                stdout=full,
                stderr=subprocess.PIPE,
                timeout=SPAWN_TIMEOUT,
            )
        assert done.returncode == 1
        assert done.stderr == b"zfind: write error\n"


# -----------------------------------------------------------------------------
# Multi-filter attribution: the documented asymmetry of the d_type walker
# -----------------------------------------------------------------------------


class TestStatsMultiFilter:
    """An entry failing several filters has one counter; the identity holds.

    The parse prefilter's order is part of the contract (type before pattern for
    known non-directories, pattern before type for directories). The lstat-only
    builds do not see known non-directories, so only the identity is asserted
    there.
    """

    def _tree(self, tmp_path: Path, entries_: dict[str, bool]) -> Path:
        tree = tmp_path / "tree"
        tree.mkdir()
        for name, is_dir in entries_.items():
            if is_dir:
                (tree / name).mkdir()
            else:
                (tree / name).write_bytes(b"")
        return tree

    def test_a_file_failing_type_and_pattern(
        self, binary: Path, request: pytest.FixtureRequest, tmp_path: Path
    ):
        tree = self._tree(tmp_path, {"abc": False})
        res = run_in(binary, tree, "--stats", "--type", "d", "zzz")
        assert res.out == b""
        if build_kind(request) in UNKNOWN_TYPE_BUILDS:
            assert_identity(res.err)
        else:
            assert_full_block(res, encountered=1, type_=1)

    def test_a_directory_failing_pattern_and_type(
        self, binary: Path, request: pytest.FixtureRequest, tmp_path: Path
    ):
        tree = self._tree(tmp_path, {"abc": True})
        res = run_in(binary, tree, "--stats", "--type", "f", "zzz")
        assert res.out == b""
        if build_kind(request) in UNKNOWN_TYPE_BUILDS:
            assert_identity(res.err)
        else:
            assert_full_block(res, encountered=1, pattern=1)

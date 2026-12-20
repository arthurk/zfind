"""Tests for --jsonl output (issue #65): one JSON object per result."""

from __future__ import annotations

import json
import os
import subprocess
from pathlib import Path
from typing import Mapping, Optional

import pytest
from helpers import SPAWN_TIMEOUT, Result, entries, run_in

# The user-set note in a --show-config dump (decision 13).
JSONL_NOTE = b"# --jsonl (command line only, not allowed in a config file)"

# The tiny tree in output order, as --jsonl must print it. A directory carries
# "type":"dir" and never a trailing slash.
TINY_JSONL = [
    b'{"path":"a","type":"file"}',
    b'{"path":"b","type":"file"}',
    b'{"path":"ca","type":"file"}',
    b'{"path":"cb","type":"file"}',
    b'{"path":"dir","type":"dir"}',
    b'{"path":"dir/c","type":"file"}',
    b'{"path":"dir/d","type":"file"}',
    b'{"path":"e","type":"file"}',
]

# The weird tree in output order. It pins every escaping class the issue names:
# a literal backslash (doubled), a newline in a file and in a directory name,
# valid UTF-8 passed through, and the invalid 0xff byte replaced by U+FFFD.
WEIRD_JSONL = [
    b'{"path":"--limit","type":"file"}',
    b'{"path":"-0","type":"file"}',
    b'{"path":"-h","type":"file"}',
    b'{"path":"-t","type":"file"}',
    b'{"path":"a*b","type":"file"}',
    b'{"path":"back\\\\slash","type":"file"}',
    b'{"path":"c?d","type":"file"}',
    b'{"path":"caf\xc3\xa9","type":"file"}',
    b'{"path":"hi\xef\xbf\xbd","type":"file"}',
    b'{"path":"q\\nr","type":"dir"}',
    b'{"path":"q\\nr/s","type":"file"}',
    b'{"path":"sp ace","type":"file"}',
    b'{"path":"x\\ny","type":"file"}',
    b'{"path":"z","type":"file"}',
]

TINY_DEFAULT = b"a\nb\nca\ncb\ndir/\ndir/c\ndir/d\ne\n"


def expected_out(lines: list[bytes]) -> bytes:
    return b"".join(line + b"\n" for line in lines)


def records(res: Result) -> list[bytes]:
    """The physical output lines; one per result, newline-terminated."""
    assert res.out == b"" or res.out.endswith(b"\n"), "output must be newline-terminated"
    return res.out.split(b"\n")[:-1]


def decoded(res: Result) -> list[dict]:
    """Each output line through a strict JSON parser (no raw control bytes)."""
    return [json.loads(line.decode("utf-8")) for line in records(res)]


def run_zfind(
    binary: Path,
    cwd: Path,
    *args: str,
    env: Optional[Mapping[str, str]] = None,
) -> Result:
    """Run zfind with exactly this environment (not the test process's)."""
    done = subprocess.run(
        [str(binary), *args],
        cwd=cwd,
        env=dict(env) if env is not None else None,
        timeout=SPAWN_TIMEOUT,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    return Result(out=done.stdout or b"", err=done.stderr or b"", status=done.returncode)


def dump_sections(out: bytes) -> tuple[list[bytes], list[bytes]]:
    """Split a --show-config dump into (built-in defaults, user-set lines)."""
    parts = out.split(b"\n\n")
    assert len(parts) >= 2, out
    defaults = parts[1].splitlines()
    user = parts[2].splitlines() if len(parts) > 2 else []
    return defaults, user


# -----------------------------------------------------------------------------
# Shape: one object per result, keys in order, no whitespace
# -----------------------------------------------------------------------------

class TestJsonlShape:
    def test_tiny_output_is_exact(self, binary: Path, testdata: Path):
        res = run_in(binary, testdata / "tiny", "--jsonl")
        assert res.status == 0, res
        assert res.err == b""
        assert res.out == expected_out(TINY_JSONL)

    def test_object_structure_has_no_whitespace(self, zfind_path: Path, testdata: Path):
        res = run_in(zfind_path, testdata / "tiny", "--jsonl")
        assert res.status == 0, res
        for line in records(res):
            # The frame is exact, which pins no whitespace between the tokens
            # while still allowing a legitimate space inside a path value.
            assert line.startswith(b'{"path":"'), line
            assert line.endswith(b'"}'), line
            assert line.count(b'","type":"') == 1, line
        for obj in decoded(res):
            assert list(obj) == ["path", "type"], obj

    def test_weird_types_and_paths(self, zfind_path: Path, testdata: Path):
        """Every weird entry and escaping class; cross-build type mapping is
        covered by the tests that stay on `binary`."""
        res = run_in(zfind_path, testdata / "weird", "--jsonl")
        assert res.status == 0, res
        assert res.err == b""
        assert res.out == expected_out(WEIRD_JSONL)

        by_path = {obj["path"]: obj["type"] for obj in decoded(res)}
        assert by_path["café"] == "file"
        assert by_path["hi\ufffd"] == "file"
        assert by_path["q\nr"] == "dir"
        assert by_path["x\ny"] == "file"
        assert by_path["back\\slash"] == "file"
        # The replacement is the raw UTF-8 encoding, never a \ufffd escape.
        assert b"hi\xef\xbf\xbd" in res.out
        assert b"\xff" not in res.out

    def test_symlink_and_other_types(self, binary: Path, tmp_path: Path):
        tree = tmp_path / "tree"
        (tree / "dir").mkdir(parents=True)
        (tree / "dir" / "inner").write_bytes(b"")
        (tree / "file").write_bytes(b"")
        (tree / "lnk").symlink_to("file")
        (tree / "dlnk").symlink_to("dir")
        (tree / "broken").symlink_to("gone")
        os.mkfifo(tree / "fifo")

        res = run_in(binary, tree, "--jsonl")
        assert res.status == 0, res
        assert res.err == b""
        types = {obj["path"]: obj["type"] for obj in decoded(res)}
        assert types == {
            "broken": "symlink",
            "dir": "dir",
            "dir/inner": "file",
            "dlnk": "symlink",
            "fifo": "other",
            "file": "file",
            "lnk": "symlink",
        }
        assert all(not path.endswith("/") for path in types)

    def test_empty_result_is_zero_bytes(self, zfind_path: Path, testdata: Path):
        res = run_in(zfind_path, testdata / "tiny", "--jsonl", "no-such-name")
        assert res == Result(out=b"", err=b"", status=0)

    def test_default_output_is_unchanged(self, zfind_path: Path, testdata: Path):
        res = run_in(zfind_path, testdata / "tiny")
        assert res == Result(out=TINY_DEFAULT, err=b"", status=0)


# -----------------------------------------------------------------------------
# Escaping: quotes, backslashes, control bytes, UTF-8
# -----------------------------------------------------------------------------

class TestJsonlEscaping:
    def test_quote_and_backslash(self, zfind_path: Path, tmp_path: Path):
        tree = tmp_path / "tree"
        tree.mkdir()
        cases = {
            b'quo"te': b'{"path":"quo\\"te","type":"file"}',
            b"back\\slash": b'{"path":"back\\\\slash","type":"file"}',
        }
        for name in cases:
            (tree / os.fsdecode(name)).write_bytes(b"")

        res = run_in(zfind_path, tree, "--jsonl")
        assert res.status == 0, res
        got = {
            json.loads(line.decode())["path"].encode(): line
            for line in records(res)
        }
        assert got == cases

    def test_newline_tab_and_control_bytes(self, zfind_path: Path, tmp_path: Path):
        tree = tmp_path / "tree"
        tree.mkdir()
        cases = {
            b"x\ny": b'{"path":"x\\ny","type":"file"}',
            b"t\tab": b'{"path":"t\\tab","type":"file"}',
            b"b\bsp": b'{"path":"b\\bsp","type":"file"}',
            b"f\ff": b'{"path":"f\\ff","type":"file"}',
            b"r\rr": b'{"path":"r\\rr","type":"file"}',
            b"c\x01c": b'{"path":"c\\u0001c","type":"file"}',
            b"u\x1fu": b'{"path":"u\\u001fu","type":"file"}',
        }
        for name in cases:
            (tree / os.fsdecode(name)).write_bytes(b"")

        res = run_in(zfind_path, tree, "--jsonl")
        assert res.status == 0, res
        lines = records(res)
        # One physical line per result: a raw newline would split a record.
        assert len(lines) == len(cases)
        got = {
            json.loads(line.decode())["path"].encode(): line
            for line in lines
        }
        assert got == cases

    def test_valid_utf8_passes_through(self, zfind_path: Path, tmp_path: Path):
        tree = tmp_path / "tree"
        tree.mkdir()
        (tree / os.fsdecode(b"caf\xc3\xa9")).write_bytes(b"")

        res = run_in(zfind_path, tree, "--jsonl")
        assert res == Result(
            out=b'{"path":"caf\xc3\xa9","type":"file"}\n', err=b"", status=0
        )
        assert decoded(res)[0]["path"] == "café"

    def test_invalid_utf8_becomes_replacement_character(
        self, zfind_path: Path, tmp_path: Path
    ):
        tree = tmp_path / "tree"
        tree.mkdir()
        (tree / os.fsdecode(b"hi\xff")).write_bytes(b"")

        res = run_in(zfind_path, tree, "--jsonl")
        assert res == Result(
            out=b'{"path":"hi\xef\xbf\xbd","type":"file"}\n', err=b"", status=0
        )
        assert decoded(res)[0]["path"] == "hi\ufffd"


# -----------------------------------------------------------------------------
# --limit: an exact line prefix, never a partial record
# -----------------------------------------------------------------------------

class TestJsonlLimit:
    @pytest.mark.parametrize("limit", [0, 1, 3, 7, 10, 14, 20])
    def test_limit_is_an_exact_line_prefix(
        self, binary: Path, testdata: Path, limit: int
    ):
        full = run_in(binary, testdata / "weird", "--jsonl")
        assert full.status == 0, full
        all_lines = full.out.splitlines(keepends=True)
        res = run_in(binary, testdata / "weird", "--jsonl", "--limit", str(limit))
        assert res.status == 0, res
        assert res.out == b"".join(all_lines[:limit])

    def test_limit_zero_is_zero_bytes(self, binary: Path, testdata: Path):
        res = run_in(binary, testdata / "tiny", "--jsonl", "--limit", "0")
        assert res == Result(out=b"", err=b"", status=0)


# -----------------------------------------------------------------------------
# Separator: only a single newline is allowed
# -----------------------------------------------------------------------------

class TestJsonlSeparator:
    def test_explicit_newline_matches_the_default(self, zfind_path: Path, testdata: Path):
        default = run_in(zfind_path, testdata / "tiny", "--jsonl")
        explicit = run_in(
            zfind_path, testdata / "tiny", "--jsonl", "--separator=\\n"
        )
        assert default.status == 0, default
        assert explicit == default

    @pytest.mark.parametrize(
        "separator",
        ["\\0", "\\t", ";", "XY", "\\\\"],
        ids=["nul", "tab", "semicolon", "two-bytes", "backslash"],
    )
    def test_other_separators_are_rejected(
        self, zfind_path: Path, testdata: Path, separator: str
    ):
        res = run_in(
            zfind_path, testdata / "tiny", "--jsonl", f"--separator={separator}"
        )
        assert res == Result(
            out=b"",
            err=b"zfind: cannot combine --jsonl and --separator\n",
            status=1,
        )


# -----------------------------------------------------------------------------
# --absolute: the path value is absolute
# -----------------------------------------------------------------------------

class TestJsonlAbsolute:
    def test_paths_are_absolute(self, binary: Path, testdata: Path):
        tree = testdata / "tiny"
        baseline = run_in(binary, tree, "--absolute")
        names = [
            name[:-1] if name.endswith(b"/") else name
            for name in entries(baseline.out)
        ]
        res = run_in(binary, tree, "--jsonl", "--absolute")
        assert res.status == 0, res
        objs = decoded(res)
        assert [obj["path"].encode() for obj in objs] == names
        assert all(os.path.isabs(obj["path"]) for obj in objs)


# -----------------------------------------------------------------------------
# --depth: the same bounds, never a trailing slash
# -----------------------------------------------------------------------------

class TestJsonlDepth:
    @pytest.mark.parametrize(
        "value",
        ["..0", "..1", "..2", "1..1", "2..2", "2..", "all"],
        ids=[
            "max-zero",
            "max-one",
            "max-two",
            "equal-one",
            "equal-two",
            "min-two",
            "all",
        ],
    )
    def test_depth_paths_match_the_default_run(
        self, binary: Path, testdata: Path, value: str
    ):
        baseline = run_in(binary, testdata / "tiny", f"--depth={value}")
        assert baseline.status == 0, baseline
        names = [
            name[:-1] if name.endswith(b"/") else name
            for name in entries(baseline.out)
        ]
        res = run_in(binary, testdata / "tiny", "--jsonl", f"--depth={value}")
        assert res.status == 0, res
        assert res.err == b""
        assert [obj["path"].encode() for obj in decoded(res)] == names

    def test_depth_zero_is_zero_bytes(self, binary: Path, testdata: Path):
        res = run_in(binary, testdata / "tiny", "--jsonl", "--depth=..0")
        assert res == Result(out=b"", err=b"", status=0)


# -----------------------------------------------------------------------------
# --color and --quote are silently off under --jsonl
# -----------------------------------------------------------------------------

class TestJsonlSuppression:
    def test_color_always_emits_no_ansi(self, zfind_path: Path, testdata: Path):
        res = run_in(zfind_path, testdata / "tiny", "--jsonl", "--color=always")
        assert res.status == 0, res
        assert res.out == expected_out(TINY_JSONL)
        assert b"\x1b" not in res.out

    def test_quote_always_applies_no_quoting(self, zfind_path: Path, testdata: Path):
        res = run_in(zfind_path, testdata / "weird", "--jsonl", "--quote=always")
        assert res.status == 0, res
        assert res.out == expected_out(WEIRD_JSONL)


# -----------------------------------------------------------------------------
# Config file: --jsonl is rejected, and --show-config prints the note
# -----------------------------------------------------------------------------

class TestJsonlConfig:
    def test_jsonl_is_rejected_in_a_config_file(
        self, zfind_path: Path, tmp_path: Path
    ):
        home = tmp_path / "home"
        cfg_dir = home / ".config" / "zfind"
        cfg_dir.mkdir(parents=True)
        cfg_file = cfg_dir / "config"
        cfg_file.write_bytes(b"--jsonl\n")

        res = run_zfind(zfind_path, tmp_path, env={"HOME": str(home)})
        assert res == Result(
            out=b"",
            err=f"zfind: {cfg_file}:1: option not allowed in a config file\n".encode(),
            status=1,
        )

    def test_show_config_prints_the_note_when_set(
        self, zfind_path: Path, tmp_path: Path
    ):
        home = tmp_path / "home"
        home.mkdir()
        res = run_zfind(
            zfind_path, tmp_path, "--show-config", "--jsonl", env={"HOME": str(home)}
        )
        assert res.status == 0, res
        assert res.err == b""
        defaults, user = dump_sections(res.out)
        assert JSONL_NOTE not in defaults
        assert user == [JSONL_NOTE]
        assert res.out.count(JSONL_NOTE) == 1

    def test_show_config_has_no_note_without_jsonl(
        self, zfind_path: Path, tmp_path: Path
    ):
        home = tmp_path / "home"
        home.mkdir()
        res = run_zfind(zfind_path, tmp_path, "--show-config", env={"HOME": str(home)})
        assert res.status == 0, res
        assert res.err == b""
        assert b"--jsonl" not in res.out

    def test_separator_conflict_uses_the_effective_separator(
        self, zfind_path: Path, tmp_path: Path
    ):
        """Decision 11 checks the effective separator, not a command-line flag.

        The only separator here comes from the config file, so an
        implementation that asked "was --separator given on the command line?"
        would print the tree instead of failing.
        """
        home = tmp_path / "home"
        cfg_dir = home / ".config" / "zfind"
        cfg_dir.mkdir(parents=True)
        (cfg_dir / "config").write_bytes(b"--separator=\\0\n")

        res = run_zfind(zfind_path, tmp_path, "--jsonl", env={"HOME": str(home)})
        assert res == Result(
            out=b"",
            err=b"zfind: cannot combine --jsonl and --separator\n",
            status=1,
        )

    def test_command_line_newline_overrides_the_config_separator(
        self, zfind_path: Path, testdata: Path, tmp_path: Path
    ):
        """The config separator is still non-newline, but the CLI wins."""
        home = tmp_path / "home"
        cfg_dir = home / ".config" / "zfind"
        cfg_dir.mkdir(parents=True)
        (cfg_dir / "config").write_bytes(b"--separator=\\0\n")

        res = run_zfind(
            zfind_path,
            testdata / "tiny",
            "--jsonl",
            "--separator=\\n",
            env={"HOME": str(home)},
        )
        assert res == Result(out=expected_out(TINY_JSONL), err=b"", status=0)

    def test_show_config_wins_over_the_separator_conflict(
        self, zfind_path: Path, tmp_path: Path
    ):
        """Decision 13: the dump exits before the separator check runs."""
        home = tmp_path / "home"
        home.mkdir()
        res = run_zfind(
            zfind_path,
            tmp_path,
            "--show-config",
            "--jsonl",
            "--separator=x",
            env={"HOME": str(home)},
        )
        assert res.status == 0, res
        assert res.err == b""
        defaults, user = dump_sections(res.out)
        assert JSONL_NOTE not in defaults
        assert user == [JSONL_NOTE, b"--separator=x"]
        assert res.out.count(JSONL_NOTE) == 1


# -----------------------------------------------------------------------------
# Option parsing: a bare boolean, no value and no aliases
# -----------------------------------------------------------------------------

class TestJsonlOptionParsing:
    @pytest.mark.parametrize(
        "arg", ["--jsonl=1", "--jsonl=", "--json", "--no-jsonl"]
    )
    def test_only_the_bare_flag_is_accepted(
        self, zfind_path: Path, testdata: Path, arg: str
    ):
        res = run_in(zfind_path, testdata / "tiny", arg)
        assert res == Result(out=b"", err=b"zfind: unknown option\n", status=1)

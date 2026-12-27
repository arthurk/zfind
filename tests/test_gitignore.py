"""Focused tests for .gitignore behavior."""

from __future__ import annotations

from pathlib import Path

import pytest
from expected import IGNORES, IGNORES_GITIGNORE, IGNORES_GITIGNORE_NO_HIDDEN
from helpers import ZfindRunner, entries, run_in


class TestGitignore:
    @pytest.mark.parametrize("args, expected", [
        pytest.param([], IGNORES, id="default-gitignore-not-applied"),
        pytest.param(["--no-gitignore"], IGNORES, id="explicit-no-gitignore"),
        pytest.param(["--gitignore"], IGNORES_GITIGNORE, id="gitignore-applied"),
        pytest.param(["--gitignore", "--no-hidden"], IGNORES_GITIGNORE_NO_HIDDEN, id="gitignore-no-hidden"),
    ])
    def test_tree_listings(self, zfind: ZfindRunner, args: list[str], expected: list[bytes]):
        res = zfind("ignores", *args)
        assert res.status == 0, f"Command failed: {res}"
        assert entries(res.out) == expected

    def test_gitignore_only_applies_if_cwd_contains_dot_git(self, zfind: ZfindRunner):
        """ignores/sub has a .gitignore, but .git is one level up."""
        res_plain = zfind("ignores/sub")
        assert res_plain.status == 0, f"Baseline run failed: {res_plain}"
        plain = entries(res_plain.out)
        assert len(plain) > 0, "Baseline output unexpectedly empty"

        res_git = zfind("ignores/sub", "--gitignore")
        assert res_git.status == 0, f"Gitignore run failed: {res_git}"
        assert entries(res_git.out) == plain
        assert b"noise.log" in plain

    def test_gitignore_question_and_double_star_syntax(
        self, zfind_path: Path, tmp_path: Path
    ):
        tree = tmp_path / "tree"
        tree.mkdir()
        (tree / ".git").mkdir()
        (tree / ".gitignore").write_bytes(b"?.log\n**/gen/*.tmp\nbuild/**\n")
        (tree / ".ignore").write_bytes(b"important.log\n")
        for name in ("a.log", "ab.log", "important.log"):
            (tree / name).write_bytes(b"")
        (tree / "gen").mkdir()
        (tree / "gen" / "x.tmp").write_bytes(b"")
        (tree / "gen" / "x.keep").write_bytes(b"")
        (tree / "deep" / "gen").mkdir(parents=True)
        (tree / "deep" / "gen" / "y.tmp").write_bytes(b"")
        (tree / "build" / "sub").mkdir(parents=True)
        (tree / "build" / "sub" / "file").write_bytes(b"")

        res = run_in(zfind_path, tree, "--gitignore")
        assert res.status == 0, f"Command failed: {res}"
        assert res.err == b""
        assert entries(res.out) == [
            b".gitignore",
            b".ignore",
            b"ab.log",
            b"build/",
            b"deep/",
            b"deep/gen/",
            b"gen/",
            b"gen/x.keep",
            b"important.log",
        ]

    def test_gitignore_case_matching_ignores_case_flags(
        self, zfind_path: Path, tmp_path: Path
    ):
        tree = tmp_path / "tree"
        tree.mkdir()
        (tree / ".git").mkdir()
        (tree / ".gitignore").write_bytes(b"foo\n")
        for name in ("foo", "FOO", "Foo"):
            (tree / name).write_bytes(b"")

        res = run_in(zfind_path, tree, "--gitignore", "--case=insensitive", "foo")
        assert res.status == 0, f"Command failed: {res}"
        assert res.err == b""
        assert entries(res.out) == [b"FOO", b"Foo"]


class TestJujutsuAndMetadataPruning:
    def test_git_only_repository_prunes_both_metadata_dirs(
        self, binary: Path, tmp_path: Path
    ):
        tree = tmp_path / "tree"
        tree.mkdir()
        (tree / ".git").mkdir()
        (tree / ".git" / "HEAD").write_bytes(b"ref: refs/heads/main\n")
        (tree / ".jj").mkdir()
        (tree / ".jj" / "repo").write_bytes(b"data\n")
        (tree / ".gitignore").write_bytes(b"*.ignored\n")
        (tree / "keep.txt").write_bytes(b"")
        (tree / "drop.ignored").write_bytes(b"")
        (tree / "nested").mkdir()
        (tree / "nested" / ".git").mkdir()
        (tree / "nested" / ".jj").mkdir()
        (tree / "nested" / "file.txt").write_bytes(b"")

        res = run_in(binary, tree, "--gitignore")
        assert res.status == 0, f"Command failed: {res}"
        assert res.err == b""
        assert entries(res.out) == [
            b".gitignore",
            b"keep.txt",
            b"nested/",
            b"nested/file.txt",
        ]

    def test_jujutsu_only_repository_applies_gitignore_and_prunes(
        self, binary: Path, tmp_path: Path
    ):
        tree = tmp_path / "tree"
        tree.mkdir()
        (tree / ".jj").mkdir()
        (tree / ".jj" / "op_heads").write_bytes(b"head\n")
        (tree / ".gitignore").write_bytes(b"*.tmp\nbuild/\n")
        (tree / "file.txt").write_bytes(b"")
        (tree / "file.tmp").write_bytes(b"")
        (tree / "build").mkdir()
        (tree / "build" / "out.bin").write_bytes(b"")
        (tree / "nested").mkdir()
        (tree / "nested" / ".git").mkdir()
        (tree / "nested" / ".jj").mkdir()
        (tree / "nested" / "keep.txt").write_bytes(b"")

        res = run_in(binary, tree, "--gitignore")
        assert res.status == 0, f"Command failed: {res}"
        assert res.err == b""
        assert entries(res.out) == [
            b".gitignore",
            b"file.txt",
            b"nested/",
            b"nested/keep.txt",
        ]

    def test_colocated_repository_applies_rules_once_and_prunes_both(
        self, binary: Path, tmp_path: Path
    ):
        tree = tmp_path / "tree"
        tree.mkdir()
        (tree / ".git").mkdir()
        (tree / ".git" / "config").write_bytes(b"")
        (tree / ".jj").mkdir()
        (tree / ".jj" / "repo").write_bytes(b"")
        (tree / ".gitignore").write_bytes(b"ignored.txt\n")
        (tree / "valid.txt").write_bytes(b"")
        (tree / "ignored.txt").write_bytes(b"")

        res = run_in(binary, tree, "--gitignore")
        assert res.status == 0, f"Command failed: {res}"
        assert res.err == b""
        assert entries(res.out) == [b".gitignore", b"valid.txt"]

    def test_no_repository_marker_in_cwd_does_not_discover_parent(
        self, binary: Path, tmp_path: Path
    ):
        root = tmp_path / "root"
        root.mkdir()
        (root / ".jj").mkdir()
        (root / ".git").mkdir()
        sub = root / "sub"
        sub.mkdir()
        (sub / ".gitignore").write_bytes(b"noise.log\n")
        (sub / "noise.log").write_bytes(b"")
        (sub / "plain.txt").write_bytes(b"")
        (sub / "child").mkdir()
        (sub / "child" / ".git").mkdir()
        (sub / "child" / ".jj").mkdir()

        res = run_in(binary, sub, "--gitignore")
        assert res.status == 0, f"Command failed: {res}"
        assert res.err == b""
        assert entries(res.out) == [
            b".gitignore",
            b"child/",
            b"child/.git/",
            b"child/.jj/",
            b"noise.log",
            b"plain.txt",
        ]

    def test_no_gitignore_does_not_apply_rules_or_prune(
        self, binary: Path, tmp_path: Path
    ):
        tree = tmp_path / "tree"
        tree.mkdir()
        (tree / ".git").mkdir()
        (tree / ".jj").mkdir()
        (tree / ".gitignore").write_bytes(b"ignored.txt\n")
        (tree / "ignored.txt").write_bytes(b"")
        (tree / "normal.txt").write_bytes(b"")

        # Default (no flags)
        res_default = run_in(binary, tree)
        assert res_default.status == 0, f"Command failed: {res_default}"
        assert res_default.err == b""
        assert entries(res_default.out) == [
            b".git/",
            b".gitignore",
            b".jj/",
            b"ignored.txt",
            b"normal.txt",
        ]

        # Explicit --no-gitignore
        res_explicit = run_in(binary, tree, "--no-gitignore")
        assert res_explicit.status == 0, f"Command failed: {res_explicit}"
        assert res_explicit.err == b""
        assert entries(res_explicit.out) == [
            b".git/",
            b".gitignore",
            b".jj/",
            b"ignored.txt",
            b"normal.txt",
        ]

    def test_hidden_flag_interactions(
        self, binary: Path, tmp_path: Path
    ):
        tree = tmp_path / "tree"
        tree.mkdir()
        (tree / ".jj").mkdir()
        (tree / ".gitignore").write_bytes(b"*.tmp\n")
        (tree / ".hidden").write_bytes(b"")
        (tree / "visible.txt").write_bytes(b"")
        (tree / "file.tmp").write_bytes(b"")

        # --gitignore --hidden: metadata pruned, other hidden kept, rules apply
        res_hidden = run_in(binary, tree, "--gitignore", "--hidden")
        assert res_hidden.status == 0, f"Command failed: {res_hidden}"
        assert res_hidden.err == b""
        assert entries(res_hidden.out) == [
            b".gitignore",
            b".hidden",
            b"visible.txt",
        ]

        # --gitignore --no-hidden: metadata pruned, other hidden skipped, rules apply
        res_nohidden = run_in(binary, tree, "--gitignore", "--no-hidden")
        assert res_nohidden.status == 0, f"Command failed: {res_nohidden}"
        assert res_nohidden.err == b""
        assert entries(res_nohidden.out) == [
            b"visible.txt",
        ]

    def test_pruned_metadata_not_traversed_or_counted(
        self, binary: Path, tmp_path: Path
    ):
        tree = tmp_path / "tree"
        tree.mkdir()
        (tree / ".jj").mkdir()
        for i in range(10):
            (tree / ".jj" / f"f{i:02d}").write_bytes(b"")
        (tree / ".git").mkdir()
        for i in range(10):
            (tree / ".git" / f"g{i:02d}").write_bytes(b"")
        (tree / "a.txt").write_bytes(b"")
        (tree / "b.txt").write_bytes(b"")

        res = run_in(binary, tree, "--gitignore", "--limit", "2")
        assert res.status == 0, f"Command failed: {res}"
        assert res.err == b""
        assert entries(res.out) == [b"a.txt", b"b.txt"]

    def test_nested_rule_precedence_in_jj_repo(
        self, binary: Path, tmp_path: Path
    ):
        tree = tmp_path / "tree"
        tree.mkdir()
        (tree / ".jj").mkdir()
        (tree / ".gitignore").write_bytes(b"*.log\n")
        sub = tree / "sub"
        sub.mkdir()
        (sub / ".gitignore").write_bytes(b"!keep.log\n")
        (sub / "noise.log").write_bytes(b"")
        (sub / "keep.log").write_bytes(b"")

        res = run_in(binary, tree, "--gitignore")
        assert res.status == 0, f"Command failed: {res}"
        assert res.err == b""
        assert entries(res.out) == [
            b".gitignore",
            b"sub/",
            b"sub/.gitignore",
            b"sub/keep.log",
        ]


class TestPathSelectedRepositoryDiscovery:
    """A selected starting path inherits rules from its nearest repository."""

    def test_no_path_keeps_cwd_only_detection(self, binary: Path, tmp_path: Path):
        repo = tmp_path / "repo"
        (repo / ".git").mkdir(parents=True)
        (repo / ".gitignore").write_bytes(b"*.log\n")
        sub = repo / "sub"
        (sub / ".gitignore").parent.mkdir(parents=True)
        (sub / ".gitignore").write_bytes(b"*.tmp\n")
        (sub / "noise.log").write_bytes(b"")
        (sub / "local.tmp").write_bytes(b"")
        (sub / "keep.txt").write_bytes(b"")

        res = run_in(binary, sub, "--gitignore")
        assert res.status == 0, f"Command failed: {res}"
        assert res.err == b""
        assert entries(res.out) == [
            b".gitignore",
            b"keep.txt",
            b"local.tmp",
            b"noise.log",
        ]

    def test_selected_dot_discovers_the_parent_repository(
        self, binary: Path, tmp_path: Path
    ):
        repo = tmp_path / "repo"
        (repo / ".git").mkdir(parents=True)
        (repo / ".gitignore").write_bytes(b"*.log\n")
        sub = repo / "sub"
        (sub / ".gitignore").parent.mkdir(parents=True)
        (sub / ".gitignore").write_bytes(b"*.tmp\n")
        (sub / "noise.log").write_bytes(b"")
        (sub / "local.tmp").write_bytes(b"")
        (sub / "keep.txt").write_bytes(b"")

        res = run_in(binary, sub, "--gitignore", ".")
        assert res.status == 0, f"Command failed: {res}"
        assert res.err == b""
        assert entries(res.out) == [b"./.gitignore", b"./keep.txt"]

    def test_selected_repository_root_loads_its_own_rules(
        self, binary: Path, tmp_path: Path
    ):
        repo = tmp_path / "repo"
        (repo / ".git").mkdir(parents=True)
        (repo / ".gitignore").write_bytes(b"*.log\n")
        (repo / "noise.log").write_bytes(b"")
        (repo / "keep").write_bytes(b"")
        (repo / "sub").mkdir()
        (repo / "sub" / "x.log").write_bytes(b"")

        res = run_in(binary, tmp_path, "--gitignore", "--path", "repo")
        assert res.status == 0, f"Command failed: {res}"
        assert res.err == b""
        assert entries(res.out) == [b"repo/.gitignore", b"repo/keep", b"repo/sub/"]

    def test_ancestor_anchored_rule_uses_the_repository_match_path(
        self, binary: Path, tmp_path: Path
    ):
        repo = tmp_path / "repo"
        (repo / ".git").mkdir(parents=True)
        (repo / ".gitignore").write_bytes(b"/sub/build/\n/sub/drop.txt\n")
        sub = repo / "sub"
        (sub / "build").mkdir(parents=True)
        (sub / "build" / "out").write_bytes(b"")
        (sub / "drop.txt").write_bytes(b"")
        (sub / "keep").write_bytes(b"")

        res = run_in(binary, sub, "--gitignore", ".")
        assert res.status == 0, f"Command failed: {res}"
        assert res.err == b""
        assert entries(res.out) == [b"./keep"]

    def test_intermediate_rules_load_in_parent_to_child_order(
        self, binary: Path, tmp_path: Path
    ):
        repo = tmp_path / "repo"
        (repo / ".git").mkdir(parents=True)
        (repo / ".gitignore").write_bytes(b"*.log\n")
        mid = repo / "mid"
        (mid / "sub").mkdir(parents=True)
        (mid / ".gitignore").write_bytes(b"!keep.log\n")
        (mid / "sub" / "keep.log").write_bytes(b"")
        (mid / "sub" / "noise.log").write_bytes(b"")

        res = run_in(binary, repo, "--gitignore", "mid/sub")
        assert res.status == 0, f"Command failed: {res}"
        assert res.err == b""
        assert entries(res.out) == [b"mid/sub/keep.log"]

    def test_selected_root_own_gitignore_applies_to_descendants(
        self, binary: Path, tmp_path: Path
    ):
        repo = tmp_path / "repo"
        (repo / ".git").mkdir(parents=True)
        (repo / ".gitignore").write_bytes(b"")
        sub = repo / "sub"
        (sub / "nested").mkdir(parents=True)
        (sub / ".gitignore").write_bytes(b"*.tmp\n")
        (sub / "nested" / "x.tmp").write_bytes(b"")
        (sub / "nested" / "keep").write_bytes(b"")

        res = run_in(binary, repo, "--gitignore", "--path", "sub")
        assert res.status == 0, f"Command failed: {res}"
        assert res.err == b""
        assert entries(res.out) == [b"sub/.gitignore", b"sub/nested/", b"sub/nested/keep"]

    def test_ancestor_rule_can_ignore_the_selected_root(
        self, binary: Path, tmp_path: Path
    ):
        repo = tmp_path / "repo"
        (repo / ".git").mkdir(parents=True)
        (repo / ".gitignore").write_bytes(b"/sub/\n")
        sub = repo / "sub"
        (sub / "deep").mkdir(parents=True)
        (sub / "keep").write_bytes(b"")
        (sub / "deep" / "file").write_bytes(b"")

        for root in ("sub", "sub/deep"):
            res = run_in(binary, repo, "--gitignore", root)
            assert res.status == 0, f"Command failed for {root}: {res}"
            assert res.err == b""
            assert res.out == b""

    def test_a_directories_rules_do_not_ignore_that_directory(
        self, binary: Path, tmp_path: Path
    ):
        repo = tmp_path / "repo"
        (repo / ".git").mkdir(parents=True)
        (repo / ".gitignore").write_bytes(b"")
        sub = repo / "a"
        (sub / "b").mkdir(parents=True)
        (sub / ".gitignore").write_bytes(b"a\n")
        (sub / "b" / "keep").write_bytes(b"")

        res = run_in(binary, repo, "--gitignore", "--path", "a/b")
        assert res.status == 0, f"Command failed: {res}"
        assert res.err == b""
        assert entries(res.out) == [b"a/b/keep"]

    def test_a_parents_rules_still_ignore_a_child_root(
        self, binary: Path, tmp_path: Path
    ):
        repo = tmp_path / "repo"
        (repo / ".git").mkdir(parents=True)
        (repo / ".gitignore").write_bytes(b"")
        sub = repo / "a"
        (sub / "b").mkdir(parents=True)
        (sub / ".gitignore").write_bytes(b"b\n")
        (sub / "b" / "keep").write_bytes(b"")

        res = run_in(binary, repo, "--gitignore", "--path", "a/b")
        assert res.status == 0, f"Command failed: {res}"
        assert res.err == b""
        assert res.out == b""

    def test_a_roots_own_rules_cannot_ignore_that_root(
        self, binary: Path, tmp_path: Path
    ):
        repo = tmp_path / "repo"
        (repo / ".git").mkdir(parents=True)
        (repo / ".gitignore").write_bytes(b"")
        sub = repo / "sub"
        sub.mkdir()
        (sub / ".gitignore").write_bytes(b"sub\n")
        (sub / "keep").write_bytes(b"")

        res = run_in(binary, repo, "--gitignore", "--path", "sub")
        assert res.status == 0, f"Command failed: {res}"
        assert res.err == b""
        assert entries(res.out) == [b"sub/.gitignore", b"sub/keep"]

    def test_symlink_root_uses_the_physical_match_path(
        self, binary: Path, tmp_path: Path
    ):
        repo = tmp_path / "repo"
        (repo / ".git").mkdir(parents=True)
        (repo / ".gitignore").write_bytes(b"/sub/drop.txt\n*.log\n")
        sub = repo / "sub"
        sub.mkdir(parents=True)
        (sub / "keep.txt").write_bytes(b"")
        (sub / "drop.txt").write_bytes(b"")
        (sub / "noise.log").write_bytes(b"")
        (tmp_path / "link").symlink_to("repo/sub")

        res = run_in(binary, tmp_path, "--gitignore", "--path", "link")
        assert res.status == 0, f"Command failed: {res}"
        assert res.err == b""
        assert entries(res.out) == [b"link/keep.txt"]

        res = run_in(binary, tmp_path, "--gitignore", "./link")
        assert res.status == 0, f"Command failed: {res}"
        assert res.err == b""
        assert entries(res.out) == [b"./link/keep.txt"]

    def test_selected_path_uses_its_own_repository_not_cwd_rules(
        self, binary: Path, tmp_path: Path
    ):
        a = tmp_path / "a"
        (a / ".git").mkdir(parents=True)
        (a / ".gitignore").write_bytes(b"*.keep\n")
        b = tmp_path / "b"
        (b / ".git").mkdir(parents=True)
        (b / ".gitignore").write_bytes(b"*.drop\n")
        sub = b / "sub"
        sub.mkdir(parents=True)
        (sub / "a.keep").write_bytes(b"")
        (sub / "b.drop").write_bytes(b"")
        (sub / "c.txt").write_bytes(b"")

        res = run_in(binary, a, "--gitignore", "../b/sub")
        assert res.status == 0, f"Command failed: {res}"
        assert res.err == b""
        assert entries(res.out) == [b"../b/sub/a.keep", b"../b/sub/c.txt"]

    def test_selected_path_outside_a_repository_inherits_nothing(
        self, binary: Path, tmp_path: Path
    ):
        repo = tmp_path / "repo"
        (repo / ".git").mkdir(parents=True)
        (repo / ".gitignore").write_bytes(b"*.log\n")
        outside = tmp_path / "outside" / "sub"
        outside.mkdir(parents=True)
        (outside / "noise.log").write_bytes(b"")
        (outside / "keep").write_bytes(b"")

        res = run_in(binary, repo, "--gitignore", "../outside/sub")
        assert res.status == 0, f"Command failed: {res}"
        assert res.err == b""
        assert entries(res.out) == [
            b"../outside/sub/keep",
            b"../outside/sub/noise.log",
        ]

    def test_nearest_nested_repository_stops_outer_inheritance(
        self, binary: Path, tmp_path: Path
    ):
        outer = tmp_path / "outer"
        (outer / ".git").mkdir(parents=True)
        (outer / ".gitignore").write_bytes(b"*.log\n")
        inner = outer / "inner"
        (inner / ".git").mkdir(parents=True)
        (inner / ".gitignore").write_bytes(b"*.tmp\n")
        sub = inner / "sub"
        sub.mkdir(parents=True)
        (sub / "a.log").write_bytes(b"")
        (sub / "b.tmp").write_bytes(b"")
        (sub / "c.txt").write_bytes(b"")

        res = run_in(binary, outer, "--gitignore", "inner/sub")
        assert res.status == 0, f"Command failed: {res}"
        assert res.err == b""
        assert entries(res.out) == [b"inner/sub/a.log", b"inner/sub/c.txt"]

    @pytest.mark.parametrize("marker", ["git-file", "jj-dir"])
    def test_git_file_and_jj_directory_are_repository_markers(
        self, binary: Path, tmp_path: Path, marker: str
    ):
        repo = tmp_path / "repo"
        repo.mkdir()
        if marker == "git-file":
            (repo / ".gitdir").mkdir()
            (repo / ".git").write_bytes(f"gitdir: {repo}/.gitdir\n".encode())
        else:
            (repo / ".jj").mkdir()
        (repo / ".gitignore").write_bytes(b"*.log\n")
        sub = repo / "sub"
        sub.mkdir()
        (sub / "noise.log").write_bytes(b"")
        (sub / "keep").write_bytes(b"")

        res = run_in(binary, tmp_path, "--gitignore", "repo/sub")
        assert res.status == 0, f"Command failed: {res}"
        assert res.err == b""
        assert entries(res.out) == [b"repo/sub/keep"]

    @pytest.mark.parametrize(
        "root",
        [".git", ".git/objects", ".jj", ".jj/store"],
    )
    def test_metadata_roots_are_pruned(
        self, binary: Path, tmp_path: Path, root: str
    ):
        repo = tmp_path / "repo"
        (repo / ".git" / "objects").mkdir(parents=True)
        (repo / ".git" / "objects" / "object").write_bytes(b"")
        (repo / ".jj" / "store").mkdir(parents=True)
        (repo / ".jj" / "store" / "data").write_bytes(b"")
        (repo / ".gitignore").write_bytes(b"")

        res = run_in(binary, repo, "--gitignore", "--path", root)
        assert res.status == 0, f"Command failed for {root}: {res}"
        assert res.err == b""
        assert res.out == b""


SIZE_LIMIT = 65535
RULE_LIMIT = 1024

# Exactly the size limit: padding comments plus a final rule hiding b.log.
FULL_IGNORE = b"#\n" * 32763 + b"#x\n" + b"b.log\n"


def _make_repo(tree: Path) -> Path:
    tree.mkdir(parents=True)
    (tree / ".git").mkdir()
    return tree


def _ignore_rules(count: int) -> bytes:
    return b"".join(b"drop%d\n" % i for i in range(count))


class TestIgnoreLimits:
    """Loader caps in load_ignore: exact messages, inclusive limits, A8 publishing."""

    @pytest.mark.parametrize("content", [
        pytest.param(FULL_IGNORE, id="terminated-last-line"),
        pytest.param(b"#\n" * 32765 + b"b.log", id="unterminated-last-line"),
    ])
    def test_size_limit_is_inclusive_and_applies_last_rule(
        self, binary: Path, tmp_path: Path, content: bytes
    ):
        assert len(content) == SIZE_LIMIT
        tree = _make_repo(tmp_path / "t")
        (tree / ".gitignore").write_bytes(content)
        (tree / "b.log").write_bytes(b"")
        (tree / "keep").write_bytes(b"")

        res = run_in(binary, tmp_path, "--gitignore", "--path", "t")
        assert res.status == 0, f"Command failed: {res}"
        assert res.err == b""
        assert entries(res.out) == [b"t/.gitignore", b"t/keep"]

    @pytest.mark.parametrize("suffix", [
        pytest.param(b"\n", id="extra-newline"),
        pytest.param(b" ", id="trailing-space"),
    ])
    def test_size_limit_one_byte_over_is_fatal(
        self, binary: Path, tmp_path: Path, suffix: bytes
    ):
        tree = _make_repo(tmp_path / "t")
        (tree / ".gitignore").write_bytes(FULL_IGNORE + suffix)
        (tree / "b.log").write_bytes(b"")
        (tree / "keep").write_bytes(b"")

        res = run_in(binary, tmp_path, "--gitignore", "--path", "t")
        assert res.status == 1, f"Expected fatal error: {res}"
        assert res.err == (
            b"zfind: ignore file too large (max 65535 bytes): 't/.gitignore'\n"
        )
        assert res.out == b""

    def test_size_limit_comments_only_file_of_65535_bytes_succeeds(
        self, binary: Path, tmp_path: Path
    ):
        content = b"#\n" * 32767 + b"#"
        assert len(content) == SIZE_LIMIT
        tree = _make_repo(tmp_path / "t")
        (tree / ".gitignore").write_bytes(content)
        (tree / "b.log").write_bytes(b"")
        (tree / "keep").write_bytes(b"")

        res = run_in(binary, tmp_path, "--gitignore", "--path", "t")
        assert res.status == 0, f"Command failed: {res}"
        assert res.err == b""
        assert entries(res.out) == [b"t/.gitignore", b"t/b.log", b"t/keep"]

    def test_rule_limit_is_inclusive_and_non_rules_after_it_do_not_count(
        self, binary: Path, tmp_path: Path
    ):
        content = (
            _ignore_rules(RULE_LIMIT)
            + b"\n# comment\n# another\n   \n\t\n!\n!   \n/\n"
        )
        assert len(content) < SIZE_LIMIT
        tree = _make_repo(tmp_path / "t")
        (tree / ".gitignore").write_bytes(content)
        (tree / "drop1023").write_bytes(b"")
        (tree / "keep").write_bytes(b"")

        res = run_in(binary, tmp_path, "--gitignore", "--path", "t")
        assert res.status == 0, f"Command failed: {res}"
        assert res.err == b""
        assert entries(res.out) == [b"t/.gitignore", b"t/keep"]

    def test_non_rule_lines_between_rules_do_not_count_toward_limit(
        self, binary: Path, tmp_path: Path
    ):
        filler = b"# comment\n\n   \n\t\n!\n!   \n/\n"
        content = filler + b"".join(
            b"drop%d\n" % i + filler for i in range(RULE_LIMIT)
        )
        assert len(content) < SIZE_LIMIT
        tree = _make_repo(tmp_path / "t")
        (tree / ".gitignore").write_bytes(content)
        (tree / "drop0").write_bytes(b"")
        (tree / "drop1023").write_bytes(b"")
        (tree / "keep").write_bytes(b"")

        res = run_in(binary, tmp_path, "--gitignore", "--path", "t")
        assert res.status == 0, f"Command failed: {res}"
        assert res.err == b""
        assert entries(res.out) == [b"t/.gitignore", b"t/keep"]

    def test_rule_limit_1025_rules_is_fatal(
        self, binary: Path, tmp_path: Path
    ):
        tree = _make_repo(tmp_path / "t")
        (tree / ".gitignore").write_bytes(_ignore_rules(RULE_LIMIT + 1))
        (tree / "keep").write_bytes(b"")

        res = run_in(binary, tmp_path, "--gitignore", "--path", "t")
        assert res.status == 1, f"Expected fatal error: {res}"
        assert res.err == (
            b"zfind: ignore file has too many rules (max 1024): 't/.gitignore'\n"
        )
        assert res.out == b""

    def test_ancestor_rule_limit_names_the_resolved_path(
        self, binary: Path, tmp_path: Path
    ):
        repo = _make_repo(tmp_path / "repo")
        (repo / ".gitignore").write_bytes(_ignore_rules(RULE_LIMIT + 1))
        sub = repo / "sub"
        sub.mkdir()
        (sub / "keep").write_bytes(b"")

        res = run_in(binary, tmp_path, "--gitignore", "--path", "repo/sub")
        expected_path = str((repo / ".gitignore").resolve()).encode()
        assert res.status == 1, f"Expected fatal error: {res}"
        assert res.err == (
            b"zfind: ignore file has too many rules (max 1024): '"
            + expected_path
            + b"'\n"
        )
        assert res.out == b""

    def test_deep_rule_limit_is_fatal_during_traversal(
        self, binary: Path, tmp_path: Path
    ):
        tree = _make_repo(tmp_path / "t")
        (tree / "a").write_bytes(b"")
        deep = tree / "z"
        deep.mkdir()
        (deep / ".gitignore").write_bytes(_ignore_rules(RULE_LIMIT + 1))
        (deep / "keep").write_bytes(b"")

        res = run_in(binary, tmp_path, "--gitignore", "--path", "t")
        assert res.status == 1, f"Expected fatal error: {res}"
        assert res.err == (
            b"zfind: ignore file has too many rules (max 1024): 't/z/.gitignore'\n"
        )
        assert b"t/z/keep" not in res.out

    def test_second_ignore_file_over_limit_fails_after_first_applied(
        self, binary: Path, tmp_path: Path
    ):
        tree = _make_repo(tmp_path / "t")
        (tree / ".gitignore").write_bytes(b"a-pruned/\n")
        pruned = tree / "a-pruned"
        pruned.mkdir()
        # The first file's rule prunes this directory, so its over-limit
        # .gitignore is never loaded.
        (pruned / ".gitignore").write_bytes(_ignore_rules(RULE_LIMIT + 1))
        (pruned / "keep1").write_bytes(b"")
        sub = tree / "z"
        sub.mkdir()
        (sub / ".gitignore").write_bytes(_ignore_rules(RULE_LIMIT + 1))
        (sub / "keep2").write_bytes(b"")

        res = run_in(binary, tmp_path, "--gitignore", "--path", "t")
        assert res.status == 1, f"Expected fatal error: {res}"
        assert res.err == (
            b"zfind: ignore file has too many rules (max 1024): 't/z/.gitignore'\n"
        )
        assert b"a-pruned" not in res.out
        assert b"keep1" not in res.out

    def test_parallel_limit_errors_print_exactly_one_line(
        self, binary: Path, tmp_path: Path
    ):
        tree = _make_repo(tmp_path / "t")
        count = 16
        for i in range(count):
            sibling = tree / f"d{i:02d}"
            sibling.mkdir()
            (sibling / ".gitignore").write_bytes(_ignore_rules(RULE_LIMIT + 1))

        res = run_in(binary, tmp_path, "--gitignore", "--path", "t")
        assert res.status == 1, f"Expected fatal error: {res}"
        assert res.err.count(b"\n") == 1
        allowed = {
            b"zfind: ignore file has too many rules (max 1024): '"
            + f"t/d{i:02d}/.gitignore".encode()
            + b"'\n"
            for i in range(count)
        }
        assert res.err in allowed, f"Unexpected stderr: {res.err!r}"

    def test_fatal_error_does_not_print_stats(
        self, binary: Path, tmp_path: Path
    ):
        tree = _make_repo(tmp_path / "t")
        (tree / ".gitignore").write_bytes(_ignore_rules(RULE_LIMIT + 1))
        (tree / "keep").write_bytes(b"")

        res = run_in(
            binary, tmp_path, "--gitignore", "--stats", "--path", "t"
        )
        assert res.status == 1, f"Expected fatal error: {res}"
        assert res.err == (
            b"zfind: ignore file has too many rules (max 1024): 't/.gitignore'\n"
        )
        assert res.out == b""

    def test_rules_equal_to_prefix_length_are_published(
        self, binary: Path, tmp_path: Path
    ):
        # "foo/" is a four-byte rule prefix; four rules used to compare equal
        # to it and be dropped as if the file had added nothing.
        tree = _make_repo(tmp_path / "tree")
        foo = tree / "foo"
        sub = foo / "sub"
        sub.mkdir(parents=True)
        (foo / ".gitignore").write_bytes(b"a.log\nb.log\nc.log\nd.log\n")
        for path in (foo / "a.log", foo / "keep", sub / "c.log", sub / "keep2"):
            path.write_bytes(b"")

        res = run_in(binary, tmp_path, "--gitignore", "--path", "tree")
        assert res.status == 0, f"Command failed: {res}"
        assert res.err == b""
        assert entries(res.out) == [
            b"tree/foo/",
            b"tree/foo/.gitignore",
            b"tree/foo/keep",
            b"tree/foo/sub/",
            b"tree/foo/sub/keep2",
        ]

    def test_comment_only_gitignore_below_root_changes_no_output(
        self, binary: Path, tmp_path: Path
    ):
        tree = _make_repo(tmp_path / "tree")
        (tree / ".gitignore").write_bytes(b"*.log\n")
        foo = tree / "foo"
        foo.mkdir()
        (foo / ".gitignore").write_bytes(b"# only comments\n\n   \n")
        (foo / "noise.log").write_bytes(b"")
        (foo / "keep.txt").write_bytes(b"")

        res = run_in(binary, tmp_path, "--gitignore", "--path", "tree")
        assert res.status == 0, f"Command failed: {res}"
        assert res.err == b""
        assert entries(res.out) == [
            b"tree/.gitignore",
            b"tree/foo/",
            b"tree/foo/.gitignore",
            b"tree/foo/keep.txt",
        ]

    def test_directory_named_gitignore_is_silently_ignored(
        self, binary: Path, tmp_path: Path
    ):
        tree = _make_repo(tmp_path / "t")
        fake = tree / ".gitignore"
        fake.mkdir()
        (fake / "inside").write_bytes(b"")
        (tree / "keep").write_bytes(b"")

        res = run_in(binary, tmp_path, "--gitignore", "--path", "t")
        assert res.status == 0, f"Command failed: {res}"
        assert res.err == b""
        assert entries(res.out) == [
            b"t/.gitignore/",
            b"t/.gitignore/inside",
            b"t/keep",
        ]

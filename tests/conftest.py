"""Test configuration and runner fixture for zfind."""

from __future__ import annotations

import os
import platform
import resource
import subprocess
import sys
from pathlib import Path
from typing import IO, Iterator, Optional

ZFIND_TESTDATA = os.environ.get("ZFIND_TESTDATA", "/tmp/zfind-testdata")

import pytest
from helpers import Result, SPAWN_TIMEOUT, ZfindRunner

TESTS_DIR = Path(__file__).resolve().parent
DATA_DIR = Path(ZFIND_TESTDATA)

# Trees required by the smoke/flags test suite (see tests/mktrees.py)
TREES = ["tiny", "hidden", "ignores", "weird", "camera", "tree2"]

# A crashing binary must not write a multi-gigabyte core into a test tree. 1, not 0:
# fs/coredump.c v6.17 refuses a file dump when limit < binfmt->min_coredump (ELF uses
# ELF_EXEC_PAGESIZE = 4096), so 0 and 1 both suppress it. A pipe pattern refuses only
# at exactly 1 (coredump_pipe's recursive-crash marker) and ignores 0, which it turns
# into RLIM_INFINITY, and a socket pattern (@) sets RLIM_INFINITY too, so neither
# honours the limit; the crash test skips on a socket pattern. 1 is the only value
# that suppresses both a file and a pipe dump. A caller may already have capped the
# hard limit; that cannot be raised without CAP_SYS_RESOURCE, and 0 already suppresses
# a file dump, so leave it inherited.
_, _hard = resource.getrlimit(resource.RLIMIT_CORE)
if _hard != 0:
    resource.setrlimit(resource.RLIMIT_CORE, (1, 1))

collect_ignore = ["testdata"]


def pytest_addoption(parser: pytest.Parser) -> None:
    """Allow specifying binary via CLI (`pytest --zfind=...`) or environment ($ZFIND)."""
    parser.addoption(
        "--zfind",
        action="store",
        default=os.environ.get("ZFIND"),
        help="Path to zfind binary (defaults to $ZFIND or build/<arch>/zfind)",
    )
    parser.addoption(
        "--serial-zfind",
        action="store",
        default=os.environ.get("ZFIND_SERIAL"),
        help="Path to serial zfind binary (defaults to $ZFIND_SERIAL or build/<arch>-serial/zfind)",
    )
    parser.addoption(
        "--unknown-zfind",
        action="store",
        default=os.environ.get("ZFIND_UNKNOWN"),
        help="Path to DT_UNKNOWN-hook binary (defaults to $ZFIND_UNKNOWN or build/<arch>-unknown/zfind)",
    )
    parser.addoption(
        "--range-zfind",
        action="store",
        default=os.environ.get("ZFIND_RANGE"),
        help="Path to range-hook binary (defaults to $ZFIND_RANGE or build/<arch>-range/zfind)",
    )
    parser.addoption(
        "--builds",
        action="store",
        default=os.environ.get("ZFIND_BUILDS"),
        help="Comma-separated walker builds for tests using `binary` "
             "(default $ZFIND_BUILDS or all: parallel,serial,unknown,range)",
    )


def get_binary_path(config: pytest.Config) -> Path:
    explicit = config.getoption("--zfind")
    if explicit:
        return Path(explicit).resolve()
    # Fallback to architecture-based default (e.g., x86_64, aarch64)
    return (TESTS_DIR.parent / "build" / platform.machine() / "zfind").resolve()


def get_serial_binary_path(config: pytest.Config) -> Path:
    explicit = config.getoption("--serial-zfind")
    if explicit:
        return Path(explicit).resolve()
    return (TESTS_DIR.parent / "build" / f"{platform.machine()}-serial" / "zfind").resolve()


def get_variant_binary_path(config: pytest.Config, kind: str) -> Path:
    """Path of a test-hook build: kind is "unknown" or "range"."""
    explicit = config.getoption(f"--{kind}-zfind")
    if explicit:
        return Path(explicit).resolve()
    return (TESTS_DIR.parent / "build" / f"{platform.machine()}-{kind}" / "zfind").resolve()


def _verify_trees() -> None:
    """Fail fast if cached testdata does not match the smoke preset."""
    done = subprocess.run(
        [
            sys.executable,
            str(TESTS_DIR / "mktrees.py"),
            "--out", str(DATA_DIR),
            "--verify",
            "--preset", "smoke",
            "--only", *TREES,
        ],
        capture_output=True,
        text=True,
    )
    if done.returncode != 0:
        pytest.exit(
            "tests/testdata does not match the smoke preset:\n"
            f"{done.stdout}{done.stderr}\n"
            f"Remove it and regenerate: rm -rf {DATA_DIR}",
            returncode=4,
        )


def pytest_sessionstart(session: pytest.Session) -> None:
    binary = get_binary_path(session.config)
    if not binary.is_file():
        pytest.exit(
            f"Binary not found: {binary}\n"
            f"Build it with `make` or specify location via --zfind or $ZFIND.",
            returncode=4,
        )

    # Ensure test trees exist using mktrees.py
    made = subprocess.run(
        [
            sys.executable,
            str(TESTS_DIR / "mktrees.py"),
            "--out",
            str(DATA_DIR),
            "--preset",
            "smoke",
            "--only",
            *TREES,
        ],
        capture_output=True,
        text=True,
    )
    if made.returncode != 0:
        pytest.exit(f"mktrees.py failed to create testdata:\n{made.stderr}", returncode=4)

    _verify_trees()

    writer = session.config.get_terminal_writer()
    writer.line(f"zfind: {binary}")
    writer.line(f"trees: {DATA_DIR}")


def make_zfind_runner(binary: Path) -> ZfindRunner:
    def run(tree: str, *args: str, stdout: Optional[IO[bytes]] = None) -> Result:
        done = subprocess.run(
            [str(binary), *args],
            cwd=DATA_DIR / tree,
            timeout=SPAWN_TIMEOUT,
            stdout=stdout if stdout is not None else subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        return Result(
            out=done.stdout or b"",
            err=done.stderr or b"",
            status=done.returncode,
        )

    return run


@pytest.fixture(scope="session", autouse=True)
def no_user_config(tmp_path_factory: pytest.TempPathFactory) -> Iterator[None]:
    """Keep the developer's real ~/.config/zfind/config out of every test.

    zfind reads a user config by default, so on a machine that has one every
    other test would silently change. Subprocesses inherit this environment;
    test_config.py builds its own explicit environments instead.
    """
    empty = tmp_path_factory.mktemp("no-user-config")
    with pytest.MonkeyPatch.context() as patch:
        patch.setenv("HOME", str(empty))
        patch.setenv("XDG_CONFIG_HOME", str(empty / "xdg"))
        yield


@pytest.fixture(scope="session")
def zfind_path(pytestconfig: pytest.Config) -> Path:
    """Path to the zfind binary, for tests that need to run it in a temporary tree."""
    return get_binary_path(pytestconfig)


@pytest.fixture(scope="session")
def testdata() -> Path:
    """Root of the generated fixture trees, one subdirectory per tree."""
    return DATA_DIR


@pytest.fixture(scope="session")
def serial_binary_path(pytestconfig: pytest.Config) -> Path:
    """Configured serial binary path; unlike serial_zfind_path, it need not exist.

    Tests use this to detect when zfind_path itself points at the serial build.
    """
    return get_serial_binary_path(pytestconfig)


@pytest.fixture(scope="session")
def zfind(pytestconfig: pytest.Config) -> ZfindRunner:
    return make_zfind_runner(get_binary_path(pytestconfig))


@pytest.fixture(scope="session")
def serial_zfind_path(pytestconfig: pytest.Config) -> Path:
    """Path to the serial zfind binary, for tests that need a temporary tree."""
    binary = get_serial_binary_path(pytestconfig)
    if not binary.is_file():
        if pytestconfig.getoption("--serial-zfind"):
            pytest.exit(f"Serial binary not found: {binary}", returncode=4)
        pytest.skip(f"Serial binary not built: {binary}; run `make test` to build it")
    return binary


@pytest.fixture(scope="session")
def serial_zfind(serial_zfind_path: Path) -> ZfindRunner:
    return make_zfind_runner(serial_zfind_path)


def _variant_path(config: pytest.Config, kind: str) -> Path:
    binary = get_variant_binary_path(config, kind)
    if not binary.is_file():
        if config.getoption(f"--{kind}-zfind"):
            pytest.exit(f"{kind} binary not found: {binary}", returncode=4)
        pytest.skip(f"{kind}-hook binary not built: {binary}; run `make test` to build it")
    return binary


@pytest.fixture(scope="session")
def unknown_zfind_path(pytestconfig: pytest.Config) -> Path:
    """DT_UNKNOWN hook build (every type resolved by lstat, wide prepass forced)."""
    return _variant_path(pytestconfig, "unknown")


@pytest.fixture(scope="session")
def range_zfind_path(pytestconfig: pytest.Config) -> Path:
    """DT_UNKNOWN hook build with RANGE_MIN/CHUNK_MIN lowered to reach walk_range."""
    return _variant_path(pytestconfig, "range")


# Every walker build: parallel, serial, DT_UNKNOWN hook and range hook.
BUILDS = {
    "parallel": "zfind_path",
    "serial": "serial_zfind_path",
    "unknown": "unknown_zfind_path",
    "range": "range_zfind_path",
}


def _parse_builds(raw: str) -> list[str]:
    choices = ", ".join(BUILDS)
    if raw == "":
        raise pytest.UsageError(
            f"--builds/ZFIND_BUILDS: build list is empty; choose from {choices}"
        )
    names = raw.split(",")
    if any(name == "" for name in names):
        raise pytest.UsageError(
            f"invalid --builds/ZFIND_BUILDS value {raw!r}: empty build name"
        )
    unknown = [name for name in names if name not in BUILDS]
    if unknown:
        raise pytest.UsageError(
            f"invalid --builds/ZFIND_BUILDS value {raw!r}: "
            f"unknown build {unknown[0]!r}; choose from {choices}"
        )
    seen: set[str] = set()
    for name in names:
        if name in seen:
            raise pytest.UsageError(
                f"invalid --builds/ZFIND_BUILDS value {raw!r}: duplicate build {name!r}"
            )
        seen.add(name)
    return names


def pytest_configure(config: pytest.Config) -> None:
    raw = config.getoption("--builds")
    config._zfind_builds = list(BUILDS) if raw is None else _parse_builds(raw)


def pytest_generate_tests(metafunc: pytest.Metafunc) -> None:
    if "binary" in metafunc.fixturenames:
        builds = getattr(metafunc.config, "_zfind_builds", list(BUILDS))
        metafunc.parametrize("binary", builds, indirect=True)


@pytest.fixture
def binary(request: pytest.FixtureRequest) -> Path:
    """Path of each selected zfind build in turn: all four by default."""
    return request.getfixturevalue(BUILDS[request.param])

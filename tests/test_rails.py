"""Tests for scripts/rails.sh, the cgroup and time wrapper for ad-hoc commands.

Only host-independent behaviour is covered here: the caps themselves (memory,
cpu, tasks, runtime, real scopes) need a user systemd bus, cgroup v2 delegation
or minutes of wall time and stay manual gates in issue #45. Every test either
sets ZFIND_IN_RAILS=1 or shadows systemd-run on PATH, so a host with a user bus
and a host without one behave identically and no real scope is ever created.
"""

from __future__ import annotations

import os
import resource
import subprocess
import sys
from pathlib import Path

import pytest

from helpers import SPAWN_TIMEOUT

RAILS = Path(__file__).resolve().parents[1] / "scripts" / "rails.sh"
USAGE = b"rails.sh: usage: rails.sh suite|run|bench|selftest [--] COMMAND..."
FALLBACK = b"rails.sh: no user systemd, time limit only"
CORE_NOTE = b"rails.sh: cannot set RLIMIT_CORE=1; file dumps only"
SELFTEST = b"rails selftest ok\n"


def rails(
    *args: str,
    env: dict[str, str] | None = None,
    preexec_fn=None,
) -> subprocess.CompletedProcess:
    """Run rails.sh with the guard environment removed, then apply `env`."""
    assert RAILS.is_file(), f"scripts/rails.sh is missing: {RAILS}"
    assert os.access(RAILS, os.X_OK), f"scripts/rails.sh is not executable: {RAILS}"
    child_env = {
        key: value
        for key, value in os.environ.items()
        if key not in ("ZFIND_IN_RAILS", "PYTHON")
    }
    child_env.update(env or {})
    return subprocess.run(
        [str(RAILS), *args],
        env=child_env,
        preexec_fn=preexec_fn,
        timeout=SPAWN_TIMEOUT,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )


def stub_systemd_run(tmp_path: Path, body: str) -> dict[str, str]:
    """Environment whose PATH starts with a fake systemd-run running `body`."""
    stub = tmp_path / "systemd-run"
    stub.write_text("#!/bin/sh\n" + body + "\n")
    stub.chmod(0o755)
    return {"PATH": f"{tmp_path}{os.pathsep}{os.environ['PATH']}"}


def test_unknown_profile_exits_2_with_usage(tmp_path: Path) -> None:
    done = rails("bogus", env=stub_systemd_run(tmp_path, "exit 1"))
    assert done.returncode == 2
    assert USAGE in done.stderr
    assert CORE_NOTE not in done.stderr
    assert done.stdout == b""


def test_run_without_command_exits_2_naming_profile() -> None:
    done = rails("run", env={"ZFIND_IN_RAILS": "1"})
    assert done.returncode == 2
    assert b"rails.sh: run needs a command" in done.stderr
    assert CORE_NOTE not in done.stderr
    assert done.stdout == b""


def test_selftest_runs_without_a_scope() -> None:
    done = rails("selftest", env={"ZFIND_IN_RAILS": "1"})
    assert done.returncode == 0
    assert done.stdout == SELFTEST
    assert FALLBACK not in done.stderr
    assert CORE_NOTE not in done.stderr


def test_missing_command_exits_127_without_traceback() -> None:
    done = rails("run", "--", "nosuchcmd-xyz", env={"ZFIND_IN_RAILS": "1"})
    assert done.returncode == 127
    assert b"rails.sh: nosuchcmd-xyz: No such file or directory" in done.stderr
    assert b"Traceback" not in done.stderr
    assert done.stdout == b""


def test_failing_systemd_run_falls_back_to_timeout(tmp_path: Path) -> None:
    done = rails("selftest", env=stub_systemd_run(tmp_path, "exit 1"))
    assert done.returncode == 0
    assert done.stdout == SELFTEST
    assert FALLBACK in done.stderr
    assert CORE_NOTE not in done.stderr


def test_probe_refused_caps_fall_back_to_timeout(tmp_path: Path) -> None:
    # Fails only when a cap is passed, so a probe without the caps would let the
    # real run exec the stub and produce no selftest output.
    body = 'for arg in "$@"; do [ "$arg" = "-p" ] && exit 1; done\nexit 0'
    done = rails("selftest", env=stub_systemd_run(tmp_path, body))
    assert done.returncode == 0
    assert done.stdout == SELFTEST
    assert FALLBACK in done.stderr


def _lower_core_limit() -> None:
    resource.setrlimit(resource.RLIMIT_CORE, (0, 0))


def _can_raise_core_limit() -> bool:
    done = subprocess.run(
        [
            sys.executable,
            "-c",
            "import resource; resource.setrlimit(resource.RLIMIT_CORE, (1, 1))",
        ],
        preexec_fn=_lower_core_limit,
        timeout=SPAWN_TIMEOUT,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    return done.returncode == 0


def test_hard_core_limit_zero_gets_note_and_runs_command() -> None:
    if _can_raise_core_limit():
        pytest.skip("caller can raise the hard RLIMIT_CORE (CAP_SYS_RESOURCE)")
    done = rails(
        "run",
        "--",
        sys.executable,
        "-c",
        "import resource; print(resource.getrlimit(resource.RLIMIT_CORE))",
        env={"ZFIND_IN_RAILS": "1"},
        preexec_fn=_lower_core_limit,
    )
    assert done.returncode == 0
    assert CORE_NOTE in done.stderr
    assert done.stdout == b"(0, 0)\n"


def test_missing_python_fails_loudly(tmp_path: Path) -> None:
    env = stub_systemd_run(tmp_path, "exit 1")
    env["PYTHON"] = "/nonexistent/bin/python3"
    done = rails("run", "--", "sh", "-c", "echo RAN", env=env)
    assert done.returncode != 0
    assert done.stdout == b""
    assert done.stderr

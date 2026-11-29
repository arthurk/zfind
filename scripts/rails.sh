#!/bin/sh
# usage: rails.sh suite|run|bench|selftest [--] COMMAND...
# Bounds an ad-hoc command: memory, cpu, tasks and wall time through a systemd
# user scope, or a plain timeout when the host has no user bus.
set -eu
usage() { echo "rails.sh: usage: rails.sh suite|run|bench|selftest [--] COMMAND..." >&2; exit 2; }
python=${PYTHON:-python3}
profile=${1-}
[ $# -ge 1 ] && shift
[ "${1-}" = "--" ] && shift
case $profile in
  suite)    mem=1G;   cpu=400%; tasks=128; secs=90 ;;
  run)      mem=512M; cpu=100%; tasks=64;  secs=10 ;;
  bench)    mem=1G;   cpu=400%; tasks=128; secs=600 ;;
  selftest) mem=512M; cpu=100%; tasks=64;  secs=10
            [ $# -gt 0 ] || set -- "$python" -c 'print("rails selftest ok")' ;;
  *) usage ;;
esac
[ $# -gt 0 ] || { echo "rails.sh: $profile needs a command" >&2; exit 2; }
# RLIMIT_CORE = 1 is the only value a piped core_pattern refuses, and no shell can set
# it (ulimit -c 1 is 1024 bytes in bash, 512 under sh). One interpreter start sets the
# limit and execs the command; it reports the raise failing on an inherited hard 0.
core_set='import os,resource,sys
try: resource.setrlimit(resource.RLIMIT_CORE,(1,1))
except (ValueError,OSError): sys.stderr.write("rails.sh: cannot set RLIMIT_CORE=1; file dumps only\n")
try: os.execvp(sys.argv[1],sys.argv[1:])
except OSError as e:
    sys.stderr.write("rails.sh: %s: %s\n" % (sys.argv[1], e.strerror))
    sys.exit(127)'
set -- "$python" -c "$core_set" "$@"
# The probe carries the same caps as the real run, so a host whose manager refuses one
# of them falls back instead of failing the command. A scope is not nested: a scope
# created from inside one recomputes the enclosing unit's name and systemd refuses it.
caps="-p MemoryMax=$mem -p MemorySwapMax=0 -p CPUQuota=$cpu -p TasksMax=$tasks -p RuntimeMaxSec=$secs"
if [ -n "${ZFIND_IN_RAILS-}" ]; then
    :
elif systemd-run --user --scope -q $caps -- true 2>/dev/null; then
    ZFIND_IN_RAILS=1
    export ZFIND_IN_RAILS
    exec systemd-run --user --scope -q --collect --same-dir $caps -- "$@"
else
    echo "rails.sh: no user systemd, time limit only" >&2
fi
exec timeout "$secs" "$@"

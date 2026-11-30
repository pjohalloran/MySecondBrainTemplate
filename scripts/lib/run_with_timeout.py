#!/usr/bin/env python3
"""Run a command with a time limit: run_with_timeout.py SECONDS COMMAND [ARGS...]

Exit status is the command's own, or 142 if it was stopped for running longer than SECONDS
(the same status a shell reports for a process killed by SIGALRM). Standard library only.
"""
import os
import signal
import subprocess
import sys


def main() -> int:
    if len(sys.argv) < 3:
        print("usage: run_with_timeout.py SECONDS COMMAND [ARGS...]", file=sys.stderr)
        return 2
    try:
        limit = float(sys.argv[1])
    except ValueError:
        print("SECONDS must be a number", file=sys.stderr)
        return 2
    try:
        # Own process group, so a timeout stops the command's child processes too.
        proc = subprocess.Popen(sys.argv[2:], start_new_session=True)
    except OSError as e:
        print(f"cannot run {sys.argv[2]}: {e}", file=sys.stderr)
        return 127

    def stop(signum, _frame):
        try:
            os.killpg(proc.pid, signal.SIGTERM)
        except ProcessLookupError:
            pass
        sys.exit(128 + signum)

    for s in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
        signal.signal(s, stop)
    try:
        rc = proc.wait(timeout=limit)
    except subprocess.TimeoutExpired:
        for sig in (signal.SIGTERM, signal.SIGKILL):
            try:
                os.killpg(proc.pid, sig)
            except ProcessLookupError:
                break
            try:
                proc.wait(timeout=5)
                break
            except subprocess.TimeoutExpired:
                continue
        return 142
    return 128 - rc if rc < 0 else rc


if __name__ == "__main__":
    sys.exit(main())

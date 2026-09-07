#!/usr/bin/env python3
"""Small ConPTY driver used by the Git Up black-box tests.

Actions use ``delay:hex`` syntax and are separated by commas. The delay is
applied before writing the decoded bytes. Keeping this driver generic makes it
useful when a failing scenario needs to be replayed manually.
"""

from __future__ import annotations

import argparse
import os
import re
import socket
import sys
import time

from winpty import PtyProcess


def parse_actions(value: str) -> list[tuple[float, bytes]]:
    actions: list[tuple[float, bytes]] = []
    if not value:
        return actions
    for item in value.split(","):
        delay_text, hex_text = item.split(":", 1)
        actions.append((float(delay_text), bytes.fromhex(hex_text)))
    return actions


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--cwd", required=True)
    parser.add_argument("--bash", required=True)
    parser.add_argument("--script", required=True)
    parser.add_argument("--actions", default="")
    parser.add_argument("--timeout", type=float, default=15.0)
    parser.add_argument("--output", required=True)
    args = parser.parse_args()

    process = PtyProcess.spawn(
        [args.bash, args.script],
        cwd=args.cwd,
        env={**os.environ, "TERM": "xterm-256color", "GIT_PAGER": "cat"},
        dimensions=(40, 140),
    )
    process.fileobj.settimeout(0.05)
    chunks: list[str] = []

    def drain_until_quiet(maximum: float = 5.0, quiet: float = 0.15) -> None:
        deadline = time.monotonic() + maximum
        last_data = time.monotonic()
        while time.monotonic() < deadline:
            try:
                data = process.read(8192)
            except socket.timeout:
                if time.monotonic() - last_data >= quiet:
                    return
                continue
            except (EOFError, OSError):
                return
            if not data:
                return
            chunks.append(data)
            last_data = time.monotonic()

    for delay, payload in parse_actions(args.actions):
        drain_until_quiet()
        time.sleep(delay)
        try:
            written = process.write(payload.decode("latin-1"))
            if os.environ.get("PTY_DEBUG"):
                print(f"PTY_WRITE: {payload.hex()} -> {written}", file=sys.stderr)
        except Exception as exc:
            print(f"PTY_WRITE_ERROR: {exc}", file=sys.stderr)
            break

    deadline = time.monotonic() + args.timeout
    while process.isalive() and time.monotonic() < deadline:
        drain_until_quiet(maximum=0.25, quiet=0.05)

    forced_close = process.isalive()
    if forced_close:
        process.terminate(force=True)
    drain_until_quiet(maximum=0.5, quiet=0.05)

    transcript = "".join(chunks)
    transcript = re.sub(r"\x1b(?:\[[0-?]*[ -/]*[@-~]|\][^\x07]*(?:\x07|\x1b\\))", "", transcript)
    transcript = transcript.replace("\r", "")
    with open(args.output, "w", encoding="utf-8", errors="replace") as handle:
        handle.write(transcript)

    if forced_close and os.environ.get("PTY_DEBUG"):
        print("PTY_FORCED_CLOSE", file=sys.stderr)
    return process.exitstatus if isinstance(process.exitstatus, int) else 0


if __name__ == "__main__":
    raise SystemExit(main())

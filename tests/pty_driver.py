#!/usr/bin/env python3
"""Small ConPTY driver used by the GitFlow black-box tests.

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
from dataclasses import dataclass

from winpty import PtyProcess


@dataclass
class Action:
    kind: str
    timeout_or_delay: float
    payload: bytes


ANSI_PATTERN = re.compile(r"\x1b(?:\[[0-?]*[ -/]*[@-~]|\][^\x07]*(?:\x07|\x1b\\))")


def strip_terminal_sequences(value: str) -> str:
    return ANSI_PATTERN.sub("", value).replace("\r", "")


def parse_actions(value: str) -> list[Action]:
    actions: list[Action] = []
    if not value:
        return actions
    for item in value.split(","):
        if item.startswith("expect:"):
            _, timeout_text, hex_text = item.split(":", 2)
            actions.append(Action("expect", float(timeout_text), bytes.fromhex(hex_text)))
        else:
            delay_text, hex_text = item.split(":", 1)
            actions.append(Action("write", float(delay_text), bytes.fromhex(hex_text)))
    return actions


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--cwd", required=True)
    parser.add_argument("--bash", required=True)
    parser.add_argument("--script", required=True)
    parser.add_argument("--arg", action="append", default=[], dest="script_args")
    parser.add_argument("--actions", default="")
    parser.add_argument("--timeout", type=float, default=15.0)
    parser.add_argument("--output", required=True)
    args = parser.parse_args()

    process = PtyProcess.spawn(
        [args.bash, args.script, *args.script_args],
        cwd=args.cwd,
        env={**os.environ, "TERM": "xterm-256color", "GIT_PAGER": "cat"},
        dimensions=(40, 140),
    )
    process.fileobj.settimeout(0.05)
    chunks: list[str] = []
    failure_message = ""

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

    def expect_output(expected: bytes, timeout: float) -> bool:
        expected_text = expected.decode("utf-8", errors="replace")
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            transcript = strip_terminal_sequences("".join(chunks))
            if expected_text in transcript:
                if os.environ.get("PTY_DEBUG"):
                    print(f"PTY_EXPECT: {expected_text!r} matched", file=sys.stderr)
                return True
            drain_until_quiet(maximum=0.25, quiet=0.05)
            time.sleep(0.02)
        return expected_text in strip_terminal_sequences("".join(chunks))

    for action in parse_actions(args.actions):
        if action.kind == "expect":
            if not expect_output(action.payload, action.timeout_or_delay):
                expected_text = action.payload.decode("utf-8", errors="replace")
                failure_message = (
                    f"\n\nPTY_EXPECT_TIMEOUT after {action.timeout_or_delay:.1f}s: "
                    f"{expected_text!r} did not appear.\n"
                )
                print(failure_message.strip(), file=sys.stderr)
                break
            continue

        drain_until_quiet()
        time.sleep(action.timeout_or_delay)
        try:
            written = process.write(action.payload.decode("latin-1"))
            if os.environ.get("PTY_DEBUG"):
                print(f"PTY_WRITE: {action.payload.hex()} -> {written}", file=sys.stderr)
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

    transcript = strip_terminal_sequences("".join(chunks))
    if failure_message:
        transcript += failure_message
    with open(args.output, "w", encoding="utf-8", errors="replace") as handle:
        handle.write(transcript)

    if forced_close and os.environ.get("PTY_DEBUG"):
        print("PTY_FORCED_CLOSE", file=sys.stderr)
    if failure_message:
        return 124
    return process.exitstatus if isinstance(process.exitstatus, int) else 0


if __name__ == "__main__":
    raise SystemExit(main())

#!/usr/bin/env python3
"""Run one child with a preflighted output reservation and a live tree-size guard.

Use this for finite diagnostic jobs whose stdout, stderr, and result files all
land beneath one output root. The caller must reserve a conservative upper bound
for the next run before launching it. The monitor terminates the process group
when the remaining budget is consumed, then preserves a receipt. This is a
polling guard, not a filesystem quota: writes between polls can overshoot it.

Example::

    receipt = run_bounded(
        argv,
        output_root=RUNS,
        run_dir=RUNS / "samples" / "candidate-n5-b2",
        reserve_bytes=12 * 1024 * 1024,
        limit_bytes=64 * 1024 * 1024,
        cwd=packet,
        env=env,
        timeout_seconds=120,
    )
"""

from __future__ import annotations

import json
import os
from pathlib import Path
import signal
import subprocess
import time
from typing import Mapping, Sequence


class OutputBudgetRefused(RuntimeError):
    """Raised before launch when the requested run plus receipt will not fit."""

    def __init__(self, used_bytes: int, reserve_bytes: int, receipt_bytes: int, limit_bytes: int):
        self.used_bytes = used_bytes
        self.reserve_bytes = reserve_bytes
        self.receipt_bytes = receipt_bytes
        self.limit_bytes = limit_bytes
        super().__init__(
            "output preflight refused before child launch: "
            f"used={used_bytes}, next_run_reserve={reserve_bytes}, "
            f"receipt_reserve={receipt_bytes}, limit={limit_bytes} bytes"
        )


def tree_bytes(root: Path) -> int:
    """Return logical bytes for regular files under root, excluding symlinks."""
    if not root.exists():
        return 0
    total = 0
    for path in root.rglob("*"):
        try:
            if path.is_file() and not path.is_symlink():
                total += path.stat().st_size
        except FileNotFoundError:
            # A child may be replacing/removing a temporary file between scans.
            continue
    return total


def _stop_process_group(proc: subprocess.Popen[bytes], grace_seconds: float) -> None:
    if proc.poll() is not None:
        return
    try:
        os.killpg(proc.pid, signal.SIGTERM)
    except ProcessLookupError:
        return
    try:
        proc.wait(timeout=grace_seconds)
    except subprocess.TimeoutExpired:
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        proc.wait()


def run_bounded(
    argv: Sequence[str],
    *,
    output_root: Path,
    run_dir: Path,
    reserve_bytes: int,
    limit_bytes: int,
    cwd: Path | None = None,
    env: Mapping[str, str] | None = None,
    timeout_seconds: float | None = None,
    poll_seconds: float = 0.05,
    terminate_grace_seconds: float = 1.0,
    receipt_reserve_bytes: int = 16 * 1024,
) -> dict:
    """Execute argv once after reserving output; stream logs to files and monitor.

    ``reserve_bytes`` is the caller's conservative ceiling for this run's result
    files and logs. Both it and ``receipt_reserve_bytes`` are checked before the
    child starts. All child-created files must remain under ``output_root`` for
    the live monitor to account for them. On a preflight refusal no directory or
    process is created; preserve the exception details in the caller's schedule
    or refusal receipt.
    """
    if not argv:
        raise ValueError("argv must contain an executable")
    if reserve_bytes < 0 or limit_bytes <= 0 or receipt_reserve_bytes <= 0:
        raise ValueError("byte reservations must be non-negative and the limit positive")
    if timeout_seconds is not None and timeout_seconds <= 0:
        raise ValueError("timeout_seconds must be positive when supplied")
    if poll_seconds <= 0 or terminate_grace_seconds < 0:
        raise ValueError("poll interval must be positive and grace interval non-negative")

    root = output_root.resolve()
    destination = run_dir.resolve()
    try:
        destination.relative_to(root)
    except ValueError as exc:
        raise ValueError("run_dir must be inside output_root") from exc
    if destination == root:
        raise ValueError("run_dir must be a child of output_root")
    if destination.exists():
        raise FileExistsError(destination)

    root.mkdir(parents=True, exist_ok=True)
    used_before = tree_bytes(root)
    if used_before + reserve_bytes + receipt_reserve_bytes > limit_bytes:
        raise OutputBudgetRefused(used_before, reserve_bytes, receipt_reserve_bytes, limit_bytes)

    destination.mkdir(parents=True, exist_ok=False)
    stdout_path = destination / "stdout.log"
    stderr_path = destination / "stderr.log"
    tripwire_bytes = limit_bytes - receipt_reserve_bytes
    started = time.monotonic()
    stop_reason: str | None = None
    spawn_error: str | None = None
    returncode: int | None = None
    used_peak = used_before

    with stdout_path.open("xb") as stdout, stderr_path.open("xb") as stderr:
        try:
            proc = subprocess.Popen(
                list(argv),
                cwd=str(cwd) if cwd is not None else None,
                env=dict(env) if env is not None else None,
                stdin=subprocess.DEVNULL,
                stdout=stdout,
                stderr=stderr,
                start_new_session=True,
            )
        except OSError as exc:
            spawn_error = repr(exc)
            proc = None

        if proc is not None:
            while proc.poll() is None:
                used_now = tree_bytes(root)
                used_peak = max(used_peak, used_now)
                elapsed = time.monotonic() - started
                if used_now >= tripwire_bytes:
                    stop_reason = "output_budget_tripwire"
                    _stop_process_group(proc, terminate_grace_seconds)
                    break
                if timeout_seconds is not None and elapsed >= timeout_seconds:
                    stop_reason = "timeout"
                    _stop_process_group(proc, terminate_grace_seconds)
                    break
                time.sleep(poll_seconds)
            returncode = proc.wait()

    elapsed = time.monotonic() - started
    used_after_child = tree_bytes(root)
    used_peak = max(used_peak, used_after_child)
    if stop_reason is None and used_after_child >= tripwire_bytes:
        stop_reason = "output_budget_reached_at_completion"
    receipt = {
        "schema": "balloonspace.bounded-child-run.v1",
        "argv": list(argv),
        "cwd": str(cwd) if cwd is not None else None,
        "run_dir": str(destination),
        "output_root": str(root),
        "preflight": {
            "used_bytes": used_before,
            "next_run_reserve_bytes": reserve_bytes,
            "receipt_reserve_bytes": receipt_reserve_bytes,
            "limit_bytes": limit_bytes,
            "passed": True,
        },
        "tripwire_bytes": tripwire_bytes,
        "observed_peak_bytes": used_peak,
        "final_output_bytes_including_prior_runs": used_after_child,
        "overrun_bytes": max(0, used_after_child - limit_bytes),
        "returncode": returncode,
        "stop_reason": stop_reason,
        "spawn_error": spawn_error,
        "elapsed_wall_seconds": elapsed,
        "stdout_path": str(stdout_path),
        "stderr_path": str(stderr_path),
        "guard_note": "Polling guard, not a filesystem quota; a write can overshoot between polls.",
    }
    receipt_path = destination / "RUN-RECEIPT.json"
    receipt_path.write_text(json.dumps(receipt, indent=2, sort_keys=True) + "\n")
    final_bytes = tree_bytes(root)
    receipt["final_output_bytes_including_receipt"] = final_bytes
    receipt["overrun_bytes_including_receipt"] = max(0, final_bytes - limit_bytes)
    receipt_path.write_text(json.dumps(receipt, indent=2, sort_keys=True) + "\n")
    return receipt

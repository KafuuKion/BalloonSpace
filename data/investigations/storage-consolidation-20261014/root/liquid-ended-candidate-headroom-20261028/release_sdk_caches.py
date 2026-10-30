#!/usr/bin/env python3
"""Release only the coordinator-approved, reproducible SDK cache subtrees."""
import datetime
import fcntl
import json
import os
from pathlib import Path
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[5]
TOPIC = Path(__file__).resolve().parent
TARGET = 10 * 1024**3 + 128 * 1024**2
BATCH = ROOT / "__deprecated/liquid-ended-candidate-headroom-20261028"


def now():
    return datetime.datetime.now(datetime.timezone.utc).isoformat()


def metadata(path):
    result = {}
    for folder, dirs, files in os.walk(path, followlinks=False):
        for name in dirs + files:
            item = Path(folder) / name
            info = item.lstat()
            result[str(item.relative_to(path))] = {
                "bytes": info.st_size,
                "allocatedBytes": info.st_blocks * 512,
                "mode": info.st_mode,
                "mtimeNS": info.st_mtime_ns,
                "type": "symlink" if item.is_symlink() else
                        "directory" if item.is_dir() else "file",
            }
    return result


def save(result):
    temporary = TOPIC / "RELEASE.json.tmp"
    with temporary.open("w") as handle:
        json.dump(result, handle, indent=2)
        handle.write("\n")
        handle.flush()
        os.fsync(handle.fileno())
    temporary.replace(TOPIC / "RELEASE.json")


def main():
    with (TOPIC / ".release.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        assert ROOT == Path("~/Documents/Dev/BalloonSpace")
        assert not (TOPIC / "RELEASE.json").exists(), "No repeated execution"
        plan = json.loads((TOPIC / "CANDIDATES.json").read_text())
        preflight = json.loads((TOPIC / "EXECUTION-PREFLIGHT.json").read_text())
        assert preflight["status"] == "EXACT14_UNCHANGED_PROJECT_EVIDENCE_PREFLIGHT_PASS"
        assert len(plan["candidates"]) == 14
        assert not BATCH.exists(), "Quarantine must be a new exact no-clobber batch"
        result = {
            "startedAtUTC": now(), "status": "RUNNING", "targetFreeBytes": TARGET,
            "floorBytes": 10 * 1024**3, "buildMarginBytes": 128 * 1024**2,
            "freeBytesBefore": shutil.disk_usage(ROOT).free, "rows": [],
            "authority": "Coordinator assigned sole cleanup owner for exact14 ended SDK subtrees; latest clarification permits completed-task/project-reference/cache-lease facts without denied process table. User permits project low-value data release.",
            "processRead": "Original ps Popen EPERM is OS/tool failure, not Guardian rejection. No retry, elevation or alternate process-table access.",
            "classification": "Reproducible low-value SDK/Clang import caches only; full source/commit/pins/build argv/SDK remain in CANDIDATES.json and original receipts. No unique source/evidence selected.",
            "recovery": "Recreate only a missing import cache using its frozen CORE-BUILD.json source/argv/SDK in a fresh registered task. Do not overwrite new live data. Current products do not require these14 caches.",
            "newCarrierBytes": 0, "physicalReclamationBytes": None,
            "physicalAccounting": "Path allocation retired and observed volume free delta are separate. APFS shared/clone blocks and other volume activity are not attributed. Same-volume moves reclaim0B.",
        }
        save(result)
        try:
            for item in sorted(plan["candidates"], key=lambda x: x["allocatedBytes"], reverse=True):
                if shutil.disk_usage(ROOT).free >= TARGET:
                    result["status"] = "ENOUGH_HEADROOM_STOPPED"
                    break
                source = ROOT / item["path"]
                assert source.parent.parent == ROOT / "data/build-cache/swiftpm/tasks"
                assert source.name == "module-cache" and source.parent.name == item["task"]
                assert source.parent.name != "liquid-invocation-pose-20261028"
                assert source.is_dir() and not source.is_symlink() and source.resolve() == source
                assert item["recoverySourceVerified"]
                expected = {x["path"]: {k: v for k, v in x.items() if k != "path"}
                            for x in item["membersMetadata"]}
                assert metadata(source) == expected, "Changed SDK cache: " + item["task"]
                destination = BATCH / item["task"] / "module-cache"
                destination.parent.mkdir(parents=True, exist_ok=False)
                assert not destination.exists()
                row = {
                    "task": item["task"], "source": str(source.relative_to(ROOT)),
                    "quarantine": str(destination.relative_to(ROOT)),
                    "sourceCommit": item["sourceCommit"], "buildReceipt": item["buildReceipt"],
                    "metadataUnchanged": True, "logicalBytes": item["logicalBytes"],
                    "allocatedBytes": item["allocatedBytes"], "freeBytesBefore": shutil.disk_usage(ROOT).free,
                    "movePhysicalReclamationBytes": 0, "status": "PREPARED", "atUTC": now(),
                }
                result["rows"].append(row)
                save(result)
                subprocess.run(["/bin/mv", "-n", str(source), str(destination)], check=True)
                assert not source.exists() and destination.is_dir()
                assert metadata(destination) == expected
                row["status"] = "MOVED_NO_CLOBBER_VERIFIED"
                row["freeBytesAfterMove"] = shutil.disk_usage(ROOT).free
                save(result)
                # Exact cache is rebuildable from retained source/SDK/argv; unique data is excluded.
                shutil.rmtree(destination)
                assert not destination.exists() and not source.exists()
                row["status"] = "RELEASED_REPRODUCIBLE_SDK_CACHE"
                row["freeBytesAfterRelease"] = shutil.disk_usage(ROOT).free
                row["finishedAtUTC"] = now()
                save(result)
                print(json.dumps({k: row[k] for k in ["task", "status", "allocatedBytes", "freeBytesAfterRelease"]}), flush=True)
            else:
                result["status"] = "APPROVED_POOL_EXHAUSTED" if shutil.disk_usage(ROOT).free < TARGET else "ENOUGH_HEADROOM_STOPPED"
        except Exception as error:
            result["status"] = "STOPPED_ON_EXACT_OPERATION_ERROR"
            result["errorType"] = type(error).__name__
            result["exactError"] = str(error)
            raise
        finally:
            released = [x for x in result["rows"] if x["status"] == "RELEASED_REPRODUCIBLE_SDK_CACHE"]
            result["finishedAtUTC"] = now()
            result["rawLogicalBytesReleased"] = sum(x["logicalBytes"] for x in released)
            result["rawAllocatedBytesReleased"] = sum(x["allocatedBytes"] for x in released)
            result["freeBytesAfter"] = shutil.disk_usage(ROOT).free
            result["observedVolumeFreeDelta"] = result["freeBytesAfter"] - result["freeBytesBefore"]
            released_names = {x["task"] for x in released}
            result["retainedApprovedPaths"] = [x["path"] for x in plan["candidates"] if x["task"] not in released_names]
            result["currentSourceProductsAndActiveSDKRetained"] = True
            save(result)
            print(json.dumps({k: v for k, v in result.items() if k != "rows"}), flush=True)


if __name__ == "__main__":
    main()

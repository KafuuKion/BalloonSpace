# BalloonSpace successor preservation package

Source: ~/Documents/Codex/2026-10-08/task-2/balloonspace-managed-successor/work
Archive payload root: payload/work/

This is an independent copy; the original source contents were not modified, and the original directory was moved to the dated Codex __deprecated batch after preservation. No deletion was performed. It includes ordinary project source, test, receipt, and evidence files. It also carries the 17 original .tar.xz packages under existing-archives/, copied byte-for-byte and validated; see EXISTING-ARCHIVES-MANIFEST.jsonl. It excludes .build, .home-native, .module-cache-native, .swift-module-cache-native, .tmp-native, and __pycache__ directories. Files with credential/secret/key/password-like names and symlinks were guarded/excluded. No products were compiled or launched.

Restore into a new empty directory:

    mkdir -p RESTORE_DIR
    tar -xJf balloonspace-managed-successor-work-source-evidence-20261008.tar.xz -C RESTORE_DIR

Then compare payload/work members with MANIFEST.jsonl. The manifest records original relative path, size, mode, mtime_ns, and SHA-256. This tar records POSIX mode/mtime/uid/gid; extended attributes/resource forks were not captured or verified.

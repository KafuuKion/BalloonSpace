# Loose endpoint-repair bytecode conservation

Two historical code-only bytecode leaves (74,580B) are preserved opaquely, never decoded/executed. Exact2member/body inventory, XZ integrity and actual fresh standaloneCLI/body/mode/UID/GID/nsmtime restoration passed. Source ACL/xattrs/flags were zero; originaldevice/inode/birthrestoration notclaimed. Current .py repair sources remain.

From this directory, choose absolute NEW_DEST beneath a UID504-owned parent:

```bash
shasum -a 256 -c SHA256SUMS
xz -t values.tar.xz
python3 restore_ownership.py --prepare NEW_DEST
tar -xJpf values.tar.xz -C NEW_DEST
python3 restore_ownership.py NEW_DEST
```

Verify all file-body hashes against source-manifest.json. Retiredoldpaths resolve through the central archive/migration ledger.

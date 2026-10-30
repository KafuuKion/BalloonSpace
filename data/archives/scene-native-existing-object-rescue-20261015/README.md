# Scene native existing-object rescue

Payload: [bundle-verify.git.tar.xz](bundle-verify.git.tar.xz)  
SHA-256: 24027008fdcbfbaa187b8b98f7c4d8eda399022da36f462e0575ffd4c6056cfc  
Source: ~/Documents/Codex/2026-10-03/task/scene-native/bundle-verify.git

This is a complete filesystem snapshot of the extant bare Git repository, including the currently present Git objects, refs, config, index, hooks, and opaque ai/ sidecar. It is intentionally a faithful snapshot of a damaged/incomplete repository state; it does not repair missing history. Independent extraction to an isolated directory matched all 43 entries, content hashes, filesystem metadata and extended attributes, all 17,289 object OID/type/size records, the ref and HEAD. See the [investigation README](../../investigations/scene-native-bundle-verify-rescue-20261015/README.md) and its manifests.

Known limitation preserved: missing parent commit b6e79768f8fa19ae6e3cfb8985ec179620c936ca, referenced by 9e9428fedc552281ebcfeb0db09cf72b5627e122; fsck exits 2. 543 extant objects remain unreachable. Do not treat this package as a complete or healthy project history. Restore into a new empty directory using the command in the investigation README.

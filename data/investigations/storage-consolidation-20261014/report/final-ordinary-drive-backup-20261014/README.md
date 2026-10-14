# Final ordinary Drive cold backup — 2026-10-14

Uploaded three immutable ordinary recovery packages and a recovery-controls packet to the existing `Dot` folder. Each file has a fresh Drive metadata readback and a raw-body SHA-256 readback matching the local source. No additional uploads were created during readback.

The three carrier bodies and the 48,360-byte controls packet were all verified from fresh remote reads. The three carrier readback bodies are preserved after re-verification in `__deprecated/final-ordinary-drive-backup-20261014/remote-readback/`; the root owner controls any eventual deletion.

The controls packet remains an unchanged historical upload. Its CSV package README and `restore_ownership.py` controls predate a later ownership correction, so that packet is now stale for current CSV restoration instructions. A separate 9,548-byte CSV correction packet was uploaded and readback-verified, but covers only two packages. The authoritative all-133 correction packet is locally complete and restore-verified; its Drive upload was rejected by auto-review because the Dot folder metadata reports `access_not_verified`. No workaround was used. The historical Drive object remains unchanged. See `ordinary-restore-correction-133-20261014/` for the local full-scope packet and exact block.

| Package | Bytes | SHA-256 | Drive file ID |
|---|---:|---|---|
| Historical signed apps | 14,019,520 | `20d2bb59925651df42502ca4963365f3f6ec7c1daed6daa7745da18d5731dd87` | `11OYAijcnyspBe9p6jzp5mUUW0xEj7dvt` |
| Idle-vertex evidence | 6,953,244 | `bf5c1928b893fe068726e37b0558191b88b52769d25d7aa08dce2cbfc66608c6` | `1BGDFXQzR_KryXyV-mRM0aG-mSczv79qw` |
| Residual historical controls | 2,342,048 | `bd8609c6514f2bf4d41eb43a8f97860af6dd18320726e4bff63441eb777e028d` | `16lippgB0A4ztx_fXNZdw23LFiSFHqkOG` |
| Recovery controls packet | 48,360 | `78575b37c52bdc1880ce55e53b6521ccee5daa46610f63878db9fe74f5267eb5` | `1yskffzIjeB84Raco-bSyfOM9TCBzfdd1` |

Full upload, metadata, remote body hashes, and task-owned readback disposition are recorded in `receipt.json`.

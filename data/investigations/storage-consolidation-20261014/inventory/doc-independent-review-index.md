# Independent document review index

- [R1: pre-new-release-delta review](doc-independent-review-r1.md) and its [machine-readable record](doc-independent-review-r1.json) are preserved byte-for-byte. R1 checked the canonical manifest SHA-256 `f99cdf62a71ba7ca015d41b9bf505df111a84df349ff688af54bb47611f2363e`; it describes only the state before the later release-scope/performance delta.
- [R2: current release-scope/performance delta review](doc-independent-review-r2.md) and its [machine-readable record](doc-independent-review-r2.json) check manifest SHA-256 `d3316777d686a3ddc0cc37908496d943eb570d882bc111fa4f1b47dc86ad3e54`. R2 verifies document consistency and recorded scope; it does not independently replay physical tests or timing.
- R1 is historical evidence. Do not use it as current release acceptance or as verification of later edits.

# First native v2 numerical failure

The numerical phase stopped after its first operation-model batch. No fixture/sign/constant/impulse GPU batch or raster view followed it. Gate A remains open; no v2 full fixture consumer is claimed implemented or accepted.

Predeclared contract: binary32 round-to-nearest-even,gradual underflow,separate subtraction/multiply/add with contraction off except explicit fma. Both host expected words and bounds were pinned before GPU answers in [PRE-GPU-OPERATION-CONTRACT.json](receipts/PRE-GPU-OPERATION-CONTRACT.json). The runtime Metal library used MSL3.1,fastMath=false,mathMode=safe,mathFloatingPointFunctions=precise and `#pragma clang fp contract(off)` on Apple M5.

First disagreement: case2,add,words `00000000 + 00000001`. Exact target and predicted output are binary32 minimum positive subnormal `00000001`; observed `00000000`. The complete2,180-case batch had148 mismatches:31add,30subtract,30multiply,57divide. All involve a subnormal input or expected output. There are zero normal-only mismatches.31 observed result bit patterns have exponent255. Status words are all0: these are arithmetic diagnostic answers,not host/kernel-reported guard errors.

A separate post-failure classification applies input/result flushing to the host operation graph. All2,149 finite cases match that model. The remaining31 have a zero denominator after input flushing and produce nonfinite GPU results. This supports flush-to-zero as the cause for the observed cases; it is not an adopted acceptance model,not proof of every instruction's subnormal behavior,and did not trigger a retry. In particular,the explicit FMA cases did not isolate a subnormal output,so that premise remains unmeasured. Fraction canonicalizes signed zero; zero comparisons were numerical and raw sign words remain available. [Full analysis](receipts/operation-failure-analysis.json),[raw receipt](results/operation-model/receipt.json).

The independent read-only census reproduced2,180cases,148mismatches,31exponent255 results and zero normal-only failures. It did not compile or execute anything. [Census receipt](receipts/independent-census.json).

## Consequence and explicit next-contract choices

The original gradual-underflow checker cannot certify this Metal configuration. Neither an empirical tolerance nor relabeling zero as a valid approximation repairs the contract. The compensated patch row checker also depends on this premise; its input-derived RN bound must not be applied to these native arithmetic semantics.

A subsequent separately reviewed contract can take either of two principled paths:

1. **Explicit native flush semantics.** First distinguish input/output behavior for add,subtract,multiply,division and explicit FMA,including subnormal FMA outputs,cancellation and signed zero. Model each operation's observed/spec-supported conversion and rounding graph before running fixtures. Propagate flush residuals from immutable exact operands,including the compensated numerator/residual/division and anchored blend. Preserve exact q admission and all atlas ownership signs. A flushed arithmetic q must never redefine the exact q used by the owner oracle. Reject nonfinite or denominator intervals containing0. Existing148 failures stay frozen under the original contract.
2. **Restricted arithmetic support.** Prove or instrument before use that every operand/intermediate in every admitted path is normal or exact0,then reject a case outside that explicit supported domain. Do not infer this property from normal source fields alone: compensated residuals,products and cancellation can be subnormal. Exact sign/admission machinery still needs its independent bit-level adversaries,including subnormal query words. This may support only a narrower fixture subset and must not be presented as the full proposed v2 contract.

No native setting to request gradual underflow is exposed by the inspected MTLLibrary compile-options header. The optional offline `xcrun metal --help` inspection reported a missing Metal Toolchain; none was installed. Runtime Metal library compilation works,so this is not a reason to replace the tested runtime route or download tools without a new justified need.

After a reviewed arithmetic contract and its guard/model gate pass,the remaining ordered work is unchanged: actual GPU recovery/sign/constant/impulse/malformed-binding controls,then only the specified five views with q words and original observables. Unexpected failure again stops that phase. Persistent contour coverage,App Gate B,appearance,continuous native cycle and performance remain separate.

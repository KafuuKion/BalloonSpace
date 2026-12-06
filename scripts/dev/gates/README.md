# Probe gates

Headless gates for physics changes on the product World route (`stepOwned`), run with `scripts/dev/sidepress-probe`. Until the 2026-12-06 milestone they lived only in the system temporary directory; these are the same scripts with the repository and output paths taken from the environment. Output goes to `$TMPDIR/balloonspace-gates` (override with `BS_GATE_TMP`). It is ordinary tmp test data and is never committed (see [data/test-data/README.md](../../../data/test-data/README.md)).

## Build and freeze a probe

```bash
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk swift build -c release --product sidepress-probe --scratch-path "$TMPDIR/balloonspace-probe"
cp "$TMPDIR/balloonspace-probe/release/sidepress-probe" "$TMPDIR/balloonspace-probe/p-$(git rev-parse --short HEAD)"
```

The probe is a single executable. Freeze one copy per commit you compare against: the base of a change and the change itself. `visible-spike` builds on first use from `scripts/dev/visible-spike/main.swift`.

## Gates

| Script | Checks | Expected on the defaults |
|---|---|---|
| `ident-g.sh <label> <base> <new>` | Bit identity: vertex hashes for many3, many10, many20 and knob20, the heart side-press files, and the reqj cycle files for heart, donut and rabbit-cookie | `ALL IDENTICAL`. Constants: many3 `94115aa5c70af7a6`, many10 `89d2431b9b0ad03b`, many20 `2a8484c6ed9556b3`, knob20 `055167a925368e57`, heart md5set `46574ca75744` |
| `PROBE=<p> feelknobs.sh "" "<knobs>"` | 1.2.2 feel: free-fall rebound, drag lag, landing compression | `rebound heights 37.1,18.5,15.6,13.0 mm`, `lag mean 19.2 max 28.7 mm, overshoot 67.9 mm`, `height compression 27.9 mm` |
| `vscore.sh <p> <out> [knobs]` | Spike census: seven families in the cycle, neck0, neck100, hsqz, soft100, wrest and wrestn scenarios | Compare with `python3 vcmp.py base:<outA>/vsp new:<outB>/vsp`. Fewer or equal visible frames and a peak no higher than the base |
| `matrix.sh rpop <p> <out> [knobs] [env...]` | Retreat returns (pops after a window leaves) | `python3 rpop-summ.py <out>`: compare jerk ≥ 60 and area < 0.7 counts with the base |
| `matrix.sh wsweep <p> <out> [knobs] [env...]` | Window sweeps (fast windows over a balloon) | `python3 wsweep-summ.py <out>`: refused frames, minimum area, spikes against the base |

Knobs are the probe's `BS_KNOBS` comma list; `scripts/dev/sidepress-probe/main.swift` documents each one. An option that stays off by default must leave `ident-g` identical. For an option you turn on, run feel, the spike census and the matrices with and without it.

These gates measure headless outlines, not the rendered App. The user has said the spikes in the probe previews are all unacceptable in real rendering, so a census equal to the base does not mean spikes are gone.

## Tests

Targeted Swift Testing suites (only `Tests/BalloonCoreTests`, `Tests/BalloonMeshKitTests` and `Tests/BalloonSpaceAppTests` compile):

```bash
BALLOON_SWIFTPM_SCRATCH_PATH=$TMPDIR/balloonspace-testbase BALLOON_TEST_JOBS=3 SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk scripts/dev/run_release_tests.sh --filter '<regex>'
```

Run only the suites a change can reach. Run the full suite only when it is necessary, such as at a milestone (user, 2026-12-05/06: avoid the full suite when not necessary; the Mac is short of resources).

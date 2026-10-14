#!/bin/bash
# 方案 B15：全量测试提效，两层跑法。
#
# 第一层：`swift test --parallel`，跳过第二层清单里的6个套件（开真实 NSWindow、建真实
# CAMetalLayer 并调用 nextDrawable、或挂在真实 NSScreen 上的 CADisplayLink）。这几个是唯一
# 真正有「跨进程资源冲突」的套件——多个并行 worker 进程会抢同一块物理屏幕/GPU drawable 队列。
# 单纯慢但没有资源冲突的套件（物理模拟等）**留在第一层**：`swift test --parallel`按单条测试
# 方法调度到各worker，移出并行池反而更慢（第一轮试跑踩过这个坑，见README「零、设计走过的弯路」）。
# 3个探针型慢套件（CoveredScreenTests等，含决策196/207记过的高负载假阳性那个）也留在第一层，
# 靠`BALLOON_SLOW_TESTS`环境变量门控是否执行（见下面`--slow`）。
#
# 第二层：把第一层跳过的那6个套件按老办法串行跑（`--filter`），它们本身都很快，串行代价可忽略。
#
# 分类依据、逐套件耗时与试跑数字见 data/investigations/test-parallelization/README.md。
#
# 用法：
#   scripts/dev/test_fast.sh                  # 日常：第二层里的慢探针套件不跑（算跳过）
#   scripts/dev/test_fast.sh --slow           # 出包前：慢探针套件也跑，数目对齐串行全量基线
#   scripts/dev/test_fast.sh --workers 6      # 覆盖并行 worker 数（默认 核数-2）
#   scripts/dev/test_fast.sh --build-workers 2 # 单独限制高内存构建，不限制测试并发
#   scripts/dev/test_fast.sh --scratch-path data/build-cache/swiftpm/tasks/<task-slug>
#   scripts/dev/test_fast.sh --filter Foo     # 两层按各自范围运行该过滤条件
#   scripts/dev/test_fast.sh --skip Bar       # 两层均排除该过滤条件
#
# bash 3.2 兼容写法（系统自带 /bin/bash 是 3.2，`set -u` 下空数组展开要用
# `${ARR[@]+"${ARR[@]}"}`，见 scripts/build_app.sh 的同类注释）。

set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"

SCRATCH_PATH="$ROOT/data/build-cache/swiftpm/main"
WORKERS=""
BUILD_WORKERS=2
SLOW=0
EXTRA_FILTERS=()
EXTRA_SKIPS=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --scratch-path)
      SCRATCH_PATH="$2"; shift 2;;
    --workers)
      WORKERS="$2"; shift 2;;
    --build-workers)
      BUILD_WORKERS="$2"; shift 2;;
    --slow)
      SLOW=1; shift;;
    --filter)
      EXTRA_FILTERS+=("$2"); shift 2;;
    --skip)
      EXTRA_SKIPS+=("$2"); shift 2;;
    -h|--help)
      sed -n '2,26p' "$0"; exit 0;;
    *)
      echo "未知参数：$1（可用：--scratch-path --workers --build-workers --slow --filter --skip）" >&2
      exit 1;;
  esac
done

if [[ -z "$WORKERS" ]]; then
  NCPU="$(sysctl -n hw.ncpu)"
  WORKERS=$(( NCPU - 2 ))
  [[ "$WORKERS" -lt 1 ]] && WORKERS=1
fi

if ! [[ "$BUILD_WORKERS" =~ ^[1-9][0-9]*$ ]] || ! [[ "$WORKERS" =~ ^[1-9][0-9]*$ ]]; then
  echo "workers与build-workers必须是正整数" >&2
  exit 1
fi

# Named temporary caches need an active task-variants.json entry before compilation.
python3 "$ROOT/scripts/dev/storage_check.py" --project-root "$ROOT" --pre-build --scratch-path "$SCRATCH_PATH" || exit $?

# 第二层套件清单：全部是 BalloonCoreTests / BalloonMeshKitTests / BalloonSpaceTests
# 里的类名，用作 --skip / --filter 的正则（SwiftPM 按子串匹配，类名本身不含正则特殊字符）。
#
# 只放真正有「跨进程资源冲突」风险的套件——开真实 NSWindow / 建真实 CAMetalLayer 并调用
# nextDrawable / 挂真实 NSScreen 的 CADisplayLink：多个并行 worker 进程会抢同一块物理屏幕
# 与 GPU drawable 队列，锁屏环境下 nextDrawable 侧本就不可靠（见 lockscreen-test-scope 记忆）。
# 这6个套件本身都很快（单跑合计约6秒），第二层的串行代价可以忽略。
#
# 「单纯慢但没有资源冲突」的套件（FrameDisplacementCapTests等6个，单跑60到356秒）**不放这里**：
# `swift test --parallel`按单条测试方法调度到各worker（不是整个套件绑一个worker），移出并行池
# 反而是纯亏——第一轮试跑把它们连同3个探针套件一起挪进第二层串行，第二层单独跑了2648秒，
# 加上第一层339秒合计2987秒，比串行基线2811秒还长，见README「试跑数字」第一节的教训。
# 3个探针型慢套件（CoveredScreenTests等）也留在第一层，只靠`BALLOON_SLOW_TESTS`门控是否执行，
# 门控关闭时代价趋近于0；门控打开时和其他套件一起被并行调度，不整体占用一个worker到底。
LAYER2_SUITES=(
  DisplayRebuildTests
  ClickFlickerTests
  SameFrameSkipTests
  VerticalDualDisplayTests
  RenderSurfaceTests
  FrameLoopProbeTests
)

DATE_TAG="$(date +%Y-%m-%d-%H%M%S)"
LOG_DIR="$ROOT/data/tests"
mkdir -p "$LOG_DIR"
LOG_FILE="$LOG_DIR/test-fast-$DATE_TAG.log"
: > "$LOG_FILE"

if [[ "$SLOW" == "1" ]]; then
  export BALLOON_SLOW_TESTS=1
else
  unset BALLOON_SLOW_TESTS
fi

echo "== test_fast.sh $(date '+%F %T') ==" | tee -a "$LOG_FILE"
echo "scratch-path=$SCRATCH_PATH workers=$WORKERS build-workers=$BUILD_WORKERS slow=$SLOW" | tee -a "$LOG_FILE"
echo "第二层套件（${#LAYER2_SUITES[@]} 个）：${LAYER2_SUITES[*]}" | tee -a "$LOG_FILE"

# 先构建一次；运行阶段只复用当前scratch，避免测试层间隐式重编和RAM峰值重叠。
BUILD_LOG="$LOG_DIR/test-fast-build-$DATE_TAG.log"
: > "$BUILD_LOG"
BUILD_START=$(date +%s)
swift build --disable-sandbox --scratch-path "$SCRATCH_PATH" --build-tests --jobs "$BUILD_WORKERS" \
  > >(tee -a "$BUILD_LOG" "$LOG_FILE") 2>&1
BUILD_STATUS=$?
BUILD_WALL=$(( $(date +%s) - BUILD_START ))
if [[ "$BUILD_STATUS" != "0" ]]; then
  echo "测试构建失败，exit=$BUILD_STATUS；未运行旧测试产物" | tee -a "$LOG_FILE"
  exit "$BUILD_STATUS"
fi

L1_SKIP_ARGS=()
for s in "${LAYER2_SUITES[@]}"; do
  L1_SKIP_ARGS+=(--skip "$s")
done

L2_FILTER_ARGS=()
EXTRA_FILTER_ARGS=()
for s in ${EXTRA_FILTERS[@]+"${EXTRA_FILTERS[@]}"}; do
  EXTRA_FILTER_ARGS+=(--filter "$s")
done
EXTRA_SKIP_ARGS=()
for s in ${EXTRA_SKIPS[@]+"${EXTRA_SKIPS[@]}"}; do
  EXTRA_SKIP_ARGS+=(--skip "$s")
done

# SwiftPM的多个`--filter`按OR合并。用户指定过滤条件时，第二层给每个
# 用户表达式加一个正向前瞻，要求实际测试标识同时包含第二层套件名和原表达式。
# 这样跨层OR表达式及完整target名仍保留原语义，且不会把第一层测试带入第二层。
L2_SUITE_PATTERN="$(IFS='|'; echo "${LAYER2_SUITES[*]}")"
if [[ ${#EXTRA_FILTERS[@]} -gt 0 ]]; then
  for f in ${EXTRA_FILTERS[@]+"${EXTRA_FILTERS[@]}"}; do
    L2_FILTER_ARGS+=(--filter "^(?=.*(${L2_SUITE_PATTERN}))(?=.*(${f})).*$")
  done
else
  for s in "${LAYER2_SUITES[@]}"; do
    L2_FILTER_ARGS+=(--filter "$s")
  done
fi

summarize() {
  # `swift test`（串行）在最后打一条干净的"Executed N tests, with S skipped and F failures"
  # 汇总行，直接取最后一条即可。但`--parallel`不打这条汇总——只打压缩的`[n/N] Testing ...`
  # 进度行，失败或崩溃的用例事后会被隔离重跑一次、各自打一段独立的"Executed 1 test, with
  # K failures"（配套件名的Suite包一层、target包一层、'Selected tests'再包一层，同一数字连打
  # 三遍）。两种格式分开处理，并行格式下的"总数"只是进度计数的分母，不代表跳过项
  # （压缩输出里跳过的用例不出现在任何一行里，这是本轮试跑发现的SwiftPM行为，见README）。
  local logfile="$1"
  local total_planned
  total_planned="$(grep -oE '^\[[0-9]+/[0-9]+\] Testing ' "$logfile" | tail -1 | sed -E 's#^\[[0-9]+/([0-9]+)\].*#\1#')"
  if [[ -n "$total_planned" ]]; then
    local failed=0 f line
    while IFS= read -r line; do
      [[ -z "$line" ]] && continue
      f="$(echo "$line" | sed -E 's/.*with ([0-9]+) failures? .*/\1/')"
      [[ "$f" =~ ^[0-9]+$ ]] && failed=$(( failed + f ))
    done < <(grep -A1 "^Test Suite 'BalloonSpacePackageTests.xctest'" "$logfile" \
      | grep -E "Executed [0-9]+ tests?, with ")
    echo "并行压缩输出：进度计数到${total_planned}项（不含跳过项，见README已知问题）；隔离重跑合计失败=${failed}"
  else
    grep -E "^\s*Executed [0-9]+ tests?, with " "$logfile" | tail -1
  fi
}

echo "" | tee -a "$LOG_FILE"
echo "-- 第一层（并行，num-workers=${WORKERS}，跳过 ${#LAYER2_SUITES[@]} 个套件）--" | tee -a "$LOG_FILE"
L1_LOG="$LOG_DIR/test-fast-layer1-$DATE_TAG.log"
: > "$L1_LOG"
L1_START=$(date +%s)
swift test --disable-sandbox --scratch-path "$SCRATCH_PATH" \
  --skip-build \
  --parallel --num-workers "$WORKERS" \
  "${L1_SKIP_ARGS[@]}" \
  ${EXTRA_SKIP_ARGS[@]+"${EXTRA_SKIP_ARGS[@]}"} \
  ${EXTRA_FILTER_ARGS[@]+"${EXTRA_FILTER_ARGS[@]}"} \
  > >(tee -a "$L1_LOG" "$LOG_FILE") 2>&1
L1_STATUS=$?
L1_END=$(date +%s)
L1_WALL=$(( L1_END - L1_START ))

echo "" | tee -a "$LOG_FILE"
echo "-- 第二层（串行，按老办法用 --filter 跑刚才跳过的 ${#LAYER2_SUITES[@]} 个套件）--" | tee -a "$LOG_FILE"
L2_LOG="$LOG_DIR/test-fast-layer2-$DATE_TAG.log"
: > "$L2_LOG"
L2_START=$(date +%s)
swift test --disable-sandbox --scratch-path "$SCRATCH_PATH" \
  --skip-build \
  "${L2_FILTER_ARGS[@]}" \
  ${EXTRA_SKIP_ARGS[@]+"${EXTRA_SKIP_ARGS[@]}"} \
  > >(tee -a "$L2_LOG" "$LOG_FILE") 2>&1
L2_STATUS=$?
L2_END=$(date +%s)
L2_WALL=$(( L2_END - L2_START ))

TOTAL_WALL=$(( BUILD_WALL + L1_WALL + L2_WALL ))

echo "" | tee -a "$LOG_FILE"
echo "================ 汇总 ================" | tee -a "$LOG_FILE"
echo "构建：墙钟 ${BUILD_WALL}s，build-worker=${BUILD_WORKERS}，exit=${BUILD_STATUS}" | tee -a "$LOG_FILE"
echo "第一层：墙钟 ${L1_WALL}s，worker=${WORKERS}，exit=${L1_STATUS}" | tee -a "$LOG_FILE"
echo "  $(summarize "$L1_LOG")" | tee -a "$LOG_FILE"
echo "第二层：墙钟 ${L2_WALL}s，串行，exit=$L2_STATUS" | tee -a "$LOG_FILE"
echo "  $(summarize "$L2_LOG")" | tee -a "$LOG_FILE"
echo "合计墙钟：${TOTAL_WALL}s" | tee -a "$LOG_FILE"
echo "原始输出：${LOG_FILE}（另有分层日志 ${L1_LOG} / ${L2_LOG}）" | tee -a "$LOG_FILE"

if [[ "$L1_STATUS" != "0" || "$L2_STATUS" != "0" ]]; then
  exit 1
fi
exit 0

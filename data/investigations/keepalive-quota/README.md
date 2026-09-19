# 29分钟heartbeat额度归因核对

## 结论

截至本次核对，没有找到`balloonspace-fable`已完成heartbeat回合的本地样本，因此无法测出单次29分钟heartbeat的token或cached input成本。没有人为唤醒模型，也没有新增自动化。现有heartbeat保持ACTIVE。

## 可归因证据

- 自动化文件：`~/.codex/automations/balloonspace-fable/automation.toml`。
- 配置：`id=balloonspace-fable`，`kind=heartbeat`，`status=ACTIVE`，`rrule=FREQ=MINUTELY;INTERVAL=29`，目标线程为`01a0b7c5-545a-7cd2-bb5f-14fe5b19cce6`。
- 当前线程本地JSONL：`~/.codex/sessions/2026/09/19/rollout-2026-09-19T11-45-57-01a0b7c5-545a-7cd2-bb5f-14fe5b19cce6.jsonl`。只找到启用自动化的当前回合记录，没有由heartbeat触发的新回合或可单独归因的heartbeat`token_count`记录。启用回合的token记录不能当作heartbeat成本。
- `get_usage_limits`本次快照：Codex周窗口`usedPercent=11`，窗口长度10080分钟，`resetsAt=1790410184`。该百分比受主代理和其他subagent并发影响，不能归因于heartbeat。

## 一次性脚本与automation的区别

自动化配置不等于脚本进程。只读进程检查发现一个独立的一次性进程：`scripts/dev/keepalive.sh 55`，PID47197，检查时已运行46分42秒。它不是`balloonspace-fable`heartbeat的运行证据，不能用来估算heartbeat额度；本次没有操作该进程。

## 后续判定

只有heartbeat实际完成至少一个回合，并在同一线程JSONL中出现对应回合的`token_count`及`cached_input_tokens`，才可以记录单回合成本。当前证据不足，不能把账户百分比、启用自动化回合或一次性脚本的token消耗当作heartbeat成本。

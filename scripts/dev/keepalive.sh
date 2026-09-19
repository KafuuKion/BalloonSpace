#!/bin/bash
# 缓存保活：主 agent 在等子 agent 期间没有任何工具调用，超过提示缓存的 1 小时 TTL 后
# 下一次唤醒要重新读入整段上下文，额度损失很大。用 Bash 工具的后台模式跑这个脚本
# （run_in_background），它 sleep 55 分钟后退出，退出会把主 agent 短暂唤醒一次；
# 主 agent 醒来后什么也不用做，只要再跑一次这个脚本重新上弦即可。等待结束就不再启动。
# 用法：scripts/dev/keepalive.sh [分钟，默认 55]
MINUTES="${1:-55}"
sleep $(( MINUTES * 60 ))
echo "keepalive: $(date '+%F %T') 已等待 ${MINUTES} 分钟，请重新上弦（若仍在等 agent）"

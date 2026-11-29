#!/usr/bin/env bash
# Jarvis bar widget data. Always prints one JSON line and exits 0:
# {"state","speaking","log":[{role,text,detail,ts}],"workers":[{name,status,cwd}],"up"}
S="$HOME/.cache/jarvis"
state="$(head -c 20 "$S/state" 2>/dev/null || echo idle)"
# a non-idle state untouched for 2 min is stale (crash, lost hook): show idle
[[ $state != idle && -n $(find "$S/state" -mmin +2 2>/dev/null) ]] && state=idle
speaking="$(curl -sf --max-time 0.3 http://127.0.0.1:7723/status | jq -c '.speaking and .prio' 2>/dev/null || echo false)"
log="$(tail -n 20 "$S/log.jsonl" 2>/dev/null | jq -cs '.' 2>/dev/null || echo '[]')"
agents="$(herdr agent list 2>/dev/null | jq -c '[.result.agents[]? | {name: (.name // ""), status: (.agent_status // "unknown"), cwd: (.cwd // "")}]' 2>/dev/null || echo '[]')"
jq -cn --arg state "$state" --argjson speaking "${speaking:-false}" --argjson log "${log:-[]}" --argjson agents "${agents:-[]}" \
  '{state: $state, speaking: $speaking, log: $log, up: ($agents | any(.name == "jarvis")), workers: [$agents[] | select(.name != "jarvis")]}' 2>/dev/null \
  || echo '{"state":"idle","speaking":false,"log":[],"workers":[],"up":false}'

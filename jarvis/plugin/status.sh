#!/usr/bin/env bash
# Jarvis bar widget data. Always prints one JSON line and exits 0:
# {"state","speaking","log":[{role,text,detail,ts}],"workers":[{machine,name,status,cwd}],"up","machines":[{machine,error}]}
# Remote (SSH herdr machine) agents come from a cache refreshed in the background, so SSH never blocks the bar.
S="$HOME/.cache/jarvis"
state="$(head -c 20 "$S/state" 2>/dev/null || echo idle)"
# a non-idle state untouched for 2 min is stale (crash, lost hook): show idle
[[ $state != idle && -n $(find "$S/state" -mmin +2 2>/dev/null) ]] && state=idle
speaking="$(curl -sf --max-time 0.3 http://127.0.0.1:7723/status | jq -c '.speaking and .prio' 2>/dev/null || echo false)"
status="$(jq -c 'select(.ts > (now - 300)) | {text, ts}' "$S/status.json" 2>/dev/null)"
[[ $state == idle ]] && status=""
log="$(tail -n 20 "$S/log.jsonl" 2>/dev/null | jq -cs '.' 2>/dev/null || echo '[]')"
agents="$(herdr agent list 2>/dev/null | jq -c '[.result.agents[]? | {name: (.name // ""), status: (.agent_status // "unknown"), cwd: (.cwd // "")}]' 2>/dev/null || echo '[]')"
# refresh remote cache if older than 15s (detached; remote-agents itself is single-instance)
age=$(( $(date +%s) - $(stat -c %Y "$S/remote.json" 2>/dev/null || echo 0) ))
(( age > 15 )) && touch "$S/remote.json" && setsid -f "$(dirname "$(readlink -f "$0")")/../remote-agents" >/dev/null 2>&1 </dev/null
remote="$(jq -c 'if type == "array" then . else [] end' "$S/remote.json" 2>/dev/null || echo '[]')"
jq -cn --arg state "$state" --argjson speaking "${speaking:-false}" --argjson log "${log:-[]}" --argjson status "${status:-null}" --argjson agents "${agents:-[]}" --argjson remote "${remote:-[]}" \
  '{state: $state, speaking: $speaking, status: $status, log: $log, up: ($agents | any(.name == "jarvis")),
    workers: ([$agents[] | select(.name != "jarvis") | . + {machine: ""}] + [$remote[] | select(has("name"))]),
    machines: [$remote[] | select(has("error"))]}' 2>/dev/null \
  || echo '{"state":"idle","speaking":false,"log":[],"workers":[],"up":false}'

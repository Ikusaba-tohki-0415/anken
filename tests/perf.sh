#!/bin/zsh
# tests/perf.sh [回数]  hook を何度も呼び、所要時間の中央値を出す。
set -u
zmodload zsh/datetime
cd "${0:a:h}/.."
runs=${1:-20}
limit=300
tmp=$(mktemp -d "${TMPDIR:-/tmp}/anken-perf.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

print -r -- "{\"root\": \"$tmp/Documents/案件\", \"desktop\": \"$tmp/Desktop\", \"settings\": \"$tmp/settings.json\", \"screenAccess\": true}" > $tmp/config.json
print -l '#!/bin/zsh' 'exit 0' > $tmp/exit0
chmod +x $tmp/exit0
start='{"session_id":"perf","hook_event_name":"SessionStart","source":"startup"}'
write="{\"session_id\":\"perf\",\"hook_event_name\":\"PreToolUse\",\"tool_name\":\"Write\",\"tool_input\":{\"file_path\":\"$tmp/a.md\",\"content\":\"x\"}}"
mkdir -p $tmp/Documents/案件/.anken-state/sessions $tmp/Documents/案件/ガイド/決定記録
print -r -- '{"anken":"ガイド"}' > $tmp/Documents/案件/.anken-state/sessions/perf-anken.json
for n in {1..9}; do : > $tmp/Documents/案件/ガイド/決定記録/000$n-題.md; done
record="{\"session_id\":\"perf-anken\",\"hook_event_name\":\"PreToolUse\",\"tool_name\":\"Write\",\"tool_input\":{\"file_path\":\"$tmp/Documents/案件/ガイド/決定記録/0010-題.md\",\"content\":\"x\"}}"
verb=$(jq -cn --arg c "\"$PWD/bin/anken\" resume \"ガイド\"" '{session_id: "perf-anken", hook_event_name: "PreToolUse", tool_name: "Bash", tool_input: {command: $c}}')

failed=0
measure() {
  local label=$1 input=$2 check=$3; shift 3
  local ts=() t0
  for i in {1..$runs}; do
    t0=$EPOCHREALTIME
    print -r -- $input | env -u CLAUDE_CODE_SESSION_ID ANKEN_CONFIG=$tmp/config.json "$@" > /dev/null
    ts+=$(printf %.0f $(( (EPOCHREALTIME - t0) * 1000 )))
  done
  ts=(${(n)ts})
  local median=$ts[$(( (runs + 1) / 2 ))]
  local verdict=
  if [[ $check == check ]]; then
    verdict=ok
    (( median > limit )) && { verdict="NG（${limit}ms 超え）"; failed=1 }
  fi
  printf '%-28s 中央値 %4dms  最小 %4dms  最大 %4dms  %s\n' $label $median $ts[1] $ts[-1] $verdict
  print "    $runs 回の値（小さい順, ms）: $ts"
}

measure '基準: exit 0' $write - $tmp/exit0
measure '基準: 何もしない osascript' $write - /usr/bin/osascript -l JavaScript -e 'function run(){}'
measure 'session-start' $start check bin/anken hook session-start
measure 'pre-tool-use' $write check bin/anken hook pre-tool-use
measure 'pre-tool-use 決定記録の作成' $record check bin/anken hook pre-tool-use
measure 'pre-tool-use 案件モードの Bash' $verb check bin/anken hook pre-tool-use
measure 'setup（上限 2000ms）' '' - env CLAUDE_CODE_SESSION_ID=perf bin/anken setup
(( failed == 0 ))

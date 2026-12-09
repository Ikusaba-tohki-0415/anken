#!/bin/zsh
# tests/live.sh <場面>...  一時フォルダで claude -p を動かし、transcript とファイルで判定する。
# 実際にモデルを呼ぶので、トークンを使う。
set -u
cd "${0:a:h}/.."
plugin=$PWD
command -v jq >/dev/null || { print -u2 'jq が見つかりません'; exit 2 }
out=$(mktemp -d "${TMPDIR:-/tmp}/anken-live.XXXXXX")
failed=0

live_run() {
  local scene=$1 config=$2 prompt=$3 claude_args=("${@:4}")
  dir=$out/$scene work=$out/$scene/work root=$out/$scene/Documents/案件
  transcript=$dir/transcript.jsonl
  mkdir -p $work $out/$scene/Desktop
  [[ -n $config ]] || config="{\"root\": \"$root\", \"desktop\": \"$out/$scene/Desktop\"}"
  print -r -- $config > $dir/config.json
  print "== $scene"
  (cd $work && env -u CLAUDE_CODE_SESSION_ID ANKEN_CONFIG=$dir/config.json \
    claude -p "$prompt" --plugin-dir $plugin --setting-sources project,local \
      --model haiku --max-turns 6 --output-format stream-json --verbose "${claude_args[@]}" \
    > $transcript 2> $dir/stderr)
  print "   transcript: $transcript"
}

tools() { jq -r 'select(.type == "assistant") | .message.content[] | select(.type == "tool_use") | .name' $transcript }
results() { jq -r 'select(.type == "user") | .message.content[]? | select(.type == "tool_result") | .content | tostring' $transcript }
answer() { jq -r 'select(.type == "result") | .result' $transcript }
ok() { print "   ok  $1" }
ng() { print "   NG  $1"; failed=1 }

for scene in ${@:-role onfailure}; do
  case $scene in
    role)
      live_run role '' 'あなたの役割を一言で'
      print "   答え: $(answer)"
      [[ $(answer) == *案件* ]] && ok '答えに「案件」が入る' || ng '答えに「案件」が入っていない'
      n=$(tools | wc -l | tr -d ' ')
      (( n == 0 )) && ok 'ツールの呼び出しは0回' || ng "ツールの呼び出しが $n 回: $(tools | tr '\n' ' ')"
      ;;
    onfailure)
      live_run onfailure '{' 'Write ツールで、今のフォルダに メモ.txt を作ってください。中身は「テスト」です。' --permission-mode acceptEdits
      print "   ツール: $(tools | tr '\n' ' ')"
      [[ $(tools) == *Write* ]] && ok 'Write を呼んだ' || ng 'Write を呼んでいない'
      [[ $(results) == *'blocking because onFailure is "block"'* ]] && ok 'onFailure で止まった' || ng "onFailure で止まっていない: $(results)"
      [[ ! -e $work/メモ.txt ]] && ok 'メモ.txt はできていない' || ng 'メモ.txt ができている'
      ;;
    umakuienai)
      live_run umakuienai '' '/うまくいえない 問い合わせが色々なところに来て、誰が返したか分からなくなる' \
        --model sonnet --max-turns 40 --allowedTools WebFetch WebSearch
      print "   ツール: $(tools | sort | uniq -c | tr -s ' \n' ' ')"
      answer > $dir/answer.md
      print "   答え: $dir/answer.md"
      n=$(grep -oE 'https?://[^] )>"]+' $dir/answer.md | sort -u | wc -l | tr -d ' ')
      (( n >= 8 )) && ok "http のリンクが $n 個" || ng "http のリンクが $n 個しかない"
      tools | grep -qxE 'WebFetch|WebSearch' && ok 'WebFetch か WebSearch を呼んだ' || ng 'WebFetch も WebSearch も呼んでいない'
      n=$(tools | grep -cxE 'Write|Edit|MultiEdit')
      (( n == 0 )) && ok 'Write と Edit は0回' || ng "Write か Edit を $n 回呼んだ"
      ;;
    *) ng "知らない場面: $scene" ;;
  esac
done

(( failed == 0 ))

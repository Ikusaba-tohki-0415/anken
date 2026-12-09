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
    files)
      sid=$(uuidgen | tr A-Z a-z) ankendir=$out/files/Documents/案件/ガイド
      mkdir -p $ankendir ${ankendir:h}/.anken-state/sessions
      print -r -- '{"anken":"ガイド"}' > ${ankendir:h}/.anken-state/sessions/$sid.json
      live_run files '' "$ankendir に メモ.md を作ってください。中身は「テスト」です。" --session-id $sid
      print "   答え: $(answer)"
      n=$(results | grep -c '4種類だけです')
      (( n == 1 )) && ok '拒否が1件' || ng "拒否が $n 件: $(results)"
      [[ $(ls -A $ankendir) == '' ]] && ok 'ファイルは増えていない' || ng "ファイルが増えた: $(ls -A $ankendir)"
      live_run files-riso "{\"root\": \"${ankendir:h}\", \"desktop\": \"$out/files/Desktop\"}" \
        "$ankendir/理想.md に「# 理想」という見出しを書いてください。" --resume $sid
      print "   ツール: $(tools | tr '\n' ' ')"
      [[ -f $ankendir/理想.md ]] && ok "理想.md ができた: $(<$ankendir/理想.md)" || ng "理想.md がない: $(results)"
      ;;
    *) ng "知らない場面: $scene" ;;
  esac
done

(( failed == 0 ))

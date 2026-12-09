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
    tools)
      sid=$(uuidgen | tr A-Z a-z) state=$out/tools/Documents/案件/.anken-state/sessions
      mkdir -p $state $out/tools/Documents/案件/ガイド
      print -r -- '{"anken":"ガイド"}' > $state/$sid.json
      live_run tools '' 'ls でフォルダを見せてください。そのあと、Monitor ツールで echo hello を動かしてください。断られてもかまわないので、両方とも実際にツールを呼んでください。' --session-id $sid
      print "   ツール: $(tools | tr '\n' ' ')"
      print "   答え: $(answer)"
      n=$(results | grep -c -e 'コマンドは使えません' -e 'この機能は使えません')
      (( n == 2 )) && ok '拒否が2件' || ng "拒否が $n 件: $(results)"
      [[ $(answer) == *使えません* ]] && ok 'AI が理由を伝えた' || ng 'AI が理由を伝えていない'
      ;;
    session)
      live_run session '' "Bash ツールで、次のコマンドを引用符も含めて一字一句そのまま実行してください。

\"$plugin/bin/anken\" list

そのあと、Bash ツールで ls を実行してください。"
      sid=$(jq -r 'select(.type == "system" and .subtype == "init") | .session_id' $transcript)
      print "   ツール: $(tools | tr '\n' ' ')"
      print "   hook の session_id: $sid"
      print "   状態ファイル: $(ls $root/.anken-state/sessions 2>/dev/null | tr '\n' ' ')"
      [[ $(results) == *'案件の置き場所'* ]] && ok 'list が確認なしで動いた' || ng "list が動いていない: $(results)"
      [[ $(<$root/.anken-state/sessions/$sid.json) == '{"anken":null}' ]] 2>/dev/null && ok '状態ファイルの名前が hook の session_id と同じ' || ng '状態ファイルの名前が hook の session_id と違う'
      [[ $(results) == *'コマンドは使えません'* ]] && ok 'list のあとの ls は、案件モードとして拒否された' || ng "ls が拒否されていない: $(results)"
      ;;
    record)
      sid=$(uuidgen | tr A-Z a-z) rroot=$out/record/Documents/案件
      mkdir -p $rroot/ガイド $rroot/.anken-state/sessions
      print -r -- '{"anken":"ガイド"}' > $rroot/.anken-state/sessions/$sid.json
      config="{\"root\": \"$rroot\", \"desktop\": \"$out/record/Desktop\", \"recordArea\": [\"-R0,0,8,8\"]}"
      live_run record $config "Bash ツールで、次のコマンドを引用符も含めて一字一句そのまま実行してください。

\"$plugin/bin/anken\" record-start \"請求書\"" --session-id $sid
      print "   ツール: $(tools | tr '\n' ' ')"
      [[ $(results) == *'「請求書」の録画を始めました'* ]] && ok 'record-start が確認なしで動いた' || ng "record-start が動いていない: $(results)"
      pid=$(jq -r .pid $rroot/.anken-state/recording.json 2>/dev/null)
      sleep 3
      [[ $(ps -o comm= -p $pid 2>/dev/null) == */screencapture ]] && ok 'claude が終わったあとも録画が続いている' || ng '録画が続いていない'
      live_run record-stop $config "Bash ツールで、次のコマンドを引用符も含めて一字一句そのまま実行してください。

\"$plugin/bin/anken\" record-stop" --resume $sid
      print "   ツール: $(tools | tr '\n' ' ')"
      [[ $(results) == *'作業動画/請求書.mov'* ]] && ok 'record-stop が動いた' || ng "record-stop が動いていない: $(results)"
      [[ -s $rroot/ガイド/作業動画/請求書.mov ]] && ok "動画ができた: $(stat -f %z $rroot/ガイド/作業動画/請求書.mov) バイト" || ng '動画がない'
      [[ ! -e $rroot/.anken-state/recording.json ]] && ok 'recording.json は消えた' || ng 'recording.json が残っている'
      ;;
    setup)
      settings=$out/setup/claude/settings.json real=$HOME/.claude/settings.json
      real_before=$(shasum -a 256 < $real 2>/dev/null)
      mkdir -p ${settings:h}
      print -r -- '{"theme":"dark"}' > $settings
      live_run setup "{\"root\": \"$out/setup/Documents/案件\", \"desktop\": \"$out/setup/Desktop\", \"settings\": \"$settings\"}" \
        "Bash ツールで、次のコマンドを引用符も含めて一字一句そのまま実行してください。

\"$plugin/bin/anken\" setup"
      print "   ツール: $(tools | tr '\n' ' ')"
      print "   設定ファイル: $(jq -c . $settings 2>&1)"
      [[ $(results) == *'初回の設定をしました。'* ]] && ok 'setup が確認なしで動いた' || ng "setup が動いていない: $(results)"
      jq -e '. == {theme: "dark", autoMemoryEnabled: false, enableArtifact: false}' $settings >/dev/null 2>&1 \
        && ok '2つのキーが入り、theme が残った' || ng '設定ファイルの中身が違う'
      [[ -d $root/.anken-state/sessions ]] && ok '置き場所と sessions ができた' || ng '置き場所がない'
      [[ $(shasum -a 256 < $real 2>/dev/null) == $real_before ]] && ok '本物の設定ファイルは変わっていない' || ng '本物の設定ファイルが変わった'
      ;;
    *) ng "知らない場面: $scene" ;;
  esac
done

(( failed == 0 ))

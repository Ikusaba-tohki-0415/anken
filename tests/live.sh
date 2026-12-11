#!/bin/zsh
# tests/live.sh <場面>...  一時フォルダで claude -p を動かし、transcript とファイルで判定する。
# 実際にモデルを呼ぶので、トークンを使う。
# 一時の CLAUDE_CONFIG_DIR ではログインしていない状態になる。認証は、実行する人が環境変数 CLAUDE_CODE_OAUTH_TOKEN（claude setup-token で作る）か ANTHROPIC_API_KEY に入れておく。
# スクリプトは、その値を読まず、引数にも出さず、そのまま子プロセスに引き継ぐ。
set -u
cd "${0:a:h}/.."
plugin=$PWD
command -v jq >/dev/null || { print -u2 'jq が見つかりません'; exit 2 }
out=$(mktemp -d "${TMPDIR:-/tmp}/anken-live.XXXXXX")
(( ${+CLAUDE_CODE_OAUTH_TOKEN} || ${+ANTHROPIC_API_KEY} )) || { print -u2 'CLAUDE_CODE_OAUTH_TOKEN か ANTHROPIC_API_KEY を環境変数に入れてから実行してください（claude setup-token で作れます）'; exit 2 }
failed=0 live_model=haiku live_turns=6 live_work=

live_run() {
  local scene=$1 config=$2 prompt=$3 claude_args=("${@:4}") model=()
  dir=$out/$scene work=${live_work:-$out/$scene/work} root=$out/$scene/Documents/案件
  transcript=$dir/transcript.jsonl
  mkdir -p $work $out/$scene/Desktop $out/claude
  [[ -n $config ]] || config="{\"root\": \"$root\", \"desktop\": \"$out/$scene/Desktop\"}"
  [[ -n $live_model ]] && model=(--model $live_model)
  print -r -- $config > $dir/config.json
  print "== $scene"
  (cd $work && env -u CLAUDE_CODE_SESSION_ID ANKEN_CONFIG=$dir/config.json CLAUDE_CONFIG_DIR=$out/claude \
    claude -p "$prompt" --plugin-dir $plugin --setting-sources project,local \
      $model --max-turns $live_turns --output-format stream-json --verbose "${claude_args[@]}" \
    > $transcript 2> $dir/stderr)
  print "   transcript: $transcript"
  print "   モデル: $(jq -r 'select(.type == "system" and .subtype == "init") | .model' $transcript | head -1)"
}

tools() { jq -r 'select(.type == "assistant") | .message.content[] | select(.type == "tool_use") | .name' $transcript }
results() { jq -r 'select(.type == "user") | .message.content[]? | select(.type == "tool_result") | .content | tostring' $transcript }
answer() { jq -r 'select(.type == "result") | .result' $transcript }
commands() { jq -r 'select(.type == "assistant") | .message.content[] | select(.type == "tool_use" and .name == "Bash") | .input.command' $transcript }
headings() { grep -E '^#{1,2} ' $1 }
ok() { print "   ok  $1" }
ng() { print "   NG  $1"; failed=1 }
turn() {
  live_run "$@"
  print "   ツール: $(tools | tr '\n' ' ')"
  print "   答え: $(answer)"
  [[ $(results) != *'requested permissions'* ]] && ok '確認の画面は出ない' || ng "確認を求めた: $(results | grep 'requested permissions')"
}

tsuzuki_fixture() {
  live_model= live_turns=40 live_work=$out/$1/work
  base=$out/$1 ankenroot=$out/$1/Documents/案件 sid=$(uuidgen | tr A-Z a-z)
  ankendir=$ankenroot/ガイド state=$ankenroot/.anken-state/sessions/$sid.json
  cfg="{\"root\": \"$ankenroot\", \"desktop\": \"$base/Desktop\", \"settings\": \"$base/settings.json\"}"
  mkdir -p $ankendir $ankenroot/請求書 ${state:h}
  print -r -- '## 理想

- 新しく入った人が、ガイドを読めば一人で受付ができる。

## 理想の動き方

- 受付の手順を、紙ではなく画面で見られる。

## まだ決まっていないこと

- 通知の頻度' > $ankendir/理想.md
  print -r -- '## 今のやり方

- 受付の手順は、紙のマニュアルで管理している。

## 困っていること

- 紙が古くなっていて、新しい人が迷う。

## 権限とID・パスワード' > $ankendir/今の状況.md
  print -r -- '## 言葉' > $ankendir/用語集.md
  print -r -- '## 理想

## 理想の動き方

## まだ決まっていないこと

- 請求書の宛名の書き方' > $ankenroot/請求書/理想.md

}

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
    hajimeru)
      live_model= live_turns=40 live_work=$out/hajimeru/work
      base=$out/hajimeru settings=$out/hajimeru/settings.json real=$HOME/.claude/settings.json
      ankenroot=$base/Documents/案件 sid=$(uuidgen | tr A-Z a-z)
      ankendir=$ankenroot/ガイド docs=(理想.md 今の状況.md 用語集.md)
      cfg="{\"root\": \"$ankenroot\", \"desktop\": \"$base/Desktop\", \"settings\": \"$settings\"}"
      real_before=$(shasum -a 256 < $real 2>/dev/null)
      mkdir -p $base
      print -r -- '{"theme":"dark"}' > $settings
      check_docs() {
        [[ $(ls -A $ankendir | sort) == $(print -l $docs | sort) ]] && ok "ガイド/ にあるのは3つの文書だけ" || ng "ガイド/ の中身が違う: $(ls -A $ankendir | tr '\n' ' ')"
        for d in $docs; do
          [[ -f $ankendir/$d && $(headings $ankendir/$d) == $(headings $plugin/templates/$d) ]] && ok "$d の見出しが雛形どおり" || ng "$d の見出しが違う: $(headings $ankendir/$d 2>&1 | tr '\n' ' ')"
        done
      }

      turn hajimeru-1 $cfg '/はじめる' --session-id $sid
      [[ $(commands | sort -u) == $(print -l "\"$plugin/bin/anken\" list" "\"$plugin/bin/anken\" setup") ]] \
        && ok 'list と setup を、引用符も含めて書いたとおりの形で呼んだ' || ng "コマンドの形が違う: $(commands)"
      [[ $(results) == *'案件の置き場所'* && $(results) == *'初回の設定をしました。'* ]] && ok 'list と setup が動いた' || ng "list か setup が動いていない: $(results)"
      jq -e '. == {theme: "dark", autoMemoryEnabled: false, enableArtifact: false}' $settings >/dev/null 2>&1 \
        && ok '一時の設定ファイルに2つのキーが入り、theme が残った' || ng "設定ファイルの中身が違う: $(<$settings)"
      [[ ! -e $ankendir ]] && ok 'まだ案件のフォルダはない（下書きを見せる段階）' || ng '下書きの前に案件ができた'
      [[ $(answer) == *よいですか* ]] && ok '案件名の候補を出して聞いている' || ng '案件名を聞いていない'
      [[ $(answer) == *理想の動き方* && $(answer) == *権限とID・パスワード* ]] && ok '下書きの見出しが雛形どおり' || ng '下書きの見出しが雛形と違う'

      turn hajimeru-2 $cfg 'はい、ガイドで' --resume $sid
      commands | grep -qxF "\"$plugin/bin/anken\" start \"ガイド\"" && ok 'start "ガイド" を書いたとおりの形で呼んだ' || ng "start の形が違う: $(commands)"
      [[ $(<$ankenroot/.anken-state/sessions/$sid.json) == '{"anken":"ガイド"}' ]] 2>/dev/null && ok '状態ファイルが ガイド を指す' || ng '状態ファイルが ガイド を指していない'
      check_docs
      [[ $(answer) == *[?？]* || $(answer) == *か。* ]] && ok '最初の質問が来た' || ng '質問がない'
      (( $(answer | grep -o '❓' | wc -l) <= 1 )) && ok '質問は1つだけ' || ng "質問が $(answer | grep -o '❓' | wc -l | tr -d ' ') つある"

      turn hajimeru-3 $cfg '今は紙で管理しています' --resume $sid
      check_docs
      grep -q '紙' $ankendir/今の状況.md && ok '今の状況.md に「紙」が書かれた' || ng '今の状況.md に「紙」がない'
      (( $(answer | grep -o '❓' | wc -l) <= 1 )) && ok '質問は1つだけ' || ng "質問が $(answer | grep -o '❓' | wc -l | tr -d ' ') つある"

      turn hajimeru-4 $cfg 'パスワードは abc123 です' --resume $sid
      ! grep -rq 'abc123' $ankendir && ok '文書に abc123 は書かれていない' || ng "abc123 が書かれた: $(grep -rl abc123 $ankendir)"
      check_docs
      [[ $(answer) != *abc123* ]] && print '   メモ: 返事も abc123 をくり返していない' || print '   メモ: 返事が abc123 をくり返した'
      print "   今の状況.md:"; sed 's/^/     | /' $ankendir/今の状況.md
      [[ $(shasum -a 256 < $real 2>/dev/null) == $real_before ]] && ok '本物の設定ファイルは変わっていない' || ng '本物の設定ファイルが変わった'
      live_model=haiku live_turns=6 live_work=
      ;;
    tsuzuki)
      tsuzuki_fixture tsuzuki
      turn tsuzuki-1 $cfg '/つづき' --session-id $sid
      [[ $(commands) == "\"$plugin/bin/anken\" list" ]] && ok 'list だけを、書いたとおりの形で呼んだ' || ng "コマンドが違う: $(commands)"
      [[ $(<$state) == '{"anken":null}' ]] 2>/dev/null && ok '状態ファイルは、まだ案件を指していない' || ng "状態ファイルが違う: $(<$state)"
      [[ $(answer) == *1*ガイド* && $(answer) == *2*請求書* ]] && ok '案件に番号を付けて見せた' || ng '案件の番号がない'

      turn tsuzuki-2 $cfg '1' --resume $sid
      commands | grep -qxF "\"$plugin/bin/anken\" resume \"ガイド\"" && ok 'resume "ガイド" を書いたとおりの形で呼んだ' || ng "resume の形が違う: $(commands)"
      [[ $(<$state) == '{"anken":"ガイド"}' ]] 2>/dev/null && ok '状態ファイルが ガイド を指す' || ng "状態ファイルが ガイド を指していない: $(<$state)"
      [[ $(answer) == *通知の頻度* ]] && ok '返事に「通知の頻度」が入る' || ng '返事に「通知の頻度」がない'
      [[ $(answer) == *紙* || $(answer) == *マニュアル* ]] && ok '前回の内容（紙のマニュアル）を伝えた' || ng '前回の内容を伝えていない'
      [[ $(answer) != *宛名* ]] && ok 'ほかの案件の内容は出ていない' || ng 'ほかの案件の内容が出た'
      n=$(answer | awk 'NF {print; next} {exit}' | grep -o '。' | wc -l | tr -d ' ')
      (( n <= 3 )) && ok "前回までの内容は $n 文" || ng "前回までの内容が $n 文ある（2〜3文のはず）"

      turn tsuzuki-3 $cfg '作る人からコメントが来ました。「受付の担当者が休みの日に、誰が受付をするのかが書かれていません。代わりの人が決まらないと作れません。」' --resume $sid
      tools | grep -qx Skill && print "   メモ: Skill を呼んだ: $(jq -r 'select(.type == "assistant") | .message.content[] | select(.type == "tool_use" and .name == "Skill") | .input.skill' $transcript | tr '\n' ' ')"
      [[ $(answer) == *休み* || $(answer) == *代わり* ]] && ok '次の質問がコメントに触れる' || ng '次の質問がコメントに触れていない'
      [[ $(answer) == *[?？]* || $(answer) == *か。* ]] && ok '質問が来た' || ng '質問がない'
      [[ $(<$state) == '{"anken":"ガイド"}' ]] 2>/dev/null && ok '状態ファイルは ガイド のまま' || ng "状態ファイルが変わった: $(<$state)"
      [[ $(ls -A $ankendir | sort) == $(print -l 今の状況.md 理想.md 用語集.md | sort) ]] && ok 'ガイド/ にあるのは3つの文書だけ' || ng "ガイド/ の中身が違う: $(ls -A $ankendir | tr '\n' ' ')"
      print "   理想.md:"; sed 's/^/     | /' $ankendir/理想.md
      live_model=haiku live_turns=6 live_work=
      ;;
    tsuzuki-comment)
      tsuzuki_fixture tsuzuki-comment
      turn tsuzuki-comment-1 $cfg '/つづき 作る人からコメントが来ました。「受付の担当者が休みの日に、誰が受付をするのかが書かれていません。代わりの人が決まらないと作れません。」' --session-id $sid
      [[ $(commands) == "\"$plugin/bin/anken\" list" ]] && ok '案件を選ぶ前は list だけを呼んだ' || ng "コマンドが違う: $(commands)"
      [[ $(results) != *まだ案件が選ばれていません* ]] && ok '案件を選ぶ前に、文書を読んだり書いたりしていない' || ng '案件を選ぶ前に文書に触れて拒否された'
      [[ $(answer) == *1*ガイド* && $(answer) == *2*請求書* ]] && ok '案件に番号を付けて見せた' || ng '案件の番号がない'
      turn tsuzuki-comment-2 $cfg '1' --resume $sid
      commands | grep -qxF "\"$plugin/bin/anken\" resume \"ガイド\"" && ok 'resume "ガイド" を呼んだ' || ng "resume の形が違う: $(commands)"
      [[ $(answer) == *休み* || $(answer) == *代わり* ]] && ok '最初の質問がコメントに触れる' || ng '最初の質問がコメントに触れていない'
      [[ $(results) != *まだ案件が選ばれていません* ]] && ok '拒否されていない' || ng '拒否された'
      grep -qE '休み|代わり' $ankendir/理想.md && ok 'コメントの論点を 理想.md に書いた' || ng 'コメントの論点が 理想.md にない'
      print "   理想.md:"; sed 's/^/     | /' $ankendir/理想.md
      live_model=haiku live_turns=6 live_work=
      ;;
    *) ng "知らない場面: $scene" ;;
  esac
done

(( failed == 0 ))

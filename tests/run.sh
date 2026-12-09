#!/bin/zsh
# tests/run.sh [名前の一部]  tests/cases.json の行を1つずつ bin/anken に流して比べる。
#
# 1行の形（name 以外は省略できる）:
#   name     表示する名前
#   args     bin/anken に渡す引数。既定は ["hook", "pre-tool-use"]
#   input    標準入力。オブジェクトなら JSON にして渡し、文字列ならそのまま渡す
#   config   ANKEN_CONFIG の中身。オブジェクトなら既定（root={root}, desktop={tmp}/Desktop, screenAccess=true）に重ね、文字列ならそのまま書く
#   env      足す環境変数。CLAUDE_CODE_SESSION_ID は、ここに書いたときだけ入る。CLAUDE_CONFIG_DIR は既定で {tmp}/claude
#   files    先に作るファイル。{"パス": "中身"}。パスが / で終わればフォルダを作る。{tmp} の中だけに作れる
#   links    先に作るシンボリックリンク。{"パス": "リンク先"}。{tmp} の中だけに作れる
#   expect   exit（既定 0）, decision（allow / deny / pass のどれか。pass は何も出力しないこと）,
#            reason, context, stdout, stderr（どれも部分一致）,
#            contextFile（そのファイルの全文が additionalContext に入っている）,
#            after（{"パス": 中身}。null はないこと、/ で終わるパスはフォルダがあること、文字列は全文一致、オブジェクトは JSON として一致）
#
# 文字列とキーの中の {tmp} {root} {plugin} {home} は、行ごとの一時フォルダなどに置き換わる。
set -u
cd "${0:a:h}/.."
plugin=$PWD
command -v jq >/dev/null || { print -u2 'jq が見つかりません'; exit 2 }

base=$(mktemp -d "${TMPDIR:-/tmp}/anken-test.XXXXXX")
trap 'rm -rf "$base"' EXIT
filter=${1:-}
pass=0 fail=0

for i in {0..$(( $(jq length tests/cases.json) - 1 ))}; do
  tmp=$base/$i root=$base/$i/Documents/案件
  mkdir -p $tmp/Desktop
  c=$(jq -c --arg tmp $tmp --arg root $root --arg plugin $plugin --arg home $HOME '
    def fill: gsub("\\{tmp\\}"; $tmp) | gsub("\\{root\\}"; $root) | gsub("\\{plugin\\}"; $plugin) | gsub("\\{home\\}"; $home);
    .['$i'] | walk(if type == "object" then with_entries(.key |= fill) elif type == "string" then fill else . end)' tests/cases.json)
  name=$(jq -r .name <<<$c)
  [[ -n $filter && $name != *$filter* ]] && continue
  errors=()

  for p in ${(f)"$(jq -r '.files // {} | keys[]' <<<$c)"}; do
    [[ $p == $tmp/* ]] || { errors+=("files: $tmp の外には作れません: $p"); continue }
    if [[ $p == */ ]]; then mkdir -p $p
    else mkdir -p ${p:h}; jq -j --arg p $p '.files[$p]' <<<$c > $p
    fi
  done

  for p in ${(f)"$(jq -r '.links // {} | keys[]' <<<$c)"}; do
    [[ $p == $tmp/* ]] || { errors+=("links: $tmp の外には作れません: $p"); continue }
    mkdir -p ${p:h}; ln -s "$(jq -r --arg p $p '.links[$p]' <<<$c)" $p
  done

  if [[ $(jq -r '.config | type' <<<$c) == string ]]; then
    jq -j .config <<<$c > $tmp/config.json
  else
    jq --arg root $root --arg tmp $tmp '{root: $root, desktop: ($tmp + "/Desktop"), screenAccess: true} + (.config // {})' <<<$c > $tmp/config.json
  fi

  cmd=(env -u CLAUDE_CODE_SESSION_ID -u CLAUDE_PLUGIN_ROOT ANKEN_CONFIG=$tmp/config.json CLAUDE_CONFIG_DIR=$tmp/claude
       ${(f)"$(jq -r '.env // {} | to_entries[] | "\(.key)=\(.value)"' <<<$c)"}
       $plugin/bin/anken ${(f)"$(jq -r '(.args // ["hook", "pre-tool-use"])[]' <<<$c)"})
  case $(jq -r '.input | type' <<<$c) in
    string) jq -j .input <<<$c > $tmp/stdin ;;
    object) jq -c .input <<<$c > $tmp/stdin ;;
    *) : > $tmp/stdin ;;
  esac
  out=$("${cmd[@]}" < $tmp/stdin 2> $tmp/stderr)
  code=$?

  e=$(jq -c '.expect // {}' <<<$c)
  want=$(jq -r '.exit // 0' <<<$e)
  [[ $code == $want ]] || errors+=("exit: 期待 $want, 実際 $code: $(<$tmp/stderr)")

  if [[ $(jq 'has("decision")' <<<$e) == true ]]; then
    got=pass
    [[ -n $out ]] && got=$(jq -r '.hookSpecificOutput.permissionDecision // "pass"' <<<$out 2>/dev/null || print 'JSON でない出力')
    want=$(jq -r .decision <<<$e)
    [[ $got == $want ]] || errors+=("decision: 期待 $want, 実際 $got: $out")
  fi
  for key field in reason permissionDecisionReason context additionalContext; do
    [[ $(jq "has(\"$key\")" <<<$e) == true ]] || continue
    want=$(jq -r ".$key" <<<$e)
    got=$(jq -r ".hookSpecificOutput.$field // empty" <<<$out 2>/dev/null)
    [[ $got == *"$want"* ]] || errors+=("$key: 「$want」がありません: $got")
  done
  if [[ $(jq 'has("contextFile")' <<<$e) == true ]]; then
    want=$(<$(jq -r .contextFile <<<$e))
    got=$(jq -r '.hookSpecificOutput.additionalContext // empty' <<<$out 2>/dev/null)
    [[ -n $want && $got == *"$want"* ]] || errors+=("contextFile: 全文が入っていません: $got")
  fi
  for key got in stdout "$out" stderr "$(<$tmp/stderr)"; do
    [[ $(jq "has(\"$key\")" <<<$e) == true ]] || continue
    want=$(jq -r ".$key" <<<$e)
    [[ $got == *"$want"* ]] || errors+=("$key: 「$want」がありません: $got")
  done
  for p in ${(f)"$(jq -r '.after // {} | keys[]' <<<$e)"}; do
    kind=$(jq -r --arg p $p '.after[$p] | type' <<<$e)
    if [[ $kind == null ]]; then
      [[ ! -e $p ]] || errors+=("after: あってはいけません: $p")
    elif [[ $p == */ ]]; then
      [[ -d $p ]] || errors+=("after: フォルダがありません: $p")
    elif [[ ! -f $p ]]; then
      errors+=("after: ありません: $p")
    elif [[ $kind == string ]]; then
      [[ $(<$p) == $(jq -r --arg p $p '.after[$p]' <<<$e) ]] || errors+=("after: 中身が違います: $p: $(<$p)")
    else
      jq -e --argjson want "$(jq -c --arg p $p '.after[$p]' <<<$e)" '. == $want' $p >/dev/null 2>&1 || errors+=("after: 中身が違います: $p: $(<$p)")
    fi
  done

  if (( ${#errors} )); then
    (( fail++ )); print "NG  $name"; print -l -- "    "${^errors}
  else
    (( pass++ )); print "ok  $name"
  fi
done

print "\n$pass 件 ok, $fail 件 NG"
(( fail == 0 ))

#!/bin/zsh
# tests/skills.sh [upstream]  skills/ のスキルを調べる。
#
# - 依頼者が打つスキル（USER）は / メニューに出る。それ以外は user-invocable: false で隠れ、AI だけが使える。
# - 取り込んだファイル（tests/skills.sha256 の行）は、原典と同じ。比べるときは、変えた frontmatter の1行
#   （原典の disable-model-invocation: true と、足した user-invocable: false）を両方から除く。
# - upstream を付けると、GitHub から原典を取り直し、tests/skills.sha256 の値とも比べる（gh が要る）。
#
# tests/skills.sha256 の1行: <原典から変えた1行を除いた sha256> <写したファイル> <リポジトリ>@<コミット>:<原典のパス>
set -u
cd "${0:a:h}/.."
USER_SKILLS=(はじめる つづき うまくいえない 録画 引き継ぎ)
CHANGED=(-e 'disable-model-invocation: true' -e 'user-invocable: false')
pass=0 fail=0

ok() { (( pass++ )); print "ok  $1" }
ng() { (( fail++ )); print "NG  $1" }
front() { sed -n '2,/^---$/p' $1 }
body_sha() { grep -vx $CHANGED | shasum -a 256 | cut -d' ' -f1 }

for f in skills/*/SKILL.md; do
  name=$(front $f | sed -n 's/^name: //p')
  hidden=$(front $f | grep -cx 'user-invocable: false')
  if (( ${USER_SKILLS[(Ie)$name]} )); then
    (( hidden == 0 )) && ok "$name は / メニューに出る" || ng "$name は依頼者が打つのに、隠れている"
  else
    (( hidden == 1 )) && ok "$name は / メニューに出ない" || ng "$name に user-invocable: false がない"
  fi
done

while read -r sha copy source; do
  if [[ ! -f $copy ]]; then ng "$copy がない"; continue; fi
  [[ $(body_sha < $copy) == $sha ]] && ok "$copy は原典と同じ" || ng "$copy が原典と違う"
  if [[ $copy == */SKILL.md ]]; then
    front $copy | grep -qx 'disable-model-invocation: true' && ng "$copy は AI から使えない" || ok "$copy は AI から使える"
  fi
  if [[ ${1:-} == upstream ]]; then
    repo=${source%%@*} rest=${source#*@}
    got=$(gh api "repos/$repo/contents/${rest#*:}?ref=${rest%%:*}" -q .content | base64 -D | body_sha)
    [[ $got == $sha ]] && ok "$source の sha256 が表と同じ" || ng "$source の sha256 が表と違う: $got"
  fi
done < tests/skills.sha256

print "\n$pass 件 ok, $fail 件 NG"
(( fail == 0 ))

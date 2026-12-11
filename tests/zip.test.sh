#!/bin/zsh
# tests/zip.test.sh [perf]  一時フォルダの案件で bin/anken zip を動かし、できた zip の中身で判定する。
# perf を付けると、文書10個と 100MB の動画1本の案件で、zip を作る時間を測る（上限 10 秒）。
set -u
zmodload zsh/datetime
cd "${0:a:h}/.."
tmp=$(mktemp -d "${${TMPDIR:-/tmp}%/}/anken-zip.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
root=$tmp/Documents/案件 desk=$tmp/Desktop anken=$tmp/Documents/案件/ガイド sid=zip-test
failed=0

ok() { print "ok  $1" }
ng() { print "NG  $1"; failed=1 }
nfc() { iconv -f UTF-8-MAC -t UTF-8 }
nfd() { osascript -l JavaScript -e 'function run(a) { return a[0].normalize("NFD") }' $1 }
config() { print -r -- "{\"root\": \"$root\", \"desktop\": \"$desk\", \"reveal\": [\"/bin/zsh\", \"-c\", \"print -r -- \$1 > $tmp/revealed\", \"-\"]$1}" > $tmp/config.json }
state() { print -r -- "{\"anken\":$1}" > $root/.anken-state/sessions/$sid.json }
run_zip() { env -u CLAUDE_PLUGIN_ROOT ANKEN_CONFIG=$tmp/config.json CLAUDE_CODE_SESSION_ID=$sid bin/anken zip > $tmp/stdout 2> $tmp/stderr }
zips() { print -l $desk/*.zip(N:t) }
reset() { rm -rf $desk $root $tmp/revealed; mkdir -p $desk $anken $root/.anken-state/sessions; state '"ガイド"'; config '' }

if [[ ${1:-} == perf ]]; then
  reset
  mkdir -p $anken/決定記録 $anken/作業動画
  for f in 理想 今の状況 用語集 決定記録/000{1..7}-方針; do head -c 20000 /dev/urandom | base64 > $anken/$f.md; done
  dd if=/dev/urandom of=$anken/作業動画/請求書.mov bs=1m count=100 2> /dev/null
  print "案件: $(ls -R $anken | grep -c '\.md$') 個の文書と $(( $(stat -f %z $anken/作業動画/請求書.mov) / 1024 / 1024 ))MB の動画"
  ts=() base=()
  for i in {1..5}; do
    rm -f $desk/*.zip(N)
    t0=$EPOCHREALTIME; ditto -c -k --norsrc --noextattr --keepParent $anken $tmp/base.zip; base+=$(printf %.0f $(( (EPOCHREALTIME - t0) * 1000 ))); rm -f $tmp/base.zip
    t0=$EPOCHREALTIME; run_zip; ts+=$(printf %.0f $(( (EPOCHREALTIME - t0) * 1000 )))
  done
  ts=(${(n)ts}) base=(${(n)base})
  print "基準: ditto だけ   中央値 $base[3]ms  (5 回: $base)"
  print "bin/anken zip      中央値 $ts[3]ms  (5 回: $ts)  zip の大きさ $(( $(stat -f %z $desk/*.zip) / 1024 / 1024 ))MB"
  (( ts[3] <= 10000 )) && ok '10 秒以内' || ng '10 秒を超えた'
  exit $failed
fi

reset
mkdir -p $anken/作業動画 $anken/決定記録 $anken/.隠し
print -r -- '# 理想' > $anken/理想.md
print -r -- '方針' > "$anken/決定記録/$(nfd 0001-ガイドの方針.md)"
print -r -- 'movie' > $anken/作業動画/請求書.mov
print -r -- 'movie2' > "$anken/作業動画/$(nfd データ入力.mov)"
print -r -- 'x' > $anken/.DS_Store
print -r -- 'x' > $anken/作業動画/._請求書.mov
print -r -- 'x' > $anken/顧客一覧.xlsx
print -r -- 'x' > $anken/メモ.txt
print -r -- 'x' > $anken/.隠し/理想.md
print -r -- 'secret' > $tmp/secret.txt
ln -s $tmp/secret.txt $anken/用語集.md
want=(ガイド/理想.md ガイド/作業動画/データ入力.mov ガイド/作業動画/請求書.mov ガイド/決定記録/0001-ガイドの方針.md)
want=(${(o)want})

while (( $(strftime %S $EPOCHSECONDS) >= 55 )); do :; done
run_zip && ok 'zip が成功する' || ng "zip が失敗した: $(<$tmp/stderr)"
first=$(zips)
[[ $first == ガイド_<->-<->-<->_<->.zip ]] && ok "名前は <案件名>_<日付>_<時刻>.zip: $first" || ng "名前が違う: $first"
[[ $(nfc < $tmp/revealed) == $(print -r -- $desk/$first | nfc) ]] 2>/dev/null && ok 'Finder に表示する操作に zip のパスを渡した' || ng "表示の操作に渡したパスが違う: $(<$tmp/revealed 2>/dev/null)"
[[ $(<$tmp/stdout) == *'入れたファイル（4個）'* && $(<$tmp/stdout) != *分けて* ]] && ok '入れたファイルの数を出し、上限の案内は出ない' || ng "出力が違う: $(<$tmp/stdout)"

listed=(${(f)"$(unzip -Z1 $desk/$first | LC_ALL=C grep -v '/$')"})
(( ${#listed} == 4 )) && [[ ${(F)listed} != *(DS_Store|xlsx|txt|隠し)* ]] && ok "unzip -l で見えるファイルは許可された4つだけ" || ng "unzip -l: ${(F)listed}"
got=(${(f)"$(tar -tf $desk/$first | grep -v '/$' | nfc)"})
[[ ${(o)got} == $want ]] && ok "名前が文字化けせずに入っている: ${(o)got}" || ng "zip の中の名前が違う: ${(o)got}"
mkdir $tmp/x && ditto -x -k $desk/$first $tmp/x
got=(${(f)"$(cd $tmp/x && find * -type f | nfc)"})
[[ ${(o)got} == $want ]] && ok 'ditto -x -k で戻すと、同じ名前で出てくる' || ng "戻した名前が違う: ${(o)got}"
[[ $(<$tmp/x/ガイド/作業動画/データ入力.mov) == movie2 && $(<$tmp/x/ガイド/決定記録/0001-ガイドの方針.md) == 方針 ]] && ok '中身もそのまま' || ng '中身が違う'

run_zip
second=(${(f)"$(zips)"})
second=${second:#$first}
[[ $second == ${first%.zip}_2.zip ]] && ok "同じ分の2回目は _2 が付く: $second" || ng "2回目の名前が違う: $second"

config ', "zipLimitBytes": 100'
run_zip
[[ $(<$tmp/stdout) == *'上限の 1 KB を超えていて'*'分けて'* ]] && ok '上限を超えると、分けて送る案内が出る' || ng "案内が出ない: $(<$tmp/stdout)"

reset
print -r -- '# 理想' > $anken/理想.md
print -r -- '{}' > $root/.anken-state/recording.json
run_zip && ng '録画中なのに成功した' || ok '録画中は失敗する'
[[ $(<$tmp/stderr) == *先に録画を止めてください* ]] && ok "理由を出す: $(<$tmp/stderr)" || ng "理由が違う: $(<$tmp/stderr)"
[[ -z $(zips) && ! -e $tmp/revealed ]] && ok '録画中は zip を作らず、Finder も開かない' || ng "zip ができた: $(zips)"

reset
print -r -- 'x' > $anken/メモ.txt
run_zip && ng '渡せるファイルがないのに成功した' || ok '渡せるファイルがないと失敗する'
[[ $(<$tmp/stderr) == *まだ渡せるファイルがありません* ]] && ok "理由を出す: $(<$tmp/stderr)" || ng "理由が違う: $(<$tmp/stderr)"
[[ -z $(zips) ]] && ok 'そのときは zip を作らない' || ng "zip ができた: $(zips)"

reset
state null
run_zip && ng '案件を選んでいないのに成功した' || ok '案件を選んでいないと失敗する'
[[ $(<$tmp/stderr) == *まだ案件が選ばれていません* ]] && ok "理由を出す: $(<$tmp/stderr)" || ng "理由が違う: $(<$tmp/stderr)"

reset
state '"ガイド"'
print -r -- '# 理想' > $anken/理想.md
run_zip
[[ $(<$root/.anken-state/sessions/$sid.json) == '{"anken":"ガイド"}' ]] && ok '今の案件は変わらない' || ng "状態ファイルが変わった: $(<$root/.anken-state/sessions/$sid.json)"

reset
print -r -- '# 理想' > $anken/理想.md
for i in {1..5}; do
  rm -f $desk/*.zip(N)
  run_zip & a=$!; run_zip & b=$!; wait $a; ea=$?; wait $b; eb=$?
  (( ea == 0 && eb == 0 )) && [[ $(zips | wc -l | tr -d ' ') == 2 ]] || { ng "同時に2回作ると zip が2つにならない（$i 回目: $(zips | tr '\n' ' ')）"; break }
  (( i == 5 )) && ok '同時に2回作っても、zip は別の名前で2つできる（5回）'
done

reset
print -r -- '# 理想' > $anken/理想.md
print -r -- x > $desk/.anken-backup.zip
mkdir -p $desk/.anken-export.zip; print -r -- x > $desk/.anken-export.zip/backup.txt
sleep 0 & gone=$!; wait $gone
sleep 60 & alive=$!
stale=$desk/.anken-$gone-0123ABCD-0123-4567-89AB-0123456789AB.zip; print -r -- x > $stale
busy=$desk/.anken-$alive-0123ABCD-0123-4567-89AB-0123456789AB.zip; print -r -- x > $busy
other=$desk/.anken-1-0123ABCD-0123-4567-89AB-0123456789AB.zip; print -r -- x > $other
touch -t 202001010000 $desk/.anken-backup.zip $desk/.anken-export.zip/backup.txt $stale $busy $other
run_zip
kill $alive
[[ -f $desk/.anken-backup.zip && -f $desk/.anken-export.zip/backup.txt ]] && ok 'デスクトップのほかの .anken-*.zip は消さない' || ng 'デスクトップのほかのファイルを消した'
[[ ! -e $stale ]] && ok '作ったプロセスが終わっている作りかけの zip は消す' || ng '終わったプロセスの作りかけの zip が残っている'
[[ -e $busy ]] && ok '作ったプロセスが動いている作りかけの zip は、古くても消さない' || ng '作っている途中の zip を消した'
[[ -e $other ]] && ok 'シグナルを送る権限がないプロセスでも、動いていれば消さない' || ng '権限のないプロセスの作りかけの zip を消した'

exit $failed

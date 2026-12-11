#!/bin/zsh
# tests/record.test.sh [perf]  record-start と record-stop を、8ピクセルの範囲で実際に録画して確かめる。
# perf を付けると、メインの画面全体を1分録り、stop の時間と大きさを測る。動画は一時フォルダに置き、測ったらすぐ消す。
set -u
cd "${0:a:h}/.."
plugin=$PWD
command -v jq >/dev/null || { print -u2 'jq が見つかりません'; exit 2 }
base=$(mktemp -d "${TMPDIR:-/tmp}/anken-record.XXXXXX")
sleepers=()
cleanup() {
  for f in $base/*/root/.anken-state/recording.json(N); do kill -INT $(jq -r .pid $f) 2>/dev/null; kill $(jq -r .watchdogPid $f) 2>/dev/null; done
  kill $sleepers 2>/dev/null
  pkill -f "anken-watchdog .*$base/"
  rm -rf $base
}
trap cleanup EXIT
pass=0 fail=0

setup() {
  print "== $2"
  tmp=$base/$1 root=$base/$1/root state=$base/$1/root/.anken-state
  mkdir -p $root/ガイド $state/sessions
  print -r -- '{"anken":"ガイド"}' > $state/sessions/s1.json
  jq -n --arg root $root --argjson extra "${3:-{\}}" '{root: $root, recordArea: ["-R0,0,8,8"], screenAccess: true} + $extra' > $tmp/config.json
}
anken() { env -u CLAUDE_PLUGIN_ROOT ANKEN_CONFIG=$tmp/config.json CLAUDE_CODE_SESSION_ID=${sid:-s1} $plugin/bin/anken "$@" 2>&1 }
alive() { kill -0 $1 2>/dev/null }
recorders() { pgrep -f "^/usr/sbin/screencapture .*$state/recording-" | wc -l | tr -d ' ' }
videos() { print -r -- $(ls $root/ガイド/作業動画 2>/dev/null) }
leftovers() { ls $state | grep -vx -e sessions -e record.lock }
ok() { print -r "   ok  $1"; (( ++pass )) }
ng() { print -r "   NG  $1"; (( ++fail )) }
seconds() {
  osascript -l JavaScript -e 'function run(a) {
    $.NSBundle.bundleWithPath("/System/Library/Frameworks/AVFoundation.framework").load;
    const m = $.NSClassFromString("AVURLAsset").URLAssetWithURLOptions($.NSURL.fileURLWithPath(a[0]), $());
    if (!m.isPlayable || !m.tracksWithMediaType("vide").count) return 0;
    const h = /bytes = 0x([0-9a-f]{24})/.exec(m.valueForKey("duration").description.js)[1];
    const le = s => parseInt(s.match(/../g).reverse().join(""), 16);
    return (le(h.slice(0, 16)) / le(h.slice(16, 24))).toFixed(1);
  }' $1 2>/dev/null || print 0
}

if [[ ${1:-} == perf ]]; then
  zmodload zsh/datetime
  setup perf 'perf: メインの画面全体を1分録る' '{"recordArea": ["-D", "1"], "screenAccess": null}'
  out=$(anken record-start 画面全体) || { print "start が失敗: $out"; exit 1 }
  raw=$(jq -r .raw $state/recording.json)
  sleep 60
  (for i in {1..600}; do s=$(stat -f %z $raw 2>/dev/null) && print $s > $tmp/rawsize; [[ -s $tmp/rawsize && ! -e $raw ]] && break; sleep 0.05; done) &
  watcher=$!
  t0=$EPOCHREALTIME
  out=$(anken record-stop)
  took=$(( EPOCHREALTIME - t0 ))
  wait $watcher
  mov=$root/ガイド/作業動画/画面全体.mov
  size=$(stat -f %z $mov) len=$(seconds $mov)
  rm -rf $root/ガイド/作業動画
  printf '   stop から動画まで: %.1f 秒（上限 30 秒）\n' $took
  printf '   縮める前: %.1f MB\n' $(( $(<$tmp/rawsize) / 1e6 ))
  printf '   縮めたあと: %.1f MB（長さ %s 秒、上限 100 MB/分）\n' $(( size / 1e6 )) $len
  (( took <= 30 && size <= 100e6 * len / 60 )) && ok perf || ng perf
  exit $(( fail > 0 ))
fi

setup basic 'start、3秒、stop で、再生できる 請求書.mov ができる'
out=$(anken record-start 請求書)
[[ $out == *「請求書」の録画を始めました* ]] && ok "start: $out" || ng "start: $out"
sleep 3
out=$(anken record-stop)
[[ $out == *作業動画/請求書.mov ]] && ok "stop: $out" || ng "stop: $out"
len=$(seconds $root/ガイド/作業動画/請求書.mov)
(( len >= 2 )) && ok "再生でき、長さは $len 秒" || ng "再生できないか短い: $len 秒"
[[ -z $(leftovers) ]] && ok 'raw と recording.json が消えた' || ng "残っている: $(leftovers)"
[[ $(recorders) == 0 ]] && ok '録画のプロセスが残っていない' || ng "録画のプロセスが $(recorders) 個"
[[ $(<$state/sessions/s1.json) == '{"anken":"ガイド"}' ]] && ok 'セッションの状態ファイルは変わらない' || ng "状態ファイル: $(<$state/sessions/s1.json)"

print '== 同じ名前の2本目は 請求書_2.mov になる'
anken record-start 請求書 >/dev/null; sleep 2; anken record-stop >/dev/null
[[ $(videos) == '請求書.mov 請求書_2.mov' ]] && ok "動画: $(videos)" || ng "動画: $(videos)"
len=$(seconds $root/ガイド/作業動画/請求書_2.mov)
(( len >= 1 )) && ok "2本目も再生できる（$len 秒）" || ng "2本目が再生できない: $len"

print '== stop を2回呼んでも、動画は増えない'
out=$(anken record-stop); code=$?
[[ $code == 0 && $out == 録画はしていません。 ]] && ok "2回目の stop は成功で終わる: $out" || ng "2回目の stop: $code $out"
[[ $(videos) == '請求書.mov 請求書_2.mov' ]] && ok "動画: $(videos)" || ng "動画: $(videos)"

setup twice '録画中の2回目の start は、新しく録画を始めない'
anken record-start 請求書 >/dev/null
before=$(<$state/recording.json)
out=$(anken record-start 見積書); code=$?
[[ $code == 0 && $out == *「請求書」を録画中です* ]] && ok "2回目の start: $out" || ng "2回目の start: $code $out"
[[ $(<$state/recording.json) == $before ]] && ok 'recording.json は前のまま' || ng "recording.json が変わった: $(<$state/recording.json)"
[[ $(recorders) == 1 ]] && ok '録画のプロセスは1つ' || ng "録画のプロセスが $(recorders) 個"
anken record-stop >/dev/null
[[ $(videos) == 請求書.mov ]] && ok "動画: $(videos)" || ng "動画: $(videos)"

setup watchdog '見張り役の時間を5秒にすると、stop の前に録画が止まり、そのあとの stop で動画ができる' '{"recordLimitSec": 5}'
anken record-start 請求書 >/dev/null
pid=$(jq -r .pid $state/recording.json) wd=$(jq -r .watchdogPid $state/recording.json)
sleep 8
! alive $pid && ! alive $wd && ok '録画も見張り役も、stop の前に終わっている' || ng "まだ動いている: 録画 $(alive $pid && print 生) 見張り役 $(alive $wd && print 生)"
out=$(anken record-stop)
len=$(seconds $root/ガイド/作業動画/請求書.mov)
(( len >= 3 && len < 6.5 )) && ok "stop で動画ができ、長さは上限の5秒前後（$len 秒）" || ng "動画: $out $len 秒"

print '== 見張り役が止めたあとの start は、前の録画を動画にしてから新しく始める'
anken record-start 見積書 >/dev/null
sleep 7
out=$(anken record-start 発注書)
[[ $out == *作業動画/見積書.mov*「発注書」の録画を始めました* ]] && ok "前の録画を保存し、新しく始めた: ${out//$'\n'/ / }" || ng "start: $out"
anken record-stop >/dev/null
[[ $(videos) == '発注書.mov 見積書.mov 請求書.mov' ]] && ok "動画: $(videos)" || ng "動画: $(videos)"

setup reuse 'pid がほかのプロセスに変わっていたら、シグナルを送らずに raw から動画を作る'
anken record-start 請求書 >/dev/null
sleep 3
pid=$(jq -r .pid $state/recording.json)
kill -INT $pid; while alive $pid; do sleep 0.1; done
kill $(jq -r .watchdogPid $state/recording.json)
# スクリプトの & で起動した sleep は SIGINT を無視するので、SIGINT で終わるように戻したプロセスを使う。
osascript -l JavaScript -e 'ObjC.bindFunction("signal", ["void *", ["int", "void *"]]); $.signal(2, null); delay(60)' & s1=$!
sleep 60 & s2=$!
sleepers+=($s1 $s2)
sleep 1
jq --argjson a $s1 --argjson b $s2 '.pid = $a | .watchdogPid = $b' $state/recording.json > $tmp/r && mv $tmp/r $state/recording.json
out=$(anken record-stop)
[[ $out == *作業動画/請求書.mov ]] && ok "stop: $out" || ng "stop: $out"
alive $s1 && ok 'pid のプロセスは生きている' || ng 'pid のプロセスが止まった'
alive $s2 && ok 'watchdogPid の sleep も生きている' || ng 'watchdogPid の sleep が止まった'
len=$(seconds $root/ガイド/作業動画/請求書.mov)
(( len >= 2 )) && ok "raw から再生できる動画ができた（$len 秒）" || ng "動画が再生できない: $len"

setup other '別のセッションからでも、recording.json だけで止められる'
anken record-start 請求書 >/dev/null; sleep 2
out=$(sid=s2 anken record-stop)
[[ $out == *作業動画/請求書.mov ]] && ok "s2 の stop: $out" || ng "s2 の stop: $out"
[[ ! -e $state/sessions/s2.json ]] && ok 's2 の状態ファイルは作られない' || ng "s2 の状態ファイル: $(<$state/sessions/s2.json)"

setup readonly 'record.lock が読み取り専用でも、stop は録画を止めて保存する'
anken record-start 請求書 >/dev/null; sleep 2
chmod 444 $state/record.lock
out=$(anken record-stop)
[[ $out == *作業動画/請求書.mov ]] && ok "stop: $out" || ng "stop: $out"
[[ $(recorders) == 0 ]] && ok '録画のプロセスは残っていない' || ng "録画のプロセスが $(recorders) 個"
chmod 644 $state/record.lock

setup denied '許可の確認が false を返すと、start は失敗し、recording.json ができない' '{"screenAccess": false}'
out=$(anken record-start 請求書); code=$?
[[ $code == 1 && $out == *画面収録の許可がありません* ]] && ok "失敗: $out" || ng "start: $code $out"
[[ -z $(leftovers) && $(recorders) == 0 ]] && ok 'recording.json も録画のプロセスもない' || ng "残っている: $(leftovers) 録画 $(recorders)"

setup noanken '案件が選ばれていないと、start は失敗する'
print -r -- '{"anken":null}' > $state/sessions/s1.json
out=$(anken record-start 請求書); code=$?
[[ $code == 1 && $out == *まだ案件が選ばれていません* ]] && ok "失敗: $out" || ng "start: $code $out"
[[ -z $(leftovers) && $(recorders) == 0 ]] && ok 'recording.json も録画のプロセスもない' || ng "残っている: $(leftovers) 録画 $(recorders)"

setup dies 'screencapture がすぐ終わると、start は失敗し、何も残さない' '{"recordArea": ["-Rbogus"]}'
watchdogs=$(pgrep -f anken-watchdog)
out=$(anken record-start 請求書); code=$?
[[ $code == 1 && $out == *録画を始められませんでした* ]] && ok "失敗: $out" || ng "start: $code $out"
[[ -z $(leftovers) ]] && ok 'recording.json も raw もない' || ng "残っている: $(leftovers)"
[[ $(pgrep -f anken-watchdog) == $watchdogs ]] && ok "見張り役が残っていない" || ng "見張り役が増えた: $(pgrep -f anken-watchdog)"

setup names '作業名は validName で調べる'
out=$(anken record-start '../外'); code=$?
[[ $code == 1 && $out == *名前は1〜40文字* ]] && ok "失敗: $out" || ng "start: $code $out"
[[ $(recorders) == 0 ]] && ok '録画のプロセスがない' || ng "録画のプロセスが $(recorders) 個"

setup concurrent '2つのセッションから同時に stop しても、動画は1本でき、どちらも成功で終わる'
anken record-start 請求書 >/dev/null
sleep 2
sid=s1 anken record-stop > $tmp/o1 & p1=$!
sid=s2 anken record-stop > $tmp/o2 & p2=$!
wait $p1; c1=$?; wait $p2; c2=$?
(( c1 == 0 && c2 == 0 )) && ok "両方 exit 0: $(<$tmp/o1) / $(<$tmp/o2)" || ng "exit $c1 $c2: $(<$tmp/o1) / $(<$tmp/o2)"
[[ $(videos) == 請求書.mov ]] && ok "動画: $(videos)" || ng "動画: $(videos)"
[[ -z $(leftovers) && $(recorders) == 0 ]] && ok 'raw も recording.json もロックも残らない' || ng "残っている: $(leftovers) 録画 $(recorders)"

setup busy '保存している間に別のセッションが start しても、新しい録画は始めない'
print -r -- '{"anken":"ガイド"}' > $state/sessions/s2.json
anken record-start 請求書 >/dev/null
sleep 2
sid=s1 anken record-stop > $tmp/o1 & stop=$!
av=
for i in {1..400}; do av=$(pgrep -f "^/usr/bin/avconvert .*$state/recording-") && kill -STOP $av && break; av=; sleep 0.01; done
if [[ -n $av ]]; then
  out=$(sid=s2 anken record-start 次); code=$?
  (( code == 0 )) && [[ $out == *始めたり止めたり* ]] && ok "待つように返す: $out" || ng "start: $code $out"
  [[ $(recorders) == 0 ]] && ok '新しい録画のプロセスはない' || ng "録画のプロセスが $(recorders) 個"
  kill -CONT $av
else
  ng 'avconvert を止められなかった'
fi
wait $stop
[[ $(videos) == 請求書.mov ]] && ok "動画: $(videos)" || ng "動画: $(videos)"
[[ -z $(leftovers) && $(recorders) == 0 ]] && ok 'raw も recording.json もロックも残らない' || ng "残っている: $(leftovers) 録画 $(recorders)"

setup killed '動画にしている途中で stop が殺されても、もう一度 stop すると動画ができ、途中のファイルも残らない'
anken record-start 請求書 >/dev/null
raw=$(jq -r .raw $state/recording.json)
sleep 2
anken record-stop > $tmp/o1 & stop=$!
av=
for i in {1..400}; do av=$(pgrep -f "^/usr/bin/avconvert .*$state/recording-") && kill -STOP $av && break; av=; sleep 0.01; done
if [[ -n $av ]]; then
  kill -KILL $av $(ps -o ppid= -p $av)
  wait $stop
  : > ${raw%.mov}-1080.mov.sb-killed
  [[ -e $raw && -e $state/recording.json && -z $(videos) ]] && ok '殺されたあと、raw と recording.json が残り、動画はまだない' || ng "殺されたあと: $(leftovers) / $(videos)"
  out=$(anken record-stop)
  [[ $out == *作業動画/請求書.mov ]] && ok "もう一度の stop: $out" || ng "もう一度の stop: $out"
  len=$(seconds $root/ガイド/作業動画/請求書.mov)
  (( len >= 1 )) && ok "再生できる（$len 秒）" || ng "再生できない: $len"
  [[ -z $(leftovers) ]] && ok '途中のファイルも raw も recording.json も残らない' || ng "残っている: $(leftovers)"
else
  ng 'avconvert を止められなかった'
  wait $stop
fi

setup foreign 'recording.json の pid が別の録画を指していたら、その録画は止めない'
anken record-start 請求書 >/dev/null
sleep 1
/usr/sbin/screencapture -v -R0,0,8,8 -k -C -x $tmp/other.mov </dev/null >/dev/null 2>&1 & other=$!
sleep 1
jq --argjson p $other '.pid = $p' $state/recording.json > $tmp/r && mv $tmp/r $state/recording.json
anken record-stop >/dev/null
alive $other && ok '別の録画は動いたまま' || ng '別の録画が止まった'
kill -INT $other 2>/dev/null; wait $other 2>/dev/null
pkill -INT -f "^/usr/sbin/screencapture .*$state/recording-"

print '== hook は record-start に名前があり、record-stop に名前がない形だけを通す'
hook() {
  jq -cn --arg c "\"$plugin/bin/anken\" $1" '{session_id: "s1", tool_name: "Bash", tool_input: {command: $c}}' |
    env ANKEN_CONFIG=$tmp/config.json $plugin/bin/anken hook pre-tool-use | jq -r .hookSpecificOutput.permissionDecision
}
for form want in 'record-start "請求書"' allow 'record-stop' allow 'record-start' deny 'record-stop "請求書"' deny; do
  [[ $(hook $form) == $want ]] && ok "$want: $form" || ng "$want のはず: $form → $(hook $form)"
done

print "\n$pass 件 ok, $fail 件 NG"
(( fail == 0 ))

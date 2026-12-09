#!/bin/zsh -f
# tests/setup-race.sh [回数]: setup の途中で別のプロセスが settings.json を置き換えても、その変更が消えないことを確かめる。 a second writer replaces settings.json at a random moment during setup; count lost edits.
repo=${0:a:h:h} n=${1:-100}
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
mkdir -p $tmp/claude
print -r -- "{\"root\":\"$tmp/cases\",\"settings\":\"$tmp/claude/settings.json\"}" > $tmp/anken.json
lost=0
for i in {1..$n}; do
  rm -rf $tmp/cases; print -r -- '{"theme":"dark"}' > $tmp/claude/settings.json
  print -r -- '{"theme":"dark","permissions":{"deny":["Read(./.env)"]}}' > $tmp/claude/edit.json
  ANKEN_CONFIG=$tmp/anken.json CLAUDE_CONFIG_DIR=$tmp/claude CLAUDE_CODE_SESSION_ID=race $repo/bin/anken setup >/dev/null 2>&1 &
  p=$!
  sleep 0.0$(( RANDOM % 9 ))$(( RANDOM % 10 ))
  mv $tmp/claude/edit.json $tmp/claude/settings.json
  wait $p
  [[ $(<$tmp/claude/settings.json) == *permissions* ]] || lost=$((lost+1))
done
print "消えた変更: $lost / $n"
(( lost == 0 ))

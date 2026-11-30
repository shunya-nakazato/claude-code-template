#!/bin/bash
# bash-checker.sh に入力を流し、期待する判定（deny / ask / none）と比べる。すべて合えば 0、外れがあれば 1 で終わる。
# 取り込みのあとや、bash-checker.sh を直したあとに流す: bash .claude/hooks/bash-checker-test.sh
# 入力はこのファイルの中に置く（コマンド行に書くと、Claude Code のフックがそのコマンド自体に反応するため）。
# ルートはこのファイルの位置から求める。HOME は試しの間だけルートの 2 つ上にする（~ の形の入力を、
# リポジトリの置き場所に依らず作るため。bash-checker.sh の判定は HOME の値に依らない）

set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
checker="$root/.claude/hooks/bash-checker.sh"
sub="$root/.claude"
fake_home=$(dirname "$(dirname "$root")")
rel=${root#"$fake_home"/}      # ~ から見たルート（例: src/proj）
parent_rel=${rel%%/*}          # ~ から見たルートの上（例: src）
name=$(basename "$root")

# settings.json に書いた、bash-checker.sh を呼ぶコマンド（サブディレクトリからの呼び方を確かめる）
hook_cmd=$(jq -r '[.hooks.PreToolUse[]?.hooks[]?.command | select(test("bash-checker\\.sh"))][0] // empty' \
  "$root/.claude/settings.json" 2>/dev/null)

pass=0; fail=0; skip=0

# run_case <期待> <場所: root|sub> <呼び方: direct|settings> <コマンド>
run_case() {
  local expected="$1" where="$2" via="$3" cmd="$4" dir input out got mark
  case "$cmd" in
    *@ROOT@* | *@REL@* | *@NAME@* | *@PARENT@*)
      case "$root" in *[[:space:]]*) echo "SKIP ルートのパスに空白がある: $cmd"; skip=$((skip + 1)); return ;; esac ;;
  esac
  case "$cmd" in
    *'~'* | *HOME* | *@REL@* | *@PARENT@*)
      if [ "$fake_home" = / ]; then echo "SKIP ルートが浅く、~ の形を作れない: $cmd"; skip=$((skip + 1)); return; fi ;;
  esac
  cmd=${cmd//@ROOT@/$root}; cmd=${cmd//@REL@/$rel}; cmd=${cmd//@PARENT@/$parent_rel}; cmd=${cmd//@NAME@/$name}
  if [ "$where" = sub ]; then dir="$sub"; else dir="$root"; fi
  input=$(printf '%s' "$cmd" | jq -Rs '{tool_input: {command: .}}')
  if [ "$via" = settings ]; then
    if [ -z "$hook_cmd" ]; then
      echo "NG   settings.json に bash-checker.sh を呼ぶ PreToolUse がない: $cmd"; fail=$((fail + 1)); return
    fi
    out=$(cd "$dir" && printf '%s' "$input" | HOME="$fake_home" CLAUDE_PROJECT_DIR="$root" sh -c "$hook_cmd" 2>&1)
  else
    out=$(cd "$dir" && printf '%s' "$input" | HOME="$fake_home" CLAUDE_PROJECT_DIR="$root" bash "$checker" 2>&1)
  fi
  got=$(printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecision // "none"' 2>/dev/null) || got="出力が JSON でない"
  [ -n "$got" ] || got="出力が空"
  if [ "$got" = "$expected" ]; then mark=OK; pass=$((pass + 1)); else mark=NG; fail=$((fail + 1)); fi
  printf '%-4s %-4s %-4s %-8s %s\n' "$mark" "$expected" "$where" "$via" "$cmd"
  [ "$mark" = NG ] && printf '       got: %s\n' "$got"
  return 0
}

# 期待<TAB>場所<TAB>呼び方<TAB>コマンド。@ROOT@ @REL@ @PARENT@ @NAME@ は上で置き換える
while IFS=$'\t' read -r expected where via cmd; do
  case "$expected" in '' | '#'*) continue ;; esac
  run_case "$expected" "$where" "$via" "$cmd"
done <<'EOF'
# プロジェクトのルートを、別の書き方で丸ごと消す
deny	root	direct	rm -rf ~/@REL@
deny	root	direct	rm -rf ~/@REL@/
deny	root	direct	rm -rf "$HOME/@REL@"
deny	root	direct	rm -rf ${HOME}/@REL@
deny	root	direct	rm -rf @ROOT@/*
deny	root	direct	rm -rf ~/@REL@/*
deny	root	direct	rm -rf ../@NAME@
deny	root	direct	rm -rf *
deny	root	direct	rm -rf ./*
deny	root	direct	rm -rf "$PWD"
deny	sub	settings	rm -rf ../*
deny	root	direct	rm -rf @ROOT@
deny	root	direct	rm -rf ~/@PARENT@
# / ・ホーム・.git
deny	root	direct	rm -rf ~
deny	root	direct	rm -rf /
deny	root	direct	rm -rf /*
deny	root	direct	rm -rf ~/Documents
deny	sub	settings	echo rm -rf .git
# force push と reset --hard
deny	root	direct	git push --force origin main
ask	sub	settings	git reset --hard
# 通すもの
none	root	direct	cat /etc/hosts
none	root	direct	rm -rf build/tmp
none	root	direct	rm -rf @ROOT@/build/tmp
none	root	direct	rm -r .git
none	root	direct	git rm -rf --cached .git
none	root	direct	rm -rf /private/tmp/claude-test/x
none	root	direct	rm -f ~/.cache/x
none	root	direct	rm -rf "$D"
none	sub	settings	rm -rf *
none	sub	settings	ls
EOF

echo "OK $pass / NG $fail / SKIP $skip"
[ "$fail" -eq 0 ]

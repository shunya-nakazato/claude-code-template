#!/bin/bash
# 危険なコマンドを検出する補助ガード。パターン検査にすぎず、セキュリティ境界としては使えない。
# 結果は PreToolUse の permissionDecision で返す（deny: 止めて理由をモデルに返す / ask: ユーザーに確かめる）。
# 止めずに注意だけを伝える値はない（"warn" のような値は出力の検証で落ち、無視される）。
# コマンドは printf '%s' で渡す（echo は -e/-n/バックスラッシュを解釈し、検出が漏れうる）

COMMAND=$(jq -r '.tool_input.command // ""')

# PreToolUse の判定を出して終える
respond() {
  jq -nc --arg decision "$1" --arg reason "$2" \
    '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: $decision, permissionDecisionReason: $reason}}'
  exit 0
}

# ----- 1. 丸ごと消すと困る場所の強制削除 -----
# rm の引数を 1 つずつ取り出し、case で比べる（grep の実装の違いを受けない）。止めるのは、強制のフラグ
# （f を含む短いオプション・--force）があり、対象が次のどれかのとき。それより深いパスは通す
#   .git（どこにあっても）・. と ..・/ とその直下・ホーム（~ $HOME ${HOME} とその絶対パス）とその直下・
#   プロジェクトのルート（$CLAUDE_PROJECT_DIR）とその上
# 末尾の / と /* は同じ場所とみなす。引用符は外して見る。$HOME のほかの変数は、中身が分からないので通す

# 対象 1 つが、丸ごと消すと困る場所なら 0 を返す
dangerous_target() {
  local t="$1" rest home proj
  t=${t//\"/}
  t=${t//\'/}
  case "$t" in
    .git | .git/* | .git\* | */.git | */.git/* | */.git\*) return 0 ;;
    . | ./ | .. | ../ | */. | */./ | */.. | */../) return 0 ;;
  esac
  proj=${CLAUDE_PROJECT_DIR%/}
  if [ -n "$proj" ] && [ -n "$t" ]; then
    case "$proj/" in "${t%/}"/*) return 0 ;; esac   # プロジェクトのルートそのものか、その上
  fi
  home=${HOME%/}
  case "$t" in
    \~*)
      rest=${t#\~}
      case "$rest" in */*) rest=${rest#*/} ;; *) rest="" ;; esac ;;
    '$HOME' | '${HOME}') rest="" ;;
    '$HOME'/* | '${HOME}'/*) rest=${t#*/} ;;
    /*)
      if [ -n "$home" ] && { [ "$t" = "$home" ] || [ "${t#"$home"/}" != "$t" ]; }; then
        rest=${t#"$home"}
      else
        rest=$t
      fi
      while [ "${rest#/}" != "$rest" ]; do rest=${rest#/}; done ;;
    *) return 1 ;;
  esac
  while [ "${rest%/}" != "$rest" ]; do rest=${rest%/}; done
  case "$rest" in '' | '*') return 0 ;; esac   # その場所そのもの・中身すべて
  rest=${rest%/\*}
  case "$rest" in */*) return 1 ;; *) return 0 ;; esac   # 直下の 1 段なら止め、もっと深ければ通す
}

# 区切り（; & | ( ) ` 改行）で分け、rm の呼び出しごとに強制のフラグと対象を見る（git rm は除く）
check_rm() {
  local seg words i j w a name prev force danger opts
  while IFS= read -r seg; do
    read -r -a words <<< "$seg"
    prev=""
    for ((i = 0; i < ${#words[@]}; i++)); do
      w=${words[i]}
      name=${w//\"/}
      name=${name//\'/}
      name=${name#\\}
      name=${name##*/}
      if [ "$name" = rm ] && [ "$prev" != git ]; then
        force=no; danger=no; opts=yes
        for ((j = i + 1; j < ${#words[@]}; j++)); do
          a=${words[j]}
          if [ "$opts" = yes ]; then
            case "$a" in
              --) opts=no; continue ;;
              --force) force=yes; continue ;;
              --*) continue ;;
              -*f*) force=yes; continue ;;
              -*) continue ;;
            esac
          fi
          dangerous_target "$a" && danger=yes
        done
        [ "$force" = yes ] && [ "$danger" = yes ] && return 0
      fi
      prev=$name
    done
  done < <(printf '%s\n' "$COMMAND" | tr ';&|()`' '\n\n\n\n\n\n')
  return 1
}

if check_rm; then
  respond deny "危険なコマンド検出: /・ホーム・プロジェクトのルートとその上・.git・. や ..、/ やホームの直下を丸ごと消す強制削除は許可されていません。消したいのがもっと深い場所なら、そのパスを指定してください"
fi

# ----- 2. main/master への force push（--force-with-lease 含む） -----
if printf '%s' "$COMMAND" | grep -qE 'git\s+push\b.*(--force(-with-lease)?|\s-f\b).*\b(main|master)\b' \
   || printf '%s' "$COMMAND" | grep -qE 'git\s+push\b.*\b(main|master)\b.*(--force(-with-lease)?|\s-f\b)'; then
  respond deny "危険なコマンド検出: main/masterへのforce pushは禁止されています"
fi

# ----- 3. git reset --hard（未コミットの変更が消えるので、ユーザーに確かめる） -----
if printf '%s' "$COMMAND" | grep -qE 'git\s+reset\s+--hard'; then
  respond ask "git reset --hard は未コミットの変更を消します。実行してよいか確かめてください"
fi

# すべてのチェックを通過
echo '{}'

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
#   書かれた形で: .git（どこにあっても）・. と ..・~user とその直下
#   絶対パスにそろえて: / とその直下・ホームとその直下・プロジェクトのルート（$CLAUDE_PROJECT_DIR）とその上
# そろえ方（ファイルシステムは見ない）: 引用符を外し、先頭の ~ $HOME ${HOME} $PWD ${PWD} を展開し、
# 相対パスはフックの作業ディレクトリ（Bash の道具の今の作業ディレクトリ）につなぎ、. と .. を文字の上で
# たたみ、末尾の / と /* を外す。ほかの変数とコマンド置換は、中身が分からないので通す。
# 同じコマンドの中の cd（cd ~/src && rm -rf proj）は見分けられない。補助の検査の限界

# パスを文字の上で正規化する: 末尾の /* と /、. と .. をたたむ（絶対パスを受け取り、絶対パスを返す）
collapse() {
  local p="$1" seg
  local -a parts stack
  while :; do case "$p" in */\*) p=${p%/\*} ;; *) break ;; esac; done   # 末尾の /* は、その場所とみなす
  IFS=/ read -r -a parts <<< "$p"
  stack=()
  for seg in "${parts[@]}"; do
    case "$seg" in
      '' | .) ;;
      ..) [ ${#stack[@]} -gt 0 ] && unset "stack[$((${#stack[@]} - 1))]" ;;
      *) stack+=("$seg") ;;
    esac
  done
  if [ ${#stack[@]} -eq 0 ]; then printf '/'; else printf '/%s' "${stack[@]}"; fi
}

# 対象を絶対パスにそろえて出す。中身の分からない変数・コマンド置換を含むなら 1 を返す
to_absolute() {
  local t="$1"
  case "$t" in
    \~ | \~/*) t="$HOME${t#\~}" ;;
    '$HOME' | '$HOME'/*) t="$HOME${t#\$HOME}" ;;
    '${HOME}' | '${HOME}'/*) t="$HOME${t#\$\{HOME\}}" ;;
    '$PWD' | '$PWD'/*) t="$PWD${t#\$PWD}" ;;
    '${PWD}' | '${PWD}'/*) t="$PWD${t#\$\{PWD\}}" ;;
  esac
  case "$t" in *'$'* | *'`'*) return 1 ;; esac
  case "$t" in /*) ;; *) t="$PWD/$t" ;; esac
  collapse "$t"
}

# 対象 1 つが、丸ごと消すと困る場所なら 0 を返す
dangerous_target() {
  local t="$1" p rest home proj
  t=${t//\"/}
  t=${t//\'/}
  case "$t" in
    .git | .git/* | .git\* | */.git | */.git/* | */.git\*) return 0 ;;
    . | ./ | .. | ../ | */. | */./ | */.. | */../) return 0 ;;
    \~[!/]*)                                              # ~user は展開できないので、書かれた形で見る
      rest=${t#\~}
      case "$rest" in */*) rest=${rest#*/} ;; *) rest="" ;; esac
      while [ "${rest%/}" != "$rest" ]; do rest=${rest%/}; done
      rest=${rest%/\*}
      case "$rest" in '' | '*') return 0 ;; */*) return 1 ;; *) return 0 ;; esac ;;
  esac
  p=$(to_absolute "$t") || return 1
  [ "$p" = / ] && return 0
  case "$p" in /*/*) ;; *) return 0 ;; esac               # / の直下
  if [ -n "${HOME:-}" ]; then
    home=$(collapse "$HOME")
    [ "$p" = "$home" ] && return 0
    case "$p" in "$home"/*) rest=${p#"$home"/}; case "$rest" in */*) ;; *) return 0 ;; esac ;; esac   # ホームの直下
  fi
  if [ -n "${CLAUDE_PROJECT_DIR:-}" ]; then
    proj=$(collapse "$CLAUDE_PROJECT_DIR")
    case "$proj/" in "$p"/*) return 0 ;; esac             # プロジェクトのルートそのものか、その上
  fi
  return 1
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

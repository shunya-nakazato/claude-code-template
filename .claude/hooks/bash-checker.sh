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

# ----- 1. 重要ディレクトリの強制削除 -----
# 対象の直後を \b で判定しない。/ や ~ のような記号のあとで \b が当たるかは grep の実装で違い（BSD は
# 文字列の終わりで当たり、GNU は当たらない）、* の前ではどちらも当たらないため /* や ~* が漏れていた。
# / と ~ はそこから始まる対象をすべて、ほかは直後が / * 空白 ; & | ) か終わりのときに止める（.github は止めない）
if printf '%s' "$COMMAND" | grep -qE 'rm\s+([a-zA-Z-]*\s+)*(/|~|(\.git|node_modules/\.\.|\$HOME)([/*[:space:];&|)]|$))' \
   && printf '%s' "$COMMAND" | grep -qE 'rm\s+([a-zA-Z-]*\s+)*(-[a-zA-Z]*f|--force)'; then
  respond deny "危険なコマンド検出: 重要ディレクトリの強制削除は許可されていません"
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

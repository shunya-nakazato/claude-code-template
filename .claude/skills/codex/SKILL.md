# Codex CLI コマンド

Codex: PATH 上の `codex` を自動解決する (`@openai/codex` npm 版を推奨)
未インストール時は `npm i -g @openai/codex`
ラッパースクリプト: `./.claude/skills/codex/codex.sh`

## トラブルシュート
| 症状 | 対応 |
|------|------|
| `codex コマンドが見つかりません` | `command -v codex` でパスを確認。PATH に無ければ `npm i -g @openai/codex` |
| `codex の最終回答が空でした` | レート制限 / セッション切れの可能性。スクリプトが自動で最大3回リトライする |
| `codex が異常終了しました` | 自動リトライされる。認証切れが原因なら `codex login` 後に再実行 |
| `codex が NNNs 応答しなかったため打ち切りました` | ハングを打ち切った。他のエラーと同じく最大3回リトライし、3回とも時間切れなら `SKIP`。正当に時間が掛かるなら `CODEX_TIMEOUT_S` を上げる（**呼び出し側のタイムアウトも一緒に上げる**） |
| `判定: SKIP` が出力された | 3回連続の実行エラー。エラーログで原因（未ログイン等）を確認。環境を直して再実行するか、レビュー省略で続行 |
| `判定: 不明` が出力された | 最終回答の 1 行目が GO か FAIL で始まっていない（Codex が 1 行目の指示に従わなかった）。直前の最終回答を読んで判定する |
| `Reading additional input from stdin...` のまま止まる | `codex exec` を Bash ツールから直接呼ぶと、標準入力の EOF を待ち続ける。`< /dev/null` を付けて呼ぶ（ラッパーは codex の標準入力を /dev/null にしているので、ラッパー経由では起きない） |

## タイムアウト

1回の試行は **既定 180s** で打ち切る（`CODEX_TIMEOUT_S` で変更）。これが無いと、codex が
ハングしたときリトライも `SKIP` も発火しない（判定はすべて codex の終了を待つため）。

3回すべて時間切れでも `3 × (180 + 5 + 5) = 570s` で `SKIP` に到達する。既定値を上げるときは、
呼び出し側のタイムアウト（Bash ツールは上限 600s）に収まるかを一緒に見る。

```bash
CODEX_TIMEOUT_S=600 ./.claude/skills/codex/codex.sh review   # 大きな diff で足りないとき
```

## 基本コマンド
```bash
./.claude/skills/codex/codex.sh review           # コードレビュー
./.claude/skills/codex/codex.sh go [plan-file]   # GO判定（planレビュー）
```

## GO判定
```bash
# 最新のplanファイルを自動検出してレビュー（.claude/plans/*.md のうち更新時刻が最新のもの。名前は問わない）
./.claude/skills/codex/codex.sh go

# 特定のplanファイルを指定してレビュー（plan-review からはこちらを使う）
./.claude/skills/codex/codex.sh go .claude/plans/<プランのファイル名>.md
```

## 判定結果

GO判定の出力の最後は、`----- 最終回答 -----` のあとの最終回答と、`判定: <結果>` の 1 行。判定はこの行で読む（最終回答から語を探さない）。codex.sh は、最終回答の最初の空でない行の先頭から GO か FAIL を読む（`**GO**`・`## GO`・`GO。…`・`FAIL: …` も読める）。review は判定を出さず、最終回答だけを出す。

| 結果 | 意味 | 次のアクション |
|------|------|--------------|
| `判定: GO` | plan承認 | 実装開始 |
| `判定: FAIL` | 要修正 | 最終回答の修正点に従い修正 |
| `判定: 不明` | 1 行目から判定を読めなかった | 最終回答を読んで GO か FAIL かを決める |
| `判定: SKIP` | codex が3回連続で実行エラー（レビュー未実施） | レビュー省略で続行可。その旨をユーザーに報告する |

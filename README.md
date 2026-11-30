# Claude Code Template

Claude Code を活用した開発プロジェクトのテンプレートリポジトリ。

## 始め方

1. このテンプレートからリポジトリを作成する
2. Claude Code を起動し `/setup` を実行する
3. 対話形式でプロジェクトのルール（技術スタック、コーディングスタイル等）を設定する
4. 設定が完了したら開発を開始する
5. テンプレートが更新されたら、[更新の取り込み](#更新の取り込み) の手順で取り込む

## 構成の概要

- `CLAUDE.md` — Claude Code が参照するメインの設定ファイル
- `.claude/rules/` — プロジェクト全体の不変ルールを定義するファイル群
- `.claude/skills/` — ワークフローを自動化するスキル（`/commit`, `/plan-review` 等）
- `.claude/hooks/` — Claude Code のフックスクリプト（Bash コマンド検査、セッション開始時の `core.hooksPath` の設定）
- `.claude/git-hooks/` — git の hook。`pre-commit` が commit される内容を gitleaks で検査し、続けてプロジェクトの検査があれば実行する。プロジェクトの検査（lint など）は、共有の `pre-commit` を変えずに `.claude/git-hooks/pre-commit.project` に書く（実行権限を付け、プロジェクトで追跡する。終了コードが 0 以外なら commit を止める）。セッション開始時に `core.hooksPath` がここに向く（既に別の値があれば変えない）。Claude Code を使わずに clone した場合は、`git config core.hooksPath .claude/git-hooks` を一度実行する
- `.gitleaks.toml` — gitleaks の設定（デフォルトルール + 誤検知の許可リスト）。検査はローカルの gitleaks で実行するため、`brew install gitleaks` が必要
- `.claude/plans/` — タスクごとの詳細プラン（gitignore 対象、`.gitkeep` のみ追跡）
- `.claude/tasks/` — タスク一覧（gitignore 対象、`.gitkeep` のみ追跡）
- `.claude/lessons.md` — 開発中に蓄積する学びの記録
- `docs/` — 開発中に成長するドキュメント

## 情報の置き場所と役割

「何を・どこに書くか」を以下のように使い分ける。スコープが狭く・変更頻度が高いものほどコードの近くに、広く・安定したものほど上位のドキュメントに置く。

| 置き場所 | 役割 | 記載するもの | 変更頻度 |
|---|---|---|---|
| `.claude/rules/` | プロジェクト開始時に決める不変のルール | 技術スタック・コーディング規約・命名規則など、開発期間を通じて変わらない方針。`/setup` で初期設定する | 低 |
| `.claude/lessons.md` | 作業を進める中で得た教訓 | 修正を受けて学んだこと・踏んだ罠・再発防止策。気づくたびに追記する | 高 |
| `docs/` | 設計・実装の根拠 | アーキテクチャ、設計判断の why、トレードオフ、非自明な UX 仕様。コードから自明な内容は書かない | 高 |
| git commit メッセージ | その変更時点の根拠 | `docs/` と同様に「なぜこの変更をしたか」。**直近の変更を時系列で追える**のが強み | 変更ごと |
| コードコメント | 実装単位の細かい why | 各コード片がなぜその実装になっているか。最も狭いスコープの根拠 | 変更ごと |

### 使い分けの指針

- **rules と docs**: rules は「変わらない決まり」、docs は「変わりうる設計の根拠」。同じ規約でも、開始時に固定するなら rules、運用で育つなら docs。
- **docs と commit メッセージ**: どちらも「根拠」を残すが、docs は現時点のあるべき姿を俯瞰でき、commit メッセージは変更の履歴を時系列で追える。両者は補完関係にある。
- **commit メッセージとコードコメント**: commit は「変更（差分）の why」、コードコメントは「その場に居続ける実装の why」。レビューや過去調査では commit を、コードを読む人にはコメントを向ける。
- **lessons.md**: 上記が「成果物に対する記録」なのに対し、lessons.md は「進め方・働き方に対する記録」。同じ失敗を繰り返さないための運用メモ。

## 更新の取り込み

各プロジェクトの CLAUDE.md と `.claude/` の土台は、このテンプレートだけ（ほかのリポジトリや文書を土台にしない）。テンプレートから作ったプロジェクトは、テンプレートと履歴を共有しないので、merge ではなく、ファイルの種類ごとに次の手順で取り込む。手順はこの節にだけ書く。

1. **remote**（初回だけ）: 名前は `template`。push は止める
   ```bash
   git remote add template https://github.com/shunya-nakazato/claude-code-template.git
   git remote set-url --push template DISABLED
   ```
2. **取る**: `GIT_TERMINAL_PROMPT=0 git fetch template`
3. **共有のファイルを上書きする**（テンプレートの版で置き換える）
   - 共有のパス: `.claude/hooks`・`.claude/git-hooks`・`.claude/skills`・`.claude/rules/README.md`・`.claude/.gitignore`・`.claude/plans/.gitkeep`・`.claude/tasks/.gitkeep`。テンプレートにあるのは、フック 2 つ・pre-commit・スキル 7 つ（cleanup・codex〈codex.sh を含む〉・collect-prompt・commit・plan-review・setup・vuln-audit）で、プロジェクトが同じ場所に足したファイルは共有ではない
   - パスの一覧を変数に入れて、引用なしで渡さない（`S=".claude/hooks .claude/skills"; git status --porcelain -- $S`）。zsh では 1 つのパスになって何にも当たらず、空のまま確かめが通る（Claude Code の Bash の道具は zsh で動くことがある）。並べて書くか、配列（`S=(…)` と `"${S[@]}"`）にする。`$(git ls-tree …)` は zsh でも分かれるので、この節のコマンドはそのままでよい
   - 先に `git status --porcelain -- <共有のパス>` が空であることを確かめる。空でなければ止めて、そのファイルを変えているセッションと先に調整する（上書きすると、その変更が消える）
   - テンプレートで何が変わったかは、前に取り込んだテンプレートの ID から見る: `git diff --name-status <前の ID> template/main -- <共有のパス>`（M: 変わった・A: 増えた・D: 消えた）。前の ID は、前の取り込みのコミットのメッセージにある（7）。分からない初回は HEAD と比べ、D に出るプロジェクトのファイルを見分ける
   - 上書きには、テンプレートのファイルを 1 つずつ並べて渡す。ディレクトリは渡さない。`git restore` は既定で、渡したパスの中にあってテンプレートにない追跡中のファイルを作業ツリーから消すので、`.claude/skills` を渡すとプロジェクトのスキルが消える（共有の索引には触らない）
     ```bash
     git restore --source=template/main --worktree -- $(git ls-tree -r --name-only template/main -- <共有のパス>)
     ```
   - A（増えた）は未追跡になる。`git add` はここでは打たず、7 で commit スキルのとおり、コミットと同じコマンド行で打つ。D（消えた）は、プロジェクトでも消すなら `git rm -- <そのファイル>`
4. **土台のファイルを手で合わせる**（`git diff HEAD template/main -- <ファイル>` を見て、プロジェクトが足したものを残す）
   - `.claude/settings.json`: テンプレートの設定に、プロジェクトの env・フック・許可を足す。フックは `bash "${CLAUDE_PROJECT_DIR:-.}/<パス>"` の形で呼ぶ（cwd がサブディレクトリでも動くように）
   - `CLAUDE.md`: コア原則とワークフローはテンプレートの版。ルール参照の表も、テンプレートと同じ（ルールのファイルは足さないため）
   - `docs/README.md`: 方針はテンプレートの文のまま。目次と、プロジェクトの文書の決まりは、その下に足す
   - `.gitignore`: スタック固有の行はプロジェクト
   - `.gitleaks.toml`: 設定はテンプレート、許可リストはプロジェクト
5. **触らない**（プロジェクトのもの）: `.claude/rules/` の中身（README.md を除く。ファイルはテンプレートと同じものだけで、足さない。中身はプロジェクトで書く）・`.claude/lessons.md`・`README.md`・`.claude/git-hooks/pre-commit.project`・`docs/` のほかのファイル。テンプレートの lessons をどこまで入れるかは、プロジェクトが決める
6. **確かめる**
   - `git diff --name-status template/main -- $(git ls-tree -r --name-only template/main -- <共有のパス>)` に出るのが、3 の A（増えた）のファイルの `D` だけ（まだ `git add` していないので、消えたと出る）。A がなければ空
   - A のファイルは、`git add` の前に 1 つずつ `git show template/main:<そのファイル> | cmp - <そのファイル>` で比べる。何も出ずに 0 で終われば同じ
   - `jq . .claude/settings.json` が通る
   - `bash .claude/hooks/bash-checker-test.sh` が 0 で終わる。bash-checker.sh の判定を、ルートとサブディレクトリから、settings.json に書いた呼び方も含めて確かめる。外れた入力は NG の行に出る
7. **コミットする**: commit スキルの手順で、取り込みのパスだけを打つ。メッセージには、取り込んだテンプレートの ID（`git rev-parse --short template/main`）を書く（次の取り込みで、3 の「前の ID」に使う）
8. **共有のファイルを直したくなったら**、プロジェクトで直さず、先にテンプレートで直してから取り込む（共有のファイルを全プロジェクトで同じに保つため）

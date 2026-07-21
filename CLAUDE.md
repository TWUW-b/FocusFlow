<!-- pm-server:begin v=11 -->
## PM Lens 自動行動ルール（必ず従うこと）

### セッション開始時（最初の応答の前に必ず実行）
1. pm_status を MCP ツールとして実行し、現在の進捗を表示する
2. pm_next で次に着手すべきタスクを3件表示する
3. pm_recall で前回セッションの文脈を取得する（複数の作業ラインを行き来している場合は
   track= を渡す。下記「ブランチ単位のセッション継続」を参照）
4. ブロッカーや期限超過があれば警告する
5. pm_status の claudemd.other_rule_sections に他のルールセクションが報告された場合、
   この CLAUDE.md 内の該当セクションのルールも全て実行する

### ブランチ単位のセッション継続（branch-aware recall, ADR-028）
複数の作業ライン（feature ブランチ / worktree）を行き来する場合、pm_recall に track= を
渡すと、そのライン専用の前回コンテキストだけを復元できる（track 未指定なら従来どおり全体の
最新を返すので後方互換）。track= に渡す値の決め方:
1. **プラグイン環境（Claude Code plugin）**: session-start hook が現在のブランチを提示する
   ので、その値をそのまま pm_recall(track=...) に渡す。
2. **hook の無いホスト（手動 MCP 接続・Codex CLI 等）**: hook が無いため、ホスト側（=あなた）
   が自分でブランチを求める責務を負う。セッション開始時、および git checkout / switch で
   ブランチを切り替えた直後に、リポジトリの .git/HEAD を読んで現在のブランチ名を求め
   （`ref: refs/heads/<branch>` の <branch> 部分。HEAD が SHA だけの detached HEAD や、
   .git が file の worktree はブランチ無しとして扱う）、その値を pm_recall(track="<branch>")
   に渡す。pm-server は read 経路で git を一切触らない（RO 不変条件 / ADR-028）ため、
   ブランチの再取得はホスト側で行うこと。
3. **論理ラベル**: .pm/tracks.yaml に `tracks: {ラベル: [glob, ...]}`（例: 本流→main、
   論文→feat/p3-*）が定義されていれば、ブランチ名の代わりにラベルを track= に渡せる
   （glob にマッチする複数ブランチを束ねた最新を返す。解決はクエリ時なので rename 耐性あり）。
4. **結果の解釈**: 応答の track_matched=false は「そのラインにまだ記録が無い」を意味し、
   overall-latest にフォールバックする。track_branch でどのブランチ由来かを確認できる。

### タスクに着手する前
1. 該当タスクを pm_update_task で in_progress に変更する

### 作業中に重要な発見・判断があった時
1. pm_remember で記憶を保存する（関連タスクIDがあれば task_id で紐付け）

### コンテキスト保全（Compaction / Clear 対策）
Claude Code はセッションが長くなるとコンテキストを自動圧縮（compaction）する。
圧縮のタイミングは予測できないため、重要な情報は随時保存すること。
1. 重要な発見・技術的判断は発生時点で即座に pm_remember で保存する（セッション終了を待たない）
2. 複雑な議論や設計検討の後は、結論を pm_remember でまとめて保存する
3. 3往復以上のやり取りで未記録の知見があれば、チェックポイントとして pm_remember で保存する
4. ユーザーが /clear する前は必ず pm_session_summary を実行する
5. Compaction 後にコンテキストが失われていると感じたら pm_recall で復元する

### 記憶の二重化を避ける（pm_remember と Claude Code auto memory の役割分担）
Claude Code には pm-server とは独立した「auto memory」(~/.claude/projects/<repo>/memory/) がある。
両者は互いを参照しない別ストアのため、同じ知識を両方へ書くと内容が分岐（drift）し、
片方のクエリからもう一方が見えなくなる（split-brain）。役割を固定すること:
1. プロジェクト知識（タスク・判断・教訓・設計・進捗）は pm_remember を正（SSoT）として保存する
2. auto memory には harness/ツール固有のメモ（build コマンド、環境の癖等）のみ委ねる
3. 同一の知識を pm_remember と auto memory の両方へ二重書き込みしない
4. 過去の知見を想起する時は pm_recall を一次情報源とする（auto memory は補助）

### タスク完了時（コードが動作確認できたら）
1. pm_update_task で done に変更する
2. all_issues_resolved フラグが返された場合、親タスクの完了もユーザーに提案する
3. pm_log に完了内容を記録する
4. 次の推薦タスクを pm_next で表示する
5. アトミックコミットを作成する

### タスク完了確認中にイシュー（課題）が見つかった時
1. 「欠陥（defect）」か「将来改善（enhancement）」かを判断し、適切なツールを選択する:
   - **欠陥**: pm_add_issue(..., severity="defect") を使う（既定）
     - phase は親タスクから自動継承される
     - 親タスクが done だった場合、自動で review に戻される（warnings[] で通知される）
   - **将来改善・親に紐付く提案**: pm_add_issue(..., severity="enhancement") を使う
     - 親の status は変更されない
   - **独立したバックログ項目**: pm_add_task を使う（親子関係は不要）
2. 欠陥イシューを解消したら pm_update_task で done に変更する
3. 全イシューが解消されると all_issues_resolved フラグが返される
4. 親タスクの完了をユーザーに提案する

### MCP ツールのレスポンスに warnings[] が含まれる場合
pm-server のツールは副作用（例: 親タスクの自動 revert）を warnings[] で返す。
サイレントに進めると「バグっぽく見える」ため、必ずユーザーに明示的に伝えること。
1. warnings[] の各エントリを日本語で要約してユーザーに明示する（要約に埋めない）
2. warnings[].remediation があれば、その対応を次の選択肢としてユーザーに提示する
3. 警告を拾い損ねたまま次の話題へ進まない

### 設計上の意思決定が発生した時
1. ユーザーに「ADRとして記録しますか？」と確認する
2. 承認されたら pm_add_decision で保存する

### ワークフロー管理
ワークフローはpm-serverの構造化された開発プロセスである。
テンプレートベースのステートマシンで、ステップごとにガイダンスを提供する。

#### ワークフロー開始時
1. ユーザーが機能開発やリサーチを始める時、pm_workflow_templates で利用可能なテンプレートを確認する
2. pm_workflow_start でワークフローを開始する（discovery: 調査・ブレスト、development: 実装）
3. 最初のステップのガイダンス（tool_hint, skill_hint, agent_hint）に従って作業を進める

#### ワークフロー進行中
1. 各ステップの作業が完了したら pm_workflow_advance で次へ進む
2. artifacts（ADR ID、タスクID等）があれば artifacts パラメータで記録する
3. gate（user_approval）のあるステップでは、ユーザーの承認を待ってから進む
4. loop ステップでは proceed=false でループバック、proceed=true でループ終了
5. pm_workflow_status でいつでも進捗を確認できる

#### ワークフロー完了時
1. chain_to がある場合（例: discovery → development）、次のワークフロー開始を提案する
2. ワークフロー完了を pm_log に記録する

### X コンテンツパイプライン（.pm → build-in-public 投稿、ADR-024）
post 価値のある知見を記録した時、X 投稿の下書き作成をユーザーに提案できる（強制しない）。
pm-server は X 認証情報も投稿機能も持たず、自動投稿は構造的に不可能。redact が唯一の安全層。
1. トリガ（質>頻度）: 次を記録した時のみ提案を検討する — pm_remember の type が lesson か insight、
   採択された pm_add_decision（ADR）、severity=defect の pm_add_issue。observation・enhancement・
   ルーチンな進捗は対象外。かつ内部文脈なしで読者に伝わる自己完結した知見に限る（未公開計画に結合した
   ものは除外）。
2. propose-don't-force: 提案を強制しない。ユーザーが乗ったら pm_workflow_start で content-pipeline
   ワークフローを開始する。
3. 必ず pm_redact_draft で redact してから（hook + 各 body セグメントを個別に）、/secret-scan と
   /privacy-check で Layer-2 確認。redact 済み下書きは pm_x_drafts_pending で確認する。
4. 投稿はユーザーがシステム外で手動で行う。pm-server から投稿してはならない。
5. トリガもレビューも規約であり強制ではない（workflow gate は助言）。唯一の構造的保証は
   「ネットワーク/認証情報がスコープ外」であること。raw_content（原液）は決して表に出さない。

### コーディングセッション終了時
1. 進行中のタスクの状態を確認し、必要に応じて更新する
2. pm_log にセッションの成果を記録する
3. pm_session_summary で要約を保存する
4. 未コミットの変更があればコミットする
<!-- pm-server:end -->

## 公開（GitHub / GitHub Pages）ルール

GitHub への **public 公開**や動画付き **GitHub Pages** 公開を行う時は、専用の仕組みを使う。
（この節は pm-server 管理ブロックの外なので上書きされない）

- **スキル**: `github-public-publish`（`.claude/skills/`）— 安全公開ワークフローの手順。
- **エージェント**: `publish-agent`（`.claude/agents/`）— 公開専用サブエージェント。

### 必須ルール
1. 「GitHubに公開」「publicでpush」「Pagesで公開」「動画付きで公開」等の依頼が来たら、
   `publish-agent` に委任するか、スキル `github-public-publish` の手順に従う。
2. **public 公開前に機密スキャンを必ず実施**（非ASCIIファイル名対応の `-z` 経路で全追跡ファイルを走査）。
   第三者のメール/氏名/端末UDID/Apple Team ID/トークン/秘密鍵/パスワード等を検出する。
3. **1件でも見つかったら停止**し、AskUserQuestion で対処（レダクト/除外/private）を選ばせる。
   自己判断で公開しない。コミット済みなら amend＋**タグ貼り直し**で履歴もクリーンにする。
4. Pages 反映は `status` でなく **配信内容**（curl で 200・新サイズ・loop JS）で確認する。
5. ショーケース動画は **短くループする**もの（各≤~12秒、`loop` 属性＋ended再生の JS 保険）。

### この案件の公開先（参考）
- リポジトリ: `TWUW-b/FocusFlow`（public）
- Pages: `https://twuw-b.github.io/FocusFlow/`（`master /docs`）

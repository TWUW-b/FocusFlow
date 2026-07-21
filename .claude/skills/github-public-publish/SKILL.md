---
name: github-public-publish
description: プロジェクトを GitHub に public で公開し、任意で動画付き GitHub Pages ショーケースを作る安全な公開ワークフロー。公開前に第三者の個人情報(PII)・機密の必須スキャンを行い、見つかれば停止してユーザーに対処を確認する。Use when ユーザーが「GitHubに公開」「publicでpush」「Pagesで公開」「動画付きで公開」「リポジトリを公開して」等を依頼した時、または非公開→公開の外向き公開を行う時。
---

# GitHub 公開 & ショーケース（安全公開ワークフロー）

プロジェクトを **public** で GitHub に公開し、必要なら `docs/` に動画付き紹介ページ(GitHub Pages)を作る。
外向き・不可逆な操作なので、**公開前の機密スキャンを必ず通す**。見つかったら勝手に進めず止める。

## 大原則

- **public 公開は不可逆**。GitHub はインデックス/キャッシュされ、後で消しても残り得る。
- **第三者の PII を公開しない**（他人のメール・氏名・端末識別子など）。自分の情報でも公開範囲をユーザーに確認。
- スキャンで疑わしい物が出たら **必ず停止し AskUserQuestion で対処を選ばせる**。自己判断で公開しない。
- 秘密鍵・トークン・パスワードが見つかったら公開しない（該当ファイルの除外＋履歴クリーン化）。

## フェーズ 0 — 前提確認

1. 本当に **public** か（private の選択肢も提示）。ユーザーが public を明示していなければ確認。
2. 何を公開するか（アプリ本体／ドキュメント／動画の有無）。
3. git 状態: `git rev-parse --is-inside-work-tree`。未初期化なら後で `git init`。

## フェーズ 1 — 機密スキャン（必須・ブロッキング）

**日本語等の非ASCIIファイル名は `xargs` で漏れるため必ず `-z` 経路を使う。**

```bash
# 追跡対象（ステージ含む）を全走査。パターンは案件に応じて足す。
git -c core.quotepath=false ls-files -z | xargs -0 grep -lniE \
  '@(icloud|gmail|outlook)\.com|[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}|(ghp|gho|github_pat)_[A-Za-z0-9]|AKIA[0-9A-Z]{16}|-----BEGIN [A-Z ]*PRIVATE KEY|DEVELOPMENT_TEAM = [A-Z0-9]{10}|password\s*[:=]' 2>/dev/null
```

チェック観点（例）:
- メールアドレス（特に第三者の @icloud/@gmail 等）、実在の氏名
- 端末 UDID / デバイス識別子、Apple Team ID（`DEVELOPMENT_TEAM = XXXXXXXXXX`）
- API トークン/キー（`ghp_` `gho_` `AKIA…`）、秘密鍵、パスワード
- 社内限定 URL・ダッシュボード

**何か見つかったら → 停止。** AskUserQuestion で「レダクトして公開／該当を除外して公開／private で公開」等を選ばせる。

## フェーズ 2 — レダクト / 除外（履歴ごとクリーンに）

選択に応じて:

- **除外**: 機密を含むディレクトリ/ファイルを `.gitignore` に追加し `git rm -r --cached <path>`（ローカルは残す）。
  - iOS 例: pm-server の `.pm/`、実機手順 `docs/dev/`（Apple ID/UDID/Team を含みがち）。
- **設定値のクリア**: iOS の `DEVELOPMENT_TEAM` は公開向けに空へ。
  `sed -i '' 's/DEVELOPMENT_TEAM = XXXXXXXXXX;/DEVELOPMENT_TEAM = "";/g' *.xcodeproj/project.pbxproj`
- **本文レダクト**: ドキュメント中の値をプレースホルダに置換。

**既にコミット済みなら履歴もクリーンにする**（push 前提）:
```bash
git add -A && git commit --amend --no-edit      # 単一コミットならこれで履歴から消える
git tag -f -a vX.Y -m "..."                      # amend でタグが古いコミットを指すので貼り直す（重要）
```
> amend/rebase で PII を含む旧コミットは到達不能になり push されない。**タグの貼り直しを忘れると PII コミットが tag push で公開される**。

**再スキャンして 0 件（クリーン）を確認**してから次へ。

## フェーズ 3 — public リポジトリ作成 & push

```bash
gh auth status                                   # 認証確認（未認証なら gh auth login を促す）
git init -q                                       # 未初期化の場合のみ
git add -A && git commit -q -F <msg>              # コミットメッセージ規約（Co-Authored-By 等）に従う
gh repo create <name> --public --source=. --remote=origin --description "<説明>" --push
git push -f origin <tag>                          # タグがあれば
```

## フェーズ 4 — 動画付き GitHub Pages ショーケース（任意）

紹介ページを `docs/` に置き、Pages を `main /docs`（既定ブランチ）で配信。

**動画の準備**（録画は verify-record-review 等で取得済み前提）:
- クライアント/公開向けは **クリーンなデモデータ**（テスト名を実運用風に）で撮影。
- `docs/videos/` に配置。**短く軽く**（各 ≤ ~12 秒、幅 ~440px、h264/yuv420p、`+faststart`）:
```bash
ffmpeg -y -i in.mp4 -vf "scale=440:-2,setpts=0.4*PTS,fps=15" \
  -c:v libx264 -crf 30 -preset veryfast -movflags +faststart -an docs/videos/feature.mp4
```

**`docs/index.html`**: self-contained なランディング。機能ごとに phone フレーム＋`<video>`。
- 動画は相対パス参照 `./videos/x.mp4`、`autoplay muted loop playsinline preload="metadata"`。
- ライト/ダーク対応（`prefers-color-scheme`）、レスポンシブ。
- **ループを確実化する JS を必ず入れる**（`loop` 属性が効かないブラウザ対策）:
```html
<script>
document.querySelectorAll('video').forEach(function(v){
  v.loop=true; v.muted=true; v.setAttribute('playsinline','');
  v.addEventListener('ended',function(){ try{v.currentTime=0;v.play();}catch(e){} });
  var p=v.play(); if(p&&p.catch)p.catch(function(){});
});
</script>
```
- 動画が長いと「ループしていない」ように見える → 短く保つ。

**Pages 有効化**:
```bash
echo '{"source":{"branch":"main","path":"/docs"}}' | gh api --method POST repos/<owner>/<repo>/pages --input -
# 既定ブランチが master の場合は "branch":"master"
```

## フェーズ 5 — 検証（ステータスでなく内容で確認）

`gh api .../pages` の `status` は前ビルドの値を返すことがある。**必ず配信内容で確認**:
```bash
# HTML と各動画が 200 で返り、差し替えたファイルの内容/サイズが更新されているか
curl -s -o /dev/null -w "%{http_code} %{content_type}\n" "https://<owner>.github.io/<repo>/?cb=$(date +%s)"
curl -s "https://<owner>.github.io/<repo>/" | grep -c "ended"          # loop JS が入っているか
curl -s -o /dev/null -w "%{http_code} %{size_download}\n" "https://<owner>.github.io/<repo>/videos/x.mp4?cb=$(date +%s)"
```
- キャッシュ回避に `?cb=<timestamp>` を付ける。
- 差し替え後は「新サイズが返るまで」ポーリング（数分かかる）。

## フェーズ 6 — 記録・報告

- pm-server があれば `pm_log`。公開 URL（repo / Pages）をユーザーに提示。
- コミット著者メールが git 履歴で公開される旨、必要なら GitHub の noreply メール設定を案内。

## チェックリスト

- [ ] 機密スキャンを実施し **0 件（クリーン）** を確認した
- [ ] （見つかった場合）ユーザーに対処を確認し、履歴もクリーンにした（タグ貼り直し含む）
- [ ] public か private かユーザーの意図どおり
- [ ] （ショーケース時）動画は短くループする／ループ JS を入れた／崩れがない
- [ ] 配信内容を URL で実際に確認した（ステータスだけで判断しない）

## 禁止事項

- 機密スキャンを飛ばして public push しない。
- PII/秘密が見つかったのに自己判断で公開しない（必ず停止して確認）。
- 秘密鍵・トークンをリポジトリに残したまま公開しない。
- タグを貼り直さずに tag push しない（旧コミット経由で漏れる）。

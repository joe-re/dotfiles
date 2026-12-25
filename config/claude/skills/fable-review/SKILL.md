---
name: fable-review
description: herdr または Rex の同じタブ（隣のペイン）で動いている別の Claude Code（Fable モデル）に、現在の変更のコードレビューを依頼する。自分のセッション内でレビューすると書いたときの考えに引きずられるため、別セッションに頼む。結果を受け取って指摘ごとに修正要否を判断し、要修正なら直して再レビューを依頼する。指摘が無くなるまで繰り返す。/fable-review や「fable にレビューしてもらって」「隣の claude にレビュー依頼」で使う。
---

# fable-review

herdr または Rex の上で隣にいる別の Claude Code（Fable）にレビューを頼み、指摘の判断・修正・再レビューまでを回します。

自分のセッションでレビューすると、変更を書いたときの意図や思い込みに引きずられます。そのため、こちらの会話の文脈を持たない別セッションに頼みます。手順は `codex-review` スキルと同じで、レビュアーの見つけ方とモデルの確認だけが違います。

## 入力

`/fable-review [対象] [観点]`

- **対象**：省略したら現在のブランチの変更（ベースブランチとの差分＋未コミットの変更）です。PR 番号、コミット範囲、ファイルパスも受け付けます。
- **観点**：特に見てほしい点があれば、依頼文に足します。

## 前提

herdr と Rex のどちらかの中で動いていること。どちらで動いているかは環境変数で見分け、以降の手順ではその列のコマンドを使います。

- **herdr**：`HERDR_ENV=1` で、`HERDR_PANE_ID`・`HERDR_TAB_ID` が設定されている。
- **Rex**：`REX_BLOCK` が設定されている。
- どちらでもなければ、その旨を伝えて終わります。両方が設定されていたら、どちらのペインを見るかユーザーに聞きます。

| 操作 | herdr | Rex |
| --- | --- | --- |
| 一覧を見る | `herdr agent list` | `rex-agent list` |
| 状態を見る | `herdr agent get <PANE>` | `rex-agent get <BLOCK>` |
| 依頼を送る | `herdr agent prompt <PANE> <TEXT>` | `rex-agent prompt <BLOCK> <FILE>` |
| 状態を待つ | `herdr agent wait <PANE> --until <状態>... --timeout <ミリ秒>` | `rex-agent wait <BLOCK> --until <状態>... --timeout <秒>` |
| 画面を読む | `herdr agent read <PANE> --lines <N> --format text` | `rex capture -b <BLOCK> --trim \| tail -n <N>` |
| キーを送る | `herdr agent send-keys <PANE> <KEY>...` | `rex send-key -b <BLOCK> <KEY>...` |

以降、相手のペインの ID（herdr の `pane_id`、Rex の `block_id`）を `$REVIEWER` と書きます。

- **herdr**
  - サブコマンドは `--help` が効かないことがあります。使い方は上の表のとおりです。
  - `herdr agent list` と `herdr agent get` は JSON を返します（`agent`・`agent_status`・`pane_id`・`tab_id`・`cwd`）。
  - 状態は `idle`/`working`/`blocked`/`done`/`unknown` です。
  - `herdr agent prompt` は、送信して Enter まで押します。`--wait --until <状態> --timeout <ミリ秒>` を付けると、その状態になるまで待ちます。
- **Rex**
  - `rex-agent` は `~/dotfiles/bin` にある補助スクリプトです（`rex-agent --help`）。Rex には herdr の `agent` に当たるコマンドが無いので、これで補います。
  - `rex-agent list` は、同じタブにある自分以外のペインを、タブ区切りで 1 行ずつ返します（`block_id`・`app`・`state`・`kind`・`program`・`cwd`）。`app` は Claude Code なら `claude-code`、Codex なら `codex` です。
  - 状態は `idle`/`working`/`blocked`/`done`/`error` です。`rex-agent list` の `-` と `rex-agent get` の `none` は、プログラムが状態を報告していないことを表します。`-`・`none`・`error` は、以降の手順で herdr の `unknown` と同じに扱います。
  - `rex-agent prompt` は、ファイルの中身を貼り付けて Enter まで押します。待ちはしないので、続けて `rex-agent wait` を呼びます。
  - `rex-agent wait` は、なった状態を 1 行で出します。時間切れなら `timeout` を出して終了コード 1 で終わります。
  - Rex のコマンドの詳しい使い方は `rex` スキル（`rex skill show`）にあります。

## 手順

### 1. レビュアーのペインを見つけて、モデルを確かめる

herdr では、`herdr agent list` から、`agent == "claude"` かつ `tab_id == $HERDR_TAB_ID` で、**自分のペイン（`$HERDR_PANE_ID`）ではない**ものを探します。Rex では、`rex-agent list` から、`app` が `claude-code` のものを探します（同じタブの、自分以外のペインだけが返ります）。

```bash
# herdr（pane_id・状態・cwd・セッション ID）
herdr agent list | jq -r --arg tab "$HERDR_TAB_ID" --arg me "$HERDR_PANE_ID" \
  '.result.agents[] | select(.agent=="claude" and .tab_id==$tab and .pane_id!=$me) | [.pane_id, .agent_status, .cwd, .agent_session.value] | @tsv'

# Rex（block_id・状態・cwd）
rex-agent list | awk -F'\t' '$2=="claude-code" {print $1 "\t" $3 "\t" $6}'
```

Rex で `app` が `-` でも `program` が `claude` のペインは、状態を報告していない Claude Code です。候補に入れ、状態は `unknown` として扱います。

- 0 件なら、同じタブに Claude Code を Fable で起動するよう（`claude --model claude-fable-5-1` など）ユーザーに頼んで終わります。
- 複数なら、`cwd` が今の作業ディレクトリと同じものを選びます。それでも絞れなければユーザーに聞きます。
- `cwd` が今の作業ディレクトリと違う場合は、レビュアーが別の作業ツリーを見ていることになるので、依頼文に絶対パスで作業ディレクトリを書きます。

**モデルを確かめます。** 画面にはモデル名が出ないことがあるので、セッションの記録から読みます。セッション ID は、herdr では 4 列目の `agent_session.value`、Rex では `rex-agent session "$REVIEWER"` で取ります。

```bash
f=$(ls ~/.claude/projects/*/"$SESSION_ID".jsonl 2>/dev/null | head -1)
tail -r "$f" | jq -r 'select(.type=="assistant") | .message.model' | head -1
```

- `claude-fable-` で始まれば Fable です。
- 別のモデルなら、ペインで `/model` を切り替えるようユーザーに頼み、切り替わるまで依頼を送りません。こちらから `/model` は送りません。
- 記録が無い・assistant の発言がまだ無い（起動直後や `/clear` 直後）ときは、ここでは確かめられません。依頼を送った後、手順 4 で確かめます。

**前の会話が残っていないか確かめます。** 記録に別の作業のやりとりが残っていると、そのレビューに引きずられます。初回の依頼の前に、残っていればユーザーに伝え、`/clear` するか聞きます（`/clear` もユーザーに頼みます）。2 回目以降の再レビューでは、前回のレビューの文脈が役に立つので、そのまま続けます。

**状態を確かめます。**

- 依頼を送ってよいのは、状態（herdr の `agent_status`、Rex の `state`）が `idle` か `done` のときだけです。
  - `working` は別の作業中、`blocked` は別の作業の承認や質問で止まっている状態です。どちらも割り込まず、ユーザーに確認します（`blocked` の画面に、今回のレビュー用の承認方針（手順 4）を当てはめません）。
  - `unknown`（Rex では `-`・`none`・`error`）なら画面を読んで、入力待ちだと判断できたときだけ送ります。判断できなければ止めます。
  - 送信の直前にも状態を見直します（`herdr agent get "$REVIEWER"`、Rex では `rex-agent get "$REVIEWER"`）。選んでから時間が空くためです。

### 2. レビュー対象と結果ファイルを決める

- 対象を決めます。範囲はコミットの SHA（ブランチ名ではなく）で固定し、依頼文に書きます。
  - **対象を省略したとき**：ベースはデフォルトブランチとの merge-base（`git merge-base origin/<default> HEAD`）です。これに未コミットの変更を足します。未コミットの変更は 3 種類あるので、全部を拾います。
    - ステージ済み：`git diff --cached`
    - 未ステージ：`git diff`
    - 未追跡：`git ls-files --others --exclude-standard`（`git diff` には出ないので、ファイル名を依頼文に列挙します）
  - **ファイルパスを指定されたとき**：そのパスだけに絞ります（pathspec を付け、未追跡ならファイル名を列挙します）。
  - **コミット範囲を指定されたとき**：その両端の SHA を使います。
  - **PR を指定されたとき**：`gh pr view` でその PR のベース先端 B とヘッド H の SHA を取ります。比較元は B そのものではなく、`git merge-base B H` で求めた共通祖先 M にします（`git diff M..H`）。B と直接比べると、ベース側だけで入った変更が削除として混ざるためです。
  - 対象を指定されたときは、それ以外の未コミット変更を混ぜません。今回の作業と関係ない変更が working tree にあれば、依頼文に「対象外」と明記します。
- 自分でも差分を読み、変更の要点を 3〜6 行でまとめます。レビュアーがどこから読めばよいか分かるようにするためです。
- 結果ファイルの置き場は、実行ごとに新しく作ります。
  - 置き場は `<repo>/.local/fable-review/<YYYYMMDD-HHMMSS>/` です。レビュアーが作業ディレクトリの中だけで書けるよう、リポジトリ内に置きます。
  - そのディレクトリが既にあれば作り直さず、名前を変えます。
  - 結果ファイルはその中の `r<回数>.md` です。依頼文には、その回の結果ファイルの絶対パスを書きます。
  - `git check-ignore -q .local/fable-review` で無視されていなければ、除外ファイルに `/.local/fable-review/` を足します。除外ファイルのパスは `git rev-parse --git-path info/exclude` で取ります（worktree では `.git` がファイルなため）。`.gitignore` はいじりません。足した後、もう一度 `git check-ignore` で無視されたことを確かめます。

### 3. レビューを依頼する

依頼文は scratchpad にファイルで書き、herdr では `"$(cat file)"` で、Rex ではファイルのパスで渡します。シェルのクォートで崩れないようにするためです。

依頼文の型：

```
別の Claude Code セッション（同じタブの隣のペイン）からのレビュー依頼です。変更を書いたのは依頼元のセッションなので、作者の意図を前提にせず、独立した視点で疑ってかかってください。読み取りのみで、ファイルの変更・コミット・push・PR へのコメントはしないでください（結果ファイルの作成だけ許可します）。

作業ディレクトリ: <絶対パス>
対象の差分: git diff <比較元 SHA>..<head SHA> [-- <pathspec>]
未コミットの変更: git diff --cached / git diff [-- <pathspec>]（無ければこの行を消す）
未追跡の新規ファイル: <パスを列挙>（無ければこの行を消す）
対象外: <working tree にある無関係な変更>（無ければこの行を消す）
変更の要点:
1. ...
2. ...

見てほしい観点: 正しさのバグ、エッジケース、セキュリティ・認可、テストの不足、既存規約（CLAUDE.md など）との食い違い。<ユーザー指定の観点があれば追記>

結果は <結果ファイルの絶対パス> に Markdown で書いてください。指摘ごとに「ID（R1, R2…）・重要度（critical/major/minor/nitpick）・file:line・何が起きるか（具体的な入力と結果）・直し方の案」を書き、指摘が無い観点は確かめた範囲（読んだファイル・実行したコマンド）を書いてください。レビューを最後までやり終えたら、ファイルの末尾に `REVIEW-STATUS: complete` の 1 行を書いてください。対象が読めないなどでやり終えられなかったら、代わりに `REVIEW-STATUS: failed` と理由を書いてください。書き終えたら、このペインへの返答は「完了」の一言で構いません。
```

送信して、動き出したことを確かめます。

```bash
# herdr
herdr agent prompt "$REVIEWER" "$(cat "$PROMPT_FILE")" --wait --until working --timeout 30000

# Rex
rex-agent prompt "$REVIEWER" "$PROMPT_FILE" && rex-agent wait "$REVIEWER" --until working --timeout 30
```

`agent_prompt_stalled` や `timeout` が返ったら、画面を 40 行読んで原因を調べます（入力欄に文字が残っている、モーダルが開いている等）。送り直す前に、依頼文が入力欄に残っていないか、すでに動き出していないかを確かめます。

### 4. 完了を待つ

Bash の `run_in_background: true` で待ち、終わったら通知を受けます。ポーリングはしません。

```bash
# herdr
herdr agent wait "$REVIEWER" --until idle --until done --until blocked --timeout 1800000

# Rex
rex-agent wait "$REVIEWER" --until idle --until done --until blocked --until error --timeout 1800
```

- 終了コードが 0 以外、または JSON に `error` があれば（`timeout`、ペインが消えた等）、画面を読めるなら読んで状況をユーザーに伝え、待ち続けるか聞きます。Rex で状態が `error` になったときも同じです。
- `blocked` で止まったら、画面を 40 行読み、何を求めているか確かめます。
  - 自動で通してよいのは、次のどちらかで、かつ表示されたコマンド全体（引数・リダイレクト・実行先）を見て副作用が無いと言えるものだけです。
    - 今回の結果ファイルへの書き込み
    - 明らかに読み取りだけのコマンド（`git diff`・`git log`・`git show`・`rg`・`cat` など）
  - テストやビルドの実行、ファイル編集、ネットワーク、破壊的な操作、中身の分からないスクリプトは通さず、ユーザーに判断を仰ぎます。
  - 通すときは、まず承認画面の中身（求められているコマンドや操作）を控えます。そのうえで、画面に出ている「今回だけ許可」の選択肢のキーを、1 回だけ送ります（`herdr agent send-keys "$REVIEWER" <キー>`、Rex では `rex send-key -b "$REVIEWER" <キー>`）。「以後すべて許可」のような権限を広げる選択肢は選びません（Claude Code の確認画面なら、多くは `1`（Yes）が今回だけの許可、`2` が以後も許可です。番号は画面で確かめます）。
  - 送った後は、`herdr agent wait "$REVIEWER" --until working --until idle --until done --timeout 15000`（Rex では `rex-agent wait "$REVIEWER" --until working --until idle --until done --timeout 15`）で状態が動いたことを確かめてから、上の待機に戻ります。`wait` は今の状態が条件に合えばすぐ返るので、確かめずに戻ると同じ `blocked` を拾ってキーを二重に送ってしまいます。
  - 15 秒たっても状態が動かなかったら、画面を読み直して、控えた中身と比べます。
    - 同じ承認画面のままなら、キーを送り直さず、ユーザーに伝えます。
    - 別の承認に進んでいたら、それは新しい要求です。上の基準で改めて判断します。
    - 同じか別か判断できなければ、何も送らずにユーザーに伝えます。

手順 1 でモデルを確かめられなかったときは、終わった後にセッションの記録を読み直します。`/clear` するとセッション ID が変わるので、`herdr agent get "$REVIEWER"`（Rex では `rex-agent session "$REVIEWER"`）で ID を取り直してから記録を読みます。Fable でなければ、その回の結果は使わず、ユーザーに伝えます。

### 5. 結果を読んで、指摘ごとに判断する

その回の結果ファイルを読み、末尾の `REVIEW-STATUS` を確かめます。

- `complete` のときだけ、指摘の判断に進みます。指摘が 0 件なら、それは「問題なし」として扱ってよい結果です。
- `failed`・`REVIEW-STATUS` が無い・ファイルが無いときは、レビューが終わっていません。「指摘 0 件」として扱わないでください。
  - 画面を 200 行読んで原因を調べ、ユーザーに伝えます。
  - 原因を直せるなら（対象の SHA が違っていた等）、同じ回の依頼を出し直します。

指摘ごとに、**実際のコードを読んで自分で検証してから**、次のどれかに分けます。レビュアーの指摘をうのみにしません。

| 判定 | 基準 |
| --- | --- |
| **要修正** | 再現できるバグ、認可・セキュリティの穴、データ破損、テストが間違っている／肝心の分岐が未テスト、規約違反。この変更の範囲で直せるもの |
| **見送り** | 事実誤認（コードを読むと起きない）、好みの問題、この変更の目的に対して過剰な対応 |
| **別対応** | 指摘は正しいが、この変更の外（既存コードの問題、設計変更が要る）。ユーザーに issue 化を提案する |

判断に迷うもの（仕様の解釈が分かれる、トレードオフがある）は、自分で決めずにユーザーに聞きます。

判断の結果は、ユーザーに表で見せます（ID・重要度・判定・根拠を 1〜2 文、file:line 付き）。

### 6. 要修正を直す

- 要修正の指摘を直します。直し方はレビュアーの案に縛られず、コードベースの流儀に合わせます。
- 関連するテスト・lint・型チェックを走らせ、通ることを確かめます。
- コミットするかどうかは、そのリポジトリの運用とユーザーの指示に従います。修正に入る前に HEAD の SHA を控えておきます。再レビューの差分範囲に使うためです。

要修正が 0 件なら、手順 8 に進みます。

### 7. 再レビューを依頼する

結果ファイルの回数を 1 つ進め（`r2.md`、`r3.md`…）、手順 3〜6 を繰り返します。再レビューの依頼文には次を入れます。

- 前回の結果ファイルのパス
- 直した指摘の ID と、どう直したか（1 行ずつ）
- 見送り・別対応にした指摘の ID と理由。レビュアーが反論できるように、「理由に誤りがあれば指摘してください」と添えます
- 対象の差分：初回の対象範囲（pathspec・対象外の指定）を引き継ぎます。
  - コミットした修正は `git diff <修正前の HEAD SHA>..HEAD` です。
  - 未コミットの修正は `git diff --cached` と `git diff` です。
  - 未追跡のファイルは、`git ls-files --others --exclude-standard -- <対象>` で毎回取り直して列挙します。前の回から未追跡のままのファイルも含め、今の全文を見てもらいます。
  - コミットした修正と未コミットの修正が混ざっていれば、両方を書きます。
- 観点：直し方が指摘を解消しているか、新しい見逃し・回帰が無いか

**終わる条件**：要修正と判断した指摘が 0 件になったら終わります。3 往復しても終わらなければ、残りの指摘と判断をまとめてユーザーに判断を仰ぎます。レビュアーが見送りの理由に反論してきたら、コードで確かめ直し、正しければ要修正に変えます。平行線ならユーザーに預けます。

### 8. まとめる

最後に、ユーザーへ次を報告します。

- 往復の回数と、各回の結果ファイルのパス
- 直した指摘（ID・内容・直したファイル）
- 見送り・別対応にした指摘と理由（別対応は issue 化の提案つき）
- 走らせたテスト・lint の結果

## 注意点

- レビュアーのペインには、レビュー依頼以外の操作（`/clear`・`/model` などのコマンド、作業の中断、`esc`）を送りません。必要なときはユーザーに頼みます。
- 依頼文に機密（トークン、顧客データ）を含めません。
- レビュアーは別セッションなので、こちらの会話の文脈を知りません。こちらの判断や意図を依頼文に書きすぎると、それに引きずられたレビューになります。変更の要点は事実（何をどう変えたか）だけにし、「なぜ正しいと考えたか」は書きません。依頼文だけで作業できるよう、パスとコミットは絶対値で書きます。

---
name: update-deps
description: ~/dotfiles で管理しているライブラリ・ソフトウェア（nix flake inputs と nixpkgs パッケージ、lazy.nvim プラグイン、mason の LSP サーバー、mise のツール）のうち更新があるものを集計して一覧にし、どれを更新するかユーザーに確認してから更新作業を行う。/update-deps や「dotfiles の依存を更新して」「アップデートが必要なものを調べて」で使う。
---

# dotfiles の依存アップデート

流れは「集計 → 一覧を提示 → ユーザーが選ぶ → 更新 → 動作確認 → コミットするか確認」です。集計は読み取りだけで、ユーザーが選ぶまでリポジトリにも環境にも手を加えない。

## 対象

| 区分 | 管理場所 | ロック/バージョン |
|---|---|---|
| nix | `nix/flake.nix`, `nix/home.nix` | `nix/flake.lock`（nixpkgs, home-manager, system-manager, crit, herdr） |
| lazy | `config/nvim/lua/plugins/*.lua` | `config/nvim/lazy-lock.json` |
| mason | `config/nvim/lua/plugins/lsp.lua` の `servers` | `~/.local/share/nvim/mason`（ロックファイルなし） |
| mise | `config/zsh/zshrc` で `mise activate` | mise のグローバル設定（dotfiles 管理外） |

新しい管理対象（Homebrew の Brewfile、tmux の tpm など）が dotfiles に増えていたら、`scripts/check.sh` に同じ形式でセクションを足す。

## 1. 集計

```bash
~/.claude/skills/update-deps/scripts/check.sh            # 全部
~/.claude/skills/update-deps/scripts/check.sh nix lazy   # 区分を絞る
```

- nix は `nix flake update --output-lock-file <tmp>` で最新を解決して比べるので、`flake.lock` は書き換わらない。初回は nixpkgs の取得に 1〜2 分かかるので、timeout は長め（5 分以上）にする。
- lazy は各プラグインの clone で `git fetch` し、ロックしている commit から何コミット進んでいるかを出す。
- `NOT-INSTALLED` / `FETCH-FAILED` / `?` が出た項目は、失敗として一覧に残す。「最新」とは扱わない。

## 2. 一覧を提示

更新があるものだけを区分ごとの表にまとめる。各行には現在の値と最新の値を並べ、nix は日付も、lazy は `+N` のコミット数も載せる。最新のものは区分ごとに「n 件は最新」と件数だけ書く。

差分が大きい項目（lazy で数十コミット以上、nixpkgs で数か月分）は、利用者が気づけるように注記する。nvim-lspconfig、nvim-treesitter（`main` ブランチ）、neo-tree のように設定 API が変わりやすいプラグインは、必要に応じて GitHub の commit 履歴や CHANGELOG を見て、破壊的変更があれば一言添える。

## 3. 何を更新するか確認

AskUserQuestion で、更新する区分を multiSelect で尋ねる（選択肢は更新がある区分だけ）。個別に除外したい項目は「Other」で書いてもらう。区分全体を一気に更新するのが既定。

## 4. 更新

選ばれた区分だけを実行する。

### nix

```bash
cd ~/dotfiles/nix
nix flake update                 # 一部だけなら: nix flake update crit herdr
make home-switch HOST=<host>     # macOS は HOST=macbook。Linux は hostname -s がそのまま使える
```

- `HOST` は `flake.nix` の `homeConfigurations` のキー。macOS では `hostname -s` と一致しないことが多いので、キーの一覧と照らして決める。
- system-manager（sshd）は Linux 専用。Linux ホストで system-manager を更新したときだけ、`sudo` が必要な `make sys-switch` をユーザーに実行してもらう（`! make sys-switch` と案内する）。
- `home-switch` が失敗したら、エラーを見て原因を報告する。原因が直せないときは `git checkout nix/flake.lock` で戻すか、ユーザーに確認する。

### lazy

```bash
nvim --headless "+Lazy! update" +qa                      # 全部
nvim --headless "+Lazy! update conform.nvim trouble.nvim" +qa   # 一部
```

`lazy-lock.json` が更新される（`~/.config/nvim` は dotfiles への symlink）。treesitter の `build = ":TSUpdate"` もここで走る。

### mason

```bash
nvim --headless "+Lazy! load mason.nvim" +'lua
  local r = require("mason-registry")
  r.refresh(function()
    local pending = 0
    for _, p in ipairs(r.get_installed_packages()) do
      if p:get_installed_version() ~= p:get_latest_version() then
        pending = pending + 1
        p:install({}, function() pending = pending - 1 end)
      end
    end
    vim.wait(300000, function() return pending == 0 end, 500)
    vim.cmd("qa!")
  end)'
```

一部だけ更新するなら、ループに名前の条件を足す。

### mise

```bash
mise upgrade            # 一部だけなら: mise upgrade node python
```

## 5. 動作確認

- 再度 `scripts/check.sh <更新した区分>` を実行し、選んだ項目が `up-to-date` になったことを確かめる。
- nvim を更新したら `nvim --headless +qa` がエラーなしで終わることを確かめる。あわせて `nvim --headless "+checkhealth lazy mason nvim-treesitter" "+w! <scratch>/health-after.txt" +qa` を実行し、ERROR（❌）の行を更新前と比べる。そのために、lazy と mason の更新前にも同じコマンドで `health-before.txt` を取っておく。luarocks 未導入の ERROR は以前からあるので、増えたものだけを問題にする。
- nix を更新したら、`home.nix` のパッケージがパスに通っていて、`--version` が新しい値を返すことを確かめる（`git`, `nvim`, `tmux` など変化があったもの）。
- 失敗や確認できなかった項目は、成功扱いにせずそのまま報告する。

## 6. 結果の報告とコミット

更新した項目について、旧→新の対応を一覧で報告する。`git diff --stat` で変わったファイル（`nix/flake.lock`, `config/nvim/lazy-lock.json`）も示す。

コミットは自動ではしない。「コミットしますか」と確認し、了承されたら変更したロックファイルだけを add してコミットする。ほかの未コミット変更は含めない。メッセージは既存の履歴に合わせて、小文字始まりの英語の短い 1 行にする（例: `bump flake.lock (nixpkgs, home-manager)`, `bump lazy-lock.json`）。

# 実行環境: EVO-X3（Windows 11 + WSL2 Ubuntu）

この PC では、処理の内容に応じて WSL と Windows のどちらで実行するかを判断すること。

## ハードウェア
- CPU: AMD Ryzen AI Max+ 395（32 スレッド）。WSL からもほぼそのままの性能で使える。
- GPU: AMD Radeon 8060S（内蔵 GPU）。**WSL からは使えない**
  （ROCm/CUDA なし、OpenGL は llvmpipe による CPU 描画）。
- WSL のメモリには上限がある（`C:\Users\joe-re\.wslconfig`。現在値は `free -g` で確認）。大きな並列ビルドでは注意する。

## どちらで実行するか
- **Windows 側**: GPU が必要な処理。
  - 動画の GPU エンコード（`ffmpeg.exe -c:v h264_amf` など）
  - AI モデルの推論・ローカル LLM（Windows で動かし、WSL からは `localhost` の API で使う。WSL は mirrored モード）
  - Flutter の Windows / Android ビルド、Android エミュレータ
- **WSL 側**: CPU だけで済む処理（通常の開発、テスト、CPU エンコードなど）。

## Windows のプログラムの呼び方
- WSL から直接実行できる: `powershell.exe -NoProfile -Command "..."`、`cmd.exe /c "..."`、`*.exe`。
- `cmd.exe` は WSL 側のディレクトリを作業ディレクトリにできないので、`cd /mnt/c/...` してから呼ぶ。
- パスは `wslpath -w`（WSL → Windows）/ `wslpath -u`（Windows → WSL）で変換して渡す。
- 出力が文字化けするときは PowerShell で `[Console]::OutputEncoding = [Text.Encoding]::UTF8` を設定する。
- 起動したままにする GUI アプリや常駐プロセスは `Start-Process` で起動する（直接起動すると WSL 側が終了を待ち続ける）。

## ファイルの置き場所
- **ファイルは処理するプログラムと同じ側に置く。** Windows のプログラムで処理するファイルは
  `/mnt/c/...`（例: `C:\work\...`）に、WSL で処理するファイルは `~/` 以下に置く。
- WSL から `/mnt/c` のファイルを大量に読み書きすると遅い（逆も同様）。同じプロジェクトを両側から直接操作しない。

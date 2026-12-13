# ACE Music V1 Flash を Intel N100 の内蔵GPUで動かす（非公式の検証）

> [!IMPORTANT]
> **これは個人による非公式の検証です。** ACE Music の開発元とは関係がなく、動作の保証もありません。
> ここでの不具合を公式リポジトリに報告しないでください。

- ACE Music: <https://acemusic.ai>
- 公式リポジトリ: <https://github.com/ACE-Music/ACE-Music-V1-Flash>
- 公式モデル: <https://huggingface.co/ACE-Music/ACE-Music-V1-Flash>

NVIDIA GPUのないミニPC（Intel N100、メモリ12GiB）で、公式のC++バックエンド（Vulkan版）を使って曲を生成した記録と、同じことをするためのスクリプトです。モデルの重みは含みません。

## 結果

**10秒の曲が約7分45秒で生成できました。** 動きますが遅いので、短い曲の試作向きです。

| 段階（10秒の曲） | 実行場所 | 時間 |
|---|---|---|
| 言語モデル（読み込み、曲の構成、音楽トークン） | 内蔵GPU | 約94秒 |
| DiT（読み込みを含む） | 内蔵GPU | 約119秒 |
| デコーダー | 内蔵GPU | 約251秒 |
| **合計** | | **約465秒（約7分45秒）** |

ほかに確認したこと:

- ブラウザの画面から作った10秒の曲は、約8分16秒でした。
- 約51秒の曲も最後まで処理でき、約36分でした（サービス起動時の試し生成での計測。音は聴いていません）。
- 音楽トークンの生成は毎秒約5.6〜5.9個です。再生に追いつくには毎秒25個必要なので、リアルタイム再生はできません。

### 検証環境

| 項目 | 内容 |
|---|---|
| CPU / GPU | Intel N100（4コア）/ 内蔵 Intel UHD Graphics（ドライバー 31.0.101.3677） |
| メモリ | 12GiB（Windowsから見えるのは11.75GiB） |
| OS | Windows 11 Home |
| Python | 3.14（64bit） |
| ACE Music | v0.1.1、言語モデル Q4_K_M、DiT Q8_0、デコーダー F16 |

## 工夫した点

1. **DiTをQ8_0に量子化**: 公式手順のF16のままだと、DiTだけでGPUメモリを約4.7GB使います。このPCの内蔵GPUが使えるのは約6GBまでで、続くデコーダーが載らず失敗しました。Q8_0なら約2.6GBになり、両方載ります。
2. **モデルを1つずつ読み込む**: `--staged` を付け、言語モデルを終了してから音声側を読み込みます。
3. **変換時のメモリを節約**: 公式の変換スクリプトは変更せず、途中のデータをメモリではなくディスクに置きます。

> [!NOTE]
> DiTの量子化は公式の手順にはありません。公式の `convert_dit.py` はF16だけに対応し、付属の `llama-quantize` はDiTを扱えませんが、v0.1.1のC++プログラムはQ8_0のファイルをそのまま読み込めました。今後のバージョンでも使えるとは限りません。F16との音質比較はしていません。

## 必要なもの

- Intel N100 か近い性能のPC、メモリ12GiB以上（8GiBでは試していません）
- Windows 11（64bit）と、新しめの Intel グラフィックスドライバー
- [Python](https://www.python.org/downloads/) 3.12〜3.14（64bit）。動作確認は3.14のみです
- インターネット接続（合計 約11GBのダウンロード）
- **空き容量**

| 時点 | 容量の目安 |
|---|---|
| 準備中（一時的） | **約27GB**（スクリプトは32GiB以上の空きを求めます） |
| 準備後 | **約6GB**（うちモデル約5.2GiB） |

### メモリとページファイルの注意

- **始める前に、ブラウザやチャットアプリなどを閉じてください。** 生成中の空きメモリは、最小で0.3〜0.4GiBまで減りました（ほかのアプリも動いている状態）。生成中はPCが重くなります。
- ページファイルは「システム管理サイズ」（検証時は約7.75GB）のままで動きました。**無効にしている場合は有効にしてください。**
- メモリの確保に失敗する場合は、16GBに増やす方法があります。`Win + R` →  `SystemPropertiesPerformance` → 「詳細設定」→ 仮想メモリの「変更」で、自動管理のチェックを外し、C: の「カスタム サイズ」の初期サイズと最大サイズに `16384` を入力し、**「設定」を押してから**「OK」で閉じて再起動します。物理メモリが増えるわけではないので、速くはなりません。

## 手順

### 1. このフォルダを置く

空白や日本語を含まない場所に置きます（例: `C:\acemusic-n100`）。以下のコマンドは、そのフォルダで開いた PowerShell で実行します。

### 2. 準備する

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\setup.ps1
```

次のことを自動で行います。検証環境では、重みのダウンロードを除いて約11分でした。

1. 公式リリース v0.1.1 のプログラムとソースを取得
2. [公式の Hugging Face](https://huggingface.co/ACE-Music/ACE-Music-V1-Flash) から重みを取得（約9.8GiB）し、ハッシュを確認
3. 言語モデルを Q4_K_M、DiT を Q8_0、デコーダーを F16 の GGUF に変換
4. 元の重み、中間ファイル、変換用の環境を削除

途中で止まった場合は、同じコマンドで続きから再開できます。重みを使うことで、[ACE Music v1 Flash Community License Agreement](https://huggingface.co/ACE-Music/ACE-Music-V1-Flash/blob/main/LICENSE) に従うことになります。先に確認してください。

| オプション | 内容 |
|---|---|
| `-Weights <フォルダ>` | ダウンロード済みの公式の重み（`lm`、`dit`、`decoder` を含むフォルダ）を使う。変更も削除もしません |
| `-KeepWeights` | ダウンロードした元の重みを残す（約9.8GiB） |
| `-Python <パス>` | 使用する `python.exe` を指定する |

### 3. 10秒の曲を作る

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\run-test.ps1 -Duration 10
```

`runs\<ID>\music.wav` に保存されます。最後に所要時間と空きメモリの最小値が表示されます。中止は `Ctrl+C` です。

曲の内容は `-Caption`、`-Lyrics`、`-Seed` で変えられます。

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\run-test.ps1 -Duration 10 -Caption "Calm acoustic guitar, slow tempo" -Seed 7
```

### 4. ブラウザから操作する

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\serve.ps1
```

起動したら <http://127.0.0.1:23765> を開きます。画面は日本語に対応しています。このPCからだけ接続でき、終了は `Ctrl+C` です。曲は `songs` フォルダに保存されます。

- **「目標の長さ（秒）」に、必ず `10` などの短い値を入れてください**（作曲欄の下のほうの「高度な設定」の中にあります）。空欄だとモデルが長さを決めるため、数時間かかるおそれがあります。
- 公式のサービスは、起動のたびに約51秒の曲を試し生成します。N100では約36分かかるため、`serve.ps1` はこれを省きます。`setup.ps1` が手元の `src\acemusic\engine.py` を1か所だけ変更しており、`-Warmup` を付けると公式と同じ動作になります。
- 同じシードでも、`run-test.ps1` で作った曲と同じ音にはなりませんでした。
- 確認したのは、説明文と長さを入れて1曲生成し、ダウンロードするところまでです。カバー作成や楽譜の編集などは試していません。

## うまくいかないとき

| 症状 | 対処 |
|---|---|
| `ErrorOutOfDeviceMemory` が出る | ほかのアプリを閉じてやり直す。`models\gguf\dit.gguf` が約3.5GiBか（Q8_0になっているか）確認する |
| PCが極端に重い、途中で止まる | 曲を短くする。ページファイルが有効か確認する |
| Python が見つからない | python.org 版を入れるか、`-Python` で `python.exe` を指定する |
| 最初からやり直したい | `work` と `models` フォルダを消して `setup.ps1` を実行する |

## ファイル

| ファイル | 内容 |
|---|---|
| `scripts/setup.ps1` | ダウンロード、変換、量子化、後片付け |
| `scripts/run-test.ps1` | 1曲生成し、時間とメモリを表示 |
| `scripts/serve.ps1` | ブラウザ用サービスの起動 |
| `scripts/quantize_dit.py` | DiTのGGUF（F16）をQ8_0に量子化 |
| `scripts/lowmem_convert.py` | 公式の変換スクリプトを省メモリで実行 |

すべて消すときは、このフォルダを削除するだけです。

## ライセンスとクレジット

- 音楽生成モデル: [ACE Music](https://acemusic.ai) v1 Flash。重みは [ACE Music v1 Flash Community License Agreement](https://huggingface.co/ACE-Music/ACE-Music-V1-Flash/blob/main/LICENSE)、ソースコードは [Apache License 2.0](https://github.com/ACE-Music/ACE-Music-V1-Flash/blob/main/LICENSE) です。
- 変換には [llama.cpp](https://github.com/ggml-org/llama.cpp)（MIT License）を使います。
- 変換したモデルを再配布する場合は、重みのライセンスの条件を確認してください。このリポジトリには重みを入れないでください（`.gitignore` で除外しています）。

検証日: 2026年12月13日

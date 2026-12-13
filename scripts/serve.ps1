# ブラウザから操作するためのサービスを起動します（非公式）。Ctrl+C で終了します
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts\serve.ps1
#
# 起動後、ブラウザで http://127.0.0.1:23765 を開いてください。このPCからだけ接続できます。
#
#   -Warmup   公式と同じ起動時の試し生成を行う（N100では約36分かかります）
param([int]$Port = 23765, [switch]$Warmup)
$root = Split-Path $PSScriptRoot
$env:ACEMUSIC_CPP_DIR = "$root\bin"
$env:ACEMUSIC_PYTHON = "$root\venv\Scripts\python.exe"
$env:PYTHONPATH = "$root\src"
$env:PYTHONUTF8 = '1'
$env:ACEMUSIC_N100_SKIP_WARMUP = if ($Warmup) { '0' } else { '1' }
# 設定ファイルをホームフォルダではなく、このフォルダの中に置く
$env:XDG_CONFIG_HOME = "$root\config"
$env:XDG_DATA_HOME = "$root\data"
& "$root\app\acemusic.exe" serve --backend cpp --bits 4 --staged --fixed-window --models "$root\models" --out "$root\songs" --port $Port
exit $LASTEXITCODE

# ACE Music V1 Flash を Intel N100 の内蔵GPUで動かすための準備（非公式）
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts\setup.ps1
#
# 公式のプログラムと重みをダウンロードし、GGUFに変換・量子化して models\ に置きます。
# 生成物はすべてこのフォルダの中に入ります。途中で止まったら、同じコマンドで続きから再開できます。
#
#   -Weights DIR   ダウンロード済みの公式の重み（lm\ dit\ decoder\ を含むフォルダ）を使う。読むだけで、変更も削除もしません
#   -KeepWeights   このスクリプトがダウンロードした元の重みを、変換後も残す
#   -Python PATH   使用する python.exe（3.12〜3.14、64bit）。省略すると自動で探します
param(
    [string]$Weights = '',
    [switch]$KeepWeights,
    [string]$Python = ''
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$root = Split-Path $PSScriptRoot
$work = "$root\work"          # 最後に削除する作業フォルダ
$gguf = "$root\models\gguf"
$env:PYTHONUTF8 = '1'

# 検証に使ったバージョンに固定
$release = 'v0.1.1'
$base = "https://github.com/ACE-Music/ACE-Music-V1-Flash"
$modelRevision = '24af681c6be59f85cca8213a898de2e0b854ea04'
$modelRepo = 'ACE-Music/ACE-Music-V1-Flash'
$llama = 'ed2153e708de813c35559102aed43b3085179c27'
$packages = @{
    'acemusic-cpp-windows-x64-vulkan.zip' = '3ab0d78f9fd1ab0c52f440e1de2a47abf928fcbf82fd2e9bb3b80578d26cd786'
    'acemusic-windows-amd64.zip'          = '1e0a8d0fa4d1ea898d297ab88a7daf48e61bb10fc186f991f806470c2fba3eaa'
}

function Show-Step($text) { Write-Host "`n== $text" -ForegroundColor Cyan }
function Assert-Exit($what) { if ($LASTEXITCODE -ne 0) { throw "$what に失敗しました（終了コード $LASTEXITCODE）" } }
function Get-File($url, $path) {
    curl.exe -fL --retry 5 --retry-delay 3 -C - -o "$path.part" $url
    Assert-Exit "ダウンロード: $url"
    Move-Item -Force "$path.part" $path
}

Show-Step '環境の確認'
if ($root -match '[^\x21-\x7e]') { throw "空白や日本語を含まないフォルダに置いてください（例: C:\acemusic-n100）。現在: $root" }
# 「python」が Microsoft Store への案内だけの場合があるので、実際に起動できるものを探す
$found = $null
$candidates = if ($Python) { , @($Python) } else { @('py', '-3.14'), @('py', '-3.13'), @('py', '-3.12'), @('python') }
foreach ($candidate in $candidates) {
    if (-not (Get-Command $candidate[0] -ErrorAction SilentlyContinue)) { continue }
    $extra = @($candidate | Select-Object -Skip 1)
    $answer = & $candidate[0] @extra -c "import sys, struct; print('%d.%d %d|%s' % (*sys.version_info[:2], struct.calcsize('P') * 8, sys.executable))" | Select-Object -Last 1
    if ($LASTEXITCODE -eq 0 -and $answer -match '^(3\.(12|13|14)) 64\|(.+)$') { $version = $Matches[1]; $found = $Matches[3]; break }
}
if (-not $found) { throw 'Python 3.12〜3.14（64bit）が見つかりません。https://www.python.org/downloads/ から入れるか、-Python で python.exe の場所を指定してください' }
$Python = $found
$needed = if ($Weights) { 22 } else { 32 }
$free = (Get-Item $root).PSDrive.Free / 1GB
'Python {0} / 空き容量 {1:N1} GiB（必要な目安 {2} GiB）' -f $version, $free, $needed
if ($free -lt $needed -and -not (Test-Path $work)) { throw '空き容量が足りません' }
New-Item -ItemType Directory -Force $work, "$work\tmp", $gguf, "$root\models\lm\loop" | Out-Null
$env:TEMP = "$work\tmp"; $env:TMP = "$work\tmp"

Show-Step '公式プログラムの取得'
foreach ($name in $packages.Keys) {
    $folder = if ($name -like '*cpp*') { "$root\bin" } else { "$root\app" }
    if (Test-Path "$folder\*.exe") { continue }
    Get-File "$base/releases/download/$release/$name" "$work\$name"
    if ((Get-FileHash "$work\$name").Hash -ne $packages[$name]) { throw "$name のハッシュが一致しません" }
    Expand-Archive "$work\$name" $folder -Force
}
if (-not (Test-Path "$root\src\acemusic")) {
    Get-File "$base/archive/refs/tags/$release.tar.gz" "$work\src.tar.gz"
    New-Item -ItemType Directory -Force "$root\src" | Out-Null
    tar.exe -xzf "$work\src.tar.gz" -C "$root\src" --strip-components 1
    Assert-Exit 'ソースの展開'
}
# ブラウザ用サービスは起動のたびに約51秒の曲を試し生成し、N100では約36分かかる。
# 環境変数 ACEMUSIC_N100_SKIP_WARMUP=1 のときだけ省けるように、手元のソースを1か所変更する
$engine = "$root\src\acemusic\engine.py"
$text = [IO.File]::ReadAllText($engine)
if (-not $text.Contains('ACEMUSIC_N100_SKIP_WARMUP')) {
    $before = "                self.pipeline.run(warm)`n                self.check_warmup(warm)`n"
    $after = "                # Local change (unofficial N100 scripts): the warm-up song takes 36 minutes there.`n" +
        "                if os.environ.get(`"ACEMUSIC_N100_SKIP_WARMUP`") != `"1`":`n" +
        "                    self.pipeline.run(warm)`n                    self.check_warmup(warm)`n"
    if (-not $text.Contains($before)) { throw 'engine.py の内容が想定と違います' }
    [IO.File]::WriteAllText($engine, $text.Replace($before, $after))
}

Show-Step '実行用の Python 環境'
$run = "$root\venv\Scripts\python.exe"
if (-not (Test-Path $run)) { & $Python -m venv "$root\venv"; Assert-Exit 'venv の作成' }
& $run -m pip install -q --no-cache-dir --disable-pip-version-check 'numpy>=2.3' 'scipy>=1.18' 'pyyaml>=6.0' 'soundfile>=0.13' 'tinytag>=2.3' 'loguru>=0.7' 'py3langid>=0.3,<0.4'
Assert-Exit 'pip install'

$done = -not (@('gguf\lm-Q4_K_M.gguf', 'gguf\lm.gguf', 'gguf\dit.gguf', 'gguf\decoder.gguf', 'lm\config.json', 'dit\config.json', 'decoder\config.json') | Where-Object { -not (Test-Path "$root\models\$_") })
if (-not $done) {
    Show-Step '変換用の Python 環境と llama.cpp（最後に削除します）'
    $source = "$work\llama"
    if (-not (Test-Path "$source\convert_hf_to_gguf.py")) {
        Get-File "https://github.com/ggml-org/llama.cpp/archive/$llama.tar.gz" "$work\llama.tar.gz"
        New-Item -ItemType Directory -Force $source | Out-Null
        tar.exe -xzf "$work\llama.tar.gz" -C $source --strip-components 1
        Assert-Exit 'llama.cpp の展開'
    }
    $convert = "$work\venv\Scripts\python.exe"
    if (-not (Test-Path $convert)) { & $Python -m venv "$work\venv"; Assert-Exit 'venv の作成' }
    & $convert -m pip install -q --no-cache-dir --disable-pip-version-check -r "$source\requirements\requirements-convert_hf_to_gguf.txt" 'loguru>=0.7'
    Assert-Exit 'pip install（変換用）'

    if (-not $Weights) {
        Show-Step "公式の重みをダウンロード（約9.8GiB: https://huggingface.co/$modelRepo ）"
        $Weights = "$work\weights"
        $list = "$work\files.json"
        curl.exe -fsSL -o $list "https://huggingface.co/api/models/$modelRepo/tree/${modelRevision}?recursive=true"
        Assert-Exit 'ファイル一覧の取得'
        $files = (Get-Content $list -Raw -Encoding UTF8 | ConvertFrom-Json) | Where-Object { $_.type -eq 'file' -and $_.path -match '^(lm|decoder)/|^dit/(config\.json|weights\.safetensors)$' }
        foreach ($file in $files) {
            $path = Join-Path $Weights $file.path
            if ((Test-Path $path) -and (Get-Item $path).Length -eq $file.size) { continue }
            New-Item -ItemType Directory -Force (Split-Path $path) | Out-Null
            Write-Host $file.path
            Get-File "https://huggingface.co/$modelRepo/resolve/$modelRevision/$($file.path)" $path
            if ($file.lfs -and (Get-FileHash $path).Hash -ne $file.lfs.oid) {
                Remove-Item $path
                throw "$($file.path) のハッシュが一致しません。もう一度実行してください"
            }
        }
    }
    foreach ($name in 'lm\model.safetensors', 'lm\loop\weights.safetensors', 'dit\weights.safetensors', 'decoder\weights.safetensors') {
        if (-not (Test-Path "$Weights\$name")) { throw "重みが見つかりません: $Weights\$name" }
    }
    # 起動時に読まれる設定とトークナイザー（大きな重みは不要）
    Get-ChildItem "$Weights\lm" -File | Where-Object Name -ne 'model.safetensors' | Copy-Item -Destination "$root\models\lm" -Force
    Copy-Item "$Weights\lm\loop\*" "$root\models\lm\loop" -Force
    foreach ($name in 'dit', 'decoder') {
        New-Item -ItemType Directory -Force "$root\models\$name" | Out-Null
        Copy-Item "$Weights\$name\config.json" "$root\models\$name" -Force
    }

    $env:PYTHONPATH = "$source\gguf-py"
    $lowmem = "$PSScriptRoot\lowmem_convert.py"
    $tools = "$root\src\src\cpp\convert"

    if (-not (Test-Path "$gguf\lm-Q4_K_M.gguf")) {
        Show-Step '言語モデル: GGUFへ変換し、Q4_K_M に量子化'
        & $convert "$source\convert_hf_to_gguf.py" "$Weights\lm" --outfile "$work\lm-24.gguf" --outtype f16 | Select-Object -Last 1
        Assert-Exit '言語モデルの変換 (1/3)'
        & $convert $lowmem "$tools\convert_lm.py" --gguf "$work\lm-24.gguf" --lm "$Weights\lm" --out "$work\lm-f16.gguf"
        Assert-Exit '言語モデルの変換 (2/3)'
        Remove-Item "$work\lm-24.gguf"
        & "$root\bin\llama-quantize.exe" "$work\lm-f16.gguf" "$work\lm-q4.gguf" Q4_K_M | Select-Object -Last 2
        Assert-Exit '言語モデルの量子化 (3/3)'
        Remove-Item "$work\lm-f16.gguf"
        Move-Item "$work\lm-q4.gguf" "$gguf\lm-Q4_K_M.gguf"
    }
    # 音声側は語彙を読むために lm.gguf という名前を要求する。同じファイルへのハードリンクなので容量は増えない
    if (-not (Test-Path "$gguf\lm.gguf")) { New-Item -ItemType HardLink -Path "$gguf\lm.gguf" -Target "$gguf\lm-Q4_K_M.gguf" | Out-Null }

    if (-not (Test-Path "$gguf\decoder.gguf")) {
        Show-Step 'デコーダー: GGUFへ変換 (F16)'
        & $convert $lowmem "$tools\convert_audio_decoder.py" --decoder "$Weights\decoder" --out "$work\decoder.gguf" --f16
        Assert-Exit 'デコーダーの変換'
        Move-Item "$work\decoder.gguf" "$gguf\decoder.gguf"
    }
    if (-not (Test-Path "$gguf\dit.gguf")) {
        Show-Step 'DiT: GGUFへ変換し、Q8_0 に量子化（非公式）'
        & $convert $lowmem "$tools\convert_dit.py" --dit "$Weights\dit" --out "$work\dit-f16.gguf"
        Assert-Exit 'DiT の変換'
        & $convert "$PSScriptRoot\quantize_dit.py" "$work\dit-f16.gguf" "$work\dit-q8.gguf" Q8_0
        Assert-Exit 'DiT の量子化'
        Remove-Item "$work\dit-f16.gguf"
        Move-Item "$work\dit-q8.gguf" "$gguf\dit.gguf"
    }
}

Show-Step '後片付け'
if ($KeepWeights -and (Test-Path "$work\weights")) {
    Get-ChildItem $work | Where-Object Name -ne 'weights' | Remove-Item -Recurse -Force -Confirm:$false
    "元の重みは $work\weights に残しました"
} else {
    Remove-Item $work -Recurse -Force -Confirm:$false
}
Get-ChildItem $gguf | Select-Object Name, @{n = 'MiB'; e = { [int]($_.Length / 1MB) } } | Format-Table -AutoSize
Write-Host '準備ができました。次のコマンドで10秒の曲を作れます:' -ForegroundColor Green
'  powershell -NoProfile -ExecutionPolicy Bypass -File scripts\run-test.ps1 -Duration 10'

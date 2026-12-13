# 1曲生成し、所要時間とメモリの使用状況を表示します（非公式）
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts\run-test.ps1 -Duration 10
#
#   -AudioDevice CPU   DiT とデコーダーをCPUで実行する（未検証）
param(
    [double]$Duration = 10,
    [string]$Caption = 'Warm instrumental jazz piano trio, relaxed tempo, soft brushed drums and upright bass',
    [string]$Lyrics = '',
    [int]$Seed = 42,
    [string]$AudioDevice = ''
)
$root = Split-Path $PSScriptRoot
$env:ACEMUSIC_CPP_DIR = "$root\bin"
$env:PYTHONPATH = "$root\src"
$env:PYTHONUTF8 = '1'
# --staged: 言語モデルを終了してから音声側を読み込む。メモリ12GiBでは必須
$arguments = @('-m', 'acemusic.generate', '--backend', 'cpp', '--bits', '4', '--staged', '--whole-song',
    '--models', "$root\models", '--out', "$root\runs", '--duration', $Duration, '--seed', $Seed,
    '--caption', $Caption)
if ($Lyrics) { $arguments += @('--lyrics', $Lyrics) }
if ($AudioDevice) { $arguments += @('--audio-device', $AudioDevice) }

# 生成中の空きメモリを5秒ごとに記録
$sampler = Start-Job {
    while ($true) {
        $os = Get-CimInstance Win32_OperatingSystem
        [pscustomobject]@{ Free = $os.FreePhysicalMemory / 1MB; Commit = ($os.TotalVirtualMemorySize - $os.FreeVirtualMemory) / 1MB }
        Start-Sleep 5
    }
}
$watch = [Diagnostics.Stopwatch]::StartNew()
& "$root\venv\Scripts\python.exe" @arguments
$code = $LASTEXITCODE
$watch.Stop()
Stop-Job $sampler
$samples = Receive-Job $sampler
Remove-Job $sampler
$free = $samples | Measure-Object Free -Minimum
$commit = $samples | Measure-Object Commit -Maximum
'終了コード {0} / 所要時間 {1:N0} 秒 / 空きメモリの最小値 {2:N2} GiB / コミットの最大値 {3:N2} GiB' -f $code, $watch.Elapsed.TotalSeconds, $free.Minimum, $commit.Maximum
exit $code

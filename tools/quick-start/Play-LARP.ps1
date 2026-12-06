param(
    [string]$RuntimeRoot,
    [string]$GameExe,
    [switch]$CheckOnly,
    [switch]$NvidiaSetup
)

$ErrorActionPreference = 'Stop'

function Read-PathFile($File) {
    if (Test-Path -LiteralPath $File -PathType Leaf) {
        ([string](Get-Content -LiteralPath $File -TotalCount 1)).Trim()
    }
}

function Find-Game($Path) {
    if ($Path -and (Test-Path -LiteralPath $Path -PathType Container)) {
        $Path = Join-Path $Path 'game_scarlett_master.exe'
    }
    if ($Path -and (Test-Path -LiteralPath $Path -PathType Leaf) -and
        [IO.Path]::GetFileName($Path) -ieq 'game_scarlett_master.exe') {
        (Resolve-Path -LiteralPath $Path).Path
    }
}

try {
    $patch = Join-Path $PSScriptRoot 'patch\larp.exe'
    if (-not (Test-Path -LiteralPath $patch -PathType Leaf)) {
        throw 'Extract the whole Quick Start ZIP before opening Play LARP.cmd.'
    }
    if ($NvidiaSetup) {
        $current = & $patch nv-profile
        $current | Write-Host
        if (($current -join "`n") -match 'shader heap 2048 MiB') { return }
        if (Get-Process -Name larp -ErrorAction SilentlyContinue) { throw 'Close LARP before changing the NVIDIA profile.' }
        $setup = Start-Process -FilePath $patch -ArgumentList @('nv-profile','--mb','2048') -Verb RunAs -Wait -PassThru
        if ($setup.ExitCode -ne 0) { throw 'NVIDIA setup did not complete.' }
        & $patch nv-profile
        exit $LASTEXITCODE
    }

    $runtimeSetting = Join-Path $PSScriptRoot 'runtime-folder.txt'
    if (-not $RuntimeRoot) { $RuntimeRoot = Read-PathFile $runtimeSetting }
    if (-not $RuntimeRoot) {
        $nearby = Split-Path -Parent $PSScriptRoot
        if (Test-Path -LiteralPath (Join-Path $nearby 'bin\larp.exe') -PathType Leaf) { $RuntimeRoot = $nearby }
    }
    if (-not $RuntimeRoot -or -not (Test-Path -LiteralPath (Join-Path $RuntimeRoot 'bin\larp.exe') -PathType Leaf)) {
        Add-Type -AssemblyName System.Windows.Forms
        $picker = New-Object System.Windows.Forms.FolderBrowserDialog
        $picker.Description = 'Choose the existing LARP folder that contains bin\larp.exe.'
        $picker.ShowNewFolderButton = $false
        try {
            if ($picker.ShowDialog() -ne 'OK') { return }
            $RuntimeRoot = $picker.SelectedPath
        } finally { $picker.Dispose() }
    }

    $RuntimeRoot = (Resolve-Path -LiteralPath $RuntimeRoot).Path
    $baseBin = Join-Path $RuntimeRoot 'bin'
    if (-not (Test-Path -LiteralPath (Join-Path $baseBin 'larp.exe') -PathType Leaf)) {
        throw 'That folder is missing bin\larp.exe. Choose a complete LARP runtime folder.'
    }
    $replacementShaders = Join-Path $baseBin 'shader-replace'
    if (-not (Get-ChildItem -LiteralPath $replacementShaders -Filter '*.dxil' -File -ErrorAction SilentlyContinue | Select-Object -First 1)) {
        throw 'The selected LARP runtime is missing bin\shader-replace. Use the full Windows runtime.'
    }

    $gameSetting = Join-Path $PSScriptRoot 'game-path.txt'
    $title = Find-Game $GameExe
    if (-not $title) { $title = Find-Game (Read-PathFile $gameSetting) }
    if (-not $title) { $title = Find-Game (Read-PathFile (Join-Path $RuntimeRoot 'game-dir.txt')) }
    if (-not $title) {
        Add-Type -AssemblyName System.Windows.Forms
        $picker = New-Object System.Windows.Forms.OpenFileDialog
        $picker.Title = 'Choose game_scarlett_master.exe from your game folder.'
        $picker.Filter = 'LARP title executable|game_scarlett_master.exe'
        try {
            if ($picker.ShowDialog() -ne 'OK') { return }
            $title = Find-Game $picker.FileName
        } finally { $picker.Dispose() }
    }
    if (-not $title) { throw 'Choose game_scarlett_master.exe to continue.' }

    if ($CheckOnly) {
        Write-Host "Checked runtime at $RuntimeRoot"
        Write-Host "Checked game at $title"
        return
    }
    if (Get-Process -Name larp -ErrorAction SilentlyContinue) {
        throw 'Close the running LARP window before opening Quick Start.'
    }

    [IO.File]::WriteAllText($runtimeSetting, $RuntimeRoot)
    [IO.File]::WriteAllText($gameSetting, $title)
    $bin = Join-Path $PSScriptRoot 'runtime'
    $logs = Join-Path $PSScriptRoot 'logs'
    New-Item -ItemType Directory -Force -Path $bin, $logs | Out-Null
    Copy-Item -LiteralPath $patch -Destination (Join-Path $bin 'larp.exe') -Force
    foreach ($name in @('SDL3.dll', 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll', 'D3D12')) {
        $source = Join-Path $baseBin $name
        if (Test-Path -LiteralPath $source) { Copy-Item -LiteralPath $source -Destination $bin -Force -Recurse }
    }

    Get-ChildItem Env:LARP_* | ForEach-Object { Remove-Item -LiteralPath "Env:$($_.Name)" }
    Remove-Item Env:SDL_GAMECONTROLLER_IGNORE_DEVICES_EXCEPT -ErrorAction SilentlyContinue
    $env:LARP_CACHE_DIR = Join-Path $RuntimeRoot 'cache'
    $env:LARP_DATA_DIR = Join-Path $RuntimeRoot 'data'
    $env:LARP_SHADER_REPLACE = $replacementShaders
    $env:LARP_DLSS_PATH = Join-Path $baseBin 'dlss'
    $env:LARP_FSR_PATH = Join-Path $baseBin 'fsr'
    $env:LARP_DISPLAY_MODE = 'borderless'
    $env:LARP_RESOLUTION = '1920x1080'
    $env:LARP_DLSS_PRESET = 'K'
    $env:LARP_KEEP_WARM_PIPELINES = '1'
    $env:LARP_PIPELINE_WAIT_MS = '0'
    $env:LARP_FG_PACE_MADE = '0'
    $env:LARP_PERF_OVERLAY = '1'
    $env:LARP_PROMPTS = 'auto'
    $env:LARP_DS_TRIGGERS = '1'
    $env:LARP_LOG = 'info'

    $settingsDir = Join-Path $env:LARP_DATA_DIR '7952987A'
    $settings = Join-Path $settingsDir 'settings.ini'
    if (-not (Test-Path -LiteralPath $settings -PathType Leaf)) {
        $gpu = Get-CimInstance -ClassName Win32_VideoController -ErrorAction SilentlyContinue
        $hasDlss = (Test-Path -LiteralPath (Join-Path $env:LARP_DLSS_PATH 'nvngx_dlss.dll') -PathType Leaf) -and
            ($gpu.Name -match 'NVIDIA.*RTX')
        $upscaler = if ($hasDlss) { 'dlss' } else { 'fsr' }
        $reflex = if ($hasDlss) { 'on' } else { 'off' }
        New-Item -ItemType Directory -Force -Path $settingsDir | Out-Null
        $defaults = @('frame_rate = 30', "upscaler = $upscaler", 'upscaler_mode = performance', 'frame_generation = 2x', 'frame_generator = fsr', "reflex = $reflex", 'motion_blur = off')
        [IO.File]::WriteAllLines($settings, [string[]]$defaults)
    }

    $log = Join-Path $logs 'play.log'
    $stderr = Join-Path $logs 'play.err.log'
    Write-Host 'Starting LARP at 1080p in the Series S profile. F10 opens the settings.'
    Write-Host 'The first warm-up can take a while. Leave the pipeline cache in place for later launches.'
    $arguments = @('run', ('"' + $title + '"'), '--execute', '--console', 'series-s', '--', '-skipToIIS')
    $process = Start-Process -FilePath (Join-Path $bin 'larp.exe') -WorkingDirectory $RuntimeRoot `
        -ArgumentList $arguments -NoNewWindow -PassThru -RedirectStandardOutput $log -RedirectStandardError $stderr
    $null = $process.Handle
    $process.WaitForExit()
    if ($process.ExitCode -ne 0) { Write-Host "LARP exited with code $($process.ExitCode). See $stderr" }
    exit $process.ExitCode
} catch {
    Write-Host $_.Exception.Message -ForegroundColor Red
    exit 1
}

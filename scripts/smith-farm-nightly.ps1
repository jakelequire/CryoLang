# Run the nightly CryoSmith farm: build the compiler under test, CryoSmith
# and CryoGate from this checkout, then `cryogate smith-farm` with the
# settings of tools/CryoSmith/farm/nightly.psd1 (or the file -Configuration
# names).  The scheduled task that starts it at 01:00 is registered by hand;
# scripts/README.md gives the command.
#
# The findings directory gets the host file the farm reads (`farm-host`,
# written from the configuration when it is missing, and never overwritten,
# so it can be tuned in place) and a transcript of each night,
# `nightly-<date>.log`.  The exit is the farm's: 0 when it met nothing new,
# 1 on a new finding or a stop short, 2 on a usage error; a failed build
# exits with make's status.

param([string] $Configuration = '')

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (-not $Configuration) { $Configuration = Join-Path $root 'tools/CryoSmith/farm/nightly.psd1' }
$settings = Import-PowerShellDataFile -Path $Configuration

# A path from the configuration: environment variables expanded, and
# relative to the repository's root unless absolute.
function Resolve-FarmPath([string] $path) {
    $expanded = [Environment]::ExpandEnvironmentVariables($path)
    if ([IO.Path]::IsPathRooted($expanded)) { return $expanded }
    return (Join-Path $root $expanded)
}

$work = Resolve-FarmPath $settings.Work
$findings = Resolve-FarmPath $settings.Findings
$null = New-Item -ItemType Directory -Force -Path $work
$null = New-Item -ItemType Directory -Force -Path $findings
$hostFile = Join-Path $findings 'farm-host'
if (-not (Test-Path $hostFile)) { [IO.File]::WriteAllLines($hostFile, [string[]] $settings.FarmHost) }

$transcript = Join-Path $findings ("nightly-{0}.log" -f (Get-Date -Format 'yyyyMMdd-HHmm'))
$null = Start-Transcript -Path $transcript
try {
    Push-Location $root
    & make cryo cryosmith cryogate
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    # The compiler under test finds no stdlib from the farm's directories on
    # its own, so it is named.
    $farm = @('smith-farm', '--cryo', (Join-Path $root 'compiler/build/cryo.exe'), '--stdlib', (Join-Path $root 'stdlib'))
    foreach ($reference in $settings.References) { $farm += @('--reference', (Resolve-FarmPath $reference)) }
    if ($settings.Interpret) { $farm += '--interpret' }
    if ($settings.Format) { $farm += '--format' }
    $linuxCompiler = $settings.LinuxCompiler
    $linuxStdlib = $settings.LinuxStdlib
    if ($settings.LinuxFromSelfhost) {
        if ($linuxCompiler -or $linuxStdlib) {
            Write-Host 'smith-farm-nightly: LinuxFromSelfhost takes the Linux arm from selfhost-check''s copy; LinuxCompiler and LinuxStdlib must be empty'
            exit 2
        }
        # selfhost-check's Linux arm runs from a copy of this checkout inside
        # WSL, at $HOME/.cache/cryo-selfhost/ and twelve hex digits of the
        # sha256 of the checkout's path (tools/CryoGate/src/selfhost/mirror.cryo);
        # its stage-3 compiler is the compiler under test as the last
        # selfhost-check run from this checkout built it, for Linux.
        $digest = [Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($root))
        $key = (($digest | ForEach-Object { $_.ToString('x2') }) -join '').Substring(0, 12)
        $wslHome = & wsl.exe -e sh -c 'printf %s "$HOME"'
        if ($LASTEXITCODE -ne 0 -or -not $wslHome) {
            Write-Host 'smith-farm-nightly: WSL could not be asked for its home directory, so the Linux arm cannot be found'
            exit 2
        }
        $copy = "$wslHome/.cache/cryo-selfhost/$key"
        $linuxCompiler = "$copy/compiler/build/self/s3/cryo"
        $linuxStdlib = "$copy/stdlib"
        $version = & wsl.exe -e $linuxCompiler version
        if ($LASTEXITCODE -ne 0) {
            Write-Host "smith-farm-nightly: selfhost-check's Linux stage-3 compiler $linuxCompiler does not run; run make selfhost-check in $root first"
            exit 2
        }
        Write-Host "smith-farm-nightly: the Linux arm is $linuxCompiler ($version)"
    }
    if ($linuxCompiler) {
        $farm += @('--linux', $linuxCompiler)
        if ($linuxStdlib) { $farm += @('--linux-stdlib', $linuxStdlib) }
    }
    if ($settings.Mutations -gt 0) { $farm += @('--mutations', [string] $settings.Mutations) }
    $farm += @('--work', $work, '--findings', $findings,
               '--seeds', ("{0}..{1}" -f $settings.FirstSeed, $settings.LastSeed),
               '--hours', [string] $settings.Hours, '--memory-cap', [string] $settings.MemoryCap)
    $farm += '--'
    $farm += $settings.Generation
    & (Join-Path $root 'tools/CryoGate/build/cryogate.exe') @farm
    exit $LASTEXITCODE
} finally {
    Pop-Location
    $null = Stop-Transcript
}

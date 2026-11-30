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
    if ($settings.LinuxCompiler) {
        $farm += @('--linux', $settings.LinuxCompiler)
        if ($settings.LinuxStdlib) { $farm += @('--linux-stdlib', $settings.LinuxStdlib) }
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

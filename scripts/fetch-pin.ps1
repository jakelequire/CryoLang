# fetch-pin - put in place the pinned compiler a sidecar names.
#
#   scripts/fetch-pin.ps1 bin\cryo.exe          # or bin\cryoc.exe, bin\cryo, bin\cryoc
#   scripts/fetch-pin.ps1 -Asset bin\cryo.exe   # print the pin's release asset name
#
# The Windows twin of scripts/fetch-pin.sh, which says where a pin is taken
# from.  The cache is $env:CRYO_PIN_CACHE, by default
# %LOCALAPPDATA%\cryo\pins; the release is under $env:CRYO_PIN_URL.
#
# Exit: 0 when the pin is in place; 1 when no source has it.

param(
    [switch]$Asset,
    [Parameter(Mandatory = $true, Position = 0)][string]$Pin
)

$ErrorActionPreference = 'Stop'

# The digest is taken with .NET, not Get-FileHash: a Windows PowerShell
# started from PowerShell 7 inherits its PSModulePath, finds 7's
# Microsoft.PowerShell.Utility first, cannot load it, and has no Get-FileHash.
function Get-PinDigest([string]$Path) {
    $stream = [System.IO.File]::OpenRead((Resolve-Path -LiteralPath $Path).ProviderPath)
    try {
        $hash = [System.Security.Cryptography.SHA256]::Create().ComputeHash($stream)
    } finally {
        $stream.Dispose()
    }
    return ([System.BitConverter]::ToString($hash) -replace '-', '').ToLowerInvariant()
}

$sidecar = "$Pin.pin.txt"
if (-not (Test-Path -LiteralPath $sidecar)) {
    [Console]::Error.WriteLine("error: $sidecar does not exist: no pin is named for $Pin")
    exit 1
}
$want = ''
foreach ($line in Get-Content -LiteralPath $sidecar) {
    if ($line -match '^sha256:\s*([0-9a-f]{64})') { $want = $Matches[1] }
}
if ($want -eq '') {
    [Console]::Error.WriteLine("error: $sidecar names no sha256")
    exit 1
}
$platform = 'linux-x86_64'
if ($Pin.EndsWith('.exe')) { $platform = 'windows-x86_64.exe' }
# The program pinned: `cryo` (the tool) or `cryoc` (the compiler).
$program = [System.IO.Path]::GetFileName($Pin)
if ($program.EndsWith('.exe')) { $program = $program.Substring(0, $program.Length - 4) }
$name = "$program-pin-$($want.Substring(0, 16))-$platform"
if ($Asset) { Write-Output $name; exit 0 }

$cache = $env:CRYO_PIN_CACHE
if (-not $cache) { $cache = Join-Path $env:LOCALAPPDATA 'cryo\pins' }
$cached = Join-Path $cache $want
New-Item -ItemType Directory -Force -Path $cache | Out-Null

if ((Test-Path -LiteralPath $Pin) -and ((Get-PinDigest $Pin) -eq $want)) {
    if (-not (Test-Path -LiteralPath $cached)) { Copy-Item -LiteralPath $Pin -Destination $cached }
    # Newer than its sidecar, so make takes it as made.
    (Get-Item -LiteralPath $Pin).LastWriteTime = Get-Date
    exit 0
}

if (-not ((Test-Path -LiteralPath $cached) -and ((Get-PinDigest $cached) -eq $want))) {
    $base = $env:CRYO_PIN_URL
    if (-not $base) { $base = 'https://github.com/jakelequire/CryoLang/releases/download/pins' }
    $url = "$base/$name"
    $part = "$cached.part"
    Write-Output "==> fetching $Pin from $url"
    try {
        $ProgressPreference = 'SilentlyContinue'
        Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $part
    } catch {
        Remove-Item -LiteralPath $part -Force -ErrorAction SilentlyContinue
        [Console]::Error.WriteLine("error: no $Pin matching $sidecar is in place or in the cache $cache, and $url could not be fetched")
        exit 1
    }
    if ((Get-PinDigest $part) -ne $want) {
        Remove-Item -LiteralPath $part -Force
        [Console]::Error.WriteLine("error: $url is not the pin $sidecar names: its sha256 differs")
        exit 1
    }
    Move-Item -LiteralPath $part -Destination $cached -Force
}

Copy-Item -LiteralPath $cached -Destination $Pin -Force
Write-Output "==> $Pin is the pin $sidecar names"

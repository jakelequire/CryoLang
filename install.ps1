<#
.SYNOPSIS
    Cryo Programming Language - Windows installer.

.DESCRIPTION
    The one-liner target for Windows:

        irm https://cryolang.org/install.ps1 | iex

    To pass options through the one-liner (a version, -Uninstall):

        & ([scriptblock]::Create((irm https://cryolang.org/install.ps1))) -Version 1.0.0

    Downloads the Windows x86_64 release zip from GitHub Releases (or takes
    a local one with -Archive), verifies its sha256, installs it into
    %USERPROFILE%\.cryo, and adds %USERPROFILE%\.cryo\bin to the User PATH.
    An existing install is replaced whole, also while a program of it runs:
    the new tree is put in place before the old one is removed.

    The install holds cryo.exe, the cryoc.exe compiler it runs, the
    cryolsp.exe language server, the LLVM and OpenSSL DLLs they load, the standard
    library and the runtime.  The compiler finds its standard library and
    runtime beside itself; no environment variable is set.

    Compiling a program links it with a C toolchain.  After installing, the
    installer builds a hello-world with the installed compiler; when that
    fails it offers to install llvm-mingw for the current user with winget
    (install-dependencies.ps1, shipped in the install).

.PARAMETER Version
    Install a specific version, a release (1.0.0) or a pre-release
    (1.0.0-alpha.4081).  Default: the latest GitHub release, and until the
    first one, the latest pre-release (an alpha built from main).

.PARAMETER Archive
    Install this local release zip instead of downloading one.  A sibling
    <zip>.sha256, when present, is checked.

.PARAMETER Prefix
    Install root. Default: $env:USERPROFILE\.cryo

.PARAMETER Uninstall
    Remove the install, its PATH entry, and the archives it built in the
    user's cache.

.PARAMETER NoModifyPath
    Do not modify the User PATH; print the directory to add instead.

.PARAMETER Upgrade
    What `cryo upgrade` runs: replace the install at -Prefix, and leave PATH
    alone.

.PARAMETER Yes
    Install a missing C toolchain without asking.
#>

[CmdletBinding()]
param(
    [string]$Version = "",
    [string]$Archive = "",
    [string]$Prefix  = "",
    [switch]$Uninstall,
    [switch]$NoModifyPath,
    [switch]$Upgrade,
    [switch]$Yes
)

$ErrorActionPreference = "Stop"
$RepoSlug = "jakelequire/CryoLang"

function Info($m) { Write-Host "[info]  $m" -ForegroundColor Cyan }
function Ok($m)   { Write-Host "[ok]    $m" -ForegroundColor Green }
function Warn($m) { Write-Host "[warn]  $m" -ForegroundColor Yellow }
function Die($m)  { Write-Host "[error] $m" -ForegroundColor Red; exit 1 }

# --- target / arch -----------------------------------------------------------
# The machine's architecture: a 32-bit PowerShell on 64-bit Windows (one a
# 32-bit `make` starts) reports x86 for itself, and the machine's in
# PROCESSOR_ARCHITEW6432.
$arch = $env:PROCESSOR_ARCHITECTURE
if ($env:PROCESSOR_ARCHITEW6432) { $arch = $env:PROCESSOR_ARCHITEW6432 }
if ($arch -ne "AMD64") {
    Die "unsupported architecture '$arch'. v1 ships Windows x86_64 only."
}
$target = "windows-x86_64"

if (-not $Prefix) { $Prefix = Join-Path $env:USERPROFILE ".cryo" }
$Prefix = [System.IO.Path]::GetFullPath($Prefix).TrimEnd('\')
if ($Prefix -match '^[A-Za-z]:$') { Die "$Prefix\ is a whole drive. Name a directory with -Prefix <dir>." }
$bindir = Join-Path $Prefix "bin"

# An install the MSI made is the MSI's to change: Apps & Features records
# it, and an upgrade or removal by this script would leave that record
# pointing at files it no longer describes.  A per-user MSI's record is in
# the user's Windows Installer data, not in the Uninstall key.
$userSid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$msiInstall = Get-ChildItem "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Installer\UserData\$userSid\Products" -ErrorAction SilentlyContinue |
    ForEach-Object { Get-ItemProperty (Join-Path $_.PSPath "InstallProperties") -ErrorAction SilentlyContinue } |
    Where-Object { $_.DisplayName -eq "Cryo" -and $_.InstallLocation -and
                   ([System.IO.Path]::GetFullPath($_.InstallLocation).TrimEnd('\') -eq $Prefix) }
if ($msiInstall) {
    Die ("Cryo is installed at $Prefix by its MSI. Upgrade it by running a newer release's MSI " +
         "(https://github.com/$RepoSlug/releases), which replaces this install in place, and remove it from Settings > Apps.")
}

# The installer replaces and removes whole directories, so it touches only
# one that holds nothing of anyone else's: none there, an empty directory, or
# a Cryo install (its VERSION and bin\cryo.exe).  A prefix naming a directory
# with other files in it is refused before anything is changed.
function Test-IsInstall($directory) {
    return (Test-Path -LiteralPath (Join-Path $directory "VERSION") -PathType Leaf) -and
           (Test-Path -LiteralPath (Join-Path $directory "bin\cryo.exe") -PathType Leaf)
}
function Assert-NotForeign($directory) {
    if (-not (Test-Path -LiteralPath $directory)) { return }
    if (Test-Path -LiteralPath $directory -PathType Container) {
        if (-not (Get-ChildItem -LiteralPath $directory -Force | Select-Object -First 1)) { return }
        if (Test-IsInstall $directory) { return }
    }
    Die ("$directory is not a Cryo install (it has no VERSION and bin\cryo.exe), so the installer will not " +
         "replace or remove it. Name a new or empty directory with -Prefix <dir>, or the directory Cryo is installed in.")
}

# Where the install's files are: the directory itself, or the one it links to,
# which may be on another volume.  The trees a replacement needs beside the
# install go beside that one, so that every move stays on its volume.
function Resolve-Link($directory) {
    for ($followed = 0; $followed -lt 16; $followed++) {
        $item = Get-Item -LiteralPath $directory -Force -ErrorAction SilentlyContinue
        if (-not $item -or -not ($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) { break }
        $linked = @($item.Target)[0]
        if (-not $linked) { break }
        if ($linked.StartsWith("UNC\")) { $linked = "\\" + $linked.Substring(4) }
        $directory = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine((Split-Path $directory), $linked)).TrimEnd('\')
    }
    return $directory
}
$tree = Resolve-Link $Prefix

# Whether `directory` holds nothing but entries an install has, if not all.
function Test-IsPartOfInstall($directory) {
    $entries = @("bin", "lib", "runtime", "stdlib", "LICENSE", "THIRD_PARTY_LICENSES", "VERSION",
                 "install-dependencies.ps1", "user-setup.ps1")
    return -not (Get-ChildItem -LiteralPath $directory -Force | Where-Object { $entries -notcontains $_.Name })
}

# There while the two trees are moved, and left by a run that was stopped in
# it: what is at the prefix may then be part of an install, which installing
# again completes, and so may what that run put beside it.
$replacing = "$tree.replacing"
$stopped = Test-Path -LiteralPath $replacing
if ($stopped -and $Uninstall) {
    Die ("an installation at $Prefix was stopped part way. Run this installer again to complete it, then uninstall, " +
         "or delete $replacing if what is there is not Cryo's.")
}
$isPart = $stopped -and (-not (Test-Path -LiteralPath $tree) -or
                         ((Test-Path -LiteralPath $tree -PathType Container) -and (Test-IsPartOfInstall $tree)))
if (-not $isPart) { Assert-NotForeign $Prefix }

# Windows lets a running program's file be renamed, but neither deleted nor
# carried along when a directory holding it is renamed.  So a tree is moved
# entry by entry where it cannot be moved whole, and a replaced install may
# leave files behind until the program that runs from them ends.  The moves are
# the system's renames, which do all or nothing: Move-Item copies and deletes
# what it cannot rename, and stops half way at a file in use.

# Move what `from` holds into `to`, a directory on the same volume.
function Move-Contents($from, $to) {
    New-Item -ItemType Directory -Path $to -Force | Out-Null
    foreach ($entry in @(Get-ChildItem -LiteralPath $from -Force)) {
        $destination = Join-Path $to $entry.Name
        if (-not ($entry.PSIsContainer -and (Test-Path -LiteralPath $destination -PathType Container))) {
            if (-not $entry.PSIsContainer) { [System.IO.File]::Move($entry.FullName, $destination); continue }
            try { [System.IO.Directory]::Move($entry.FullName, $destination); continue } catch { }
        }
        Move-Contents $entry.FullName $destination
        # One that is some program's current directory stays, empty.
        try { [System.IO.Directory]::Delete($entry.FullName) } catch { }
    }
}

# Delete the replaced install at `directory` but for the files in use.  Its
# VERSION and cryo.exe go last, so that what is left still reads as an
# install, which a later run may delete.
function Remove-Replaced($directory) {
    $marks = @((Join-Path $directory "VERSION"), (Join-Path $directory "bin\cryo.exe"))
    Get-ChildItem -LiteralPath $directory -Recurse -Force -File | Where-Object { $marks -notcontains $_.FullName } |
        Remove-Item -Force -ErrorAction SilentlyContinue
    if (@(Get-ChildItem -LiteralPath $directory -Recurse -Force -File).Count -gt 2) { return }
    Remove-Item -LiteralPath $marks[1] -Force -ErrorAction SilentlyContinue
    if (Test-Path -LiteralPath $marks[1]) { return }
    Remove-Item -LiteralPath $directory -Recurse -Force -ErrorAction SilentlyContinue
}

# The installs replaced here before that were still in use then, and what a run
# that was stopped left.  A tree still being written may be another run's, so
# only one an hour old is taken for left.
function Remove-Leftovers {
    $name = [regex]::Escape((Split-Path $tree -Leaf))
    Get-ChildItem -LiteralPath (Split-Path $tree) -Directory -Force -ErrorAction SilentlyContinue |
        Where-Object {
            ($_.Name -match "^$name\.old(\.\d+)?$" -and ((Test-IsInstall $_.FullName) -or ($stopped -and (Test-IsPartOfInstall $_.FullName)))) -or
            ($_.Name -match "^$name\.new\.\w{8}\.\w{3}$" -and $_.CreationTime -lt (Get-Date).AddHours(-1) -and
             (Test-IsPartOfInstall $_.FullName))
        } |
        ForEach-Object { Remove-Replaced $_.FullName }
}

# How far the replacement of the install has come: 0 when nothing is moved, 1
# while the old one is moved to `outgoing`, 2 while the new one is moved in.  A
# table, since a function changes it and this may run from no script file.
$swap = @{ Phase = 0; Failed = $false }
$incoming = $null
$outgoing = $null

# Put the install back as it was before a replacement that did not finish.
function Undo-Replacement {
    if ($swap.Phase -eq 0) { return }
    if ($swap.Phase -eq 2) { Move-Contents $tree $incoming }
    if (Test-Path -LiteralPath $outgoing) {
        Move-Contents $outgoing $tree
        Remove-Item -LiteralPath $outgoing -Recurse -Force -ErrorAction SilentlyContinue
    }
    $swap.Phase = 0
    # What an earlier run left in part is in part again.
    if (-not $stopped) { Remove-Item -LiteralPath $replacing -Force -ErrorAction SilentlyContinue }
}

# A path as `&` takes it, which reads `[` in one as a pattern.
function Format-Command($path) { return [System.Management.Automation.WildcardPattern]::Escape($path) }

# The install's changes outside its tree (the PATH entry, the archives it
# builds in the user's cache) are made and undone by the user-setup.ps1 it
# ships, the script the MSI runs too.
$userSetup = Join-Path $Prefix "user-setup.ps1"

# --- uninstall ---------------------------------------------------------------
if ($Uninstall) {
    if (-not (Test-Path -LiteralPath $Prefix)) {
        Info "nothing to remove at $Prefix"
        exit 0
    }
    $undo = @{ RemoveArchives = $true }
    if (-not $NoModifyPath) { $undo["RemoveFromPath"] = $true }
    & (Format-Command $userSetup) @undo
    # A link is removed without what it links to.
    if ($tree -ne $Prefix) { Remove-Item -LiteralPath $tree -Recurse -Force }
    if (Test-Path -LiteralPath $Prefix) { Remove-Item -LiteralPath $Prefix -Recurse -Force }
    elseif ($tree -ne $Prefix) { [System.IO.Directory]::Delete($Prefix) }
    Remove-Leftovers
    Ok "removed $Prefix"
    Ok "Done. (uninstall)"
    exit 0
}

# --- the zip -----------------------------------------------------------------
$tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("cryo-" + [System.IO.Path]::GetRandomFileName())
New-Item -ItemType Directory -Path $tmp | Out-Null
try {
    if ($Archive) {
        if (-not (Test-Path -LiteralPath $Archive)) { Die "no archive at $Archive" }
        $zipPath = [System.IO.Path]::GetFullPath($Archive)
        $sumPath = "$zipPath.sha256"
        $sumText = if (Test-Path -LiteralPath $sumPath) { Get-Content -Raw -LiteralPath $sumPath } else { "" }
        Info "installing $zipPath"
    } else {
        if ($Version) {
            $ver = $Version.TrimStart('v')
        } else {
            # The newest release, and until the first one is published, the
            # newest pre-release: GitHub answers releases/latest with 404
            # while only pre-releases exist, and lists releases newest first.
            Info "resolving latest release..."
            $api = "https://api.github.com/repos/$RepoSlug/releases"
            $headers = @{ "User-Agent" = "cryo-install" }
            $rel = $null
            try {
                $rel = Invoke-RestMethod -Uri "$api/latest" -Headers $headers
            } catch {
                $status = $null
                if ($_.Exception.Response) { $status = [int]$_.Exception.Response.StatusCode }
                if ($status -ne 404) { Die "could not resolve the latest release ($($_.Exception.Message)). Pass -Version X.Y.Z explicitly." }
                try { $rel = @(Invoke-RestMethod -Uri "$api`?per_page=1" -Headers $headers)[0] }
                catch { Die "could not list the releases on GitHub. Pass -Version X.Y.Z explicitly." }
            }
            if (-not $rel -or -not $rel.tag_name) { Die "GitHub lists no release of Cryo yet. Pass -Version X.Y.Z explicitly." }
            $ver = ($rel.tag_name).TrimStart('v')
        }
        $zip = "cryo-$ver-$target.zip"
        $url = "https://github.com/$RepoSlug/releases/download/v$ver/$zip"
        $zipPath = Join-Path $tmp $zip
        Info "downloading $url"
        try { Invoke-WebRequest -Uri $url -OutFile $zipPath -UseBasicParsing }
        catch { Die "download failed - is v$ver a published release for ${target}? $($_.Exception.Message)" }
        Info "downloading checksum"
        try { $sumText = (Invoke-WebRequest -Uri "$url.sha256" -UseBasicParsing).Content }
        catch { Die "checksum download failed ($url.sha256): $($_.Exception.Message)" }
        if ($sumText -is [byte[]]) { $sumText = [System.Text.Encoding]::ASCII.GetString($sumText) }
    }
    if ($sumText) {
        # sha256sum format: "<hex>  <filename>" (a leading '*' marks binary mode)
        $expected = ($sumText.Trim() -split '\s+')[0].ToLower()
        $actual = (Get-FileHash -Algorithm SHA256 -LiteralPath $zipPath).Hash.ToLower()
        if ($expected -ne $actual) {
            Die "checksum mismatch - refusing to install.`n  expected $expected`n  actual   $actual"
        }
        Ok "checksum verified"
    } elseif (-not $Archive) {
        Die "no checksum was published beside the release zip - refusing to install."
    } else {
        Warn "no $sumPath beside the archive; installing it unchecked"
    }

    # Extract (the zip wraps everything in one top dir) then swap into place.
    Info "extracting"
    $stage = Join-Path $tmp "stage"
    Expand-Archive -LiteralPath $zipPath -DestinationPath $stage
    $top = @(Get-ChildItem -Directory $stage)
    if ($top.Count -ne 1) {
        Die "unexpected archive layout (expected exactly one top-level directory, found $($top.Count))."
    }
    $top = $top[0]
    foreach ($required in @("bin\cryo.exe", "bin\cryoc.exe", "bin\cryolsp.exe", "bin\LLVM-C.dll", "bin\libclang.dll",
                            "bin\libssl-4-x64.dll", "bin\libcrypto-4-x64.dll", "lib\lld\ld.lld.exe", "lib\musl\x86_64\libc.a",
                            "stdlib\lib.cryo", "stdlib\.bin\shipped", "runtime\lib.cryo",
                            "runtime\.bin\shipped", "install-dependencies.ps1", "user-setup.ps1", "VERSION")) {
        if (-not (Test-Path (Join-Path $top.FullName $required))) {
            Die "archive is missing '$required' - corrupted or unexpected layout, refusing to install."
        }
    }
    $ver = (Get-Content -Raw (Join-Path $top.FullName "VERSION")).Trim()

    # The previous install is moved ASIDE (not deleted) until the new one is
    # in place, and moved back when that fails.  The temporary directory may be
    # on another volume, so the new one is first copied beside the install.
    New-Item -ItemType Directory -Path (Split-Path $tree) -Force | Out-Null
    $incoming = "$tree.new." + [System.IO.Path]::GetRandomFileName()
    try { Copy-Item -LiteralPath $top.FullName -Destination $incoming -Recurse -Force }
    catch { Die "could not write $incoming, so $Prefix is unchanged: $_" }
    $started = $false
    try {
        & (Format-Command (Join-Path $incoming "bin\cryo.exe")) --version | Out-Null
        $started = $LASTEXITCODE -eq 0
    } catch { }
    if (-not $started) { Die "the new cryo.exe does not start on this machine, so $Prefix is unchanged." }

    $outgoing = "$tree.old"
    for ($count = 1; Test-Path -LiteralPath $outgoing; $count++) { $outgoing = "$tree.old.$count" }
    try {
        [System.IO.File]::WriteAllText($replacing, "")
        $swap.Phase = 1
        if (Test-Path -LiteralPath $tree) { Move-Contents $tree $outgoing }
        $swap.Phase = 2
        Move-Contents $incoming $tree
        $swap.Phase = 0
        Remove-Item -LiteralPath $replacing -Force -ErrorAction SilentlyContinue
    } catch {
        $why = $_
        try { Undo-Replacement }
        catch {
            $swap.Phase = 0
            $swap.Failed = $true
            Die ("could not put the new install at ${Prefix}: $why`n  Nor could the old one be put back ($_): " +
                 "end every Cryo program and run this installer again, which completes it.")
        }
        Die "could not put the new install at $Prefix, so it is unchanged: $why"
    }
    if (Test-Path -LiteralPath $outgoing) { Remove-Replaced $outgoing }
    Remove-Leftovers
    if (Test-Path -LiteralPath $outgoing) {
        Info "files of the previous install still in use are in $outgoing; the next upgrade removes them"
    }
    Ok "installed cryo $ver to $Prefix"
} finally {
    # Also where Ctrl-C ends the script, which no `catch` sees.
    Undo-Replacement
    Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
    if ($incoming -and -not $swap.Failed) {
        Remove-Item -LiteralPath $incoming -Recurse -Force -ErrorAction SilentlyContinue
    }
}

& (Format-Command (Join-Path $bindir "cryo.exe")) --version
if ($LASTEXITCODE -ne 0) {
    Die "post-install verification failed: 'cryo.exe --version' exited with code $LASTEXITCODE. The download may be corrupted - re-run the installer."
}

# --- PATH --------------------------------------------------------------------
if ($Upgrade) {
    # The install was on PATH, or not, as its user wants it.
} elseif ($NoModifyPath) {
    Info "PATH not modified. Add this directory to your PATH: $bindir"
} else {
    & (Format-Command $userSetup) -AddToPath
}

# --- the C toolchain ---------------------------------------------------------
$dependencyArguments = @{}
if ($Yes) { $dependencyArguments["Yes"] = $true }
& (Format-Command (Join-Path $Prefix "install-dependencies.ps1")) @dependencyArguments
$linked = ($LASTEXITCODE -eq 0)

if (-not $Upgrade) { Write-Host "" }
if ($linked) {
    Ok "Done.  cryo $ver is installed and links programs."
} else {
    Warn "cryo $ver is installed, but cannot link programs until the step above succeeds:"
    Warn "  $Prefix\install-dependencies.ps1"
}
if (-not $Upgrade) {
    Write-Host "  which install runs:  cryo version --verbose"
    Write-Host "  uninstall:           & ([scriptblock]::Create((irm https://cryolang.org/install.ps1))) -Uninstall"
}
if (-not $linked) { exit 1 }

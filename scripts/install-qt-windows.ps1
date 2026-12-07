# Installs the Qt version pinned in apps/windows/qt-version.txt for MSVC x64 from the official
# Qt archive (download.qt.io), without an account or the online installer. Only the modules the
# Windows frontend uses are installed; each archive is checked against its published SHA-1.
# Extraction uses 7-Zip when it is installed (GitHub's Windows images have it; their tar.exe
# lacks the LZMA codec), otherwise Windows' tar (libarchive), which reads .7z on Windows 11.
param(
    [string]$Destination = (Join-Path $env:USERPROFILE 'Qt'),
    [string]$Mirror = 'https://download.qt.io/online/qtsdkrepository'
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$version = (Get-Content (Join-Path $root 'apps/windows/qt-version.txt') -Raw).Trim()
$compact = $version -replace '\.', ''
$sevenZip = @((Get-Command 7z -ErrorAction SilentlyContinue).Source, (Join-Path $env:ProgramFiles '7-Zip\7z.exe')) | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
$repo = "$Mirror/windows_x86/desktop/qt6_$compact/qt6_${compact}_msvc2022_64"
$prefix = Join-Path $Destination "$version/msvc2022_64"

# Package → archive name prefixes to install. Qt Quick 3D, Graphs, PDF and other GPLv3-only
# modules are deliberately absent (docs/WINDOWS_PLAN.md §3).
$wanted = @{
    "qt.qt6.$compact.win64_msvc2022_64"                    = @('qtbase', 'qtdeclarative', 'qtsvg', 'qttools')
    "qt.qt6.$compact.addons.qtshadertools.win64_msvc2022_64" = @('qtshadertools')
}

$downloads = Join-Path ([IO.Path]::GetTempPath()) "fieldwork-qt-$version"
New-Item -ItemType Directory -Force $downloads, $prefix | Out-Null
[xml]$updates = (Invoke-WebRequest -UseBasicParsing "$repo/Updates.xml").Content
foreach ($package in $updates.Updates.PackageUpdate) {
    if (-not $wanted.ContainsKey($package.Name)) { continue }
    foreach ($archive in ($package.DownloadableArchives -split ',\s*')) {
        if ($wanted[$package.Name] -notcontains ($archive -split '-')[0]) { continue }
        $url = "$repo/$($package.Name)/$($package.Version)$archive"
        $file = Join-Path $downloads $archive
        if (-not (Test-Path $file)) {
            Write-Host "Downloading $archive"
            Invoke-WebRequest -UseBasicParsing $url -OutFile $file
        }
        # Mirrors serve the .sha1 as text or as bytes, depending on its content type.
        $content = (Invoke-WebRequest -UseBasicParsing "$url.sha1").Content
        if ($content -is [byte[]]) { $content = [Text.Encoding]::ASCII.GetString($content) }
        $expected = ($content.Trim() -split '\s')[0]
        $actual = (Get-FileHash -Algorithm SHA1 $file).Hash.ToLowerInvariant()
        if ($actual -ne $expected) { throw "SHA-1 mismatch for $archive ($actual, expected $expected)" }
        Write-Host "Verified $archive"
        if ($sevenZip) { & $sevenZip x -y -bso0 -bsp0 "-o$prefix" $file } else { tar -xf $file -C $prefix }
        if ($LASTEXITCODE -ne 0) { throw "Could not extract $archive" }
    }
}
Write-Host "Qt $version installed in $prefix"

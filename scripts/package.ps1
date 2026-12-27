# Run from the repository, with the MoonBit Native toolchain on PATH.
$ErrorActionPreference = 'Stop'
Push-Location (Split-Path $PSScriptRoot -Parent)
try {
    moon build --release --target native
    if ($LASTEXITCODE -ne 0) { throw 'MoonBit build failed' }
    $homeDir = if ($env:MOON_HOME) { $env:MOON_HOME } else { Join-Path $HOME '.moon' }
    $core = Join-Path $homeDir 'lib/core'
    $dist = Join-Path (Get-Location) 'dist'
    $folder = Join-Path $dist 'Jiezheyong'
    if (Test-Path -LiteralPath $folder) {
        throw 'dist/Jiezheyong exists. Use a clean checkout or rename the prior package first.'
    }
    New-Item -ItemType Directory -Path $folder -Force | Out-Null
    # Only tracked files, with no local data, test outputs or compiler caches.
    $files = git -c core.quotepath=false ls-files
    if ($LASTEXITCODE -ne 0 -or !$files) { throw 'Run from a Git checkout' }
    foreach ($file in $files) {
        if ($file -notmatch '^(cmd/|qrcode/|imgcheck/|highlight/|archive/|web/|docs/|examples/|tests/|scripts/|[^/]+\.(cmd|mbt|mbti|md)$|config\.example\.ps1$|moon\.(mod|pkg)$|\.moonignore$|LICENSE$)') { continue }
        $target = Join-Path $folder $file
        New-Item -ItemType Directory -Path (Split-Path $target -Parent) -Force | Out-Null
        Copy-Item -LiteralPath $file -Destination $target
    }
    Copy-Item -LiteralPath '_build/native/release/build/cmd/jiezheyong/jiezheyong.exe' -Destination $folder
    Copy-Item -LiteralPath "$core/LICENSE" -Destination "$folder/MoonBit-LICENSE.txt"
    Copy-Item -LiteralPath "$core/NOTICE" -Destination "$folder/MoonBit-NOTICE.txt"
    $zip = Join-Path $dist 'Jiezheyong-windows-x64.zip'
    if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force }
    Compress-Archive -LiteralPath $folder -DestinationPath $zip
    Get-Item -LiteralPath $zip
} finally {
    Pop-Location
}

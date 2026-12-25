$ErrorActionPreference = 'Stop'
if ($global) { throw 'These fonts support per-user installation only. Omit -g.' }
$fontRoot = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Fonts'
$registryPath = 'HKCU:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts'

function Get-FontValueName($Name) {
    $kind = if ($Name -like '*.otf') { 'OpenType' } else { 'TrueType' }
    "$([IO.Path]::GetFileNameWithoutExtension($Name)) ($kind)"
}

# Receipt contains filenames only, not versions. Never sweep all fonts in a folder.
function Get-OwnedFonts($Folder) {
    $receipt = Join-Path $Folder '.scoop-fonts'
    if (Test-Path -LiteralPath $receipt) {
        foreach ($name in Get-Content -LiteralPath $receipt -Encoding UTF8) {
            if ($name -notmatch '^[^\\/:*?"<>|]+\.(ttf|otf|ttc)$') { throw "Invalid font filename in $receipt" }
            $name
        }
    }
}

function Remove-OwnedFont($Folder, $Name) {
    $path = Join-Path $Folder $Name
    $value = Get-FontValueName $Name
    if (Test-Path -LiteralPath $path) {
        [IO.File]::Move($path, "$path.legacy-$([guid]::NewGuid().ToString('N'))")
    }
    if ((Test-Path -LiteralPath $registryPath) -and (Get-Item -LiteralPath $registryPath).GetValue($value) -eq $path) {
        Remove-ItemProperty -LiteralPath $registryPath -Name $value
    }
}

function Remove-LegacyFonts($Folder) {
    Get-ChildItem -LiteralPath $Folder -File -Filter '*.legacy-*' |
        Where-Object Name -Match '\.(ttf|otf|ttc)\.legacy-[a-f0-9]{32}$' |
        Remove-Item -Force -ErrorAction SilentlyContinue
}

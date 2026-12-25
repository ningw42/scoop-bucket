# Offline lifecycle test for the script arrays shipped in the Scoop manifests.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$id = [guid]::NewGuid().ToString('N')
$temp = Join-Path ([IO.Path]::GetTempPath()) "scoop font test $id"
$testKey = "HKCU:\Software\ScoopFontTest-$id"
$testFonts = Join-Path $temp 'Microsoft\Windows\Fonts'

function Assert($Condition, $Message) {
    if (!$Condition) { throw $Message }
}

function Invoke-FontHook($Command, [switch]$AllUsers) {
    $cmd = $Command
    $global = [bool]$AllUsers
    $kind = if ($cmd -eq 'install') { 'installer' } else { 'uninstaller' }
    $script = $manifest.$kind.script -join "`n"
    $realKey = 'HKCU:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts'
    Assert ($script.Contains($realKey) -and $script.Contains('$env:LOCALAPPDATA')) 'Cannot redirect font hook safely.'
    $script = $script.Replace($realKey, $testKey).Replace('$env:LOCALAPPDATA', '$temp')
    & ([scriptblock]::Create($script))
}

function Assert-Fails($Action, $Pattern) {
    try { & $Action } catch {
        if ($_.Exception.Message -notmatch $Pattern) { throw }
        return
    }
    throw "Expected failure: $Pattern"
}

function Test-Package($Definition) {
    $manifest = Get-Content -LiteralPath "$root/bucket/$($Definition.Name)" -Raw | ConvertFrom-Json
    $dir = Join-Path $temp $Definition.BaseName
    $families = @($manifest.extract_to)
    foreach ($family in $families) {
        $source = Join-Path $dir $family
        $null = [IO.Directory]::CreateDirectory($source)
        [IO.File]::WriteAllText("$source/$family-Regular.ttf", 'one')
        [IO.File]::WriteAllText("$source/$family-Removed.ttf", 'old style')
    }
    Assert-Fails { Invoke-FontHook install -AllUsers } 'per-user'
    Invoke-FontHook install
    $family = $families[0]
    $source = Join-Path $dir $family
    $folder = Join-Path $testFonts $family
    $face = Join-Path $folder "$family-Regular.ttf"
    $value = "$family-Regular (TrueType)"
    $key = Get-Item -LiteralPath $testKey
    foreach ($pack in $families) {
        $installed = Join-Path $testFonts "$pack\$pack-Regular.ttf"
        Assert ($key.GetValue("$pack-Regular (TrueType)") -eq $installed) "Missing registration for $pack."
        $acl = (Get-Acl -LiteralPath $installed).GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier])
        foreach ($sid in 'S-1-15-2-1', 'S-1-15-2-2') {
            Assert ($acl.Where({ $_.IdentityReference.Value -eq $sid -and $_.AccessControlType -eq 'Allow' -and
                ($_.FileSystemRights -band [Security.AccessControl.FileSystemRights]::ReadAndExecute) -eq [Security.AccessControl.FileSystemRights]::ReadAndExecute })) "Missing inherited access: $sid."
        }
    }
    # A pre-existing, registered copy may be held open without delete sharing.
    # The first Scoop install must record it without renaming it or taking over other files.
    Remove-Item -LiteralPath "$folder/.scoop-fonts"
    $locked = [IO.File]::Open($face, 'Open', 'Read', 'Read')
    try {
        Invoke-FontHook install
        Assert ((Get-Content -LiteralPath "$folder/.scoop-fonts") -contains "$family-Regular.ttf") 'Identical locked font not adopted.'
        Assert ($key.GetValue($value) -eq $face) 'Adoption changed the existing registration.'
        [IO.File]::WriteAllText("$source/$family-Regular.ttf", 'two')
        Assert-Fails { Invoke-FontHook install } "${family}-Regular.ttf.*in use"
        Assert ([IO.File]::ReadAllText($face) -eq 'one') 'Locked, different font was replaced.'
    } finally { $locked.Dispose() }
    [IO.File]::WriteAllText("$folder/Unrelated.ttf", 'unmanaged')
    [IO.File]::Delete("$source/$family-Removed.ttf")
    [IO.File]::WriteAllText("$source/$family-New.otf", 'new style')
    $handle = [IO.File]::Open($face, 'Open', 'Read', 'Read, Delete')
    try {
        Invoke-FontHook update
        Assert ([IO.File]::ReadAllText($face) -eq 'one') 'Update uninstaller removed the active file.'
        Invoke-FontHook install
        Assert ([IO.File]::ReadAllText($face) -eq 'two') 'Canonical filename was not replaced.'
        Assert ($handle.ReadByte() -eq [byte][char]'o') 'Open handle lost access to old bytes.'
    } finally { $handle.Dispose() }
    Assert (!(Test-Path -LiteralPath "$folder/$family-Removed.ttf")) 'Dropped style not removed.'
    Assert ($null -eq $key.GetValue("$family-Removed (TrueType)")) 'Dropped registration not removed.'
    Assert ($key.GetValue("$family-New (OpenType)") -eq (Join-Path $folder "$family-New.otf")) 'Incorrect OTF registration.'

    # A failed copy in the last archive also rolls back earlier families.
    [IO.File]::WriteAllText("$source/$family-Regular.ttf", 'three')
    $last = $families[-1]
    # A different size forces a copy even when the source cannot be opened for hashing.
    [IO.File]::WriteAllText("$dir/$last/$last-Regular.ttf", 'different length')
    $blocked = [IO.File]::Open("$dir/$last/$last-Regular.ttf", 'Open', 'Read', 'None')
    try {
        Assert-Fails { Invoke-FontHook install } 'Copy'
        Assert ([IO.File]::ReadAllText($face) -eq 'two') 'Failed replacement lost the old font.'
        Assert (Test-Path -LiteralPath "$testFonts/$last/$last-Regular.ttf") 'Failed copy did not restore the last family.'
    } finally { $blocked.Dispose() }
    $null = Set-ItemProperty -LiteralPath $testKey -Name $value -Value 'elsewhere.ttf'
    Assert-Fails { Invoke-FontHook install } 'Conflicting font registration'
    Invoke-FontHook uninstall
    Assert ($key.GetValue($value) -eq 'elsewhere.ttf') 'Removed a repointed registration.'
    Assert ($null -eq $key.GetValue("$family-New (OpenType)")) 'Uninstall left a registration.'
    Assert ((Get-ChildItem -LiteralPath $folder -Force).Name -join ',' -eq 'Unrelated.ttf') 'Uninstall touched unrelated files or left managed files.'
    foreach ($pack in $families | Select-Object -Skip 1) {
        Assert (!(Test-Path -LiteralPath (Join-Path $testFonts $pack))) "Uninstall left $pack."
    }
    $key.Close()
    Write-Host "Passed: $($Definition.BaseName)"
}

try {
    foreach ($definition in Get-ChildItem -LiteralPath "$root/fonts/packages" -Filter '*.json' -File) {
        Test-Package $definition
    }
} finally {
    if (Test-Path -LiteralPath $testKey) { Remove-Item -LiteralPath $testKey -Recurse -Force }
    if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force }
}

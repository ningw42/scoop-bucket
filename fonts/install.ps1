
# Windows 10 1809 introduced per-user fonts. A manually created Fonts directory
# can lack the inherited read permissions needed by packaged apps (nerd-fonts #198).
if ([Environment]::OSVersion.Version.Build -lt 17763) { throw 'Per-user fonts require Windows 10 1809 or later.' }
$null = [IO.Directory]::CreateDirectory($fontRoot)
$acl = Get-Acl -LiteralPath $fontRoot
$changed = $false
foreach ($sid in 'S-1-15-2-1', 'S-1-15-2-2') {
    $rule = [Security.AccessControl.FileSystemAccessRule]::new(
        [Security.Principal.SecurityIdentifier]::new($sid), 'ReadAndExecute', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
    $access = $acl.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier])
    if (!$access.Where({ $_.IdentityReference -eq $rule.IdentityReference -and $_.AccessControlType -eq 'Allow' -and
            $_.InheritanceFlags -eq $rule.InheritanceFlags -and $_.PropagationFlags -eq 'None' -and
            ($_.FileSystemRights -band $rule.FileSystemRights) -eq $rule.FileSystemRights })) {
        $acl.AddAccessRule($rule)
        $changed = $true
    }
}
if ($changed) { Set-Acl -LiteralPath $fontRoot -AclObject $acl }
if (!(Test-Path -LiteralPath $registryPath)) { $null = New-Item -Path $registryPath -Force }
$key = Get-Item -LiteralPath $registryPath

# Validate every archive and registration before replacing any family.
$values = @{}
$plans = foreach ($family in $manifest.extract_to) {
    $folder = Join-Path $fontRoot $family
    $owned = @(Get-OwnedFonts $folder)
    $files = @(Get-ChildItem -LiteralPath (Join-Path $dir $family) -File -Recurse |
        Where-Object Extension -In '.ttf', '.otf', '.ttc')
    if (!$files.Count) { throw "No font files found for $family." }
    foreach ($file in $files) {
        $path = Join-Path $folder $file.Name
        $value = Get-FontValueName $file.Name
        $previous = $key.GetValue($value)
        if ($values.ContainsKey($value) -or ($null -ne $previous -and $previous -ne $path)) {
            throw "Conflicting font registration: $value"
        }
        if ((Test-Path -LiteralPath $path) -and $file.Name -notin $owned -and $previous -ne $path) {
            throw "Refusing to overwrite an unregistered font: $path"
        }
        $values[$value] = $previous
    }
    @{ Folder = $folder; Files = $files; Owned = $owned }
}

# Keep both archives of a multi-family package on the same release if a copy fails.
$token = [guid]::NewGuid().ToString('N')
$written = @()
try {
    foreach ($plan in $plans) {
        $folder = $plan.Folder
        $null = [IO.Directory]::CreateDirectory($folder)
        foreach ($file in $plan.Files) {
            $path = Join-Path $folder $file.Name
            if (Test-Path -LiteralPath $path) {
                # Readers may deny rename. Already registered, identical files need
                # only the receipt below; never include them in replacement rollback.
                if ($values[(Get-FontValueName $file.Name)] -eq $path -and
                    (Get-Item -LiteralPath $path).Length -eq $file.Length -and
                    (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -eq
                    (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash) { continue }
                try { [IO.File]::Move($path, "$path.legacy-$token") }
                catch {
                    if (($_.Exception.GetBaseException().HResult -band 0xffff) -in 32, 33) {
                        throw "Cannot replace '$path' while it is in use. Close applications using the font and retry."
                    }
                    throw
                }
            }
            $written += $path
            [IO.File]::Copy($file.FullName, $path)
            $null = New-ItemProperty -LiteralPath $registryPath -Name (Get-FontValueName $file.Name) -Value $path -PropertyType String -Force
        }
    }
} catch {
    # Restore the previous canonical files and registrations on a partial copy.
    foreach ($path in $written) {
        $value = Get-FontValueName ([IO.Path]::GetFileName($path))
        if ($null -eq $values[$value]) {
            Remove-ItemProperty -LiteralPath $registryPath -Name $value -ErrorAction SilentlyContinue
        }
        [IO.File]::Delete($path)
        if (Test-Path -LiteralPath "$path.legacy-$token") { [IO.File]::Move("$path.legacy-$token", $path) }
    }
    throw
}

foreach ($plan in $plans) {
    $folder = $plan.Folder
    foreach ($name in $plan.Owned) {
        if ($name -notin $plan.Files.Name) { Remove-OwnedFont $folder $name }
    }
    Set-Content -LiteralPath (Join-Path $folder '.scoop-fonts') -Value $plan.Files.Name -Encoding UTF8
    Remove-LegacyFonts $folder
}

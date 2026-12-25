
# Scoop runs the old uninstaller before the new archive is extracted. Let the
# incoming installer replace mapped files and reconcile dropped styles instead.
if ($cmd -eq 'update') { return }
foreach ($family in $manifest.extract_to) {
    $folder = Join-Path $fontRoot $family
    if (!(Test-Path -LiteralPath $folder -PathType Container)) { continue }
    foreach ($name in Get-OwnedFonts $folder) { Remove-OwnedFont $folder $name }
    $receipt = Join-Path $folder '.scoop-fonts'
    if (Test-Path -LiteralPath $receipt) { Remove-Item -LiteralPath $receipt }
    Remove-LegacyFonts $folder
    if (!(Get-ChildItem -LiteralPath $folder -Force)) { [IO.Directory]::Delete($folder) }
}
Write-Host 'Some applications may continue using the removed fonts until Windows restarts.'

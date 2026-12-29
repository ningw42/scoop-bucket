# Scoop bucket

| Name | Architecture | Official website |
| --- | --- | --- |
| [`cua-driver`](bucket/cua-driver.json) | x64, arm64 | [Cua Driver](https://cua.ai/docs/cua-driver) |
| [`iosevkata`](bucket/iosevkata.json) | Any | [Iosevkata + IosevkataSymbolsNerdFont](https://github.com/ningw42/Iosevkata) |
| [`moshi-hook`](bucket/moshi-hook.json) | x64, arm64 | [Moshi Hook](https://getmoshi.app/docs/install-moshi-hook) |
| [`sarasa-fixed-sc`](bucket/sarasa-fixed-sc.json) | Any | [Sarasa Gothic — Fixed SC, hinted TTF](https://github.com/be5invis/Sarasa-Gothic) |

## Automatic updates

[Update manifests](.github/workflows/update-manifests.yml) runs every four hours and can also be run manually from the Actions tab on the default branch. It pushes changed manifests directly to that branch. To include a new package, define `checkver` and `autoupdate` in its `bucket/` manifest.

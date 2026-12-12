param([Parameter(Mandatory)][long]$Run)
$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath (Split-Path -Parent $PSScriptRoot)
$repo = 'dexsium/nova-vpn'
$env:GH_NO_UPDATE_NOTIFIER = "1"
$env:TEMP = $env:TMP = Join-Path (Get-Location) '.cache\tmp'
New-Item -ItemType Directory -Force $env:TEMP | Out-Null
do {
    $meta = gh run view $Run -R $repo --json status,conclusion,workflowName,headBranch | ConvertFrom-Json
    if ($LASTEXITCODE -ne 0 -or $meta.workflowName -ne 'Unsigned iPhone' -or $meta.headBranch -ne 'main') { throw 'Unexpected workflow' }
    if ($meta.status -ne 'completed') { Start-Sleep -Seconds 20 }
} until ($meta.status -eq 'completed')
if ($meta.conclusion -ne 'success') {
    gh run view $Run -R $repo --log-failed | Select-String 'error:|Error:|failed|unexpected|not found' | Select-Object -Last 20
    throw 'Build failed'
}
$logs = gh run view $Run -R $repo --log
if ($LASTEXITCODE -ne 0) { throw 'Missing build log' }
$logs | Select-String 'error:|warning:|Xcode [0-9]|\.ipa$' | Select-Object -Last 16
$destination = Join-Path (Get-Location) "Builds"
New-Item -ItemType Directory -Force $destination | Out-Null
$staging = Join-Path $env:TEMP ([guid]::NewGuid().ToString())
gh run download $Run -R $repo --name NovaVPN --dir $staging
if ($LASTEXITCODE -ne 0) { throw 'Download failed' }
$items = @(Get-ChildItem -LiteralPath $staging -File)
if ($items.Count -ne 1 -or $items[0].Name -notmatch '^NovaVPN-v\d+\.\d+\.\d+-b\d{3,}\.ipa$') { throw 'Wrong artifact' }
$file = $items[0]
python -B scripts/verify.py $file.FullName
if ($LASTEXITCODE -ne 0) { throw 'IPA verification failed' }
$hash = (Get-FileHash -LiteralPath $file.FullName).Hash
if (-not ($logs -match $hash)) { throw 'Hash mismatch' }
$target = Join-Path $destination $file.Name
if (Test-Path -LiteralPath $target) {
    if ((Get-FileHash -LiteralPath $target).Hash -ne $hash) { throw 'Build number already exists' }
} else { Copy-Item -LiteralPath $file.FullName -Destination $target }
Get-Item -LiteralPath $target | Select-Object FullName,Length

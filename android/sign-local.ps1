param([Parameter(Mandatory=$true)][string]$Apk)
$ErrorActionPreference='Stop'
$inputFile=(Resolve-Path -LiteralPath $Apk).Path
$name=[IO.Path]::GetFileName($inputFile)
if($name -notmatch '^NovaVPN-v\d+\.\d+\.\d+-b\d+\.apk$'){throw 'Unexpected APK name'}
$signingFolder=Join-Path $env:LOCALAPPDATA 'NovaVPN\AndroidSigning'
$keystore=Join-Path $signingFolder 'nova.p12'
$passwordFile=Join-Path $signingFolder 'key.dpapi'
if(!(Test-Path -LiteralPath $keystore)){throw 'Permanent Android key not found'}
$tools='D:\Android\sdk\build-tools\35.0.0'
$destination=Join-Path (Split-Path $PSScriptRoot -Parent) 'Builds'
New-Item -ItemType Directory -Force -Path $destination|Out-Null
$outputFile=Join-Path $destination $name
if(Test-Path -LiteralPath $outputFile){throw 'Output already exists'}
$secure=(Get-Content -LiteralPath $passwordFile -Raw).Trim() | ConvertTo-SecureString
$bstr=[Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
try {
 $env:NOVA_SIGN_PASS=[Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
 & "$tools\apksigner.bat" sign --ks $keystore --ks-key-alias nova-android --ks-pass env:NOVA_SIGN_PASS --out $outputFile $inputFile
 if($LASTEXITCODE){throw 'Signing failed'}
} finally {
 $env:NOVA_SIGN_PASS=$null
 [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
 $secure.Dispose()
}
& "$tools\apksigner.bat" verify --verbose $outputFile
if($LASTEXITCODE){throw 'Signature verification failed'}
& "$tools\zipalign.exe" -c -P 16 4 $outputFile
if($LASTEXITCODE){throw 'Alignment verification failed'}
& "$tools\aapt.exe" dump badging $outputFile | Select-String '^(package:|native-code:|sdkVersion|launchable-activity:)'
Get-FileHash -LiteralPath $outputFile -Algorithm SHA256
Get-Item -LiteralPath $outputFile|Select-Object Name,Length

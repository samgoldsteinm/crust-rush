# Makes the key that signs Crust Rush for Android, and gives it to GitHub so every new build installs over the old one.
# Run it once, yourself. It keeps the key and its password in E:\crust-rush-key: back that folder up and never share it.
# (Lose the key and the app can't be updated any more, only removed and installed again.)
param([string]$Dir = "E:\crust-rush-key", [string]$Repo = "samgoldsteinm/crust-rush", [switch]$NoUpload)
$ErrorActionPreference = "Stop"
$ssl = $null
$g = Get-Command git -ErrorAction SilentlyContinue
if ($g) {
    $d = Split-Path $g.Source
    while ($d -and -not $ssl) {
        foreach ($t in "mingw64\bin\openssl.exe", "usr\bin\openssl.exe") { $q = Join-Path $d $t; if (-not $ssl -and (Test-Path $q)) { $ssl = $q } }
        $d = Split-Path $d
    }
}
if (-not $ssl) { throw "openssl (part of Git for Windows) was not found" }
$p12 = Join-Path $Dir "crust-rush.p12"
$pwf = Join-Path $Dir "password.txt"
if (Test-Path $p12) {
    Write-Host "Using the key already in $Dir"
} else {
    New-Item -ItemType Directory -Force $Dir | Out-Null
    $b = New-Object byte[] 24
    [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b)
    [IO.File]::WriteAllText($pwf, (($b | ForEach-Object { $_.ToString("x2") }) -join ""))
    $k = Join-Path $Dir "tmp-key.pem"; $c = Join-Path $Dir "tmp-cert.pem"
    $ErrorActionPreference = "Continue"
    & $ssl req -x509 -newkey rsa:3072 -sha256 -days 18250 -nodes -subj "/CN=Crust Rush" -keyout $k -out $c 2>$null
    & $ssl pkcs12 -export -name crustrush -inkey $k -in $c -out $p12 -passout "file:$pwf"
    $ErrorActionPreference = "Stop"
    Remove-Item $k, $c -ErrorAction SilentlyContinue
    if (-not (Test-Path $p12)) { throw "the key was not made" }
    Write-Host "Key made in $Dir"
}
if ($NoUpload) { return }
[Convert]::ToBase64String([IO.File]::ReadAllBytes($p12)) | gh secret set ANDROID_KEYSTORE_B64 -R $Repo
if ($LASTEXITCODE -ne 0) { throw "GitHub did not take the key" }
[IO.File]::ReadAllText($pwf) | gh secret set ANDROID_KEYSTORE_PASSWORD -R $Repo
if ($LASTEXITCODE -ne 0) { throw "GitHub did not take the password" }
Write-Host "Done. The next Android build is signed with it. Back up $Dir."

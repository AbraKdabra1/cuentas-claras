<#
  Sube la llave de firma a los Secrets (cifrados) del repo de GitHub, para que
  GitHub Actions compile el APK firmado con la MISMA llave que esta PC.

  Requisitos:
    1. Haber corrido tool\crear_llave.ps1 (existe android\key.properties).
    2. GitHub CLI instalado (winget install GitHub.cli) y con sesión
       iniciada (gh auth login).
    3. El repo ya creado en GitHub (gh repo create, ver CLAUDE.md §9).

  Uso, desde la carpeta del proyecto:
    powershell -ExecutionPolicy Bypass -File tool\subir_llave_github.ps1

  La contraseña no se muestra; GitHub solo deja usarla a los workflows.
#>
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
  throw 'Falta GitHub CLI. Instálalo con: winget install GitHub.cli'
}
gh auth status *> $null
if ($LASTEXITCODE -ne 0) { throw 'Inicia sesión primero con: gh auth login' }
gh repo view --json name *> $null
if ($LASTEXITCODE -ne 0) {
  throw 'Este proyecto todavía no tiene repo en GitHub (ver CLAUDE.md §9).'
}

$propsFile = Join-Path $root 'android\key.properties'
if (-not (Test-Path $propsFile)) {
  throw 'Falta android\key.properties: corre antes tool\crear_llave.ps1.'
}
$props = @{}
foreach ($line in Get-Content $propsFile) {
  if ($line -match '^\s*([A-Za-z]+)\s*=(.*)$') { $props[$Matches[1]] = $Matches[2] }
}
$jks = $props['storeFile'] -replace '/', '\'
if (-not $jks -or -not (Test-Path $jks)) { throw "No encuentro la llave en '$jks'." }
if (-not $props['storePassword']) { throw 'key.properties no tiene storePassword.' }

$keystore = [Convert]::ToBase64String([IO.File]::ReadAllBytes($jks))
gh secret set ANDROID_KEYSTORE_BASE64 --body $keystore
if ($LASTEXITCODE -ne 0) { throw 'No se pudo subir ANDROID_KEYSTORE_BASE64.' }
gh secret set ANDROID_KEYSTORE_PASSWORD --body $props['storePassword']
if ($LASTEXITCODE -ne 0) { throw 'No se pudo subir ANDROID_KEYSTORE_PASSWORD.' }

Write-Host ''
Write-Host 'Listo: la llave quedó en los Secrets del repo (cifrada).'
Write-Host 'GitHub Actions ya puede compilar el APK firmado con la misma llave.'

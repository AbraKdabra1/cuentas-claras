<#
  Crea UNA SOLA VEZ la llave de firma de Cuentas Claras y android\key.properties.

  Uso, desde la carpeta del proyecto:
    powershell -ExecutionPolicy Bypass -File tool\crear_llave.ps1

  Guarda una copia del .jks y de la contraseña fuera de esta PC (USB, nube):
  si se pierden, la siguiente actualización obliga a desinstalar la app y se
  pierden los datos. En la otra PC (usuario caop) copia el .jks a
  %USERPROFILE%\keys\ y crea android\key.properties con la ruta de esa PC
  (ver android\key.properties.example).
#>
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$keytool = Join-Path $env:USERPROFILE 'develop\jdk-21\bin\keytool.exe'
$dir = Join-Path $env:USERPROFILE 'keys'
$jks = Join-Path $dir 'cuentas_claras.jks'
$props = Join-Path $root 'android\key.properties'

if (-not (Test-Path $keytool)) { throw "No encontré keytool en $keytool" }
if (Test-Path $jks) {
  throw ("Ya existe $jks. No la reemplaces: con otra llave ya no se puede " +
    "actualizar la app instalada. Si solo falta android\key.properties, " +
    "créalo a mano copiando android\key.properties.example.")
}

function Read-Plain([string]$prompt) {
  $secure = Read-Host $prompt -AsSecureString
  $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
  try { [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
  finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
}

Write-Host 'Contraseña de la llave: mínimo 8 caracteres; letras sin acentos,'
Write-Host 'números y símbolos (sin espacios, comillas ni diagonal invertida).'
$pass = Read-Plain 'Contraseña'
if ($pass -cnotmatch '^[A-Za-z0-9!#$%&()*+,./:;<=>?@^_{|}~\[\]-]{8,}$') {
  throw 'La contraseña no cumple las reglas de arriba.'
}
if ((Read-Plain 'Repite la contraseña') -cne $pass) {
  throw 'Las contraseñas no coinciden.'
}

New-Item -ItemType Directory -Force $dir | Out-Null
& $keytool -genkeypair -keystore $jks -storetype PKCS12 -alias cuentas `
  -keyalg RSA -keysize 2048 -validity 10000 `
  -storepass $pass -keypass $pass `
  -dname 'CN=Cuentas Claras, O=Personal, C=MX'
if ($LASTEXITCODE -ne 0) { throw 'keytool falló; no se creó la llave.' }

$store = $jks -replace '\\', '/'
@(
  "storePassword=$pass",
  "keyPassword=$pass",
  'keyAlias=cuentas',
  "storeFile=$store"
) | Set-Content -Encoding ascii $props

Write-Host ''
Write-Host "Listo: $jks"
Write-Host "       $props"
Write-Host 'IMPORTANTE: guarda una copia del .jks y de la contraseña fuera de esta PC.'

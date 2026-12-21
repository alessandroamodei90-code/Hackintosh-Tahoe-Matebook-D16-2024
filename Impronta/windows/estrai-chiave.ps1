# estrai-chiave.ps1 - estrae la chiave TLS (PSK, 32 byte) che il driver Goodix di Windows ha scritto nel sensore
# GXFP5130, cosi' macOS puo' usare la STESSA chiave e i due sistemi smettono di sovrascriversela.
# Stessa logica di tools/unseal_bb010002.py di Void755/gxfpmoc (MIT), riscritta in PowerShell (niente Python).
# Uso (PowerShell come amministratore):
#   powershell -ExecutionPolicy Bypass -File .\estrai-chiave.ps1
# Scrive psk_windows.bin nella stessa cartella dello script. NON stampa la chiave.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Security

function Hex([string]$h) { [byte[]]($h -split '(..)' | Where-Object { $_ } | ForEach-Object { [Convert]::ToByte($_, 16) }) }
$c1 = Hex '9d7992b38402b66c81d1f555218942a9'
$c2 = Hex '1848d71550d270d219c80632ab4f8bb3'
$c3 = Hex 'e47c8938db5250f0205617ee17da4eb4'
$root = New-Object byte[] 16
for ($i = 0; $i -lt 8; $i++)  { $root[$i] = $c1[$i] -bxor $c2[$i] -bxor $c1[$i + 8] }
for ($i = 8; $i -lt 16; $i++) { $root[$i] = $c2[$i] -bxor $c3[$i] -bxor $c3[$i - 8] }

$cache = Get-ChildItem -Path $env:ProgramData -Recurse -Filter 'Goodix_Cache.bin' -ErrorAction SilentlyContinue |
         Sort-Object LastWriteTime -Descending | Select-Object -First 1
if (-not $cache) { throw 'Goodix_Cache.bin non trovato in ProgramData (driver Goodix installato e sensore attivo?)' }
Write-Host "cache: $($cache.FullName)  ($($cache.Length) byte, modificato $($cache.LastWriteTime))"

$fs = [IO.File]::Open($cache.FullName, 'Open', 'Read', 'ReadWrite')
$data = New-Object byte[] $fs.Length; [void]$fs.Read($data, 0, $data.Length); $fs.Close()
$seed8 = $data[($data.Length - 8)..($data.Length - 1)]
$blob  = $data[0..($data.Length - 9)]

$sha = [Security.Cryptography.SHA256]::Create()
$seedHash = $sha.ComputeHash([byte[]]$seed8)
$session  = $sha.ComputeHash([byte[]]($seedHash[0..15] + $root))
$entropy  = [byte[]]($seedHash[16..31] + $session)

$psk = $null
foreach ($scope in 'LocalMachine', 'CurrentUser') {
    try { $psk = [Security.Cryptography.ProtectedData]::Unprotect([byte[]]$blob, $entropy, $scope); break } catch { $err = $_ }
}
if (-not $psk) { throw "DPAPI non riesce ad aprire la cache: $err" }
if ($psk.Length -ne 32) { throw "lunghezza inattesa: $($psk.Length) byte" }

$out = Join-Path $PSScriptRoot 'psk_windows.bin'
[IO.File]::WriteAllBytes($out, $psk)
$check = ($sha.ComputeHash($psk)[0..3] | ForEach-Object { $_.ToString('x2') }) -join ''
Write-Host "chiave scritta in $out (32 byte). Controllo (sha256, primi 4 byte): $check"
Write-Host "Copia anche l'ora della cache qui sopra: serve a capire se Windows ha appena rigenerato la chiave."

# copia anche la cache sigillata (non serve a niente senza questo Windows): macOS la usa per ricostruire
# lo stesso blocco BB010002 che ha scritto Windows, se mai dovesse riscriverlo nel sensore
Copy-Item -LiteralPath $cache.FullName -Destination (Join-Path $PSScriptRoot 'Goodix_Cache.bin') -Force
Write-Host "copiata anche Goodix_Cache.bin accanto allo script"

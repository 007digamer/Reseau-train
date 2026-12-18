# Installe Réseaux sur CE PC : fait confiance au certificat personnel puis installe le paquet.
# Double-clic droit > « Exécuter avec PowerShell » (une demande d'administrateur apparaît).
$ErrorActionPreference = 'Stop'
$dossier = Split-Path -Parent $MyInvocation.MyCommand.Path

$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
  [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) {
  Start-Process powershell -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$($MyInvocation.MyCommand.Path)`""
  exit
}

Get-ChildItem -LiteralPath $dossier -Recurse | Unblock-File
$cer = Join-Path $dossier 'reseaux-certificat.cer'
$msix = Join-Path $dossier 'Reseaux.msix'
if (-not (Test-Path $cer) -or -not (Test-Path $msix)) { throw 'reseaux-certificat.cer ou Reseaux.msix introuvable dans ce dossier.' }

Import-Certificate -FilePath $cer -CertStoreLocation 'Cert:\LocalMachine\TrustedPeople' | Out-Null
Add-AppxPackage -Path $msix
Write-Host 'Reseaux est installe : cherche « Réseaux » dans le menu Démarrer.'
Read-Host 'Appuie sur Entrée pour fermer'

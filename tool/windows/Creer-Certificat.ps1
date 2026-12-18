# À lancer UNE SEULE FOIS sur ton PC Windows (PowerShell) : crée ton certificat
# personnel de signature « Reseaux Antoine » (valable 10 ans) et prépare le secret GitHub.
#   powershell -ExecutionPolicy Bypass -File Creer-Certificat.ps1
param([string]$Sujet = 'CN=Reseaux Antoine')

$cert = New-SelfSignedCertificate -Type Custom -Subject $Sujet `
  -KeyUsage DigitalSignature -FriendlyName 'Reseaux (usage personnel)' `
  -CertStoreLocation 'Cert:\CurrentUser\My' `
  -TextExtension @('2.5.29.37={text}1.3.6.1.5.5.7.3.3', '2.5.29.19={text}') `
  -NotAfter (Get-Date).AddYears(10)

$mdp = Read-Host -AsSecureString 'Choisis un mot de passe pour le certificat (a garder)'
Export-PfxCertificate -Cert $cert -FilePath .\reseaux-certificat.pfx -Password $mdp | Out-Null
Export-Certificate -Cert $cert -FilePath .\reseaux-certificat.cer | Out-Null
[Convert]::ToBase64String([IO.File]::ReadAllBytes('.\reseaux-certificat.pfx')) |
  Set-Content .\reseaux-certificat-pfx-base64.txt -NoNewline

Write-Host ''
Write-Host 'Fichiers crees dans ce dossier :'
Write-Host '  reseaux-certificat.pfx              (cle privee : ne la partage jamais)'
Write-Host '  reseaux-certificat.cer              (partie publique)'
Write-Host '  reseaux-certificat-pfx-base64.txt   (a coller dans GitHub)'
Write-Host ''
Write-Host 'Dans GitHub : depot > Settings > Secrets and variables > Actions > New repository secret'
Write-Host '  WINDOWS_PFX_B64      = contenu de reseaux-certificat-pfx-base64.txt'
Write-Host '  WINDOWS_PFX_PASSWORD = le mot de passe choisi ci-dessus'
Write-Host ''
Write-Host 'Ensuite chaque compilation produit un paquet Reseaux.msix signe avec ce certificat.'

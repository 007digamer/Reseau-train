# Lecture du texte d'une image avec l'OCR integre a Windows 10/11.
# Le chemin de l'image est lu dans la variable d'environnement RESEAUX_IMAGE.
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$null = [Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]
$null = [Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType = WindowsRuntime]
$null = [Windows.Graphics.Imaging.BitmapDecoder, Windows.Graphics, ContentType = WindowsRuntime]

$asTask = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
    $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and
    $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
function Attendre($operation, $type) {
    $tache = $asTask.MakeGenericMethod($type).Invoke($null, @($operation))
    $tache.Wait(-1) | Out-Null
    $tache.Result
}

$fichier = Attendre ([Windows.Storage.StorageFile]::GetFileFromPathAsync($env:RESEAUX_IMAGE)) ([Windows.Storage.StorageFile])
$flux = Attendre ($fichier.OpenAsync([Windows.Storage.FileAccessMode]::Read)) ([Windows.Storage.Streams.IRandomAccessStream])
$decodeur = Attendre ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($flux)) ([Windows.Graphics.Imaging.BitmapDecoder])
$image = Attendre ($decodeur.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
$moteur = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages()
if ($null -eq $moteur) { [Console]::Error.WriteLine('AUCUNE_LANGUE_OCR'); exit 2 }
$resultat = Attendre ($moteur.RecognizeAsync($image)) ([Windows.Media.Ocr.OcrResult])
$resultat.Lines | ForEach-Object { $_.Text }
$flux.Dispose()

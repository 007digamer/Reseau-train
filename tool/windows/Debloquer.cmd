@echo off
rem Retire la marque "telecharge depuis Internet" de tous les fichiers de ce dossier
rem (supprime l'avertissement Windows "non securise" au lancement de reseaux.exe).
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-ChildItem -LiteralPath '%~dp0' -Recurse | Unblock-File; Write-Host 'Fichiers debloques : lance reseaux.exe.'"
pause

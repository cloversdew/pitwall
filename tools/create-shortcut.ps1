# Creates "SimRaceOverlays Live" shortcuts (Desktop + Start menu) that run the
# app straight from this folder's source, with no installer involved.
# Changes to the source take effect the next time the app starts; while it is
# running, the app offers a "Restart now" button when its files change.
#
#   powershell -ExecutionPolicy Bypass -File tools\create-shortcut.ps1

$ErrorActionPreference = 'Stop'

$desktopDir = Join-Path (Split-Path $PSScriptRoot -Parent) 'desktop'
$electron = Join-Path $desktopDir 'node_modules\electron\dist\electron.exe'
$icon = Join-Path $desktopDir 'assets\icon.ico'

if (-not (Test-Path $electron)) {
    throw "Electron is not installed yet. Run 'npm install' and then 'npx electron --version' in $desktopDir first."
}

$shell = New-Object -ComObject WScript.Shell
$targets = @(
    [Environment]::GetFolderPath('Desktop'),
    [Environment]::GetFolderPath('Programs')
)
foreach ($folder in $targets) {
    $path = Join-Path $folder 'SimRaceOverlays Live.lnk'
    $shortcut = $shell.CreateShortcut($path)
    $shortcut.TargetPath = $electron
    $shortcut.Arguments = '"' + $desktopDir + '"'
    $shortcut.WorkingDirectory = $desktopDir
    $shortcut.Description = 'SimRaceOverlays, running from source'
    if (Test-Path $icon) { $shortcut.IconLocation = $icon }
    $shortcut.Save()
    Write-Output "Created $path"
}

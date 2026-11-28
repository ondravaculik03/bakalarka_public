#Requires -RunAsAdministrator
$INSTALL_DIR = "$env:ProgramFiles\Mastiff"
$CONFIG_DIR = "$env:ProgramData\Mastiff"

# rmdir místo Remove-Item: Remove-Item -Recurse v PowerShellu 5.1 projde junction uvnitř složky
# a smaže i to, kam vede. rmdir /s smaže jen junction samotnou.

# Odstranění souborů
if (Test-Path $INSTALL_DIR) {
    cmd /c rmdir /s /q "$INSTALL_DIR"
    Write-Host "Install folder removed."
}

# Odstranění configu
if (Test-Path $CONFIG_DIR) {
    cmd /c rmdir /s /q "$CONFIG_DIR"
    Write-Host "Config folder removed."
}

# Odstranění z PATH
$path = [Environment]::GetEnvironmentVariable("Path", "Machine")
$newPath = ($path -split ";" | Where-Object { $_ -ne $INSTALL_DIR }) -join ";"
[Environment]::SetEnvironmentVariable("Path", $newPath, "Machine")
Write-Host "PATH updated."

# Odstranění Scheduled Tasks
schtasks /delete /tn "MonitoringAgent" /f
schtasks /delete /tn "MonitoringAgentHourly" /f
Write-Host "Scheduled Tasks removed."

Write-Host "Uninstall done."

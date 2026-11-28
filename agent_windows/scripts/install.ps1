#Requires -RunAsAdministrator
$ErrorActionPreference = "Stop"

$GITHUB_REPO = "ondravaculik03/bakalarka_public"
$INSTALL_DIR = "$env:ProgramFiles\Mastiff"
$CONFIG_DIR = "$env:ProgramData\Mastiff"

# Hlavičky pro GitHub API
$headers = @{
    "Accept" = "application/vnd.github+json"
    "User-Agent" = "MonitoringAgentInstaller"
}

# Stáhni z GitHub
try {
    $release = Invoke-RestMethod "https://api.github.com/repos/$GITHUB_REPO/releases/latest" -Headers $headers
} catch {
    throw "Couldn't get the latest release from GitHub. Check that a published release exists."
}


# Najdi agent-service a agent-cli .exe soubory podle prefixu a přípony
$agentAsset = $release.assets | Where-Object { $_.name -like "agent-service*.exe" }
$cliAsset   = $release.assets | Where-Object { $_.name -like "agent-cli*.exe" }

if (-not $agentAsset -or -not $cliAsset) {
    throw "Couldn't find agent-service*.exe or agent-cli*.exe in the release."
}

$agentUrl = $agentAsset[0].browser_download_url
$cliUrl   = $cliAsset[0].browser_download_url

$temp = "$env:TEMP\monitoring-agent"
New-Item -ItemType Directory -Path $temp -Force | Out-Null

# Stáhni a ulož pod pevnými názvy
Invoke-WebRequest -Uri $agentUrl -OutFile "$temp\agent-service.exe"
Invoke-WebRequest -Uri $cliUrl -OutFile "$temp\agent-cli.exe"

# Instaluj
New-Item -ItemType Directory -Path $INSTALL_DIR -Force | Out-Null

# Do ProgramData může psát každý uživatel a kdo složku vytvoří, je její vlastník a může si
# kdykoli vrátit přístup. Existující složku proto beru jen když ji udělal tenhle instalátor.
# Mazat jen Explorerem nebo rmdir, Remove-Item v PowerShellu 5.1 jde i do cíle junction.
$notOursMessage = "$CONFIG_DIR wasn't created by this installer. Delete it in Explorer or with cmd /c rmdir /s /q $CONFIG_DIR (not Remove-Item), then run the installer again."
$justCreated = $false
if (Test-Path $CONFIG_DIR) {
    $folder = Get-Item $CONFIG_DIR -Force
    $acl = Get-Acl $CONFIG_DIR
    $owner = $acl.GetOwner([Security.Principal.SecurityIdentifier]).Value
    if ($folder.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw $notOursMessage
    }
    if ($owner -ne "S-1-5-18" -and $owner -ne "S-1-5-32-544") {
        throw $notOursMessage
    }
    # Pořád dědí z ProgramData = náš icacls na ni nikdy neběžel (třeba ji vytvořil sám agent)
    if (-not $acl.AreAccessRulesProtected) {
        throw $notOursMessage
    }
} else {
    # Bez -Force, ať to spadne když ji někdo stihne vytvořit mezi Test-Path a tímhle
    New-Item -ItemType Directory -Path $CONFIG_DIR | Out-Null
    $justCreated = $true
}

# Config obsahuje tajné údaje (klíč stroje agent.key), číst je smí jen SYSTEM a Administrators.
# SID místo názvů skupin, protože česká Windows je pojmenovávají jinak.
icacls $CONFIG_DIR /inheritance:r /grant:r "*S-1-5-18:(OI)(CI)F" "*S-1-5-32-544:(OI)(CI)F" | Out-Null
# Stop nezachytí chybový kód nativního programu, proto se kontroluje ručně
if ($LASTEXITCODE -ne 0) {
    throw "Couldn't restrict access to $CONFIG_DIR to SYSTEM and Administrators."
}
# Vlastník může ACL kdykoli přepsat, tak ho nastavím natvrdo na Administrators.
# Elevovaný admin je tak většinou vlastník už sám, ale jistota.
icacls $CONFIG_DIR /setowner "*S-1-5-32-544" | Out-Null
if ($LASTEXITCODE -ne 0) {
    throw "Couldn't set Administrators as the owner of $CONFIG_DIR."
}
# Mezi vytvořením a icacls měla složka práva ProgramData, takže tam mohl někdo něco podstrčit.
# Čerstvě vytvořená složka musí být prázdná.
if ($justCreated -and (Get-ChildItem $CONFIG_DIR -Force)) {
    throw $notOursMessage
}
Copy-Item "$temp\agent-service.exe" "$INSTALL_DIR\" -Force
Copy-Item "$temp\agent-cli.exe" "$INSTALL_DIR\" -Force

# PATH
$path = [Environment]::GetEnvironmentVariable("Path", "Machine")
if ($path -notlike "*$INSTALL_DIR*") {
    [Environment]::SetEnvironmentVariable("Path", "$path;$INSTALL_DIR", "Machine")
}
# Skript běží přes irm | iex v otevřeném okně, takže agent-cli funguje hned bez nového okna
if ($env:Path -notlike "*$INSTALL_DIR*") {
    $env:Path += ";$INSTALL_DIR"
}

# Scheduled tasks
# Register-ScheduledTask misto schtasks: schtasks neumi nastavit beh na baterku (notebook by jinak
# na baterce vubec nehlasil) a cestu bere jako jeden retezec s uvozovkami, ktere PowerShell 5.1 zahodi.
# Tady je cesta zvlast, takze uvozovky nejsou potreba. S-1-5-18 = SYSTEM, SID kvuli ceskym nazvum.
$action = New-ScheduledTaskAction -Execute "$INSTALL_DIR\agent-service.exe"
$principal = New-ScheduledTaskPrincipal -UserId "S-1-5-18" -LogonType ServiceAccount -RunLevel Highest
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
# Hned po startu jeste nemusi bezet sit, check-in by spadl a dalsi by byl az za hodinu
$startup = New-ScheduledTaskTrigger -AtStartup
$startup.Delay = "PT1M"
Register-ScheduledTask -TaskName "MonitoringAgent" -Action $action -Trigger $startup -Principal $principal -Settings $settings -Force | Out-Null
Register-ScheduledTask -TaskName "MonitoringAgentHourly" -Action $action -Trigger (New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Hours 1)) -Principal $principal -Settings $settings -Force | Out-Null

# Cleanup
Remove-Item -Path $temp -Recurse -Force

Write-Host "Done. Next: agent-cli enroll <server> --code <code> --cert-hash <hash> (copy it from the dashboard's Add machines)"

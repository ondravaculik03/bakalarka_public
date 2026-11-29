import json
import os
import stat
import subprocess
from pathlib import Path

CONFIG_DIR = Path(os.getenv("PROGRAMDATA", ".")) / "Mastiff"
CONFIG_FILE = CONFIG_DIR / "config.json"
KEY_FILE = CONFIG_DIR / "agent.key"
CERTIFICATE_FILE = CONFIG_DIR / "agent.pem"
CA_FILE = CONFIG_DIR / "ca.pem"

# celé cesty: Windows hledá exe v aktuální složce dřív než v System32 a PATH, agent-cli spuštěný
# jako admin ze složky, kam může psát uživatel, by spustil podstrčený powershell.exe
POWERSHELL_EXE = Path(os.environ["SystemRoot"]) / "System32" / "WindowsPowerShell" / "v1.0" / "powershell.exe"
SCHTASKS_EXE = Path(os.environ["SystemRoot"]) / "System32" / "schtasks.exe"


def load():
    """Loads the config, an empty one if it doesn't exist yet."""
    # agent_id tady nevzniká, dělá ho jen enroll, jinak by každý naklonovaný image měl stejné ID
    if CONFIG_FILE.exists():
        with open(CONFIG_FILE, "r") as f:
            return json.load(f)
    return {}


def save(config):
    """Saves the config."""
    with open(CONFIG_FILE, "w") as f:
        json.dump(config, f, indent=2)


def is_config_dir_trusted():
    """Returns True when CONFIG_DIR passes install.ps1's checks (no junction, owner, no inheritance)."""
    # Složku dělá jen install.ps1, agent ji nikdy nevytváří: nová složka v ProgramData by dostala
    # jeho práva a uživatelé by v ní mohli číst klíč i log. Kontroly jsou stejné jako v install.ps1.
    # cokoli, co se nepovede (složka chybí, PowerShell spadne), znamená nedůvěryhodná
    try:
        if os.lstat(CONFIG_DIR).st_file_attributes & stat.FILE_ATTRIBUTE_REPARSE_POINT:
            return False
        # SID místo názvů, česká Windows skupiny pojmenovávají jinak
        script = (
            f"$acl = Get-Acl -LiteralPath '{CONFIG_DIR}'; "
            "[PSCustomObject]@{ "
            "owner = $acl.GetOwner([Security.Principal.SecurityIdentifier]).Value; "
            "protected = $acl.AreAccessRulesProtected "
            "} | ConvertTo-Json -Compress"
        )
        result = subprocess.run(
            [str(POWERSHELL_EXE), "-NoProfile", "-NonInteractive", "-Command", script],
            capture_output=True,
            text=True,
            encoding="utf-8",
            timeout=30,
            creationflags=subprocess.CREATE_NO_WINDOW,
        )
        acl = json.loads(result.stdout)
        if acl["owner"] not in ("S-1-5-18", "S-1-5-32-544"):
            return False
        # pořád dědí z ProgramData = icacls z install.ps1 na ni nikdy neběžel
        return acl["protected"] is True
    except Exception:
        return False

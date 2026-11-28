import json
import logging
import sys
from datetime import date
from logging.handlers import RotatingFileHandler

import requests
from lib.message_sender import MessageSender
from lib.system_info_reporter import SystemInfoReporter

from src import config, updater

# Kontrola ještě před logováním: do nedůvěryhodné složky nesmí jít ani log, uživatelé by ho
# mohli číst. Proto konec bez zprávy, chybu ukáže jen kód 1 v "Last Run Result" úlohy.
if not config.is_config_dir_trusted():
    sys.exit(1)

# Nastavení základního logování do C:\ProgramData\Mastiff\agent_info.log
log_file = config.CONFIG_DIR / "agent_info.log"
# Nejvýš 10 MB + jedna starší kopie .1, jinak by log rostl napořád.
# encoding nutně: vlastní handler bez něj znak mimo kódovou stránku (třeba "ř") nezapíše
# a celý řádek se ztratí
logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(message)s",
    handlers=[
        RotatingFileHandler(log_file, maxBytes=10_000_000, backupCount=1, encoding="utf-8")
    ],
)

logger = logging.getLogger(__name__)


def update_checked_today():
    """Returns True when the last update check that got an answer from GitHub was today."""
    # soubor chybí, nejde přečíst nebo je v něm nesmysl = zkontroluj znova
    try:
        return updater.LAST_UPDATE_CHECK_FILE.read_text().strip() == date.today().isoformat()
    except Exception:
        return False


class Agent:
    def __init__(self):
        cfg = config.load()
        self.agent_id = cfg.get("agent_id")
        self.server_url = cfg.get("server_url")
        # bez zápisu (ID, klíč, certifikát) nemá agent čím se serveru prokázat
        if (
            not self.agent_id
            or not config.KEY_FILE.exists()
            or not config.CERTIFICATE_FILE.exists()
        ):
            logger.error("Not enrolled yet, run agent-cli enroll")
            sys.exit(1)
        self._message_sender = MessageSender(self.server_url, self.agent_id)
        self._system_info_reporter = SystemInfoReporter()
        self.message_count = 0

    def send_message(self, content):
        """Sends the check-in to the server over mutual TLS."""
        try:
            return self._message_sender.send_message(
                json.loads(content), self.message_count
            )

        except requests.exceptions.RequestException as e:
            logger.error("%s: Sending the check-in failed - %s", self.agent_id, e)
            return False

    def start_agent(self):
        """Collects the system info and sends one check-in."""
        logger.info("Agent %s starting...", self.agent_id)
        logger.info("Server URL: %s", self.server_url)

        self.message_count += 1
        system_info = self._system_info_reporter.report_system_info()

        content = json.dumps(system_info, ensure_ascii=False)

        self.send_message(content)


if __name__ == "__main__":
    # GitHub dovolí 60 dotazů za hodinu z jedné IP a ve škole je za ní třeba víc strojů,
    # proto jen jednou denně. agent-cli check-update / update se ptá vždycky
    if not update_checked_today():
        updater.update_agent()
    agent = Agent()
    agent.start_agent()

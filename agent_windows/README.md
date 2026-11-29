Build & release

Step by step, with the signing key and troubleshooting: RELEASE_AND_SIGNING_KEY_TUTORIAL.md

Fresh install: run scripts/install.ps1 as admin, it pulls agent-service and agent-cli from the latest release, installs to Program Files\Mastiff, sets up scheduled tasks.
Already-installed agents self-update by checking the latest release tag against __version__ and downloading all three exes via updater.py, which installs them only when they match the signed release manifest.

CLI usage

The agent needs Windows 10 or newer: it's built with Python 3.13+, which doesn't run on Windows 8.1 or Server 2012 R2.

Run agent-cli in an administrator prompt, its files in C:\ProgramData\Mastiff are for administrators only.

The agent sends check-ins only after the machine is enrolled with agent-cli enroll.

agent-cli enroll [server_url] [--code CODE] [--cert-hash HASH] - enroll this machine (copy the command from the dashboard's Add machines; asks for what's missing)
agent-cli status - show current config
agent-cli check-update [--auto] - check for new version
agent-cli update - update to latest version
agent-cli --version - show version

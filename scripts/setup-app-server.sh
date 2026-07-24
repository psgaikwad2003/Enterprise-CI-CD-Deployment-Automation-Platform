#!/usr/bin/env bash
# =============================================================================
# scripts/setup-app-server.sh
#
# Bootstraps a bare Ubuntu 22.04 VM into an application host.
# Ansible is NOT installed here — it only runs on the Jenkins control node.
#
# Run as a user with sudo privileges on the APP SERVER.
#
# After this script, copy the Jenkins server's public key
# (/var/lib/jenkins/.ssh/id_ed25519.pub) into ~deploy/.ssh/authorized_keys.
#
# Usage:
#   chmod +x setup-app-server.sh
#   ./setup-app-server.sh
# =============================================================================

set -euo pipefail

echo "──────────────────────────────────────────"
echo " Enterprise CI/CD — App Server Setup      "
echo "──────────────────────────────────────────"

# ── System update ─────────────────────────────────────────────────────────── #
echo "[1/4] Updating system packages..."
sudo apt-get update -qq && sudo apt-get upgrade -y -qq

# ── Java 17 ───────────────────────────────────────────────────────────────── #
echo "[2/4] Installing Java 17..."
sudo apt-get install -y -qq openjdk-17-jdk

java -version

# ── Git ───────────────────────────────────────────────────────────────────── #
echo "[3/4] Installing Git..."
sudo apt-get install -y -qq git

# ── Deploy user ───────────────────────────────────────────────────────────── #
echo "[4/4] Creating 'deploy' user and SSH directory..."

if ! id -u deploy > /dev/null 2>&1; then
    sudo adduser --disabled-password --gecos "" deploy
fi

sudo mkdir -p /home/deploy/.ssh
sudo chmod 700 /home/deploy/.ssh
sudo touch /home/deploy/.ssh/authorized_keys
sudo chmod 600 /home/deploy/.ssh/authorized_keys
sudo chown -R deploy:deploy /home/deploy/.ssh

# Grant deploy user passwordless sudo for Ansible tasks
# (scope this down to specific commands for production hardening)
echo "deploy ALL=(ALL) NOPASSWD:ALL" | sudo tee /etc/sudoers.d/deploy > /dev/null

# ── Summary ───────────────────────────────────────────────────────────────── #
echo ""
echo "══════════════════════════════════════════════════════"
echo " App server is ready. Next step:                      "
echo "                                                       "
echo " On the JENKINS SERVER, run:                          "
echo "   sudo cat /var/lib/jenkins/.ssh/id_ed25519.pub      "
echo "                                                       "
echo " Then on THIS server, append that key:                "
echo "   echo '<paste key>' | sudo tee -a \                 "
echo "     /home/deploy/.ssh/authorized_keys                "
echo "                                                       "
echo " Then test from the Jenkins server:                   "
echo "   sudo -u jenkins ssh deploy@$(hostname -I | awk '{print $1}') hostname"
echo "══════════════════════════════════════════════════════"

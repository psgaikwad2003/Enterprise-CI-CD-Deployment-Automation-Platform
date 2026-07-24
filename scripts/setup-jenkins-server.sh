#!/usr/bin/env bash
# =============================================================================
# scripts/setup-jenkins-server.sh
#
# Bootstraps a bare Ubuntu 22.04 VM into a Jenkins + Ansible + Maven CI node.
# Run as a user with sudo privileges (NOT as root).
#
# Usage:
#   chmod +x setup-jenkins-server.sh
#   ./setup-jenkins-server.sh
# =============================================================================

set -euo pipefail

echo "──────────────────────────────────────────"
echo " Enterprise CI/CD — Jenkins Server Setup  "
echo "──────────────────────────────────────────"

# ── System update ─────────────────────────────────────────────────────────── #
echo "[1/6] Updating system packages..."
sudo apt-get update -qq && sudo apt-get upgrade -y -qq

# ── Java 17 ───────────────────────────────────────────────────────────────── #
echo "[2/6] Installing Java 17..."
sudo apt-get install -y -qq openjdk-17-jdk

java -version

# ── Jenkins ───────────────────────────────────────────────────────────────── #
echo "[3/6] Installing Jenkins..."
curl -fsSL https://pkg.jenkins.io/debian-stable/jenkins.io-2023.key \
  | sudo tee /usr/share/keyrings/jenkins-keyring.asc > /dev/null

echo "deb [signed-by=/usr/share/keyrings/jenkins-keyring.asc] \
  https://pkg.jenkins.io/debian-stable binary/" \
  | sudo tee /etc/apt/sources.list.d/jenkins.list > /dev/null

sudo apt-get update -qq
sudo apt-get install -y -qq jenkins

sudo systemctl enable jenkins
sudo systemctl start jenkins

# ── Git ───────────────────────────────────────────────────────────────────── #
echo "[4/6] Installing Git..."
sudo apt-get install -y -qq git

# ── Ansible ───────────────────────────────────────────────────────────────── #
echo "[5/6] Installing Ansible..."
sudo apt-get install -y -qq software-properties-common
sudo add-apt-repository --yes --update ppa:ansible/ansible
sudo apt-get install -y -qq ansible

# ── Maven ─────────────────────────────────────────────────────────────────── #
echo "[6/6] Installing Maven..."
sudo apt-get install -y -qq maven

# ── Summary ───────────────────────────────────────────────────────────────── #
echo ""
echo "══════════════════════════════════════════"
echo " Installation complete. Verify versions:  "
echo "══════════════════════════════════════════"
java        -version
git         --version
ansible     --version | head -1
mvn         -version  | head -1
sudo systemctl status jenkins | grep "Active:"

echo ""
echo "Jenkins initial admin password:"
sudo cat /var/lib/jenkins/secrets/initialAdminPassword

echo ""
echo "Open http://$(hostname -I | awk '{print $1}'):8080 to finish Jenkins setup."

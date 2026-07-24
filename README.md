# Enterprise CI/CD Deployment Automation Platform

> A production-shaped Jenkins + Ansible pipeline that builds a Spring Boot application,
> archives the artifact, and deploys it to **dev / QA / prod** with health checks,
> automatic rollback, and a manual approval gate before production.

---

## Table of Contents

- [Architecture](#architecture)
- [Project Structure](#project-structure)
- [Prerequisites](#prerequisites)
- [Quick Start](#quick-start)
- [Pipeline Stages](#pipeline-stages)
- [Multi-Environment Configuration](#multi-environment-configuration)
- [Rollback](#rollback)
- [Documentation](#documentation)
- [Common Pitfalls](#common-pitfalls)
- [License](#license)

---

## Architecture

```
GitHub push
    │
    ▼
Jenkins: Checkout → Build & Test → Archive JAR
    │
    ├─ (prod only) Manual Approval gate
    │
    ▼
Ansible: backup → copy JAR → systemd unit → enable → health check
    │
    ├─ healthy  ──► Success notification (Slack)
    │
    └─ unhealthy ─► Auto-rollback → Failure notification (Slack)
```

See [docs/architecture.md](docs/architecture.md) for the full Mermaid diagram and component map.

---

## Project Structure

```
enterprise-cicd-demo/
├── Jenkinsfile                          # Declarative pipeline (all stages)
├── pom.xml                              # Maven / Spring Boot build config
├── .gitignore
│
├── src/
│   ├── main/
│   │   ├── java/com/example/App.java   # Spring Boot app + /health endpoint
│   │   └── resources/application.yml
│   └── test/
│       └── java/com/example/AppTest.java
│
├── ansible/
│   ├── deploy.yml                       # Top-level deploy playbook
│   ├── rollback.yml                     # Standalone rollback playbook
│   │
│   ├── inventories/
│   │   ├── dev/
│   │   │   ├── hosts.ini               # Dev app server IP
│   │   │   └── group_vars/app.yml      # service_port: 8081
│   │   ├── qa/
│   │   │   ├── hosts.ini               # QA app server IP
│   │   │   └── group_vars/app.yml      # service_port: 8082
│   │   └── prod/
│   │       ├── hosts.ini               # Two prod app server IPs
│   │       └── group_vars/app.yml      # service_port: 8080
│   │
│   └── roles/
│       └── deploy_app/
│           ├── defaults/main.yml        # Role defaults (lowest precedence)
│           ├── handlers/main.yml        # restart demo-app (fires on change)
│           ├── tasks/main.yml           # backup → deploy → systemd → health
│           ├── templates/
│           │   └── demo-app.service.j2  # Jinja2 systemd unit template
│           └── meta/main.yml
│
├── scripts/
│   ├── setup-jenkins-server.sh          # Bootstrap Jenkins + Ansible + Maven
│   └── setup-app-server.sh             # Bootstrap app server + deploy user
│
└── docs/
    ├── build-guide.md                   # Phases 1–7  (setup through first pipeline)
    ├── build-guide-phases-8-12.md       # Phases 8–12 (artifacts, roles, rollback)
    ├── build-guide-phases-13-16.md      # Phases 13–16 (multi-env, approvals, health)
    ├── architecture.md                  # Diagram + component map
    └── runbook.md                       # Troubleshooting reference
```

---

## Prerequisites

| Requirement | Notes |
|---|---|
| 8 GB RAM (16 GB recommended) | Running 2+ VMs simultaneously |
| VirtualBox + Vagrant **or** AWS account | Free tier works; `t3.small` recommended for Jenkins |
| GitHub account | For source control and webhook triggers |
| Basic Linux CLI | `sudo`, `ssh`, `nano`/`vim`, file permissions |

**VM Sizing:**

| Machine | Role | OS | Specs |
|---|---|---|---|
| `jenkins-server` | Jenkins, Ansible, Maven | Ubuntu 22.04 LTS | 2 vCPU / 4 GB RAM |
| `app-server` | Runs the deployed app | Ubuntu 22.04 LTS | 1 vCPU / 2 GB RAM |

---

## Quick Start

### 1. Bootstrap the servers

```bash
# On jenkins-server
chmod +x scripts/setup-jenkins-server.sh
./scripts/setup-jenkins-server.sh

# On app-server
chmod +x scripts/setup-app-server.sh
./scripts/setup-app-server.sh
```

### 2. Configure passwordless SSH

```bash
# On jenkins-server — generate key for the jenkins OS user
sudo -u jenkins -H ssh-keygen -t ed25519 -C "jenkins-ci" \
  -f /var/lib/jenkins/.ssh/id_ed25519 -N ""

# Copy the public key to the app server
sudo cat /var/lib/jenkins/.ssh/id_ed25519.pub
# Paste it into /home/deploy/.ssh/authorized_keys on the app server

# Test
sudo -u jenkins ssh deploy@<app-server-ip> "hostname"
```

### 3. Update inventory IPs

Edit `ansible/inventories/*/hosts.ini` to match your actual server IPs.

### 4. Create the Jenkins pipeline job

1. New Item → `enterprise-cicd-pipeline` → **Multibranch Pipeline** (or **Pipeline**)
2. Source: **Pipeline script from SCM** → Git → this repo URL
3. Script path: `Jenkinsfile`
4. Build with Parameters → choose `ENVIRONMENT`

### 5. Verify

```bash
# On jenkins-server
ansible app -i ansible/inventories/dev/hosts.ini -m ping

# After first pipeline run — on app-server
sudo systemctl status demo-app
curl http://localhost:8081/health
```

---

## Pipeline Stages

| Stage | Description |
|---|---|
| **Checkout** | Pulls source from GitHub |
| **Build & Test** | `mvn clean package`, publishes JUnit results |
| **Archive Artifact** | Stores fingerprinted JAR on Jenkins build page |
| **Approval** | Manual gate — prod deploys only |
| **Deploy** | Ansible: backup → copy JAR → systemd → health check; auto-rollback on failure |

---

## Multi-Environment Configuration

Select the target with **Build with Parameters** → `ENVIRONMENT`:

| Environment | Inventory | Port |
|---|---|---|
| `dev` | `inventories/dev/hosts.ini` | `8081` |
| `qa` | `inventories/qa/hosts.ini` | `8082` |
| `prod` | `inventories/prod/hosts.ini` | `8080` |

Per-environment settings live in `inventories/<env>/group_vars/app.yml` and override role defaults automatically — no changes to the role itself required.

---

## Rollback

**Automatic:** triggered by the Jenkinsfile `try/catch` when the Ansible health check fails.

**Manual:**

```bash
ansible-playbook \
  -i ansible/inventories/<env>/hosts.ini \
  ansible/rollback.yml
```

Restores the most recent timestamped backup from `/opt/demo/backups/` and restarts the service. If no backups exist, the playbook fails fast with a clear message.

---

## Documentation

| Document | Purpose |
|---|---|
| [docs/build-guide.md](docs/build-guide.md) | Phase-by-phase setup guide (Phases 1–7) |
| [docs/build-guide-phases-8-12.md](docs/build-guide-phases-8-12.md) | Artifact archiving, Ansible roles, rollback (Phases 8–12) |
| [docs/build-guide-phases-13-16.md](docs/build-guide-phases-13-16.md) | Multi-env, approvals, health checks, docs (Phases 13–16) |
| [docs/architecture.md](docs/architecture.md) | Pipeline flow diagram + component map |
| [docs/runbook.md](docs/runbook.md) | Troubleshooting for every failure mode |

---

## Common Pitfalls

| Symptom | Root Cause | Fix |
|---|---|---|
| "Works in terminal, not in Jenkins" | Jenkins runs as `jenkins` OS user with different PATH/SSH keys | Test with `sudo -u jenkins <command>` |
| Ansible connectivity fails | SSH key or permission issue | Re-run Phase 2; use `ssh -v` to diagnose |
| Variable has wrong value | Ansible precedence: `defaults` < `group_vars` < `--extra-vars` | Run with `-v` to inspect resolved values |
| Service restarts on every deploy | Playbook copies an always-new file (e.g. timestamp in filename) | Ensure JAR name is stable; Ansible's `copy` uses checksums |
| `input` step blocks all builds | Single Jenkins executor is held by approval wait | Click Proceed/Abort in Jenkins UI |

---

## License

MIT — see [LICENSE](LICENSE) for details.

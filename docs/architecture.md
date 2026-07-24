# Architecture

## Pipeline Flow

```mermaid
flowchart LR
    A[Developer pushes to GitHub] --> B[Jenkins: Checkout]
    B --> C[Jenkins: Build & Test]
    C --> D[Jenkins: Archive Artifact]
    D --> E{Environment = prod?}
    E -- yes --> F[Manual Approval]
    E -- no --> G[Ansible: Deploy]
    F --> G
    G --> H[Ansible: Health Check]
    H -- healthy --> I[Success notification]
    H -- unhealthy --> J[Ansible: Auto-Rollback]
    J --> K[Failure notification]
```

## Component Map

| Component | Location | Purpose |
|---|---|---|
| Jenkins | `jenkins-server:8080` | CI orchestrator — build, test, archive, deploy |
| Ansible | Jenkins server (control node) | Agentless remote configuration |
| `deploy_app` role | `ansible/roles/deploy_app/` | Reusable unit: copy JAR, write systemd, health check |
| `deploy.yml` | `ansible/deploy.yml` | Top-level playbook — hosts + role reference |
| `rollback.yml` | `ansible/rollback.yml` | Standalone restore from latest backup |
| App server | `app-server` | Runs `demo-app` as a systemd service |
| GitHub | Remote | Source of truth for code and `Jenkinsfile` |

## Key Design Decisions

- **Ansible is agentless** — only installed on Jenkins server, SSH to app server
- **Role defaults < group_vars < --extra-vars** — env-specific config flows in without touching the role
- **Backup before deploy** — timestamped JAR in `/opt/demo/backups/` before every overwrite
- **Handler = restart only on change** — idempotent runs don't bounce healthy services
- **Auto-rollback at pipeline level** — Jenkins `try/catch` calls `rollback.yml` and re-raises the error, so build stays FAILED

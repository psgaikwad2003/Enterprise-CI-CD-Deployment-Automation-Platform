# Enterprise CI/CD — Build Guide (Phases 13–16)

---

## Phase 13 — Multi-Environment Support (Dev / QA / Prod)

### 13.1 Restructure Inventory

```bash
mkdir -p ~/ansible-deploy/inventories/{dev,qa,prod}/group_vars
```

`inventories/dev/hosts.ini`:
```ini
[app]
192.168.1.20 ansible_user=deploy
```

`inventories/qa/hosts.ini`:
```ini
[app]
192.168.1.30 ansible_user=deploy
```

`inventories/prod/hosts.ini`:
```ini
[app]
192.168.1.40 ansible_user=deploy
192.168.1.41 ansible_user=deploy
```

### 13.2 Per-Environment Variables

`inventories/dev/group_vars/app.yml`:
```yaml
---
service_port: 8081
```

`inventories/qa/group_vars/app.yml`:
```yaml
---
service_port: 8082
```

`inventories/prod/group_vars/app.yml`:
```yaml
---
service_port: 8080
```

> `group_vars` override role `defaults/main.yml` automatically — nothing inside the role needs to change.

### 13.3 Invoke Per Environment

```bash
ansible-playbook -i inventories/dev/hosts.ini deploy.yml --extra-vars "jar_source=<path>.jar"
ansible-playbook -i inventories/qa/hosts.ini deploy.yml --extra-vars "jar_source=<path>.jar"
ansible-playbook -i inventories/prod/hosts.ini deploy.yml --extra-vars "jar_source=<path>.jar"
```

### 13.4 Parameterize the Jenkins Pipeline

```groovy
pipeline {
    agent any
    parameters {
        choice(name: 'ENVIRONMENT', choices: ['dev', 'qa', 'prod'], description: 'Target environment')
    }
    stages {
        stage('Checkout') {
            steps {
                git branch: 'main', url: 'https://github.com/<your-username>/enterprise-cicd-demo.git'
            }
        }
        stage('Build') {
            steps { sh 'mvn clean package' }
        }
        stage('Archive') {
            steps {
                archiveArtifacts artifacts: 'target/*.jar', fingerprint: true, allowEmptyArchive: false
            }
        }
        stage('Deploy') {
            steps {
                sh """
                  ansible-playbook -i /home/jenkins/ansible-deploy/inventories/${params.ENVIRONMENT}/hosts.ini \
                    /home/jenkins/ansible-deploy/deploy.yml \
                    --extra-vars "jar_source=${WORKSPACE}/target/demo-app-1.0-SNAPSHOT.jar"
                """
            }
        }
    }
}
```

Use **Build with Parameters** → select `dev`, `qa`, or `prod`.

### 13.5 Checklist

- [ ] Three inventories with distinct IPs and `service_port` values
- [ ] Dev and QA deploy back-to-back on different ports
- [ ] Jenkins job shows `ENVIRONMENT` dropdown
- [ ] Nothing inside `roles/deploy_app/` changed to support this

---

## Phase 14 — Deployment Approvals and Notifications

### 14.1 Manual Gate Before Prod

```groovy
stage('Approval') {
    when {
        expression { params.ENVIRONMENT == 'prod' }
    }
    steps {
        input message: "Deploy build ${env.BUILD_NUMBER} to PRODUCTION?", ok: 'Deploy'
    }
}
```

> A paused `input` step ties up a Jenkins executor. Fine for single-agent setups; revisit if adding more pipelines.

### 14.2 Post-Build Notifications

**Email:**
```groovy
post {
    success {
        mail to: 'you@example.com',
             subject: "SUCCESS: ${env.JOB_NAME} #${env.BUILD_NUMBER}",
             body: "Deployed to ${params.ENVIRONMENT} successfully. ${env.BUILD_URL}"
    }
    failure {
        mail to: 'you@example.com',
             subject: "FAILED: ${env.JOB_NAME} #${env.BUILD_NUMBER}",
             body: "Build/deploy to ${params.ENVIRONMENT} failed. Check ${env.BUILD_URL}console"
    }
}
```

**Slack** (requires Slack Notification plugin + webhook configured):
```groovy
post {
    success {
        slackSend channel: '#deployments', color: 'good',
                  message: "✅ ${env.JOB_NAME} #${env.BUILD_NUMBER} deployed to ${params.ENVIRONMENT}"
    }
    failure {
        slackSend channel: '#deployments', color: 'danger',
                  message: "❌ ${env.JOB_NAME} #${env.BUILD_NUMBER} failed for ${params.ENVIRONMENT} — ${env.BUILD_URL}console"
    }
}
```

### 14.3 Full Pipeline with Approval + Notifications

```groovy
pipeline {
    agent any
    parameters {
        choice(name: 'ENVIRONMENT', choices: ['dev', 'qa', 'prod'], description: 'Target environment')
    }
    stages {
        stage('Checkout') {
            steps {
                git branch: 'main', url: 'https://github.com/<your-username>/enterprise-cicd-demo.git'
            }
        }
        stage('Build') {
            steps { sh 'mvn clean package' }
        }
        stage('Archive') {
            steps {
                archiveArtifacts artifacts: 'target/*.jar', fingerprint: true, allowEmptyArchive: false
            }
        }
        stage('Approval') {
            when {
                expression { params.ENVIRONMENT == 'prod' }
            }
            steps {
                input message: "Deploy build ${env.BUILD_NUMBER} to PRODUCTION?", ok: 'Deploy'
            }
        }
        stage('Deploy') {
            steps {
                sh """
                  ansible-playbook -i /home/jenkins/ansible-deploy/inventories/${params.ENVIRONMENT}/hosts.ini \
                    /home/jenkins/ansible-deploy/deploy.yml \
                    --extra-vars "jar_source=${WORKSPACE}/target/demo-app-1.0-SNAPSHOT.jar"
                """
            }
        }
    }
    post {
        success {
            slackSend channel: '#deployments', color: 'good',
                      message: "✅ ${env.JOB_NAME} #${env.BUILD_NUMBER} deployed to ${params.ENVIRONMENT}"
        }
        failure {
            slackSend channel: '#deployments', color: 'danger',
                      message: "❌ ${env.JOB_NAME} #${env.BUILD_NUMBER} failed for ${params.ENVIRONMENT} — ${env.BUILD_URL}console"
        }
    }
}
```

### 14.4 Checklist

- [ ] `dev`/`qa` deploys skip Approval stage
- [ ] `prod` deploy shows Proceed / Abort prompt
- [ ] Clicking Abort stops pipeline before touching prod server
- [ ] Success and failure each produce correct notification

---

## Phase 15 — Health Checks and Error Handling

### 15.1 Health-Check Task

Add to end of `roles/deploy_app/tasks/main.yml`:

```yaml
- name: Wait for service to report healthy
  uri:
    url: "http://localhost:{{ service_port }}/health"
    status_code: 200
  register: health_check
  until: health_check.status == 200
  retries: 10
  delay: 3
  ignore_errors: yes

- name: Fail deploy if health check never passed
  fail:
    msg: "Service failed health check after deploy — see rollback.yml"
  when: health_check.failed
```

> Retries every 3s, up to 30s total — long enough for JVM startup, short enough not to hang.

### 15.2 Auto-Rollback in Jenkins

```groovy
stage('Deploy') {
    steps {
        script {
            try {
                sh """
                  ansible-playbook -i /home/jenkins/ansible-deploy/inventories/${params.ENVIRONMENT}/hosts.ini \
                    /home/jenkins/ansible-deploy/deploy.yml \
                    --extra-vars "jar_source=${WORKSPACE}/target/demo-app-1.0-SNAPSHOT.jar"
                """
            } catch (err) {
                echo "Deploy failed health check — rolling back automatically"
                sh """
                  ansible-playbook -i /home/jenkins/ansible-deploy/inventories/${params.ENVIRONMENT}/hosts.ini \
                    /home/jenkins/ansible-deploy/rollback.yml
                """
                error("Deploy to ${params.ENVIRONMENT} failed and was rolled back. See console output above.")
            }
        }
    }
}
```

> Auto-rollback re-raises an error so the build is still marked **FAILED** and notifications fire.

### 15.3 Checklist

- [ ] Working JAR passes health check → pipeline green
- [ ] Broken JAR (crashes on startup) fails health check
- [ ] `rollback.yml` runs automatically on failure; previous version restored
- [ ] Jenkins build still marked **FAILED** even after successful rollback

---

## Phase 16 — Professional Documentation

### 16.1 Target Repo Structure

```
enterprise-cicd-demo/
├── Jenkinsfile
├── pom.xml
├── src/main/java/com/example/App.java
├── ansible/
│   ├── deploy.yml
│   ├── rollback.yml
│   ├── inventories/
│   │   ├── dev/{hosts.ini,group_vars/app.yml}
│   │   ├── qa/{hosts.ini,group_vars/app.yml}
│   │   └── prod/{hosts.ini,group_vars/app.yml}
│   └── roles/deploy_app/
│       ├── defaults/main.yml
│       ├── handlers/main.yml
│       ├── tasks/main.yml
│       └── templates/demo-app.service.j2
├── docs/
│   ├── build-guide.md
│   ├── architecture.md
│   └── runbook.md
└── README.md
```

> Move `~/ansible-deploy` contents into `ansible/` inside the git repo, and update Jenkinsfile paths accordingly.

### 16.2 Documentation Checklist

- [ ] A stranger could clone the repo and understand it from `README.md` alone
- [ ] `docs/architecture.md` diagram matches what the Jenkinsfile actually does
- [ ] `docs/runbook.md` covers every failure mode you personally hit while building this
- [ ] You can explain each phase's *why*, not just the *how*, without looking at this guide

---

## ✅ Full Project Checklist

| Phases | Goal |
|---|---|
| 1–7 | Jenkins + Ansible installed, SSH working, first pipeline green, first playbook idempotent |
| 8 | Artifacts archived and fingerprinted, `allowEmptyArchive: false` guards against silent failures |
| 9 | Ansible deploy wired into Jenkins, JAR lands on app server via pipeline |
| 10 | Deploy logic refactored into proper `deploy_app` role |
| 11 | Variables in `defaults/`, systemd unit from Jinja2 template, handler restarts only on change |
| 12 | Pre-deploy backups with timestamps, `rollback.yml` restores the latest one |
| 13 | Dev/QA/prod inventories, `group_vars` per env, Jenkins `choice` parameter selects target |
| 14 | Manual approval gate before prod, Slack/email notifications on success and failure |
| 15 | Health check with retries, auto-rollback + pipeline failure on unhealthy deploys |
| 16 | README, architecture diagram, runbook — all complete and accurate |

---

## Common Pitfalls

| Pitfall | Fix |
|---|---|
| "Works in terminal, not in Jenkins" | Always test as `sudo -u jenkins <command>` — PATH/SSH keys differ |
| Ansible connectivity fails | 90% SSH issues — re-check Phase 2 before touching Ansible config |
| Variable not taking expected value | Check precedence: `defaults/` < `group_vars` < `--extra-vars` |
| `become` confusion | `ansible_user` = login user; `become: yes` = privilege escalation after login |
| Re-run changes something unexpected | Playbook isn't idempotent — a task is written incorrectly |

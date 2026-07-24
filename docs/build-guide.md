# Enterprise CI/CD — Build Guide (Phases 1–7)

---

## Phase 1 — Environment Setup

### 1.1 Provision the Two Machines

**VirtualBox:** Create two Ubuntu 22.04 VMs. Note IPs with `ip a`.

| VM | IP (example) |
|---|---|
| Jenkins server | `192.168.1.10` |
| App server | `192.168.1.20` |

**AWS EC2 (alternative):** Launch two Ubuntu 22.04 instances in the same VPC/subnet. Open ports:
- `22` (SSH) — from your IP
- `8080` (Jenkins UI) — from your IP
- `22` between the two instances

### 1.2 Install on the Jenkins Server

```bash
sudo apt update && sudo apt upgrade -y

# Java
sudo apt install -y openjdk-17-jdk

# Jenkins (official repo)
curl -fsSL https://pkg.jenkins.io/debian-stable/jenkins.io-2023.key | sudo tee \
  /usr/share/keyrings/jenkins-keyring.asc > /dev/null
echo "deb [signed-by=/usr/share/keyrings/jenkins-keyring.asc]" \
  "https://pkg.jenkins.io/debian-stable binary/" | sudo tee \
  /etc/apt/sources.list.d/jenkins.list > /dev/null
sudo apt update && sudo apt install -y jenkins

# Git, Ansible, Maven
sudo apt install -y git software-properties-common
sudo add-apt-repository --yes --update ppa:ansible/ansible
sudo apt install -y ansible maven
```

Start Jenkins:

```bash
sudo systemctl enable jenkins && sudo systemctl start jenkins
sudo cat /var/lib/jenkins/secrets/initialAdminPassword
# Open http://<jenkins-ip>:8080 → Install suggested plugins → create admin user
```

Verify:

```bash
java -version && git --version && ansible --version && mvn -version
```

### 1.3 Install on the App Server

```bash
sudo apt update && sudo apt upgrade -y
sudo apt install -y openjdk-17-jdk git
# Ansible is NOT installed here — it only runs on the control node (Jenkins server)
```

---

## Phase 2 — Passwordless SSH

> Jenkins runs as the `jenkins` system user, not your personal login.

**On the Jenkins server:**

```bash
sudo -u jenkins -H ssh-keygen -t ed25519 -C "jenkins-ci" \
  -f /var/lib/jenkins/.ssh/id_ed25519 -N ""
sudo cat /var/lib/jenkins/.ssh/id_ed25519.pub
```

**On the App server** (paste the public key):

```bash
sudo adduser --disabled-password --gecos "" deploy
sudo mkdir -p /home/deploy/.ssh
echo "<paste public key here>" | sudo tee -a /home/deploy/.ssh/authorized_keys
sudo chown -R deploy:deploy /home/deploy/.ssh
sudo chmod 700 /home/deploy/.ssh && sudo chmod 600 /home/deploy/.ssh/authorized_keys

# Passwordless sudo for Ansible tasks
echo "deploy ALL=(ALL) NOPASSWD:ALL" | sudo tee /etc/sudoers.d/deploy
```

**Test from the Jenkins server:**

```bash
sudo -u jenkins ssh deploy@192.168.1.20 "hostname"
# Should return the app server hostname with NO password prompt
# Debug: sudo -u jenkins ssh -v deploy@192.168.1.20
```

---

## Phase 3 — Create the Sample Java Application

```bash
mvn archetype:generate -DgroupId=com.example -DartifactId=demo-app \
  -DarchetypeArtifactId=maven-archetype-quickstart \
  -DarchetypeVersion=1.4 -DinteractiveMode=false

cd demo-app && mvn clean package
# Produces: target/demo-app-1.0-SNAPSHOT.jar
```

---

## Phase 4 — Push to GitHub

```bash
cd demo-app
git init && git add . && git commit -m "Initial commit"
git branch -M main
git remote add origin https://github.com/<your-username>/enterprise-cicd-demo.git
git push -u origin main
# Use a Personal Access Token as password if prompted
```

---

## Phase 5 — Configure Jenkins (First Pipeline)

1. Manage Jenkins → Plugins → ensure **Pipeline** and **Git** are installed.
2. New Item → `demo-app-pipeline` → **Pipeline**.
3. Paste this script:

```groovy
pipeline {
    agent any
    stages {
        stage('Checkout') {
            steps {
                git branch: 'main', url: 'https://github.com/<your-username>/enterprise-cicd-demo.git'
            }
        }
        stage('Build') {
            steps { sh 'mvn clean package' }
        }
        stage('Success') {
            steps { echo 'Build completed successfully!' }
        }
    }
}
```

Click **Build Now** and watch Console Output. Once green, move the script to a `Jenkinsfile` in the repo and switch the job to **Pipeline script from SCM**.

---

## Phase 6 — Configure Ansible

```bash
mkdir -p ~/ansible-deploy && cd ~/ansible-deploy
```

`inventory.ini`:

```ini
[app]
192.168.1.20 ansible_user=deploy
```

Test:

```bash
ansible app -i inventory.ini -m ping
# Expected: 192.168.1.20 | SUCCESS => { "ping": "pong" }
```

---

## Phase 7 — First Playbook

`deploy.yml`:

```yaml
- name: Create deployment folder
  hosts: app
  become: yes
  tasks:
    - name: Create folder
      file:
        path: /opt/demo
        state: directory
        owner: deploy
        group: deploy
        mode: '0755'
```

```bash
ansible-playbook -i inventory.ini deploy.yml
# Run twice — second run should show changed=0 (idempotency)
```

---

## ✅ End of Week 1 Checklist

- [ ] `systemctl status jenkins` → active/running
- [ ] Jenkins UI at `http://<jenkins-ip>:8080`
- [ ] `sudo -u jenkins ssh deploy@<app-ip> hostname` → no password prompt
- [ ] GitHub repo exists with `demo-app` pushed
- [ ] Jenkins pipeline builds Maven app successfully
- [ ] `ansible app -i inventory.ini -m ping` → pong
- [ ] `ansible-playbook deploy.yml` creates `/opt/demo` on app server

---

▶ Continue: [build-guide-phases-8-12.md](build-guide-phases-8-12.md)

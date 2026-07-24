# Enterprise CI/CD — Build Guide (Phases 8–12)

---

## Phase 8 — Archive Build Artifacts in Jenkins

Update your `Jenkinsfile`:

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
        stage('Archive') {
            steps {
                archiveArtifacts artifacts: 'target/*.jar', fingerprint: true, allowEmptyArchive: false
            }
        }
        stage('Success') {
            steps { echo 'Build completed successfully!' }
        }
    }
}
```

> **`fingerprint: true`** — Jenkins computes an MD5 checksum and tracks the artifact across builds.  
> **`allowEmptyArchive: false`** — Fails loudly if no JAR is found instead of silently succeeding.

**Verify:** Build page → "Build Artifacts" link → `demo-app-1.0-SNAPSHOT.jar` downloadable.

---

## Phase 9 — Deploy the Artifact with Ansible

### 9.1 Extend the Playbook

`~/ansible-deploy/deploy.yml`:

```yaml
- name: Create deployment folder and deploy app
  hosts: app
  become: yes
  vars:
    jar_source: "{{ jar_path }}"
    jar_dest: /opt/demo/demo-app.jar
  tasks:
    - name: Create folder
      file:
        path: /opt/demo
        state: directory
        owner: deploy
        group: deploy
        mode: '0755'

    - name: Copy JAR to app server
      copy:
        src: "{{ jar_source }}"
        dest: "{{ jar_dest }}"
        owner: deploy
        group: deploy
        mode: '0644'
      register: jar_copy_result

    - name: Show whether file changed
      debug:
        msg: "JAR changed: {{ jar_copy_result.changed }}"
```

### 9.2 Test Manually

```bash
ansible-playbook -i inventory.ini deploy.yml \
  --extra-vars "jar_path=/home/<you>/demo-app/target/demo-app-1.0-SNAPSHOT.jar"

# Verify on app server:
ls -l /opt/demo/demo-app.jar
# Run again — debug should print: JAR changed: false
```

### 9.3 Wire into Jenkins Pipeline

```groovy
stage('Deploy') {
    steps {
        sh """
          ansible-playbook -i /home/jenkins/ansible-deploy/inventory.ini \
            /home/jenkins/ansible-deploy/deploy.yml \
            --extra-vars "jar_path=${WORKSPACE}/target/demo-app-1.0-SNAPSHOT.jar"
        """
    }
}
```

> **Note:** Confirm jenkins home with `sudo -u jenkins sh -c 'echo $HOME'` — may be `/var/lib/jenkins` instead of `/home/jenkins`.

### 9.4 Checklist

- [ ] JAR downloadable from Jenkins build page
- [ ] Manual `ansible-playbook` with `--extra-vars` copies JAR to `/opt/demo`
- [ ] Second run reports `changed: false`
- [ ] Jenkins `Deploy` stage succeeds end-to-end

---

## Phase 10 — Convert to Ansible Roles

### 10.1 Generate Role Skeleton

```bash
cd ~/ansible-deploy
mkdir -p roles && cd roles
ansible-galaxy init deploy_app
```

### 10.2 Move Tasks Into the Role

`roles/deploy_app/tasks/main.yml`:

```yaml
---
- name: Create deployment folder
  file:
    path: /opt/demo
    state: directory
    owner: deploy
    group: deploy
    mode: '0755'

- name: Copy JAR to app server
  copy:
    src: "{{ jar_source }}"
    dest: "{{ jar_dest }}"
    owner: deploy
    group: deploy
    mode: '0644'
  register: jar_copy_result

- name: Show whether file changed
  debug:
    msg: "JAR changed: {{ jar_copy_result.changed }}"
```

> `hosts:` and `become:` belong in the **playbook**, not the role.

### 10.3 New Top-Level Playbook

`~/ansible-deploy/deploy.yml`:

```yaml
---
- name: Deploy demo app
  hosts: app
  become: yes
  roles:
    - deploy_app
```

### 10.4 Re-test

```bash
ansible-playbook -i inventory.ini deploy.yml \
  --extra-vars "jar_source=<path>.jar jar_dest=/opt/demo/demo-app.jar"
# Behavior should be identical to Phase 9
```

### 10.5 Checklist

- [ ] `roles/deploy_app/tasks/main.yml` has folder + copy tasks; no `hosts`/`become` inside
- [ ] `deploy.yml` is ~6 lines referencing only the role
- [ ] Manual re-run produces identical behavior
- [ ] Jenkins `Deploy` stage still works unchanged

---

## Phase 11 — Variables, Templates, and Handlers

### 11.1 Defaults

`roles/deploy_app/defaults/main.yml`:

```yaml
---
app_name: demo-app
deploy_dir: /opt/demo
jar_dest: "{{ deploy_dir }}/{{ app_name }}.jar"
service_name: demo-app
service_port: 8081
deploy_user: deploy
deploy_group: deploy
```

### 11.2 Systemd Template

`roles/deploy_app/templates/demo-app.service.j2`:

```ini
[Unit]
Description={{ app_name }} service
After=network.target

[Service]
Type=simple
User={{ deploy_user }}
Group={{ deploy_group }}
WorkingDirectory={{ deploy_dir }}
ExecStart=/usr/bin/java -jar {{ jar_dest }} --server.port={{ service_port }}
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
```

### 11.3 Handler

`roles/deploy_app/handlers/main.yml`:

```yaml
---
- name: restart demo-app
  systemd:
    name: "{{ service_name }}"
    state: restarted
    daemon_reload: yes
```

### 11.4 Updated Tasks

`roles/deploy_app/tasks/main.yml`:

```yaml
---
- name: Create deployment folder
  file:
    path: "{{ deploy_dir }}"
    state: directory
    owner: "{{ deploy_user }}"
    group: "{{ deploy_group }}"
    mode: '0755'

- name: Copy JAR to app server
  copy:
    src: "{{ jar_source }}"
    dest: "{{ jar_dest }}"
    owner: "{{ deploy_user }}"
    group: "{{ deploy_group }}"
    mode: '0644'
  register: jar_copy_result
  notify: restart demo-app

- name: Deploy systemd unit file
  template:
    src: demo-app.service.j2
    dest: "/etc/systemd/system/{{ service_name }}.service"
    mode: '0644'
  notify: restart demo-app

- name: Ensure service is enabled
  systemd:
    name: "{{ service_name }}"
    enabled: yes
    daemon_reload: yes
```

### 11.5 Test

```bash
ansible-playbook -i inventory.ini deploy.yml \
  --extra-vars "jar_source=/home/<you>/demo-app/target/demo-app-1.0-SNAPSHOT.jar"

# On app server:
sudo systemctl status demo-app
curl http://localhost:8081/
```

### 11.6 Checklist

- [ ] `defaults/main.yml` holds all config values
- [ ] `cat /etc/systemd/system/demo-app.service` shows real values, not `{{ }}`
- [ ] `systemctl status demo-app` → active/running
- [ ] Re-run with same JAR → service NOT restarted
- [ ] Re-run with changed JAR → service IS restarted

---

## Phase 12 — Backup and Rollback

### 12.1 Add Backup Tasks (before the copy task)

`roles/deploy_app/tasks/main.yml` — prepend:

```yaml
- name: Check if a JAR is already deployed
  stat:
    path: "{{ jar_dest }}"
  register: existing_jar

- name: Set backup timestamp
  set_fact:
    backup_timestamp: "{{ ansible_date_time.iso8601_basic_short }}"
  when: existing_jar.stat.exists

- name: Ensure backup directory exists
  file:
    path: "{{ deploy_dir }}/backups"
    state: directory
    owner: "{{ deploy_user }}"
    group: "{{ deploy_group }}"
    mode: '0755'
  when: existing_jar.stat.exists

- name: Back up current JAR before overwriting
  copy:
    src: "{{ jar_dest }}"
    dest: "{{ deploy_dir }}/backups/{{ app_name }}-{{ backup_timestamp }}.jar"
    remote_src: yes
    owner: "{{ deploy_user }}"
    group: "{{ deploy_group }}"
  when: existing_jar.stat.exists
```

> **`remote_src: yes`** — source file lives on the remote host, not the control node.

### 12.2 Rollback Playbook

`~/ansible-deploy/rollback.yml`:

```yaml
---
- name: Roll back demo app to previous version
  hosts: app
  become: yes
  vars:
    deploy_dir: /opt/demo
    app_name: demo-app
    jar_dest: "{{ deploy_dir }}/{{ app_name }}.jar"
    service_name: demo-app

  tasks:
    - name: Find backup JARs
      find:
        paths: "{{ deploy_dir }}/backups"
        patterns: "{{ app_name }}-*.jar"
      register: backups

    - name: Fail if no backups exist
      fail:
        msg: "No backups found in {{ deploy_dir }}/backups — nothing to roll back to."
      when: backups.matched == 0

    - name: Identify most recent backup
      set_fact:
        latest_backup: "{{ (backups.files | sort(attribute='mtime', reverse=true) | first).path }}"

    - name: Show which backup will be restored
      debug:
        msg: "Rolling back to {{ latest_backup }}"

    - name: Restore the most recent backup
      copy:
        src: "{{ latest_backup }}"
        dest: "{{ jar_dest }}"
        remote_src: yes
        owner: deploy
        group: deploy
        mode: '0644'
      notify: restart demo-app

  handlers:
    - name: restart demo-app
      systemd:
        name: "{{ service_name }}"
        state: restarted
```

### 12.3 Test

```bash
# Deploy twice to generate a backup
ansible-playbook -i inventory.ini deploy.yml --extra-vars "jar_source=<path-to-v1>.jar"
ansible-playbook -i inventory.ini deploy.yml --extra-vars "jar_source=<path-to-v2>.jar"

# Confirm backup exists
ansible app -i inventory.ini -m shell -a "ls -la /opt/demo/backups" --become

# Roll back
ansible-playbook -i inventory.ini rollback.yml
```

### 12.4 Checklist

- [ ] Deploying a second time creates a timestamped backup in `/opt/demo/backups`
- [ ] Fresh server (no existing JAR) does NOT error on backup step
- [ ] `rollback.yml` correctly identifies and restores newest backup
- [ ] Running `rollback.yml` with empty `backups/` fails cleanly with a clear message

---

▶ Continue: [build-guide-phases-13-16.md](build-guide-phases-13-16.md)

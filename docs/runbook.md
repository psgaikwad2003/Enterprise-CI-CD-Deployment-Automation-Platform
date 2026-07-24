# Runbook

Operational reference for "something's wrong, what do I do."

---

## Deploy Fails at Checkout

- Check Jenkins can reach GitHub: Manage Jenkins → Credentials, verify repo URL
- Check branch name matches (`main` vs `master`)
- Test: `sudo -u jenkins git ls-remote https://github.com/<user>/<repo>.git`

## Deploy Fails at Build

- SSH to Jenkins server: `sudo -u jenkins mvn -version`
- Check Maven tool config: Manage Jenkins → Tools
- Check the full Maven output in Jenkins Console Output for the exact compilation error

## Ansible Connectivity Fails

```bash
sudo -u jenkins ssh -v deploy@<app-ip>
```

Re-check Phase 2:
- Key at `/var/lib/jenkins/.ssh/id_ed25519.pub` was copied to app server
- `/home/deploy/.ssh` is `700`, `authorized_keys` is `600`
- Firewall allows port `22` between machines

## Health Check Fails / Auto-Rollback Triggered

1. Check app server logs:
   ```bash
   sudo journalctl -u demo-app -n 100
   ```
2. Rollback should already have run — confirm:
   ```bash
   systemctl status demo-app
   ls -lt /opt/demo/backups/
   ```
3. If rollback ALSO failed — manual restore:
   ```bash
   sudo cp /opt/demo/backups/<latest>.jar /opt/demo/demo-app.jar
   sudo systemctl restart demo-app
   ```

## Variable Not Taking Expected Value

Variable precedence (lowest → highest):
1. Role `defaults/main.yml`
2. Inventory `group_vars/`
3. `--extra-vars` on command line

Run with `-v` flag to see which value is resolved: `ansible-playbook ... -v`

## Service Not Restarting After Deploy

- Handler only fires if a task reports `changed: true`
- If the same JAR is re-deployed (identical bytes), Ansible skips the copy → handler not notified
- Force restart manually: `sudo systemctl restart demo-app`

## Jenkins Input Step Blocking All Builds

A pending `input` (approval gate) ties up one executor. To unblock:
- Go to the pipeline build → click **Proceed** or **Abort**
- Or increase Jenkins executor count: Manage Jenkins → Nodes

## Manual Rollback (Outside Jenkins)

```bash
ansible-playbook -i ansible/inventories/<env>/hosts.ini ansible/rollback.yml
```

## Manual Service Control on App Server

```bash
sudo systemctl start demo-app
sudo systemctl stop demo-app
sudo systemctl restart demo-app
sudo systemctl status demo-app
sudo journalctl -u demo-app -f       # follow live logs
sudo journalctl -u demo-app --since "10 minutes ago"
```

## Inspect Deployed Artifact

```bash
ls -lh /opt/demo/demo-app.jar
ls -lt /opt/demo/backups/
cat /etc/systemd/system/demo-app.service
```

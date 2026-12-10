#!/usr/bin/env bash
# remote-provision.sh — runs INSIDE the guest (invoked by provision.sh
# over SSH as ctfbuilder, with sudo). Native build: real nginx + a real
# git repo under the docroot, no Docker anywhere -- a direct
# translation of this same box's own docker/entrypoint.sh (see
# ctf-orchestrator/boxes-src/cloudbreak-beginner-gitleak/docker/).
# Idempotent (rebuilds the git repo from scratch each run).
#
# Flags are STATIC (same convention as every other Halcyon-series VM):
# derived once from a fixed release secret at provisioning time, baked
# into this image -- not per-deployment-secret like the Docker build.
# Reuses the box's own real flags/generate_flags.py verbatim (scp'd in
# by provision.sh), so there's exactly one place the HMAC formula lives.
set -euo pipefail

: "${RELEASE_SECRET:?RELEASE_SECRET must be passed in (never hardcode it here -- this script is public)}"
export CTF_SECRET="$RELEASE_SECRET"
DEPLOY_PASSWORD="CorpNimbus-Staging-88!"  # fixed/narrative -- discoverable via the git-history-only secrets.yml

flag() { python3 /tmp/generate_flags.py "$1"; }

echo "[*] Initializing Nimbus Freight web deployment..."

echo "== nginx site config (no dotfile-deny block -- that's the whole point) =="
sudo cp /tmp/nginx-default.conf /etc/nginx/sites-available/default

echo "== Flag substitution, before anything gets committed to git =="
rm -rf /tmp/site
mkdir -p /tmp/site/admin-x7f3
cp /tmp/seed/web/index.html /tmp/seed/web/status.html /tmp/seed/web/robots.txt /tmp/seed/web/style.css /tmp/site/
cp /tmp/seed/templates/panel.html /tmp/site/admin-x7f3/panel.html
cp /tmp/seed/templates/secrets.yml /tmp/site/secrets.yml.staged

sed -i "s/FLAG1_PLACEHOLDER/$(flag 1)/" /tmp/site/index.html
sed -i "s/FLAG2_PLACEHOLDER/$(flag 2)/" /tmp/site/status.html
sed -i "s/FLAG3_PLACEHOLDER/$(flag 3)/" /tmp/site/robots.txt
sed -i "s/FLAG4_PLACEHOLDER/$(flag 4)/" /tmp/site/secrets.yml.staged
sed -i "s/FLAG5_PLACEHOLDER/$(flag 5)/" /tmp/site/admin-x7f3/panel.html

echo "== A real git repo, built fresh so per-team flags live inside the =="
echo "== actual commit blobs; secrets.yml is committed, then removed in =="
echo "== a later commit -- recoverable only via the exposed .git history =="
export GIT_AUTHOR_NAME="deploy-bot" GIT_AUTHOR_EMAIL="deploy@nimbusfreight.internal"
export GIT_COMMITTER_NAME="deploy-bot" GIT_COMMITTER_EMAIL="deploy@nimbusfreight.internal"
export GIT_AUTHOR_DATE="2026-10-01T09:00:00" GIT_COMMITTER_DATE="2026-10-01T09:00:00"

sudo rm -rf /var/www/html
sudo mkdir -p /var/www/html
sudo chown "$(whoami):$(whoami)" /var/www/html
cd /var/www/html
git init -q -b main
cp /tmp/site/index.html /tmp/site/status.html /tmp/site/robots.txt /tmp/site/style.css .
mkdir -p admin-x7f3
cp /tmp/site/admin-x7f3/panel.html admin-x7f3/panel.html
cp /tmp/site/secrets.yml.staged secrets.yml
git add -A
git commit -q -m "Initial site + ops panel + deploy secrets"

export GIT_AUTHOR_DATE="2026-10-03T14:30:00" GIT_COMMITTER_DATE="2026-10-03T14:30:00"
git rm -q secrets.yml
git commit -q -m "Security cleanup before launch (remove secrets.yml)"

# Dumb-HTTP git clients (a real `git clone http://host/.git`, not just
# a tool that walks objects one at a time) need info/refs regenerated
# after every commit -- git commit doesn't do this on its own. Without
# it, a plain `git clone` 404s even though every object is genuinely
# sitting there fetchable.
git update-server-info

sudo chown -R www-data:www-data /var/www/html

echo "== ops-deploy account (also the SSH foothold, password reused from the git-history-only secret) =="
sudo id -u ops-deploy >/dev/null 2>&1 || sudo useradd -m -s /bin/bash ops-deploy
echo "ops-deploy:${DEPLOY_PASSWORD}" | sudo chpasswd

HOME_DIR="/home/ops-deploy"
flag 6 | sudo tee "$HOME_DIR/user.txt" >/dev/null
sudo tee "$HOME_DIR/notes.txt" >/dev/null <<EOF
To-do:
- Stop reusing the staging DB password as my own login.
- Ops gave me passwordless sudo on 'python3' for a one-off log-parsing
  script, ages ago. Never got around to asking for anything narrower.

Flag 7: $(flag 7)
EOF
sudo chown -R ops-deploy:ops-deploy "$HOME_DIR"
sudo chmod 600 "$HOME_DIR/user.txt"
sudo chmod 644 "$HOME_DIR/notes.txt"

echo "== A root-only file, reachable via the 'python3' GTFOBins trick (flag 8) =="
sudo tee /var/log/deploy-audit.log >/dev/null <<EOF
[audit] secrets.yml removal didn't scrub it from git history
[audit] ops-deploy password unchanged since onboarding

Flag 8: $(flag 8)
EOF
sudo chown root:root /var/log/deploy-audit.log
sudo chmod 600 /var/log/deploy-audit.log

echo "== sudoers: ops-deploy may run 'python3' as root, no password =="
echo "ops-deploy ALL=(ALL) NOPASSWD: /usr/bin/python3" | sudo tee /etc/sudoers.d/ops-deploy >/dev/null
sudo chmod 440 /etc/sudoers.d/ops-deploy

echo "== Post-escalation checkpoint (flag 9) + final root flag (flag 10) =="
sudo mkdir -p /root
sudo tee /root/decommission_notes.txt >/dev/null <<EOF
This deployment pipeline is getting replaced next quarter. Nobody's
touched the cleanup commit's actual git objects in months -- which is
probably how you got this far.

Flag 9: $(flag 9)
EOF
sudo chmod 600 /root/decommission_notes.txt

flag 10 | sudo tee /root/root.txt >/dev/null
sudo chmod 600 /root/root.txt

echo "== Enabling SSH password auth for ops-deploy only (everyone else stays key-only) =="
sudo tee /etc/ssh/sshd_config.d/90-ops-deploy-password-auth.conf >/dev/null <<'EOF'
Match User ops-deploy
    PasswordAuthentication yes
EOF
sudo chmod 644 /etc/ssh/sshd_config.d/90-ops-deploy-password-auth.conf
sudo sshd -t

echo "== Restarting services =="
sudo systemctl restart nginx
sudo systemctl enable nginx

# Same sshd socket-activation gotcha confirmed on earlier boxes: kill
# any stray listener before restarting, or roughly half of new
# connections can be served by a stale process running an old sshd_config.
sudo pkill -9 -f 'sshd: /usr/sbin/sshd -D \[listener\]' 2>/dev/null || true
sleep 1
sudo systemctl restart ssh
sudo systemctl enable ssh

echo "Done."

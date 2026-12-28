#!/usr/bin/env bash
# Installs the build server's automatic cleaner: after every build (and every 20 minutes),
# it deletes leftovers that rebuild themselves, so the disk never fills up for any app.
# It never runs while a build is running. Run once as root:
#   curl -fsSL https://raw.githubusercontent.com/us-crypto/cutline-updates/main/tools/disk-clean.sh | bash
set -e

cat > /usr/local/bin/disk-clean <<'C'
#!/usr/bin/env bash
# Never while a build is running.
pgrep -f Runner.Worker >/dev/null && exit 0
H=/home/builder
rm -rf $H/.gradle/daemon $H/.gradle/caches/build-cache-1 $H/.gradle/.tmp 2>/dev/null
find $H/.gradle/caches -maxdepth 1 -name 'transforms-*' -mtime +3 -exec rm -rf {} + 2>/dev/null
# Keep only the newest two Gradle versions.
ls -dt $H/.gradle/wrapper/dists/* 2>/dev/null | tail -n +3 | xargs -r rm -rf
ls -dt $H/.gradle/caches/[0-9]* 2>/dev/null | tail -n +3 | xargs -r rm -rf
# Build outputs inside every app's workspace (they are rebuilt each time).
find $H/actions-runner-*/_work -maxdepth 6 -type d \( -name build -o -name .cxx -o -name intermediates \) -prune -exec rm -rf {} + 2>/dev/null
find $H/actions-runner-*/_work -maxdepth 8 -type d -path '*/node_modules/*/android/build' -prune -exec rm -rf {} + 2>/dev/null
rm -rf $H/actions-runner-*/_work/_temp/* 2>/dev/null
find $H/actions-runner-*/_diag -type f -mtime +1 -delete 2>/dev/null
find /tmp -mindepth 1 -mtime +0 -exec rm -rf {} + 2>/dev/null
rm -rf $H/.npm/_cacache/tmp /root/.npm/_cacache 2>/dev/null
journalctl --vacuum-size=100M >/dev/null 2>&1
apt-get clean >/dev/null 2>&1
command -v docker >/dev/null && docker system prune -af >/dev/null 2>&1
exit 0
C
chmod 755 /usr/local/bin/disk-clean

cat > /etc/systemd/system/disk-clean.service <<'C'
[Unit]
Description=Delete build leftovers so the disk never fills up
[Service]
Type=oneshot
ExecStart=/usr/local/bin/disk-clean
C
cat > /etc/systemd/system/disk-clean.timer <<'C'
[Unit]
Description=Run the build-leftover cleaner every 20 minutes
[Timer]
OnBootSec=5min
OnUnitActiveSec=20min
[Install]
WantedBy=timers.target
C
systemctl daemon-reload
systemctl enable --now disk-clean.timer >/dev/null

# Also clean right after every build, through the shared end-of-build script.
F=/usr/local/bin/ms-build-done.sh
if [ -f "$F" ] && ! grep -q disk-clean "$F"; then
  printf '\n(sleep 20; /usr/local/bin/disk-clean) >/dev/null 2>&1 &\n' >> "$F"
fi

/usr/local/bin/disk-clean
echo "CLEANER INSTALLED"
df -h / | tail -1
echo "Biggest folders:"
du -xh / --max-depth=3 2>/dev/null | sort -h | tail -14

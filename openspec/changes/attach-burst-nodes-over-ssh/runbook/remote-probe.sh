#!/bin/sh
# Sent to a measured node with `ssh … sh -s <remote-probe.sh`. Reads only.
echo "id: $(id)"
echo "pid1: $(ps -p 1 -o comm= 2>/dev/null || cat /proc/1/comm)"
if [ -d /run/systemd/system ]; then echo "systemd: yes"; else echo "systemd: no"; fi
if sudo -n true 2>/dev/null; then echo "sudo: yes"; else echo "sudo: no"; fi
k=/etc/ssh/ssh_host_ed25519_key.pub
if [ -r "$k" ]; then ssh-keygen -lf "$k"; else echo "no readable $k"; fi
echo "nix: $(command -v nix || echo absent)"
echo "PATH: $PATH"
for f in /etc/environment /etc/profile /etc/bash.bashrc /etc/profile.d/*; do
  if [ -f "$f" ] && grep -qE '^[[:space:]]*(export[[:space:]]+)?PATH=' "$f"; then echo "path files: $f"; fi
done

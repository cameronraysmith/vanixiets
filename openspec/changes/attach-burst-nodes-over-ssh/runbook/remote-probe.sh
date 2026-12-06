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
if command -v systemctl >/dev/null 2>&1; then
  echo "user manager: $(systemctl --user is-system-running 2>&1 | head -n 1)"
else
  echo "user manager: no systemctl"
fi
echo "login shell: $(getent passwd "$(id -un)" | cut -d: -f7)"
# What a login bash on this node sets, which is what a direct ssh login sees.
bash -lc 'echo "NIX_PROFILES: ${NIX_PROFILES-unset}"; echo "XDG_DATA_DIRS: ${XDG_DATA_DIRS-unset}"' 2>/dev/null
for f in "$HOME/.bashrc" "$HOME/.profile" "$HOME/.bash_profile"; do
  if [ -L "$f" ]; then
    echo "shell file: $f symlink -> $(readlink "$f")"
  elif [ -f "$f" ]; then
    echo "shell file: $f $(sha256sum "$f" | cut -d' ' -f1)"
  else
    echo "shell file: $f absent"
  fi
done

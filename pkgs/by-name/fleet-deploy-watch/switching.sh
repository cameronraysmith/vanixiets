# switching: whether switch-to-configuration holds its lock under $root, read
# from the kernel's table: taking the lock, even for an instant, fails a switch
# starting then. The table names a file by its filesystem's device, in hex, and
# its inode, and inode numbers repeat between filesystems.
switching() {
  local major minor inode
  read -r major minor inode < <(stat -c '%Hd %Ld %i' "$root/run/nixos/switch-to-configuration.lock" 2>/dev/null) &&
    grep -q " FLOCK .* $(printf '%02x:%02x:%s' "$major" "$minor" "$inode") " "$root/proc/locks"
}


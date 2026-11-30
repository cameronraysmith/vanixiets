# flake.lib.nixDaemonWorkers: the age of the oldest nix-daemon worker with a
# child process, a builder or build hook, which both host probes write as
# nix_daemon_busy_worker_age_seconds; an idle connection has no child.
# `awk` reads `ps <psArgs>` with -v daemon=<the master's pid> and prints 0
# when that pid is empty or 0, a stopped systemd unit's MainPID, whose
# children are init and kthreadd. A line it cannot parse prints nothing and
# exits 1, so RuleSignalMissing reports the host. It holds no single quote,
# because the probes pass it single-quoted.
{
  flake.lib.nixDaemonWorkers = {
    seriesName = "nix_daemon_busy_worker_age_seconds";
    psArgs = "-A -o pid=,ppid=,etime=";
    awk = ''
      function seconds(t,   days, f, n, i, s) {
        days = 0
        # mutant: daysDropped
        if (t ~ /-/) { days = substr(t, 1, index(t, "-") - 1); t = substr(t, index(t, "-") + 1) }
        n = split(t, f, ":")
        s = 0
        for (i = 1; i <= n; i++) s = s * 60 + f[i]
        return days * 86400 + s
      }
      NF != 3 || $1 !~ /^[0-9]+$/ || $2 !~ /^[0-9]+$/ || $3 !~ /^([0-9]+-)?([0-9]+:)?[0-9]+:[0-9]+$/ { bad = 1; exit }
      { ppid[$1] = $2; etime[$1] = $3; parent[$2] = 1 }
      END {
        if (bad) exit 1
        oldest = 0
        # mutant: stoppedDaemonMatched
        if (daemon ~ /^[1-9][0-9]*$/)
          for (p in ppid)
            # mutant: idleWorkerCounted
            if (ppid[p] == daemon && (p in parent) && seconds(etime[p]) > oldest) oldest = seconds(etime[p])
        print "# HELP nix_daemon_busy_worker_age_seconds The age of the oldest nix-daemon worker with a child process, a builder or build hook; 0 when none."
        print "# TYPE nix_daemon_busy_worker_age_seconds gauge"
        print "nix_daemon_busy_worker_age_seconds " oldest
      }
    '';
  };
}

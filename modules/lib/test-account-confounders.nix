# flake.lib.testAccountConfounders: what stibnite's configuration and history
# give every account on it, so that a test on a test account
# (lib/test-accounts.nix) states what it ran with. A borrowed Mac is modelled
# as stock macOS plus the upstream Nix installer. test-account-shell affects
# only the processes it starts; an application launched in the desktop
# session runs in launchd's environment, so only the residual entries
# describe what the system gave it.
{ lib, ... }:
let
  entry = lib.types.submodule {
    options = {
      name = lib.mkOption {
        type = lib.types.str;
        description = "The contribution.";
      };
      source = lib.mkOption {
        type = lib.types.str;
        description = "What gives it: the module, cask or history it comes from.";
      };
      handling = lib.mkOption {
        type = lib.types.enum [
          "removed"
          "absent"
          "residual"
          "stock"
        ];
        description = "How a test on the test account treats it: removed (test-account-shell drops it), absent (it does not reach a test account), residual (it cannot be removed per account, so --report prints its probe's output) or stock (macOS's own, kept, because a borrowed Mac has it too).";
      };
      probe = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "A zsh command line printing the contribution's current value, run in the test shell's environment; required of a residual entry, and runnable without administrator rights.";
      };
    };
  };

  # flake.nix's nixConfig.extra-substituters. The daemon accepts one from an
  # untrusted user only when its own substituters or trusted-substituters
  # list it, so the probe prints, for each, which list holds it or that the
  # daemon ignores it for this account.
  flakeSubstituters = (import ../../flake.nix).nixConfig.extra-substituters;
  substituterProbe = lib.concatStringsSep "; " [
    "print -r -- \"account: $(id -un), groups: $(id -Gn)\""
    "print -r -- \"trusted-users: $(nix config show trusted-users)\""
    "subs=\" $(nix config show substituters) \""
    "trusted=\" $(nix config show trusted-substituters) \""
    "for s in ${lib.escapeShellArgs flakeSubstituters}; do if [[ $trusted == *\" $s \"* ]]; then w=trusted-substituters; elif [[ $subs == *\" $s \"* ]]; then w=\"the daemon's substituters\"; else w=\"neither: ignored for an untrusted user\"; fi; print -r -- \"flake.nix extra-substituter $s: $w\"; done"
  ];

  entries = [
    {
      name = "Nix daemon and its settings (substituters, trusted keys, remote builders, registry pin, auto-allocate-uids); an untrusted user's nix ignores flake.nix's extra-substituters, while stibnite's daemon lists the same caches itself";
      source = "nix.*, base-nix-*, base-caches, nix-builders";
      handling = "residual";
      probe = "${substituterProbe}; nix config show builders; nix --version; nix store info --store daemon";
    }
    {
      name = "nix-darwin's environment script in /etc/zshenv (PATH, NIX_PATH, NIX_SSL_CERT_FILE, EDITOR, PAGER, TERMINFO_DIRS, XDG_CONFIG_DIRS, XDG_DATA_DIRS)";
      source = "environment.*";
      handling = "removed";
      probe = "print -r -- \"__NIX_DARWIN_SET_ENVIRONMENT_DONE=\${__NIX_DARWIN_SET_ENVIRONMENT_DONE-unset}\"";
    }
    {
      name = "global zsh and bash start-up files /etc/zprofile, /etc/zshrc, /etc/bashrc";
      source = "programs.zsh, programs.bash";
      handling = "removed";
    }
    {
      name = "system packages on /run/current-system/sw";
      source = "environment.systemPackages";
      handling = "removed";
      probe = "print -r -- \"$PATH\"";
    }
    {
      name = "per-user profile /etc/profiles/per-user/<account>";
      source = "home-manager integration";
      handling = "absent";
    }
    {
      name = "per-user sops-nix boot daemon and home-manager launchd primer";
      source = "home-manager integration, darwin/sops-boot-install.nix";
      handling = "absent";
    }
    {
      name = "secure-input-watch user agent";
      source = "darwin/secure-input-watch.nix (installed for the primary user only)";
      handling = "absent";
    }
    {
      name = "Homebrew prefix /opt/homebrew (incus, mas, pinentry-mac): /etc/paths.d/homebrew dropped, but a development home's ~/.zshenv appends /opt/homebrew/bin after the stock entries";
      source = "base-homebrew; home/shell/session-path.nix (programs.zsh.envExtra of every development home)";
      handling = "residual";
      probe = "p=(\${(s.:.)PATH}); l=0; for e in $(cat /etc/paths /etc/paths.d/10-cryptex /etc/paths.d/10-pmk-global); do i=\${p[(ie)$e]}; (( i <= $#p && i > l )) && l=$i; done; i=\${p[(ie)/opt/homebrew/bin]}; if (( i > $#p )); then print -r -- \"/opt/homebrew/bin: not on PATH\"; else print -r -- \"/opt/homebrew/bin: PATH entry $i of $#p; the last stock entry is entry $l\"; fi; print -r -- \"brew: $(command -v brew || print -r -- none)\"";
    }
    {
      name = "stock /etc/paths and /etc/paths.d/{10-cryptex,10-pmk-global}; Xcode's /etc/paths.d/100-rvictl dropped";
      source = "macOS";
      handling = "stock";
      probe = "cat /etc/paths /etc/paths.d/10-cryptex /etc/paths.d/10-pmk-global";
    }
    {
      name = "casks, Mac App Store applications and fonts in /Applications and /Library/Fonts";
      source = "base-homebrew, host casks";
      handling = "residual";
      probe = "ls /Applications; ls /Library/Fonts | wc -l";
    }
    {
      name = "third-party launch agents in /Library/LaunchAgents (residual) and /etc/paths.d/MacGPG2 (dropped from PATH)";
      source = "casks";
      handling = "residual";
      probe = "ls /Library/LaunchAgents";
    }
    {
      name = "system defaults: login window, Software Update, startup chime";
      source = "base-system-defaults";
      handling = "residual";
      probe = "defaults read /Library/Preferences/com.apple.loginwindow; defaults read /Library/Preferences/com.apple.SoftwareUpdate";
    }
    {
      name = "per-account defaults";
      source = "mac-defaults through the integration (attached accounts only; the test account's own home writes its own)";
      handling = "absent";
    }
    {
      name = "Caps Lock as Escape on every keyboard (hidutil at activation and at boot)";
      source = "base-keyboard";
      handling = "residual";
      probe = "hidutil property --get UserKeyMapping";
    }
    {
      name = "DNS: dnscrypt-proxy as resolver, /etc/resolver/zt, /etc/resolver/vanixiets.internal, /etc/resolver/sciexp.internal, host entries";
      source = "dnscrypt-proxy, base-mesh-dns, base-etc-hosts";
      handling = "residual";
      probe = "scutil --dns | grep -E 'domain|nameserver' | sort -u; ls /etc/resolver; grep -v '^#' /etc/hosts";
    }
    {
      name = "mesh reachability (tincr, ZeroTier)";
      source = "mesh-hosts, tincr";
      handling = "residual";
      probe = "ifconfig | grep -E '^(utun|feth|zt)' ; netstat -rn -f inet6 | grep -c fddb";
    }
    {
      name = "SSH client: /etc/ssh/ssh_config with nix-darwin's ssh_config.d and /etc/ssh/ssh_known_hosts";
      source = "macOS, ssh-known-hosts, ssh-ca-trust";
      handling = "residual";
      probe = "ls /etc/ssh/ssh_config.d; wc -l /etc/ssh/ssh_known_hosts";
    }
    {
      name = "trust stores: /etc/ssl/certs/ca-certificates.crt (dropped for Nix tools) and the fleet services CA in the system keychain";
      source = "environment.etc, fleet-services-trust";
      handling = "residual";
      probe = "security find-certificate -a -c 'Caddy Local Authority' /Library/Keychains/System.keychain | grep -c labl; print -r -- \"NIX_SSL_CERT_FILE=$NIX_SSL_CERT_FILE\"";
    }
    {
      name = "Nix's default profile (the installer's Nix, nix-daemon.sh, ca-bundle.crt) and the systems.determinate.nix-installer.nix-hook launch daemon";
      source = "stibnite's original Nix installation";
      handling = "residual";
      probe = "/nix/var/nix/profiles/default/bin/nix --version; ls /Library/LaunchDaemons | grep -i determinate";
    }
    {
      name = "sudo: pam.d/sudo_local and sudoers.d/10-nix-darwin-extra-config";
      source = "base-essentials (administrators only)";
      handling = "absent";
    }
    {
      name = "reads through staff: crs58's 0755 directories under a 0750 home owned by group staff";
      source = "macOS defaults on crs58's home";
      handling = "residual";
      probe = "ls -ld /Users/crs58 /Users/crs58/projects 2>&1";
    }
    {
      name = "system daemons (nix-daemon, activate-system, dnscrypt-proxy, harmonia-gc, nix-grpc, otel collectors and probes, node exporter, omnigent host, ghq writer)";
      source = "various";
      handling = "residual";
      probe = "launchctl print system | grep -cE 'org\\.nixos|vanixiets|dnscrypt|otel|omnigent'";
    }
  ];

  typed =
    (lib.evalModules {
      modules = [
        {
          options.entries = lib.mkOption { type = lib.types.listOf entry; };
          config.entries = entries;
        }
      ];
    }).config.entries;

  unprobed = map (e: e.name) (lib.filter (e: e.handling == "residual" && e.probe == null) typed);
in
{
  flake.lib.testAccountConfounders =
    assert lib.assertMsg (unprobed == [ ])
      "flake.lib.testAccountConfounders: residual entries without a probe: ${lib.concatStringsSep "; " unprobed}";
    typed;
}

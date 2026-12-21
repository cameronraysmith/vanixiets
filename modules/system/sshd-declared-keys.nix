{
  # sshd accepts a login only with a key from the files the repository writes
  # under /etc/ssh/authorized_keys.d, never from an account's own
  # ~/.ssh/authorized_keys. Gitea's account is the one exception, scoped in
  # modules/nixos/gitea.nix. loginSources (modules/lib/commit-signing.nix)
  # holds every host of both classes to the rule.
  flake.modules.nixos.base-sshd-declared-keys = {
    services.openssh.authorizedKeysInHomedir = false;
  };
}

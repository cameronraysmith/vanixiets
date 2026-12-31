# flake.lib.terranixInstall: installs NixOS on a new cloud machine, once, over
# ssh with the deploy key that the provider put on it. The key lies in a file
# only while clan runs.
{
  flake.lib.terranixInstall =
    {
      name,
      address,
      key,
    }:
    {
      provisioner.local-exec = {
        environment.DEPLOY_KEY = key;
        command = ''
          file=$(mktemp) && trap 'rm -f "$file"' EXIT && printf '%s' "$DEPLOY_KEY" >"$file" &&
            clan machines install ${name} --update-hardware-config nixos-facter --target-host root@${address} -i "$file" --yes
        '';
      };
    };
}

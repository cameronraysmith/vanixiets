{ ... }:
{
  flake.modules.homeManager.tools =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      programs.rclone = {
        enable = true;
        # home-manager writes rclone.conf from the remotes only through its
        # `rclone-config` user unit, so a home without a per-user service
        # manager declares none and keeps the binary for an explicit config.
        remotes = lib.mkIf (config.vanixiets.sandbox.userServiceManager or true) {
          gcs.config = {
            type = "google cloud storage";
            env_auth = true;
          };
          r2.config = {
            type = "s3";
            provider = "Cloudflare";
            env_auth = true;
            profile = "r2";
            shared_credentials_file = "${config.home.homeDirectory}/.aws/credentials";
            endpoint = "https://1ece4a9a8f092f8cbdd679d22b9ecb1f.r2.cloudflarestorage.com";
            region = "auto";
            no_check_bucket = true;
            acl = "private";
          };
        };
      };

      launchd.agents.rclone-config.domain = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin "user";
    };
}

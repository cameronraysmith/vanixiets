{ ... }:
{
  flake.modules.homeManager.tools =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      # Null in a home that is not given the file, which then has no r2 remote.
      awsCredentialsFile = config.sops.secrets.aws-credentials.path or null;
    in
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
          r2 = lib.mkIf (awsCredentialsFile != null) {
            config = {
              type = "s3";
              provider = "Cloudflare";
              env_auth = true;
              profile = "r2";
              shared_credentials_file = awsCredentialsFile;
              endpoint = "https://1ece4a9a8f092f8cbdd679d22b9ecb1f.r2.cloudflarestorage.com";
              region = "auto";
              no_check_bucket = true;
              acl = "private";
            };
          };
        };
      };

      launchd.agents.rclone-config.domain = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin "user";
    };
}

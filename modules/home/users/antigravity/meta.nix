{ config, ... }:
{
  flake.users.antigravity = {
    meta = {
      # An Antigravity remote environment runs its install step and every agent
      # command as the unprivileged user antigravity, home /home/antigravity.
      fullname = "Cameron Smith";
      email = "cameron.ray.smith@gmail.com";
      githubUser = "cameronraysmith";
      # The profile declares no secrets.
      sopsAgeKeyId = null;
      sshKeys = [ ];
      # Remote environments are granted no signing key.
      signingKey = null;
    };

    # The account exists only inside an Antigravity remote environment, which
    # is x86_64-linux.
    systems = [ "x86_64-linux" ];

    # claude-sandbox's aggregates less claude-code-hooks: the user context, the
    # skill corpus and the tools the skills call. `ai` is not imported, for
    # claude-sandbox's reasons; the platform owns the agent binary. base-sops
    # stays because the `sandbox` aggregate sets options it declares.
    aggregates = with config.flake.modules.homeManager; [
      base-sops
      sandbox
      agents-md
      agent-context
      ai-capabilities
      engineering-tools
      fd
      gh
      ghq
      git
      jq
      jujutsu
      linear
      mergify
      openspec
      pandoc
      ripgrep
      terminal
      typst
      vcs-author
      worktrunk
    ];
  };
}

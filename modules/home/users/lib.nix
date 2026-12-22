{ config, lib, ... }:
let
  # Synthesize a home-manager identity module fragment from a username,
  # parameterized over whether the setters use `lib.mkDefault` (canonical
  # user, may be overridden by per-host configuration) or `lib.mkForce`
  # (alias user, must override the inherited canonical identity).
  mkUserIdentity =
    {
      user,
      force ? false,
    }:
    {
      config,
      pkgs,
      ...
    }:
    let
      setter = if force then lib.mkForce else lib.mkDefault;
    in
    {
      home.username = setter user;
      home.homeDirectory = setter (
        if pkgs.stdenv.hostPlatform.isDarwin then
          "/Users/${config.home.username}"
        else
          "/home/${config.home.username}"
      );
    };

  flakeSystems = config.systems;
  flakeLib = config.flake.lib;
  people = config.flake.users;
  homeModules = config.flake.modules.homeManager;
  interactiveAggregates = with homeModules; [
    core
    development
    shell
    terminal
  ];
  defaultAggregates =
    interactiveAggregates
    ++ (with homeModules; [
      development-gui
      development-vcs-personal
      base-sops
      agents
      bioinformatics
      compute
      database
      languages
      publishing
      security
      tools
      agents-md
    ]);
  signingKeyLine = lib.types.strMatching "ssh-ed25519 [A-Za-z0-9+/]+=*( .*)?";
  loginKeyLine = lib.types.strMatching "(ssh-ed25519|ssh-rsa) [A-Za-z0-9+/]+=*( .*)?";
  steeringKeyLine = lib.types.strMatching "sk-ssh-ed25519@openssh\\.com [A-Za-z0-9+/]+=*( .*)?";

  # A person's home content: `module` is a home-manager module holding what
  # is particular to the person, left as written, and the person's state
  # version and sops file are added as an import keyed
  # userContentDefaultsKey, so a check can set them aside.
  userContentDefaultsKey = "vanixiets/user-content-defaults";
  mkUserContent =
    name: module:
    let
      userModule = lib.toFunction module;
    in
    lib.setFunctionArgs (
      args:
      let
        m = userModule args;
      in
      m
      // {
        imports = (m.imports or [ ]) ++ [
          {
            key = userContentDefaultsKey;
            home.stateVersion = "23.11";
            sops.defaultSopsFile = ../../../secrets/home-manager/users/${name}/secrets.yaml;
          }
        ];
      }
    ) (lib.functionArgs userModule);

  # A clan `users` instance for `user` on every host with an attachment of
  # that account (modules/lib/host-users.nix). The password is generated and
  # shared among the account's hosts. With `shellAndKeys` the service also
  # sets the login shell and the person's SSH keys, which the host modules
  # then leave alone (flake.lib.shellAndKeysFromUserService).
  mkUserInstance =
    {
      user,
      groups,
      shellAndKeys ? false,
      extraModules ? [ ],
    }:
    {
      module = {
        name = "users";
        input = "clan-core";
      };

      roles.default = {
        machines = lib.genAttrs (flakeLib.hostsOfAccount user) (_: { });

        settings = {
          inherit user groups;
          share = true;
          prompt = false;
        };
      }
      // lib.optionalAttrs (shellAndKeys || extraModules != [ ]) {
        extraModules =
          lib.optional shellAndKeys (
            { pkgs, ... }:
            {
              users.users.${user} = {
                shell = pkgs.zsh;
                openssh.authorizedKeys.keys = people.${user}.meta.sshKeys;
              };
              programs.zsh.enable = true;
            }
          )
          ++ extraModules;
      };
    };
in
{
  config.flake.lib.mkUserIdentity = mkUserIdentity;
  config.flake.lib.mkUserContent = mkUserContent;
  config.flake.lib.userContentDefaultsKey = userContentDefaultsKey;
  # The lists several users take, each named once so that a profile takes a
  # list and appends its own aggregates rather than restating the list.
  # interactiveAggregates gives a person a shell, terminal, editor and tools,
  # and is a prefix of defaultAggregates, the list most people take, which
  # adds the parts of development that need a secret or a display.
  # development-radicle is in no list: a home that runs a Radicle node
  # appends it to its aggregates, and its secrets file holds the node key
  # `radicle-key`.
  config.flake.lib.interactiveAggregates = interactiveAggregates;
  config.flake.lib.defaultAggregates = defaultAggregates;
  # The user context, skill corpus and agent tools that every agent sandbox
  # profile takes after `base-sops` and `sandbox`.
  config.flake.lib.agentSandboxAggregates = with homeModules; [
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
  config.flake.lib.mkUserInstance = mkUserInstance;
  config.flake.lib.vcsAuthor = meta: {
    name = meta.fullname;
    email = meta.gitEmail;
  };

  options.flake.users = lib.mkOption {
    description = ''
      Typed per-user identity and profile data consumed by home-manager
      configurations and capability aggregates.

      Each user provides identity metadata under `meta` and a list of
      capability-aggregate home-manager modules under `aggregates`. The
      `homeConfigurations` flake output is emitted only for users whose
      `aggregates` is non-empty (conservative auto-discovery), and only
      for the systems listed in `systems`.
    '';
    default = { };
    type = lib.types.attrsOf (
      lib.types.submodule (
        { name, config, ... }:
        {
          options = {
            meta = {
              username = lib.mkOption {
                type = lib.types.str;
                default = name;
                defaultText = lib.literalExpression "<name>";
                description = "Login username for this user; the attribute key unless the account's name differs.";
              };
              fullname = lib.mkOption {
                type = lib.types.str;
                description = "Full personal name (e.g. for git commits).";
              };
              email = lib.mkOption {
                type = lib.types.str;
                description = "Primary email address.";
              };
              gitEmail = lib.mkOption {
                type = lib.types.str;
                default = config.meta.email;
                defaultText = lib.literalExpression "config.meta.email";
                description = "Git author email, separate from the primary or SSO address.";
              };
              githubUser = lib.mkOption {
                type = lib.types.nullOr lib.types.str;
                default = null;
                description = "GitHub username, if any.";
              };
              sopsAgeKeyId = lib.mkOption {
                type = lib.types.nullOr lib.types.str;
                default = null;
                description = ''
                  Identifier under `secrets/bridge/<id>-age-key.enc` for the
                  `hm-sops-bridge` NixOS module to deploy this user's age key.
                '';
              };
              loginKeys = {
                current = lib.mkOption {
                  type = lib.types.nullOr loginKeyLine;
                  default = null;
                  description = ''
                    The person's login key: the one their workstations offer
                    fleet hosts (`flake.modules.homeManager.bitwarden-key-pins`)
                    and the one checks name when they mean the person's login
                    key. Null for a profile that logs in nowhere.
                  '';
                };
                previous = lib.mkOption {
                  type = lib.types.nullOr loginKeyLine;
                  default = null;
                  description = ''
                    A login key being withdrawn. Hosts still authorize it and
                    workstations offer it after `current`, so a host not yet
                    deployed with `current` still admits the person; it is
                    removed once `current` is proven on every host. Nothing
                    may rely on it.
                  '';
                };
                phones = lib.mkOption {
                  type = lib.types.listOf loginKeyLine;
                  default = [ ];
                  description = ''
                    Keys generated on and held by the person's phones, each
                    naming its phone and client in its comment.
                  '';
                };
              };
              attachKeys = {
                app = lib.mkOption {
                  type = lib.types.nullOr loginKeyLine;
                  default = null;
                  description = ''
                    The key the person's Tern windows attach to session hosts
                    with. Never a login key: those are authorized for ssh and
                    for root.
                  '';
                };
                phones = lib.mkOption {
                  type = lib.types.listOf loginKeyLine;
                  default = [ ];
                  description = ''
                    The keys the Tern app on the person's phones attaches
                    with, each naming its phone in its comment.
                  '';
                };
              };
              sshKeys = lib.mkOption {
                type = lib.types.listOf loginKeyLine;
                readOnly = true;
                default =
                  lib.optional (config.meta.loginKeys.previous != null) config.meta.loginKeys.previous
                  ++ config.meta.loginKeys.phones
                  ++ lib.optional (config.meta.loginKeys.current != null) config.meta.loginKeys.current;
                defaultText = lib.literalExpression "previous, then phones, then current, of meta.loginKeys";
                description = ''
                  SSH public keys authorized for this user across machines
                  and clan inventory services, derived from `loginKeys`.
                  Consumed by per-host `users.users.<u>.openssh.authorizedKeys.keys`
                  setters; read a key by its name in `loginKeys`, never by its
                  position here.
                '';
              };
              steeringKeys = lib.mkOption {
                type = lib.types.listOf steeringKeyLine;
                default = [ ];
                description = ''
                  Public halves of the person's steering keys for the fleet
                  deployer: `sk-ssh-ed25519@openssh.com` keys the person
                  generates resident on security keys with user verification,
                  so no account an agent session runs as holds a private
                  half:
                  `ssh-keygen-sk -t ed25519-sk -O resident -O verify-required -O application=ssh:vanixiets-steering -C "<name> steering"`
                  (plain `ssh-keygen` on Linux).
                  Neither property shows in the public half. The deployer's
                  line for each carries `verify-required`, so a key made without
                  user verification fails closed: sshd refuses its signatures.
                  The deployer admits them to release holds on the hosts the
                  person reaches, never to deploy. Each must differ from every
                  login, signing and deploy-request key and from every other
                  steering key. There is one key per security key the person
                  carries, so losing one leaves the others; a hold still ends
                  by its session's release or its expiry. An empty list renders
                  no line.
                '';
              };
              signingKey = lib.mkOption {
                type = lib.types.nullOr signingKeyLine;
                default = lib.fileContents (
                  flakeLib.vars.path {
                    generator = flakeLib.commitSigningGenerator (flakeLib.accountOf name);
                    file = "key.pub";
                  }
                  + "/value"
                );
                defaultText = lib.literalExpression ''
                  lib.fileContents (
                    flake.lib.vars.path {
                      generator = "<person>-commit-signing-key";
                      file = "key.pub";
                    }
                    + "/value"
                  )
                '';
                description = ''
                  Public half of the key this person signs commits with, read
                  from the committed public file of their
                  `<person>-commit-signing-key` entry of `vanixiets.secrets`.
                  No host may authorize it for login and no secret may be
                  encrypted to it. Null for a person whose every host is in
                  `flake.lib.commitSigningLegacyMachines`, whose homes sign with
                  the login key until that host is enrolled, and for a profile
                  on no clan machine whose homes sign nothing.
                '';
              };
              retiredSigningKeys = lib.mkOption {
                type = lib.types.listOf (
                  lib.types.submodule {
                    options = {
                      key = lib.mkOption {
                        type = signingKeyLine;
                        description = "Public half of a key that signed earlier commits.";
                      };
                      validBefore = lib.mkOption {
                        type = lib.types.strMatching "[0-9]{14}Z";
                        description = "Cutover as UTC YYYYMMDDhhmmssZ; signatures by the key verify only when the commit claims an earlier time.";
                      };
                    };
                  }
                );
                default = [ ];
                description = "Keys that signed this person's earlier commits, kept in allowed_signers.";
              };
            };
            systems = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = flakeSystems;
              defaultText = lib.literalExpression "config.systems";
              description = ''
                Systems for which this user's
                `homeConfigurations."<user>@<system>"` entry is emitted, and
                for which the per-user home-manager activation check is
                wired. Defaults to every system the flake builds for;
                narrow it for a user whose profile only makes sense on a
                subset (e.g. a Linux-only agent sandbox account).
              '';
            };
            aggregates = lib.mkOption {
              type = lib.types.listOf lib.types.deferredModule;
              default = [ ];
              description = ''
                Home-manager aggregate modules to include for this user, given
                as direct references against `config.flake.modules.homeManager.<name>`
                (e.g. `with config.flake.modules.homeManager; [ core development shell ]`),
                or `config.flake.lib.defaultAggregates`, the list most people take.
                The order of the list is the order of the home's modules. An
                empty list signals that no `homeConfigurations` entry should
                be emitted for this user.
              '';
            };
            contentPrivate = lib.mkOption {
              type = lib.types.deferredModule;
              default = { };
              description = ''
                Identity-bound, secret-bearing home-manager content for this
                user (sops secrets, git/jujutsu user identity, deploy-time
                keys). Composed by `mk-home` alongside the capability
                aggregates. Authored in `modules/home/users/<u>/default.nix`.
              '';
            };
            identity = lib.mkOption {
              type = lib.types.deferredModule;
              default = mkUserIdentity { user = name; };
              description = ''
                Home-manager module fragment that pins this user's
                `home.username` and `home.homeDirectory` for both the
                standalone (`homeConfigurations.<u>@<sys>`) and embedded
                (`<dC|nC>.<host>.config.home-manager.users.<u>`) pathways.

                For canonical users (entries declared directly in
                `flake.users`), this slot defaults to a parametric
                derivation keyed on the attribute name: it sets
                `home.username = lib.mkDefault "<name>"` and a
                self-referential `home.homeDirectory`.

                For alias users (materialized from `flake.userAliases`
                by `aliases-fold.nix`), the alias-fold extension overrides
                the inherited canonical identity using
                `flake.lib.mkUserIdentity { user = alias; force = true; }`,
                pinning the alias name with `lib.mkForce` setters.
              '';
            };
            modules = lib.mkOption {
              type = lib.types.listOf lib.types.deferredModule;
              default = config.aggregates ++ [ config.contentPrivate ] ++ [ config.identity ];
              readOnly = true;
              description = ''
                Materialized home-manager module list for this user:
                `aggregates ++ [ contentPrivate ] ++ [ identity ]` composed
                in standard order. Consumer-side smart constructor — host
                modules import this rather than re-computing the recipe,
                and `mk-home` consumes it for `homeConfigurations.<u>@<sys>`.
                Read-only: derived from the other submodule fields.
              '';
            };
          };
        }
      )
    );
  };
}

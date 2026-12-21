# Profile-level relations and predicate controls for commit signing keys, the
# agent-free signing program's runtime behaviour, the valid-before round trip,
# and the scan of every sops recipient for a signing key's age image. Per-host
# facts are asserted by modules/checks/machines.nix through
# flake.lib.commitSigningObligations.failures; no host is evaluated here.
{
  config,
  lib,
  inputs,
  ...
}:
{
  perSystem =
    {
      pkgs,
      system,
      fleetPkgs,
      ...
    }:
    let
      o = config.flake.lib.commitSigningObligations;
      users = config.flake.users;
      inherit (o) keyMaterial;
      program = lib.getExe (config.flake.lib.agentFreeSshKeygen pkgs);
      loginKeys = lib.concatMap (user: user.meta.sshKeys) (lib.attrValues users);
      signingKeys = lib.unique (
        lib.filter (key: key != null) (lib.mapAttrsToList (_: user: user.meta.signingKey) users)
      );

      apart =
        meta: login:
        !lib.elem (keyMaterial meta.signingKey) (
          map keyMaterial (login ++ map (retired: retired.key) meta.retiredSigningKeys)
        );
      bounded =
        signers: signingKey:
        lib.all (
          line:
          let
            fields = lib.splitString " " line;
          in
          signingKey != null
          && keyMaterial (lib.concatStringsSep " " (lib.drop 2 fields)) == keyMaterial signingKey
          || builtins.match ''namespaces="git",valid-before="[0-9]{14}Z"'' (lib.elemAt fields 1) != null
        ) (lib.filter (line: line != "") (lib.splitString "\n" signers));
      renderedSigners =
        meta:
        config.flake.lib.allowedSigners {
          principal = meta.gitEmail;
          inherit (meta) signingKey retiredSigningKeys;
        };
      crs58 = users.crs58.meta;

      fixtureKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFixtureSigningKeyFixtureSigningKeyFixture0 fixture";
      host =
        {
          root ? [ ],
          user ? [ ],
          initrd ? [ ],
          keyFiles ? [ ],
          command ? "none",
          files ? [ "/etc/ssh/authorized_keys.d/%u" ],
          settings ? { },
          giteaUser ? null,
          etc ? { },
          extra ? "AuthorizedKeysFile /etc/ssh/authorized_keys.d/%u",
        }:
        {
          users.users = {
            root.openssh.authorizedKeys = {
              keys = root;
              keyFiles = [ ];
            };
            person.openssh.authorizedKeys = {
              keys = user;
              inherit keyFiles;
            };
          };
          boot.initrd.network.ssh = {
            enable = true;
            authorizedKeys = initrd;
            authorizedKeyFiles = [ ];
          };
          services.openssh = {
            authorizedKeysCommand = command;
            authorizedKeysFiles = files;
            extraConfig = extra;
            inherit settings;
          };
          services.gitea = {
            enable = giteaUser != null;
            user = giteaUser;
          };
          environment.etc = lib.mapAttrs (target: text: {
            enable = true;
            inherit target text;
          }) etc;
        };
      denies =
        hostConfig:
        !o.unauthorized {
          isDarwin = false;
          inherit hostConfig;
          signingKeys = [ fixtureKey ];
        };

      # A fixture host is refused for its sshd key sources when the judge
      # reports some, each naming the host and `item`.
      declaredLine = "AuthorizedKeysFile /etc/ssh/authorized_keys.d/%u";
      giteaBlock = ''
        Match User gitea
          AuthorizedKeysFile %h/.ssh/authorized_keys
      '';
      # An included file opens Gitea's Match block and the parent then sets
      # the home file: sshd reads that line as global, while a judge carrying
      # the Match on, as the mutant does, reads it as Gitea's.
      matchIncludeHost = host {
        giteaUser = "gitea";
        etc."ssh/match.conf" = "Match User gitea";
        extra = "${declaredLine}\nInclude match.conf\nAuthorizedKeysFile %h/.ssh/authorized_keys";
      };
      refused =
        item: hostConfig:
        let
          messages = o.keySourceFailures "alpha" false hostConfig;
        in
        messages != [ ] && lib.all (m: lib.hasPrefix "alpha: " m && lib.hasInfix item m) messages;

      # A Mac's drop-ins: nix-darwin's command and srvos' darwin profile text,
      # read from the locked srvos.
      srvosDropIn = "ssh/sshd_config.d/102-srvos.conf";
      macDropIns = {
        "ssh/sshd_config.d/101-authorized-keys.conf" = ''
          AuthorizedKeysCommand /bin/cat /etc/ssh/nix_authorized_keys.d/%u
          AuthorizedKeysCommandUser _sshd
        '';
        ${srvosDropIn} =
          (import "${inputs.srvos}/darwin/common/openssh.nix" { inherit lib; })
          .environment.etc.${srvosDropIn}.text;
      };
      mac = dropIns: {
        users.users = { };
        environment.etc = lib.mapAttrs (target: text: {
          enable = true;
          inherit target text;
        }) dropIns;
      };
      macRefused =
        item: hostConfig:
        let
          messages = o.keySourceFailures "dvt" true hostConfig;
        in
        lib.all (lib.hasPrefix "dvt: ") messages && lib.any (lib.hasInfix item) messages;

      goodGenerator = {
        share = true;
        prompts = { };
        files.key = {
          secret = true;
          owner = "cameron";
          mode = "0400";
        };
        files."key.pub".secret = false;
      };

      homeKey = "/run/secrets/vars/shared/fixture-commit-signing-key/key";
      homeProgram = "/nix/store/00000000000000000000000000000000-ssh-keygen/bin/ssh-keygen";
      homeMeta = {
        gitEmail = "a@example.invalid";
        signingKey = "ssh-ed25519 AAAAnew";
        retiredSigningKeys = [
          {
            key = "ssh-ed25519 AAAAold";
            validBefore = "20260101000000Z";
          }
        ];
      };
      homeSigners = ''
        a@example.invalid namespaces="git" ssh-ed25519 AAAAnew
        a@example.invalid namespaces="git",valid-before="20260101000000Z" ssh-ed25519 AAAAold
      '';
      unboundedSigners = ''
        a@example.invalid namespaces="git" ssh-ed25519 AAAAnew
        a@example.invalid namespaces="git" ssh-ed25519 AAAAold
      '';
      home =
        {
          gitKey ? homeKey,
          jjKey ? homeKey,
          gitProgram ? homeProgram,
          signers ? homeSigners,
        }:
        {
          programs.git.signing = {
            key = gitKey;
            format = "ssh";
            signByDefault = true;
          };
          programs.git.settings.gpg.ssh.program = gitProgram;
          programs.jujutsu.settings.signing = {
            key = jjKey;
            behavior = "own";
            backend = "ssh";
            backends.ssh.program = homeProgram;
          };
          xdg.configFile."git/allowed_signers".text = signers;
        };
      bound =
        h:
        o.homeSigningBound {
          home = h;
          meta = homeMeta;
          program = homeProgram;
          keyPath = homeKey;
        };
      # No standalone home sets a signing key file and host homes are judged
      # per host, so this home renders the binding through the real vcs-author
      # and vcs-signing modules with only the key file supplied.
      signingHomeKey = "/run/secrets/vars/shared/fixture-commit-signing-key/key";
      signingHome =
        (inputs.home-manager.lib.homeManagerConfiguration {
          pkgs = fleetPkgs;
          extraSpecialArgs.osConfig = null;
          modules = [
            config.flake.modules.homeManager.vcs-author
            config.flake.modules.homeManager.vcs-signing
            {
              _module.args.flake = config.flake.lib.homeFlake;
              home = {
                username = "crs58";
                homeDirectory = "/home/crs58";
                stateVersion = "23.11";
              };
              vcs.signing.keyFile = signingHomeKey;
            }
          ];
        }).config;

      cases = {
        profilesApart = lib.all (user: user.meta.signingKey == null || apart user.meta loginKeys) (
          lib.attrValues users
        );
        retiredBounded = lib.all (user: bounded (renderedSigners user.meta) user.meta.signingKey) (
          lib.attrValues users
        );
        boundedControl = bounded homeSigners homeMeta.signingKey;
        retiredUnbounded = !bounded unboundedSigners homeMeta.signingKey;
        retiredUnboundedWithoutSigningKey = !bounded unboundedSigners null;
        signingKeyIsLoginKey = !apart (crs58 // { signingKey = crs58.loginKeys.current; }) loginKeys;
        signingKeyIsRecommentedLoginKey =
          !apart (crs58 // { signingKey = "${keyMaterial crs58.loginKeys.current} other"; }) loginKeys;
        signingKeyIsOthersLoginKey =
          !apart (crs58 // { signingKey = users.janettesmith.meta.loginKeys.current; }) loginKeys;

        unauthorizedControl =
          !denies (host {
            user = [ crs58.loginKeys.current ];
          });
        keyInAccount = denies (host {
          user = [ fixtureKey ];
        });
        keyInRoot = denies (host {
          root = [ fixtureKey ];
        });
        keyInInitrd = denies (host {
          initrd = [ fixtureKey ];
        });
        keyRecommented = denies (host {
          user = [ "${keyMaterial fixtureKey} other" ];
        });
        keyFilesPresent = denies (host {
          keyFiles = [ "/etc/extra" ];
        });
        commandPresent = denies (host {
          command = "/bin/true";
        });
        extraFilePresent = denies (host {
          extra = "AuthorizedKeysFile /etc/ssh/authorized_keys.d/%u /etc/extra";
        });

        sourcesControl = o.keySourceFailures "alpha" false (host { }) == [ ];
        homeFileRead = refused "%h/.ssh/authorized_keys" (host {
          files = [
            "%h/.ssh/authorized_keys"
            "/etc/ssh/authorized_keys.d/%u"
          ];
          extra = "AuthorizedKeysFile %h/.ssh/authorized_keys /etc/ssh/authorized_keys.d/%u";
        });
        homeFileReadWritten = refused "authorizedkeysfile=.ssh/authorized_keys" (host {
          extra = "${declaredLine}\nauthorizedkeysfile=.ssh/authorized_keys";
        });
        strayCommand = refused "AuthorizedKeysCommand /bin/true" (host {
          extra = "${declaredLine}\nAuthorizedKeysCommand /bin/true";
        });
        trustedCa = refused "TrustedUserCAKeys /etc/ssh/ca.pub" (host {
          extra = "${declaredLine}\nTrustedUserCAKeys /etc/ssh/ca.pub";
        });
        principalsFile = refused "AuthorizedPrincipalsFile" (host {
          settings.AuthorizedPrincipalsFile = "/etc/ssh/principals/%u";
        });
        principalsFileNone =
          o.keySourceFailures "alpha" false (host {
            settings.AuthorizedPrincipalsFile = "none";
            extra = "${declaredLine}\nTrustedUserCAKeys none";
          }) == [ ];
        includeFile = refused "Include /etc/ssh/more.conf" (host {
          extra = "${declaredLine}\nInclude /etc/ssh/more.conf";
        });
        giteaBlockAccepted =
          o.keySourceFailures "alpha" false (host {
            giteaUser = "gitea";
            extra = "${declaredLine}\n${giteaBlock}";
          }) == [ ];
        giteaBlockNotExempt = refused "(in Match User gitea)" (host {
          extra = "${declaredLine}\n${giteaBlock}";
        });
        matchOtherAccount = refused "(in Match User person)" (host {
          giteaUser = "gitea";
          extra = "${declaredLine}\nMatch User person\n  AuthorizedKeysFile %h/.ssh/authorized_keys";
        });
        giteaSecondSource = refused "(in Match User gitea)" (host {
          giteaUser = "gitea";
          extra = "${declaredLine}\nMatch User gitea\n  AuthorizedKeysFile %h/.ssh/authorized_keys /etc/ssh/authorized_keys.d/%u";
        });
        relativeHome =
          refused "AuthorizedKeysFile .ssh/authorized_keys (a home source: .ssh/authorized_keys)"
            (host {
              extra = "AuthorizedKeysFile .ssh/authorized_keys";
            });
        tildeHome =
          refused "AuthorizedKeysFile ~/.ssh/authorized_keys (a home source: ~/.ssh/authorized_keys)"
            (host {
              extra = "AuthorizedKeysFile ~/.ssh/authorized_keys";
            });
        relativePerAccount = refused "AuthorizedKeysFile keys/%u (a home source: keys/%u)" (host {
          extra = "AuthorizedKeysFile keys/%u";
        });
        includeHostState =
          refused "Include /etc/ssh/local.d/*.conf names a file the configuration does not write"
            (host {
              extra = "${declaredLine}\nInclude /etc/ssh/local.d/*.conf";
            });
        includeRenderedRead =
          refused "services.openssh.extraConfig: Include extra.conf: TrustedUserCAKeys /etc/ssh/ca.pub"
            (host {
              etc."ssh/extra.conf" = "TrustedUserCAKeys /etc/ssh/ca.pub";
              extra = "${declaredLine}\nInclude extra.conf";
            });
        includeRenderedClean =
          o.keySourceFailures "alpha" false (host {
            etc."ssh/extra.conf" = "X11Forwarding no";
            extra = "${declaredLine}\nInclude /etc/ssh/extra.conf";
          }) == [ ];
        commandOption = refused "/bin/true" (host {
          command = "/bin/true";
          extra = "${declaredLine}\nAuthorizedKeysCommand /bin/true\nAuthorizedKeysCommandUser nobody";
        });
        includeOpensMatch = refused "(scope ambiguous: it follows services.openssh.extraConfig: Include match.conf, whose text opens a Match block)" matchIncludeHost;
        includeOpensMatchMutant = o.keySourceFailuresWith false "alpha" false matchIncludeHost == [ ];
        includeWithoutMatchPasses =
          o.keySourceFailures "alpha" false (host {
            etc."ssh/plain.conf" = "X11Forwarding no";
            extra = "Include plain.conf\n${declaredLine}";
          }) == [ ];
        includeWithoutMatchJudged =
          let
            messages = o.keySourceFailures "alpha" false (host {
              etc."ssh/plain.conf" = "X11Forwarding no";
              extra = "Include plain.conf\nAuthorizedKeysFile .ssh/authorized_keys";
            });
          in
          messages == [
            "alpha: sshd reads keys from a source the repository does not declare: services.openssh.extraConfig: AuthorizedKeysFile .ssh/authorized_keys (a home source: .ssh/authorized_keys)"
          ];
        keysFileTwice = refused "(repeated in its scope)" (host {
          extra = "${declaredLine}\n${declaredLine}";
        });
        matchAll = refused "AuthorizedKeysFile none (in Match all)" (host {
          extra = "${declaredLine}\nMatch all\n  AuthorizedKeysFile none";
        });

        macControl = o.keySourceFailures "dvt" true (mac macDropIns) == [ ];
        macWithoutSrvos = macRefused "AuthorizedKeysFile none" (
          mac (removeAttrs macDropIns [ srvosDropIn ])
        );
        macHomeFileFirst =
          macRefused
            ''environment.etc."ssh/sshd_config.d/050-home.conf": AuthorizedKeysFile .ssh/authorized_keys''
            (
              mac (
                macDropIns // { "ssh/sshd_config.d/050-home.conf" = "AuthorizedKeysFile .ssh/authorized_keys"; }
              )
            );
        macStrayCommand = macRefused "AuthorizedKeysCommand /usr/local/bin/keys %u" (
          mac (
            macDropIns
            // {
              "ssh/sshd_config.d/050-keys.conf" = "AuthorizedKeysCommand /usr/local/bin/keys %u";
            }
          )
        );
        macMatchBeforeNone = macRefused "(in Match User person)" (
          mac (
            macDropIns // { "ssh/sshd_config.d/050-match.conf" = "Match User person\n  X11Forwarding no"; }
          )
        );
        macNoText = macRefused ''environment.etc."ssh/sshd_config.d/050-file.conf" has no text'' (
          lib.recursiveUpdate (mac macDropIns) {
            environment.etc."ssh/sshd_config.d/050-file.conf" = {
              enable = true;
              target = "ssh/sshd_config.d/050-file.conf";
              text = null;
            };
          }
        );
        macNoneTwice = macRefused "(repeated in its scope)" (
          mac (macDropIns // { "ssh/sshd_config.d/103-again.conf" = "AuthorizedKeysFile none"; })
        );
        macIncludeHostState = macRefused "Include /etc/ssh/local.d/*.conf names a file" (
          mac (macDropIns // { "ssh/sshd_config.d/050-local.conf" = "Include /etc/ssh/local.d/*.conf"; })
        );

        generatorControl = o.personGenerator {
          generator = goodGenerator;
          owner = "cameron";
        };
        generatorMissing =
          !o.personGenerator {
            generator = null;
            owner = "cameron";
          };
        generatorPrompted =
          !o.personGenerator {
            generator = goodGenerator // {
              prompts.key.type = "hidden";
            };
            owner = "cameron";
          };
        generatorWrongOwner =
          !o.personGenerator {
            generator = goodGenerator;
            owner = "root";
          };

        signingHomeBound = o.homeSigningBound {
          home = signingHome;
          meta = crs58;
          inherit program;
          keyPath = signingHomeKey;
        };
        homeControl = bound (home { });
        homeDarwinBranch =
          !bound (home {
            gitKey = "/Users/crs58/.config/sops-nix/secrets/ssh-public-key";
          });
        homeNoProgram =
          !bound (home {
            gitProgram = null;
          });
        homeJjRadicleKey =
          !bound (home {
            jjKey = "/Users/crs58/.radicle/keys/radicle";
          });
        homeMissingRetired =
          !bound (home {
            signers = ''
              a@example.invalid namespaces="git" ssh-ed25519 AAAAnew
            '';
          });
        homeUnboundedRetired =
          !bound (home {
            signers = unboundedSigners;
          });
        unsignedControl = o.homeUnsigned {
          programs.git.signing.key = null;
          programs.jujutsu.settings = { };
        };
        unsignedSigningHome = !o.homeUnsigned (home { });
        unsignedSignByDefault =
          !o.homeUnsigned {
            programs.git.signing = {
              key = null;
              signByDefault = true;
            };
          };
        unsignedJjSigning =
          !o.homeUnsigned {
            programs.git.signing.key = null;
            programs.jujutsu.settings.signing.backend = "ssh";
          };

        presenceControl = o.signingKeyPresent {
          signingKey = null;
          legacy = true;
          recipients = [ ];
        };
        presenceGenerated = o.signingKeyPresent {
          signingKey = fixtureKey;
          legacy = true;
          recipients = [ "cinnabar" ];
        };
        nullKeyOffLegacy =
          !o.signingKeyPresent {
            signingKey = null;
            legacy = false;
            recipients = [ ];
          };
        nullKeyGeneratedElsewhere =
          !o.signingKeyPresent {
            signingKey = null;
            legacy = true;
            recipients = [ "cinnabar" ];
          };
        keyWithoutGeneration =
          !o.signingKeyPresent {
            signingKey = fixtureKey;
            legacy = true;
            recipients = [ ];
          };
        legacyListed = lib.all o.unenrolled config.flake.lib.commitSigningLegacyMachines;
        enrolledMachineListed = !o.unenrolled "magnetite";
      };
      failed = lib.attrNames (lib.filterAttrs (_: ok: !ok) cases);
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        commit-signing-key.class = "small";
      };
      checks.commit-signing-key =
        assert lib.assertMsg (
          failed == [ ]
        ) "commit-signing-key cases failed: ${lib.concatStringsSep ", " failed}";
        pkgs.runCommand "commit-signing-key"
          {
            nativeBuildInputs = [
              pkgs.openssh
              pkgs.ssh-to-age
              pkgs.jq
              pkgs.yq-go
            ];
            signingKeys = lib.concatMapStrings (key: key + "\n") signingKeys;
            passAsFile = [ "signingKeys" ];
            tree = lib.fileset.toSource {
              root = ../..;
              fileset = lib.fileset.unions [
                ../../.sops.yaml
                ../../sops
                ../../secrets
                ../../vars
              ];
            };
          }
          ''
            set -euo pipefail
            export HOME=$TMPDIR
            cd "$TMPDIR"

            # The agent-free program never asks an agent holding the signing key.
            ssh-keygen -q -t ed25519 -N "" -C test -f key
            ssh-agent -d -a "$TMPDIR/agent.sock" 2> agent.log &
            agent=$!
            for _ in $(seq 50); do test -S agent.sock && break; sleep 0.1; done
            SSH_AUTH_SOCK=$TMPDIR/agent.sock ssh-add -c key
            echo payload > msg
            before=$(wc -l < agent.log)
            SSH_AUTH_SOCK=$TMPDIR/agent.sock ${program} -Y sign -f key -n git msg
            test "$(wc -l < agent.log)" -eq "$before" || { echo "agent-free program contacted the agent"; exit 1; }
            rm msg.sig
            before=$(wc -l < agent.log)
            SSH_AUTH_SOCK=$TMPDIR/agent.sock ssh-keygen -Y sign -f key -n git msg || true
            test "$(wc -l < agent.log)" -gt "$before" || { echo "mutant: plain ssh-keygen did not contact the agent"; exit 1; }
            kill "$agent"

            # A retired key's signature verifies before its valid-before bound and not after.
            ssh-keygen -q -t ed25519 -N "" -f old
            rm -f msg.sig
            ssh-keygen -Y sign -f old -n git msg
            printf 'a@example.invalid namespaces="git",valid-before="20260101000000Z" %s\n' "$(cut -d' ' -f1-2 old.pub)" > signers
            ${program} -Y verify -f signers -I a@example.invalid -n git -s msg.sig -Overify-time=20251231000000Z < msg
            if ${program} -Y verify -f signers -I a@example.invalid -n git -s msg.sig -Overify-time=20260102000000Z < msg; then
              echo "valid-before did not bound the retired key"; exit 1
            fi

            # No signing key is a sops recipient; every file is parsed in its sops format.
            while IFS= read -r line; do
              test -n "$line" || continue
              printf '%s\n' "$line" | ssh-to-age
            done < "$signingKeysPath" | sort -u > signing.age
            test "$(wc -l < signing.age)" -eq ${toString (lib.length signingKeys)}
            {
              grep -oE 'age1[0-9a-z]{58}' "$tree/.sops.yaml"
              for f in "$tree"/sops/users/*/key.json "$tree"/sops/machines/*/key.json; do
                jq -er '.[].publickey' "$f"
              done
              find "$tree/secrets" -type f ! -name '.*' -print0 | while IFS= read -r -d "" f; do
                case "$f" in
                  *.yaml | *.yml) yq -e '.sops.age[].recipient' "$f" ;;
                  *) jq -er '.sops.age[].recipient' "$f" ;;
                esac || { echo "not parseable in its sops format: $f" >&2; exit 1; }
              done
              find "$tree/vars" -type f -name secret -print0 | while IFS= read -r -d "" f; do
                jq -er '.sops.age[].recipient' "$f" || { echo "not parseable in its sops format: $f" >&2; exit 1; }
              done
            } | sort -u > recipients
            test -s recipients
            if comm -12 signing.age recipients | grep .; then
              echo "a signing key is a sops recipient"; exit 1
            fi
            { cat recipients; head -n1 signing.age; } | sort -u > fixture
            comm -12 signing.age fixture | grep -q . || { echo "mutant: recipient scan missed a planted recipient"; exit 1; }

            touch "$out"
          '';
    };
}

# checks.x86_64-linux.login-envelope: the judge of the loginEnvelope fleet
# obligation (modules/lib/login-envelope.nix) over fixture hosts, and
# login-envelope-fingerprints' rowsOf over fixture lines, whose rows must
# equal the literal below. The fixture keys are throwaway keys whose private
# halves were never kept; each literal fingerprint is the unpadded base64 of
# the SHA-256 of the key's decoded body, computed outside ssh-keygen.
# The real rows, the set SshLoginWithUndeclaredKey reads, must hold root's
# keys on every collecting NixOS host and none for Gitea's account on
# magnetite. The judge of the loginKeyFloor obligation
# (modules/lib/login-key-floor.nix) runs over its own fixture hosts here too.
# Real hosts are judged in modules/checks/machines.nix.
{ self, lib, ... }:
let
  ed25519 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIORwfxUbPBzKZ9XwngxfA1Ne6xQhCziGjadDFUYMOgO+ fixture-ed25519";
  rsa = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCdND95HV4Hu+zuK9fu8ySVWxdWP+qnLm2GNSu3unbB2O+/Zw3z+S9seRQk1FAxQ05k/iDg49DIScXzqHv/7mvQ61sgN0EbAzudzM+kbzWe4yqWKB4ej6+y02RLpPLqXra+qzIhQ6SnIpYtvv/SkGAVrUxz7Z37G5gk4+Os8P2+KkURj/bf7YIs674rQ8+E7ZE8Tee6jbbwE1YrfISPTNIHIUZs4xBfKbk96OTCNDiCTqnx2Z2lcWdyei3WZ4J7fGg+iCFK/qhLCQBVWWRrPV8ou7FlBt6zaDtVxPiZ3Ca9qWpnB5azqymq7RXy3xCVwugZXqwLR87hf4a5mL2hRDrb fixture-rsa";
  forced = ''restrict,from="10.0.0.1,fd00::1",command="/bin/echo \"a, b\" 'c d'" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIZzsAtSBm+5rOBFrmIzyVn//pqPE0UoUMwji/bgQXcC fixture-options'';
  sourceOnly = ''from="10.0.0.0/8" ${rsa}'';
  securityKey = "sk-ssh-ed25519@openssh.com AAAAGnNrLXNzaC1lZDI1NTE5QG9wZW5zc2guY29tAAAAIHCSZPCfZcDagSy40redR78JTTa3rB5qa/YfvOBrolGRAAAAC3NzaDpmaXh0dXJl fixture-ed25519-sk";

  entries = [
    {
      host = "alpha";
      account = "root";
      line = ed25519;
    }
    {
      host = "alpha";
      account = "root";
      line = rsa;
    }
    {
      host = "alpha";
      account = "root";
      line = ed25519;
    }
    {
      host = "alpha";
      account = "deploy";
      line = forced;
    }
    {
      host = "beta";
      account = "root";
      line = sourceOnly;
    }
    {
      host = "alpha";
      account = "steer";
      line = securityKey;
    }
  ];
  withoutForced = lib.filter (e: e.line != forced) entries;

  malformed = {
    truncated = {
      line = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIORwfxUbPBzKZ9XwngxfA1Ne6xQhCziGjadDFUYMOgO fixture-truncated";
      reason = "ssh-keygen cannot read the key";
    };
    typeMismatch = {
      line = "ssh-rsa AAAAC3NzaC1lZDI1NTE5AAAAIORwfxUbPBzKZ9XwngxfA1Ne6xQhCziGjadDFUYMOgO+ fixture-mismatch";
      reason = "ssh-keygen cannot read the key";
    };
    openQuote = {
      line = ''command="/bin/true ${ed25519}'';
      reason = "an option's quote is not closed";
    };
  };

  declared = {
    root = [
      ed25519
      rsa
    ];
    cameron = [ ed25519 ];
  };
  hostConfig =
    {
      root ? [
        ed25519
        rsa
        ed25519
      ],
      cameron ? [ ed25519 ],
      keyFiles ? [ ],
      initrd ? [ ],
      others ? { },
    }:
    {
      users.users = {
        root.openssh.authorizedKeys = {
          keys = root;
          keyFiles = [ ];
        };
        cameron.openssh.authorizedKeys = {
          keys = cameron;
          inherit keyFiles;
        };
        nobody = { };
      }
      // lib.mapAttrs (_: keys: {
        openssh.authorizedKeys = {
          inherit keys;
          keyFiles = [ ];
        };
      }) others;
      boot.initrd.network.ssh = {
        enable = initrd != [ ];
        authorizedKeys = initrd;
        authorizedKeyFiles = [ ];
      };
      services.openssh = {
        authorizedKeysCommand = "none";
        authorizedKeysFiles = [ "/etc/ssh/authorized_keys.d/%u" ];
        extraConfig = "";
      };
    };
in
{
  perSystem =
    {
      pkgs,
      self',
      system,
      ...
    }:
    let
      o = self.lib.loginEnvelopeObligations;
      rows = self'.packages.login-envelope-fingerprints.rowsOf;
      judgeWith =
        problems: case:
        let
          sources = self.lib.commitSigningObligations.loginSources {
            isDarwin = false;
            hostConfig = hostConfig case.host;
          };
        in
        problems {
          name = "alpha";
          inherit declared;
          sources = sources // {
            keys = sources.keys ++ case.extraSources or [ ];
          };
        };
      judge = judgeWith o.problems;
      withoutUnknownSources = judgeWith (o.problemsWith (_: _: [ ]));
      cases = {
        declaredSet = {
          host = { };
          problems = 0;
        };
        initrdOutside = {
          host.initrd = [ forced ];
          problems = 0;
        };
        extraKey = {
          host.cameron = [
            ed25519
            rsa
          ];
          problems = 1;
        };
        missingKey = {
          host.root = [ ed25519 ];
          problems = 1;
        };
        keyFile = {
          host.keyFiles = [ "/var/lib/fixture/authorized_keys" ];
          problems = 1;
        };
        undeclaredAccount = {
          host.others.gitea = [ rsa ];
          problems = 1;
        };
        optionsAdded = {
          host.cameron = [ ''from="10.0.0.0/8" ${ed25519}'' ];
          problems = 2;
        };
        unknownSource = {
          host = { };
          extraSources = [
            {
              source = "services.fixture";
              key = rsa;
            }
          ];
          problems = 1;
        };
      };
      messagesOf = case: judge cases.${case};
      messageIs = case: message: {
        assertion = messagesOf case == [ message ];
        message = "${case}: expected [ ${message} ], the judge gave ${builtins.toJSON (messagesOf case)}";
      };

      floor = self.lib.loginKeyFloor.problems;
      ownerForced = ''restrict,command="/bin/true" ${ed25519}'';
      deployerLine = self.lib.fleetDeployer.targetKeyLine false rsa;
      floorLoginKeys = {
        current = ed25519;
        previous = securityKey;
        phones = [ rsa ];
      };
      nixosFloor =
        {
          root ? [
            ed25519
            deployerLine
          ],
          sshd ? true,
          permitRootLogin ? "prohibit-password",
          loginKeys ? floorLoginKeys,
        }:
        {
          name = "alpha";
          isDarwin = false;
          inherit loginKeys;
          hostConfig = {
            users.users = {
              root.openssh.authorizedKeys.keys = root;
              cameron = {
                extraGroups = [ "wheel" ];
                openssh.authorizedKeys.keys = [ ed25519 ];
              };
            };
            services.openssh = {
              enable = sshd;
              settings.PermitRootLogin = permitRootLogin;
            };
          };
        };
      darwinFloor =
        {
          primary ? [ ed25519 ],
          other ? [ ],
          sudoRules ? "cameron ALL=(ALL) NOPASSWD: ALL\n",
        }:
        {
          name = "beta";
          isDarwin = true;
          loginKeys = floorLoginKeys;
          hostConfig = {
            system.primaryUser = "cameron";
            security.sudo.extraConfig = sudoRules;
            users.users = {
              cameron.openssh.authorizedKeys.keys = primary;
              raquel.openssh.authorizedKeys.keys = other;
            };
          };
        };
      noCurrentKeyOn =
        host: account:
        "${host}: ${account} does not accept crs58's current login key without options, so a deploy would lock him out";
      floorCases = {
        floorCurrentKey = {
          args = nixosFloor { };
          messages = [ ];
        };
        floorRemovedFromRoot = {
          args = nixosFloor { root = [ ]; };
          messages = [ (noCurrentKeyOn "alpha" "root") ];
        };
        floorPhoneKeyOnly = {
          args = nixosFloor { root = floorLoginKeys.phones; };
          messages = [ (noCurrentKeyOn "alpha" "root") ];
        };
        floorPreviousKeyOnly = {
          args = nixosFloor { root = [ floorLoginKeys.previous ]; };
          messages = [ (noCurrentKeyOn "alpha" "root") ];
        };
        floorDeployerLineOnly = {
          args = nixosFloor { root = [ deployerLine ]; };
          messages = [ (noCurrentKeyOn "alpha" "root") ];
        };
        floorForcedCommandOnly = {
          args = nixosFloor { root = [ ownerForced ]; };
          messages = [ (noCurrentKeyOn "alpha" "root") ];
        };
        floorCurrentNull = {
          args = nixosFloor {
            loginKeys = floorLoginKeys // {
              current = null;
            };
          };
          messages = [
            "alpha: crs58 declares no current login key (loginKeys.current is null), so a deploy would lock him out; to withdraw a compromised key, name another key he holds as current in the same change"
          ];
        };
        floorSshdDisabled = {
          args = nixosFloor { sshd = false; };
          messages = [
            "alpha: sshd is off (services.openssh.enable is false), so crs58's current login key reaches nothing"
          ];
        };
        floorRootLoginRefused = {
          args = nixosFloor { permitRootLogin = "no"; };
          messages = [
            "alpha: sshd refuses root's key logins (PermitRootLogin), so crs58's current login key does not reach root"
          ];
        };
        floorMac = {
          args = darwinFloor { };
          messages = [ ];
        };
        floorMacOtherAccountOnly = {
          args = darwinFloor {
            primary = [ deployerLine ];
            other = [ ed25519 ];
          };
          messages = [ (noCurrentKeyOn "beta" "cameron") ];
        };
        floorMacWithoutSudo = {
          args = darwinFloor { sudoRules = ""; };
          messages = [
            "beta: the primary user has no passwordless sudo rule, so crs58's current login key does not reach root"
          ];
        };
      };
      # The mutant that reads the declared key in place of the host's lines.
      floorDeclaredOnly =
        args:
        floor (
          args
          // {
            hostConfig = lib.recursiveUpdate args.hostConfig {
              users.users.root.openssh.authorizedKeys.keys = [ args.loginKeys.current ];
            };
          }
        );

      expected = pkgs.writeText "login-envelope-expected" ''
        ('alpha', 'deploy', 'ED25519', 'SHA256:ynPXnDv2di4GfjSF5cTJPdNmN0u7liADqdCahaA86YM', true, true),
        ('alpha', 'root', 'ED25519', 'SHA256:tQhtF7TThji8YeZzEM6XEX6lEQtwmvyDW9XQhkurcII', false, false),
        ('alpha', 'root', 'RSA', 'SHA256:EI1i8eeEs2SJ0yxqVDXNUxGgamlmKX2Gtk+RfQhK+5k', false, false),
        ('alpha', 'steer', 'ED25519-SK', 'SHA256:HEfs1sAkMzF+cXuIeRSR2naTj/ZacInlyGSeZ1R5KRg', false, false),
        ('beta', 'root', 'RSA', 'SHA256:EI1i8eeEs2SJ0yxqVDXNUxGgamlmKX2Gtk+RfQhK+5k', false, true)
      '';
      droppedRow = "< ('alpha', 'deploy', 'ED25519', 'SHA256:ynPXnDv2di4GfjSF5cTJPdNmN0u7liADqdCahaA86YM', true, true),";
      fingerprinter = lib.getExe self'.packages.login-envelope-fingerprints;
      malformedRuns = lib.concatStrings (
        lib.mapAttrsToList (
          name: m:
          let
            input = pkgs.writeText "login-envelope-${name}.json" (
              builtins.toJSON [
                {
                  host = "alpha";
                  account = "root";
                  inherit (m) line;
                }
              ]
            );
          in
          ''
            if ${fingerprinter} ${input} > /dev/null 2> ${name}.err; then
              echo "login-envelope: ${name}: the malformed line gave a row" >&2
              exit 1
            fi
            grep -qF ${lib.escapeShellArg "alpha root: ${m.reason}: ${m.line}"} ${name}.err || {
              echo "login-envelope: ${name}: the failure does not name the host, the account, ${lib.escapeShellArg m.reason} and the line:" >&2
              cat ${name}.err >&2
              exit 1
            }
          ''
        ) malformed
      );
      real = rows self.lib.loginEnvelope;
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks.login-envelope = {
        class = "medium";
        measured = false;
      };
      checks.login-envelope =
        self.lib.judgeCases
          {
            name = "login-envelope";
            inherit judge cases;
            assertions = [
              (messageIs "extraKey" "alpha: cameron accepts a key the envelope does not declare: ssh-rsa …f4a5mL2hRDrb (fixture-rsa)")
              (messageIs "missingKey" "alpha: root lacks a key the envelope declares: ssh-rsa …f4a5mL2hRDrb (fixture-rsa)")
              (messageIs "keyFile" "alpha: users.users.cameron.openssh.authorizedKeys.keyFiles is read only at activation, so its keys cannot be judged against the envelope")
              (messageIs "undeclaredAccount" "alpha: gitea accepts a key the envelope does not declare: ssh-rsa …f4a5mL2hRDrb (fixture-rsa)")
              (messageIs "unknownSource" "alpha: services.fixture authorizes keys that are neither an account's nor the initrd's")
              {
                assertion = withoutUnknownSources cases.unknownSource == [ ];
                message = "unknownSource: the judge without unknownSources still finds a problem, so the case does not tell the two apart: ${builtins.toJSON (withoutUnknownSources cases.unknownSource)}";
              }
              {
                assertion = floorDeclaredOnly floorCases.floorRemovedFromRoot.args == [ ];
                message = "floorRemovedFromRoot: the judge of the declared side alone still finds a problem, so the case does not tell the two apart";
              }
            ]
            ++ lib.mapAttrsToList (name: case: {
              assertion = floor case.args == case.messages;
              message = "${name}: expected ${builtins.toJSON case.messages}, the judge gave ${builtins.toJSON (floor case.args)}";
            }) floorCases;
          }
          (
            pkgs.runCommand "login-envelope" { } ''
              diff ${expected} ${rows entries} || {
                echo "login-envelope: the fixture rows differ from the literal" >&2
                exit 1
              }
              if diff ${expected} ${rows withoutForced} > dropped.diff; then
                echo "login-envelope: the rows without the forced-command line equal the literal" >&2
                exit 1
              fi
              grep -qxF ${lib.escapeShellArg droppedRow} dropped.diff || {
                echo "login-envelope: dropping the forced-command line does not drop its row:" >&2
                cat dropped.diff >&2
                exit 1
              }
              ${malformedRuns}
              ${lib.concatMapStrings (host: ''
                grep -qF ${lib.escapeShellArg "('${host}', 'root', "} ${real} || {
                  echo ${lib.escapeShellArg "login-envelope: the real rows have none for root on ${host}"} >&2
                  exit 1
                }
              '') o.collectingHosts}
              if grep -F "('magnetite', 'gitea', " ${real}; then
                echo "login-envelope: the real rows declare a key for gitea on magnetite" >&2
                exit 1
              fi
              touch $out
            ''
          );
    };
}

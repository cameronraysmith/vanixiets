# vmTests.x86_64-linux.sshd-declared-keys: sshd under the base part
# base-sshd-declared-keys and Gitea's exception gitea-sshd-keys, in one
# container whose logins come over loopback; its subtests name the cases.
# Gitea does not run: the script writes the file Gitea would write.
# Each -without-* mutant leaves one part out and passes only when the first
# failure is in the subtest that part decides.
{ self, ... }:
{
  perSystem =
    {
      pkgs,
      lib,
      system,
      fleetPkgs,
      ...
    }:
    let
      keys = import (pkgs.path + "/nixos/tests/ssh-keys.nix") pkgs;

      testScript = ''
        # -F /dev/null: the container sees the store's files as owned by
        # another user, which ssh refuses in the system ssh_config's includes.
        ssh = (
            "ssh -F /dev/null -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=no"
            " -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5"
        )

        # The AuthorizedKeysFile lines of sshd's effective configuration for
        # a login as `user`; sshd -T prints keywords in either case.
        def keys_file(user: str) -> list[str]:
            spec = f"user={user},host=localhost,addr=127.0.0.1"
            lines = machine.succeed(f"sshd -T -C {spec}").splitlines()
            return [
                line.split(None, 1)[1] for line in lines if line.lower().startswith("authorizedkeysfile ")
            ]

        machine.wait_for_unit("sshd.service")
        machine.succeed(
            "install -m 600 ${keys.snakeOilPrivateKey} /root/declared",
            "ssh-keygen -q -t ed25519 -N ''' -f /root/home-only",
            "ssh-keygen -q -t ed25519 -N ''' -f /root/forge",
            "install -d -m 700 -o alice -g users /home/alice/.ssh",
            "install -m 600 -o alice -g users /root/home-only.pub /home/alice/.ssh/authorized_keys",
            "install -d -m 750 -o gitea -g gitea /var/lib/gitea /var/lib/gitea/.ssh",
            "install -m 600 -o gitea -g gitea /root/forge.pub /var/lib/gitea/.ssh/authorized_keys",
        )

        with subtest("sshd reads the declared file alone for an ordinary account"):
            got = keys_file("alice")
            assert got == ["/etc/ssh/authorized_keys.d/%u"], f"alice: {got!r}"

        with subtest("sshd reads the home file alone for Gitea's account"):
            got = keys_file("gitea")
            assert got == ["%h/.ssh/authorized_keys"], f"gitea: {got!r}"

        # A login over loopback as `user` with `key`: ssh's exit status and
        # its output.
        def login(key: str, user: str) -> tuple[int, str]:
            return machine.execute(f"{ssh} -i {key} {user}@127.0.0.1 true 2>&1")

        with subtest("a declared key logs in"):
            status, out = login("/root/declared", "alice")
            assert status == 0, f"alice with the declared key: {out}"

        with subtest("a key only in an ordinary account's home file is refused"):
            status, out = login("/root/home-only", "alice")
            assert status != 0 and "Permission denied (publickey" in out, f"alice with the home-only key: {out}"

        with subtest("a key in Gitea's account's home file logs in"):
            status, out = login("/root/forge", "gitea")
            assert status == 0, f"gitea with its home file's key: {out}"
      '';

      sshdTest =
        {
          name,
          testScript,
          parts ? [
            "base-sshd-declared-keys"
            "gitea-sshd-keys"
          ],
        }:
        pkgs.testers.runNixOSTest {
          inherit name testScript;
          requiredFeatures = {
            nixos-test = true;
            uid-range = true;
          };
          node.pkgs = lib.mkForce fleetPkgs;
          containers.machine = {
            imports = map (part: self.modules.nixos.${part}) parts;
            system.stateVersion = lib.trivial.release;
            # A container's sshd is socket-activated by default.
            services.openssh = {
              enable = true;
              startWhenNeeded = false;
            };
            # The account and the option Gitea's exception reads; the forge
            # does not start.
            services.gitea = {
              enable = true;
              settings.server.ROOT_URL = "http://localhost/";
            };
            systemd.services.gitea.wantedBy = lib.mkForce [ ];
            # A container's sshd runs without PAM, and so refuses a locked
            # account ("!") even by key; "*" admits no password and is not
            # locked. The hosts' sshd runs with PAM, which admits Gitea's
            # locked account by key.
            # The test shows the configuration's effect; this lock state is
            # the container's, not production's.
            users.users.gitea.hashedPassword = "*";
            users.users.alice = {
              isNormalUser = true;
              hashedPassword = "*";
              openssh.authorizedKeys.keys = [ keys.snakeOilPublicKey ];
            };
          };
        };
    in
    {
      testSizes.vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        sshd-declared-keys.class = "small";
        sshd-declared-keys-without-base-part.class = "small";
        sshd-declared-keys-without-gitea-block.class = "small";
      };
      vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        sshd-declared-keys = sshdTest {
          name = "sshd-declared-keys";
          inherit testScript;
        };
        sshd-declared-keys-without-base-part = sshdTest {
          name = "sshd-declared-keys-without-base-part";
          testScript = self.lib.vmTestMutantScript {
            subtest = "sshd reads the declared file alone for an ordinary account";
            failure = "%h/.ssh/authorized_keys";
          } testScript;
          parts = [ "gitea-sshd-keys" ];
        };
        sshd-declared-keys-without-gitea-block = sshdTest {
          name = "sshd-declared-keys-without-gitea-block";
          testScript = self.lib.vmTestMutantScript {
            subtest = "sshd reads the home file alone for Gitea's account";
            failure = "/etc/ssh/authorized_keys.d/%u";
          } testScript;
          parts = [ "base-sshd-declared-keys" ];
        };
      };
    };
}

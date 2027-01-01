# vmTests.x86_64-linux.homepage-kept: the released build of the front page outlives
# the cleanup of old links, a garbage collection and a restart of the server,
# after main's link has gone on to a newer build. Collector and cleanup are the
# units that magnetite runs. Beside the two builds lies a third of the same kind,
# which both must take away: its link is old, and nothing else leads to it.
# One QEMU VM, because a container has the build host's store, read-only.
# nginx is asked from cinnabar's address; Caddy's part is in ./books.nix.
{ config, lib, ... }:
let
  inherit (config.flake.lib) books homepage mesh;
  inherit (config.flake.modules.nixos)
    base-harmonia-gc
    base-nix-cleanup-gcroots
    observability-notify
    ;
  serving = config.flake.modules.nixos.books;
  frontPage = config.flake.modules.nixos.homepage;
  cinnabar = mesh.addressOf mesh.instance "cinnabar";
in
{
  perSystem =
    {
      pkgs,
      system,
      fleetPkgs,
      ...
    }:
    let
      page =
        text:
        pkgs.runCommand homepage.check { } ''
          mkdir $out
          echo ${text} > $out/index.html
        '';
      released = page "released";
      newest = page "newest";
      unlinked = page "unlinked";
      # What chosen-build calls a build.
      nameOf = build: builtins.hashString "sha256" (builtins.unsafeDiscardStringContext "${build}");
    in
    {
      testSizes.vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        homepage-kept = {
          class = "medium";
          measured = false;
        };
      };
      vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        homepage-kept = pkgs.testers.runNixOSTest {
          name = "homepage-kept";
          requiredFeatures = {
            kvm = true;
            nixos-test = true;
          };
          # A notice goes to a file, if the server's network can be reached
          # from where it is sent.
          node.pkgs = lib.mkForce (
            fleetPkgs.extend (
              final: _: {
                ntfy-send = final.writeShellScriptBin "ntfy-send" ''
                  ${lib.getExe final.curl} -s -o /dev/null --max-time 5 'http://[::1]:${toString books.port}/' || exit 1
                  echo "$1" >> /var/lib/observability-notify/sent
                '';
              }
            )
          );
          nodes.machine = {
            imports = [
              base-harmonia-gc
              base-nix-cleanup-gcroots
              frontPage
              observability-notify
              serving
            ];
            services.observability-notify.units = [ "homepage-builds" ];
            # Started by hand: a run by itself would report that nothing is kept
            # yet, and would make the kept link new again.
            systemd.timers.homepage-builds.wantedBy = lib.mkForce [ ];
            vanixiets.homepage.released = nameOf released;
            # The disk is nearly empty and every path new, so magnetite's 40 %
            # of free space and its 12 hours would spare everything. These
            # limits spare only what a link leads to.
            services.harmonia-dev.gc = {
              automatic = lib.mkForce false;
              deleteOlderThan = "3d";
              ensureFree = "100%";
              keepRecent = null;
              noVacuum = true;
            };
            networking.interfaces.lo.ipv6.addresses = [
              {
                address = cinnabar;
                prefixLength = 128;
              }
            ];
            virtualisation = {
              additionalPaths = [
                released
                newest
                unlinked
              ];
              # The guest's own store, and not the build host's, of which the
              # collector would take all that the guest's database lacks.
              useNixStoreImage = true;
              writableStore = true;
              # What is deleted stays so after the restart.
              writableStoreUseTmpfs = false;
            };
          };
          testScript = ''
            link = "${books.roots}/checks.x86_64-linux.${homepage.check}"
            old = "${books.roots}/checks.x86_64-linux.old"
            kept = "${homepage.builds}/${nameOf released}"


            def shows(name):
                """The status and body of the page that nginx has for cinnabar under this name."""
                out = machine.succeed(
                    f"curl -s --max-time 10 -w '\n%{{http_code}}' -H 'Host: {name}' 'http://[${cinnabar}]:${toString books.port}/'"
                )
                body, _, status = out.rpartition("\n")
                return status, body.strip()


            def is_up():
                machine.wait_for_unit("multi-user.target")
                machine.wait_for_open_port(${toString books.port})


            machine.start(allow_reboot=True)
            is_up()
            with subtest("the unit's own user keeps the build, also where root had kept it"):
                machine.succeed(
                    "mkdir -p ${books.roots}",
                    f"ln -s ${released} {kept}",
                    "chown root:root ${homepage.builds}",
                    "systemd-tmpfiles --create --prefix=${homepage.builds}",
                    f"ln -s ${released} {link}",
                    "systemctl start homepage-builds.service",
                    f"test $(stat -c %U {kept}) = homepage-builds",
                )

            with subtest("main goes on to a newer build, and the released one stays"):
                machine.succeed(
                    f"ln -sfn ${newest} {link}",
                    "systemctl start homepage-builds.service",
                )
                assert shows("${homepage.stage}") == ("200", "newest"), shows("${homepage.stage}")
                assert shows("${homepage.production}") == ("200", "released"), shows("${homepage.production}")

            with subtest("a failure and its end are each reported once"):
                sent = "/var/lib/observability-notify/sent"
                machine.succeed(f"ln -sfn /etc/passwd {link}")
                machine.fail("systemctl start homepage-builds.service")
                machine.wait_until_succeeds(f"test -e {sent}", timeout=30)
                machine.succeed(f"ln -sfn ${newest} {link}", "systemctl start homepage-builds.service")
                notices = machine.succeed(f"cat {sent}").splitlines()
                assert notices == [f"{what} homepage-builds.service on machine" for what in ("FAILED", "RESOLVED")], notices

            with subtest("the released build missing among the kept ones is a failure"):
                machine.succeed(f"rm {kept}")
                machine.fail("systemctl start homepage-builds.service")
                assert shows("${homepage.production}")[0] == "404", shows("${homepage.production}")
                machine.succeed(f"ln -s ${released} {kept}", "systemctl start homepage-builds.service")

            with subtest("the cleanup takes an old link of nixbot's, and not the kept one"):
                machine.succeed(
                    f"ln -s ${unlinked} {old}",
                    f"touch -h -d '40 days ago' {old} {kept}",
                    "systemctl start nix-cleanup-gcroots.service",
                    f"test -L {kept}",
                )
                machine.fail(f"test -L {old}")

            with subtest("the collector takes the build without a link, and not the released one"):
                machine.succeed("nix-store --check-validity ${released} ${newest} ${unlinked}")
                machine.succeed("systemctl start harmonia-gc.service")
                machine.succeed("nix-store --check-validity ${released} ${newest}")
                machine.fail("nix-store --check-validity ${unlinked}")
                machine.fail("test -e ${unlinked}")
                assert shows("${homepage.production}") == ("200", "released"), shows("${homepage.production}")

            with subtest("the released build is there after a restart"):
                before = machine.succeed("cat /proc/sys/kernel/random/boot_id")
                machine.reboot()
                is_up()
                assert machine.succeed("cat /proc/sys/kernel/random/boot_id") != before, "the server did not restart"
                machine.fail("test -e ${unlinked}")
                assert shows("${homepage.stage}") == ("200", "newest"), shows("${homepage.stage}")
                assert shows("${homepage.production}") == ("200", "released"), shows("${homepage.production}")
          '';
        };
      };
    };
}

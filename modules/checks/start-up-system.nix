# checks.x86_64-linux.start-up-system: the reader of
# modules/nixos/start-up-system.nix on files as GRUB's installer writes them.
# Each mutant must fail the case its name gives.
{ self, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      reader = self.lib.startUpSystem.reader pkgs {
        entries = "grub.cfg";
        out = "path";
        store = "/build/host/store";
      };
      mutants = {
        first = {
          from = "grep -m 1 -oE";
          to = "tac \"$entries\" | grep -m 1 -oE";
          andThen = {
            from = "' \"$entries\") ||";
            to = "') ||";
          };
        };
        otherForm = {
          from = " || [ ! -e \"$system/nixos-version\" ]";
          to = "";
        };
        elsewhere = {
          from = "[[ $system != /build/host/store/* ]]";
          to = "false";
        };
      };
      mutant =
        name:
        {
          from,
          to,
          andThen ? null,
        }:
        pkgs.runCommand "start-up-system-${name}" { } ''
          cp ${lib.getExe reader} "$out"
          chmod +w "$out"
          ${lib.concatMapStrings (change: ''
            substituteInPlace "$out" --replace-fail ${lib.escapeShellArg change.from} ${lib.escapeShellArg change.to}
          '') ([ { inherit from to; } ] ++ lib.optional (andThen != null) andThen)}
        '';
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks.start-up-system = {
        class = "small";
        measured = false;
      };
      checks.start-up-system = pkgs.runCommand "start-up-system" { } ''
        mkdir /build/host && cd /build/host
        for name in new-nixos-system old-nixos-system; do
          mkdir -p store/$name && touch store/$name/{init,nixos-version}
        done
        mkdir -p store/systemd elsewhere && touch store/systemd/init elsewhere/{init,nixos-version}
        entry() { printf 'menuentry "%s" --class nixos {\n  linux ($drive1)//kernels/k init=%s loglevel=4\n  initrd ($drive1)//kernels/i\n}\n' "$1" "$PWD/$2"; }
        # judge <reader> <case>: whether it writes what the case wants, or fails and leaves what was there.
        judge() {
          echo before >path
          want=before
          {
            printf 'set default=0\n'
            case $2 in
              first)
                want=$PWD/store/new-nixos-system
                entry NixOS store/new-nixos-system/init
                printf 'submenu "NixOS - All configurations" {\n'
                entry 2 store/new-nixos-system/init
                entry 1 store/old-nixos-system/init
                printf '}\n'
                ;;
              otherForm) entry NixOS store/systemd/init ;;
              elsewhere) entry NixOS elsewhere/init ;;
              none) ;;
            esac
          } >grub.cfg
          if "$1" 2>/dev/null; then [ "$2" = first ] || return 1; else [ "$2" != first ] || return 1; fi
          [ "$(cat path)" = "$want" ]
        }
        for case in first otherForm elsewhere none; do
          judge ${lib.getExe reader} "$case" || { echo "FAIL: $case"; cat path; exit 1; }
          echo "ok: $case"
        done
        ${lib.concatStrings (
          lib.mapAttrsToList (name: change: ''
            if judge ${mutant name change} ${name}; then echo "FAIL: the mutant ${name} passed its case"; exit 1; fi
            echo "ok: mutant ${name} rejected"
          '') mutants
        )}
        touch "$out"
      '';
    };
}

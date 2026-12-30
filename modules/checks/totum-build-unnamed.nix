# checks.x86_64-linux.totum-build-unnamed: neither this repository nor what
# magnetite's system consists of says where a build of totum lies. Its code is
# not public, but its builds lie in the public cache, where whoever knows a
# store path can fetch it, and what a system refers to can be read there too.
#
# In the repository it takes any store path with totum in its name. In the
# system it takes those of totum's package and of the stage's check, since the
# units have totum in their names; only parts up to 1 MiB are read, which every
# unit, script and page is.
{ self, ... }:
{
  perSystem =
    {
      pkgs,
      lib,
      system,
      ...
    }:
    lib.mkIf (system == "x86_64-linux") {
      testSizes.checks.totum-build-unnamed = {
        class = "medium";
        measured = false;
      };
      checks.totum-build-unnamed =
        pkgs.runCommand "totum-build-unnamed"
          {
            source = lib.fileset.toSource {
              root = ../..;
              fileset = ../..;
            };
            closure = pkgs.closureInfo {
              rootPaths = [ self.nixosConfigurations.magnetite.config.system.build.toplevel ];
            };
            nativeBuildInputs = [ pkgs.gawk ];
          }
          ''
            hash='[0-9a-df-np-sv-z]{32}'
            anywhere="$hash-[A-Za-z0-9_.+-]*totum"
            program="$hash-(rust_totum|stage-totum|totum-[0-9])"

            planted=${lib.concatStrings (lib.replicate 32 "a")}
            for name in rust_totum-0.0.0 stage-totum totum-0.1.0; do
              for pattern in "$anywhere" "$program"; do
                if ! grep -qE "$pattern" <<<"/nix/store/$planted-$name/bin/totum"; then
                  echo "FAILED: the search does not see $name"
                  exit 1
                fi
              done
            done
            if grep -qE "$program" <<<"/nix/store/$planted-unit-totum-main.service"; then
              echo "FAILED: the search takes a unit for the program"
              exit 1
            fi

            # Only the file, since the text would tell the path once more.
            if grep -rlE "$anywhere" "$source"; then
              echo "FAILED: these files say where a build of totum lies. Name it by its SHA-256 (pkgs/by-name/chosen-build)."
              exit 1
            fi
            # Four lines for each path: path, hash, size, and others after them.
            awk '/^\/nix\/store\// && !named { path = $0; named = 1; next }
                 named == 1 { named = 2; next }
                 named == 2 { if ($0 + 0 <= 1048576) print path; named = 3; next }
                 named == 3 { named = 4; next }
                 named == 4 { left = $0; named = left ? 5 : 0; next }
                 named == 5 { if (--left == 0) named = 0 }' "$closure/registration" >small
            [ "$(wc -l <small)" -gt 500 ] || { echo "FAILED: only $(wc -l <small) small parts were found"; exit 1; }
            # A link that leads nowhere is an error to grep, and xargs fails when any
            # of its runs finds nothing. So the names it prints count, not how it
            # ends, and a planted file has to be the only one.
            echo "/nix/store/$planted-rust_totum-0.0.0/bin/totum" >planted
            echo "$PWD/planted" >>small
            { grep -HlE "$program" "$closure/store-paths" || true
              xargs -d '\n' grep -rlsE --devices=skip "$program" <small || true; } >found
            if ! grep -qxF "$PWD/planted" found; then
              echo "FAILED: the search does not see a planted path"
              exit 1
            fi
            if grep -vxF "$PWD/planted" found; then
              echo "FAILED: magnetite's system says where a build of totum lies"
              exit 1
            fi
            touch $out
          '';
    };
}

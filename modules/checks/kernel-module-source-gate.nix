# The source gate of pyrite's two out-of-tree kernel modules fails on each kind
# of change it exists to catch: every mutant alters one entry of a module's
# record, its kernel.dev source tree, its Module.symvers or the kernel's
# applied patches and must fail naming that entry, while the module's own gate
# passes. The mutants reuse the module builds; only the comparison runs again.
{
  config,
  lib,
  ...
}:
{
  perSystem =
    { system, pkgs, ... }:
    lib.mkIf (system == "x86_64-linux") {
      testSizes.checks = {
        # nixbot: 0 runs, too few to class
        kernel-module-source-gate = {
          class = "medium";
          measured = false;
        };
      };
      checks.kernel-module-source-gate =
        let
          cfg = config.flake.nixosConfigurations.pyrite.config;
          moduleNamed =
            pname:
            lib.findFirst (
              p: (p.pname or "") == pname
            ) (throw "pyrite carries no ${pname}") cfg.boot.extraModulePackages;
          modules = map moduleNamed [
            "snd-hda-macbookpro"
            "hci-uart-macbook"
          ];
          first = attrs: builtins.head (builtins.attrNames attrs);
          zeros = lib.fixedWidthString 64 "0" "";
          mutants =
            module:
            let
              recorded = lib.importJSON module.recordedSources;
              file = first recorded.files;
              watched = first recorded.watched;
              option = first recorded.config;
              symbol = first recorded.symbols;
              export = builtins.head recorded.symbols.${symbol};
              absent = "${dirOf file}/kernel-source-gate-absent.h";
              header = lib.findFirst (
                path: lib.hasSuffix ".h" path && lib.any (p: lib.hasPrefix p path) module.devHeaders
              ) null (builtins.attrNames recorded.files);
              writeRecord =
                label: value: pkgs.writeText "${module.pname}-${label}.sources.json" (builtins.toJSON value);
              mutant =
                label: changed: expectFailure:
                module.sourceGate {
                  recorded = writeRecord label (lib.recursiveUpdate recorded changed);
                  inherit expectFailure;
                };
              # kernel.dev's copies of the recorded prefixes, with `header` changed by `edit`.
              devSource =
                label: edit:
                pkgs.runCommand "${module.pname}-${label}-dev-source" { } ''
                  source=${module.kernel.dev}/lib/modules/${module.kernel.modDirVersion}/source
                  ${lib.concatMapStrings (p: ''
                    mkdir -p "$out/${dirOf (lib.removeSuffix "/" p)}"
                    cp -r "$source/${lib.removeSuffix "/" p}" "$out/${dirOf (lib.removeSuffix "/" p)}/"
                  '') module.devHeaders}
                  chmod -R u+w "$out"
                  ${edit} "$out/${header}"
                '';
            in
            [
              (mutant "file-hash" { files.${file} = zeros; } "file ${file}: recorded")
              (mutant "file-absent" { files.${absent} = zeros; } "file ${absent}: recorded, now absent")
              (mutant "watched" { watched.${watched} = zeros; } "watched file ${watched}: recorded")
              (mutant "config" {
                config.${option} = if recorded.config.${option} == "y" then "n" else "y";
              } "config ${option}: recorded")
              (mutant "symbol-namespace" {
                symbols.${symbol} = [
                  export
                  "MUTANT"
                ];
              } "symbol ${symbol}: recorded")
              (mutant "symbol-export" {
                symbols.${symbol} = [
                  (if export == "EXPORT_SYMBOL" then "EXPORT_SYMBOL_GPL" else "EXPORT_SYMBOL")
                  (lib.last recorded.symbols.${symbol})
                ];
              } "symbol ${symbol}: recorded")
              (module.sourceGate {
                recorded = writeRecord "unrecorded" (recorded // { files = removeAttrs recorded.files [ file ]; });
                expectFailure = "file ${file}: \"${recorded.files.${file}}\", not recorded";
              })
              (module.sourceGate {
                symvers = pkgs.runCommand "${module.pname}-unexported.symvers" { } ''
                  awk -F '\t' '$2 != "${symbol}"' \
                    ${module.kernel.dev}/lib/modules/${module.kernel.modDirVersion}/build/Module.symvers > "$out"
                '';
                expectFailure = "symbol ${symbol}: imported, but the kernel does not export it";
              })
              (
                let
                  compiled = lib.findFirst (lib.hasSuffix ".c") null (builtins.attrNames recorded.files);
                in
                module.sourceGate {
                  kernelPatches = module.kernel.patches ++ [
                    (pkgs.writeText "kernel-source-gate-stub.patch" ''
                      --- a/${compiled}
                      +++ b/${compiled}
                    '')
                  ];
                  expectFailure = "kernel-source-gate-stub.patch touches ${compiled}";
                }
              )
            ]
            ++ lib.optionals (header != null) [
              (module.sourceGate {
                devSource = devSource "diverged" "echo >>";
                expectFailure = "${header} differs between kernel.src and kernel.dev's source tree";
              })
              (module.sourceGate {
                devSource = devSource "missing" "rm";
                expectFailure = "${header} is missing from kernel.dev's source tree";
              })
            ];
        in
        pkgs.runCommand "kernel-module-source-gate"
          {
            gates = map (m: m.gate) modules ++ lib.concatMap mutants modules;
            # What `nix run .#record-kernel-module-sources` copies into
            # pkgs/kernel-modules.
            passthru.manifests = lib.listToAttrs (map (m: lib.nameValuePair m.pname m.sourceManifest) modules);
          }
          ''
            printf '%s\n' $gates > "$out"
          '';
    };
}

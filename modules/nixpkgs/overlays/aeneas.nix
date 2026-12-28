# aeneas + the rust charon frontend, as top-level packages.
#
# These install the upstream AeneasVerif/aeneas PREBUILT release bundle rather than
# building charon/aeneas from source. The per-platform `aeneas-*.tar.gz` release asset
# is a self-contained bundle carrying `aeneas`, `charon`, `charon-driver`,
# `backends/{coq,fstar,hol4,lean}`, a `rust-toolchain` marker, and (on macOS) `libs/`.
# The Lean backend is not installed here: the generated Lean needs the version in
# the bundle's `backends/lean/lean-toolchain`, which a consuming project pins in its
# own `lean-toolchain`.
#
# Version bump procedure (all four values live where noted):
#   1. `tag` below:             the release tag (github:AeneasVerif/aeneas releases).
#   2. `assets.<system>.hash`:  the three per-platform tarball sha256 (hex); a wrong
#                               value fails the fetch loudly. Confirm via
#                               `gh release view <tag> -R AeneasVerif/aeneas --json assets`.
#   3. ./rust-toolchain:        the committed nightly-channel marker beside this file
#                               (must equal the channel in the bundle's own `rust-toolchain`);
#                               its `channel` seeds the slim host toolchain whose
#                               librustc_driver must match charon-driver byte-for-byte.
# On a bump also re-verify the darwin re-signing/rpath wiring still applies (upstream
# could change how charon-driver is linked).
#
# Runtime wiring reused verbatim from the prior source-build overlay:
#   - `charon` (frontend) links libiconv only but panics demanding rustup unless
#     CHARON_TOOLCHAIN_IS_IN_PATH=1 and a complete matching nightly toolchain
#     (rustc + cargo + miri) are on PATH; the wrapper supplies both. CHARON_MIRI_SYSROOTS=""
#     makes charon-driver do a runtime `cargo miri setup` (driver.rs treats empty as
#     "no baked sysroot") rather than expecting a baked one.
#   - On darwin the bundle's `charon-driver` names librustc_driver-<hash>.dylib and
#     libLLVM.dylib by bare leaf name with no LC_RPATH, so dyld cannot find them; they
#     are re-pointed at the slim toolchain's lib/ by absolute path. install_name_tool
#     voids the ad-hoc signature, which arm64 dyld enforces, hence the re-sign. On linux
#     autoPatchelfHook resolves them from the toolchain.
#
# The slim toolchain is host-only: charon-driver only links the host librustc_driver and
# the runtime `cargo miri setup` only needs the host target. A host-only nightly is
# therefore byte-identical for what gets linked, and it drops the ~9 GiB of cross-target
# std/rustc-dev the bundle's own 8-target marker would otherwise pull. The channel is read
# from the committed ./rust-toolchain marker (the source-build overlay read charon's own
# rust-toolchain file, which disappears with the removed aeneas flake input).
{ inputs, ... }:
{
  nixpkgsOverlaysByName.aeneas = [
    (
      final: prev:
      let
        lib = prev.lib;

        # renovate: datasource=github-releases depName=AeneasVerif/aeneas versioning=regex:^nightly-(?<major>\d+)\.(?<minor>\d+)\.(?<patch>\d+)-[0-9a-f]+$
        tag = "nightly-2026.12.22-6aaefc2";
        assets = {
          aarch64-darwin = {
            name = "aeneas-macos-aarch64.tar.gz";
            hash = "51798f32c5e2db773696590a8d83199102883920b433c994b3c961bde4a36acb";
          };
          x86_64-linux = {
            name = "aeneas-linux-x86_64.tar.gz";
            hash = "58f3b7b8790c33d6bfdf85d30c553b1d1bb53d727aa136b5205d3222369526ba";
          };
          aarch64-linux = {
            name = "aeneas-linux-aarch64.tar.gz";
            hash = "8323b69c2352847f87c0b786fae2550bbb225e95a1ce6299cf451f09f4d08fdd";
          };
        };

        inherit (prev.stdenv.hostPlatform) system;
        isDarwin = prev.stdenv.hostPlatform.isDarwin;
        asset = assets.${system} or (throw "aeneas: unsupported system ${system}");

        fetchAsset =
          a:
          prev.fetchurl {
            url = "https://github.com/AeneasVerif/aeneas/releases/download/${tag}/${a.name}";
            sha256 = a.hash;
          };
        bundle = fetchAsset asset;

        # Host-only slim nightly whose librustc_driver matches charon-driver byte-for-byte;
        # channel sourced from the committed marker beside this file.
        rustChannel = (builtins.fromTOML (builtins.readFile ./rust-toolchain)).toolchain.channel;
        rustDate = lib.removePrefix "nightly-" rustChannel;
        rustPkgs = prev.appendOverlays [ (import inputs.rust-overlay) ];
        slimRustToolchain = rustPkgs.rust-bin.nightly.${rustDate}.minimal.override {
          extensions = [
            "rustc-dev"
            "llvm-tools-preview"
            "rust-src"
            "miri"
          ];
          targets = [ prev.stdenv.hostPlatform.rust.rustcTarget ];
        };

        commonAttrs = {
          version = tag;
          src = bundle;
          sourceRoot = ".";
          dontConfigure = true;
          dontBuild = true;
        };

        aeneasPkg = prev.stdenv.mkDerivation (
          commonAttrs
          // {
            pname = "aeneas";
            installPhase = ''
              runHook preInstall
              mkdir -p $out/bin
              cp aeneas $out/bin/aeneas
              # macOS aeneas resolves libgmp via @executable_path/libs; keep libs/ beside
              # the binary. linux aeneas is static-musl and ships no libs/.
              if [ -d libs ]; then
                cp -r libs $out/bin/libs
              fi
              runHook postInstall
            '';
          }
        );

        charonPkg = prev.stdenv.mkDerivation (
          commonAttrs
          // {
            pname = "charon";

            nativeBuildInputs = [
              prev.makeWrapper
            ]
            ++ lib.optionals isDarwin [
              prev.bintools
              prev.darwin.sigtool
            ]
            ++ lib.optionals prev.stdenv.hostPlatform.isLinux [ prev.autoPatchelfHook ];

            buildInputs = lib.optionals prev.stdenv.hostPlatform.isLinux [
              slimRustToolchain
              prev.stdenv.cc.cc.lib
              prev.zlib
            ];

            installPhase = ''
              runHook preInstall
              mkdir -p $out/bin
              cp charon charon-driver $out/bin/
              chmod u+w $out/bin/charon $out/bin/charon-driver
            ''
            + lib.optionalString isDarwin ''
              for bin in charon charon-driver; do
                for dep in $(otool -L "$out/bin/$bin" | awk 'NR>1{print $1}'); do
                  case "$dep" in
                    /usr/lib/* | /System/*) ;;
                    */*)
                      echo "charon: unexpected library reference $dep in $bin" >&2
                      exit 1
                      ;;
                    *)
                      if [ ! -e "${slimRustToolchain}/lib/$dep" ]; then
                        echo "charon: $bin needs $dep, absent from ${slimRustToolchain}/lib" >&2
                        exit 1
                      fi
                      install_name_tool -change "$dep" "${slimRustToolchain}/lib/$dep" "$out/bin/$bin"
                      ;;
                  esac
                done
                codesign -f -s - "$out/bin/$bin"
              done
            ''
            + ''
              wrapProgram $out/bin/charon \
                --set CHARON_TOOLCHAIN_IS_IN_PATH 1 \
                --set CHARON_MIRI_SYSROOTS "" \
                --prefix LD_LIBRARY_PATH : "${lib.makeLibraryPath [ slimRustToolchain ]}" \
                --prefix PATH : "${lib.makeBinPath [ slimRustToolchain ]}"
              runHook postInstall
            '';

            # charon-driver's librustc_driver is resolved from the slim toolchain.
            runtimeDependencies = lib.optionals prev.stdenv.hostPlatform.isLinux [ slimRustToolchain ];

            # Consumed by modules/checks/aeneas-toolchain.nix, which asserts the
            # marker channel equals the channel inside every platform's bundle.
            # Exposed here so the check reads the values this overlay actually
            # uses rather than re-deriving them from the same sources. The
            # bundles are fixed-output downloads, so one builder can fetch all.
            passthru = {
              inherit rustChannel;
              bundles = lib.mapAttrs (_: fetchAsset) assets;
            };

            meta = {
              description = "Charon frontend (prebuilt) for the Aeneas verification toolchain";
              platforms = builtins.attrNames assets;
            };
          }
        );
      in
      {
        charon = charonPkg;

        aeneas =
          if isDarwin then
            # Co-locate charon for the stibnite consumer (which installs both, with charon
            # at hiPrio to win this collision), matching the prior overlay's structure.
            aeneasPkg.overrideAttrs (old: {
              installPhase = old.installPhase + ''
                ln -s ${charonPkg}/bin/charon $out/bin/charon
              '';
            })
          else
            aeneasPkg;
      }
    )
  ];
}

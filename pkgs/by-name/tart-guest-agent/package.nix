# tart-guest-agent: the agent `tart exec` talks to inside a macOS guest, built
# from source at the revision flake.lib.darwinVmTestBase records, for the
# darwin clone tests' base. The bake installs it as a root LaunchDaemon
# running `--run-rpc`, which opens only its virtio-socket listener; on macOS
# it stops its parent unless it finds Tart's version device. Only
# aarch64-darwin, where the base is baked, is packaged; elsewhere this file
# yields null, so the package and its package-* check are absent.
#
# The bake copies the binary alone into a guest that has no Nix store yet,
# so the output must refer to no other store path. nixpkgs' Go patches its
# standard library with the tzdata, mailcap and iana-etc of the package set
# Go was called from, which embeds their paths. postInstall removes them,
# taking the same three from this package set, and allowedReferences fails
# the build if any reference remains. The removed paths exist nowhere in
# the guest. Zoneinfo and mime types fall back to the system's files
# (/usr/share/zoneinfo, the system mime.types lists). The iana-etc paths
# replace rather than precede /etc/services and /etc/protocols, so service
# and protocol names fall back to Go's built-in tables. The agent
# consults none of these: it listens on AF_VSOCK by port number, its
# ResolveIP only enumerates interface addresses, and it makes no time zone,
# mime or named-port lookup outside its tests.
# passthru.tests.closure asserts the closure is the agent alone and that it
# still runs.
{
  lib,
  stdenv,
  inputs,
  buildGoModule,
  fetchFromGitHub,
  removeReferencesTo,
  runCommand,
  writeClosure,
  tzdata,
  mailcap,
  iana-etc,
}:
let
  rev = inputs.self.lib.darwinVmTestBase.agentRevision;
in
if stdenv.hostPlatform.system != "aarch64-darwin" then
  null
else
  buildGoModule (finalAttrs: {
    pname = "tart-guest-agent";
    version = "0.15.0-unstable-2026-09-23";

    src = fetchFromGitHub {
      owner = "openai";
      repo = "tart-guest-agent";
      inherit rev;
      hash = "sha256-NcAYKZV7ZE8xuk2McrwwnYB4Bhabd8FZK8Mzqaxxe/o=";
    };

    vendorHash = "sha256-czFoocJkvcNndyhxv7sl13WFUHkk/M/l4IssCrzWGdU=";

    subPackages = [ "cmd" ];

    ldflags = [
      "-s"
      "-w"
      "-X github.com/cirruslabs/tart-guest-agent/internal/version.Version=0.15.0"
      "-X github.com/cirruslabs/tart-guest-agent/internal/version.Commit=${lib.substring 0 7 rev}"
    ];

    nativeBuildInputs = [ removeReferencesTo ];

    postInstall = ''
      mv $out/bin/cmd $out/bin/tart-guest-agent
      remove-references-to -t ${tzdata} -t ${mailcap} -t ${iana-etc} \
        $out/bin/tart-guest-agent
    '';

    allowedReferences = [ ];

    doInstallCheck = true;
    installCheckPhase = ''
      runHook preInstallCheck
      $out/bin/tart-guest-agent --help | grep -q -- --run-rpc
      runHook postInstallCheck
    '';

    passthru.tests.closure =
      runCommand "tart-guest-agent-closure"
        {
          agent = finalAttrs.finalPackage;
          closure = writeClosure [ finalAttrs.finalPackage ];
        }
        ''
          if [ "$(cat "$closure")" != "$agent" ]; then
            echo "the agent's closure is more than the agent:" >&2
            cat "$closure" >&2
            exit 1
          fi
          "$agent/bin/tart-guest-agent" --help | grep -q -- --run-rpc
          touch $out
        '';

    meta = {
      description = "Guest agent serving tart exec in a macOS virtual machine";
      homepage = "https://github.com/openai/tart-guest-agent";
      license = lib.licenses.fsl11Asl20;
      sourceProvenance = with lib.sourceTypes; [ fromSource ];
      mainProgram = "tart-guest-agent";
      platforms = [ "aarch64-darwin" ];
    };
  })

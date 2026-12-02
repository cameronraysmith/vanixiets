# tart-guest-agent: the agent `tart exec` talks to inside a macOS guest, built
# from source at the revision flake.lib.darwinVmTestBase records, for the
# darwin clone tests' base. The bake installs it as a root LaunchDaemon
# running `--run-rpc`, which opens only its virtio-socket listener; on macOS
# it stops its parent unless it finds Tart's version device. Only
# aarch64-darwin, where the base is baked, is packaged; elsewhere this file
# yields null, so the package and its package-* check are absent.
{
  lib,
  stdenv,
  inputs,
  buildGoModule,
  fetchFromGitHub,
}:
let
  rev = inputs.self.lib.darwinVmTestBase.agentRevision;
in
if stdenv.hostPlatform.system != "aarch64-darwin" then
  null
else
  buildGoModule {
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

    postInstall = ''
      mv $out/bin/cmd $out/bin/tart-guest-agent
    '';

    doInstallCheck = true;
    installCheckPhase = ''
      runHook preInstallCheck
      $out/bin/tart-guest-agent --help | grep -q -- --run-rpc
      runHook postInstallCheck
    '';

    meta = {
      description = "Guest agent serving tart exec in a macOS virtual machine";
      homepage = "https://github.com/openai/tart-guest-agent";
      license = lib.licenses.fsl11Asl20;
      sourceProvenance = with lib.sourceTypes; [ fromSource ];
      mainProgram = "tart-guest-agent";
      platforms = [ "aarch64-darwin" ];
    };
  }

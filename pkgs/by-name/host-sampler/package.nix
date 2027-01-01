# host-sampler: one-second samples of a host sent over UDP to a receiver on
# another host, which records them with echo replies, stalls, silences and
# boots. It reads Linux's /proc and /sys and serves systemd units, so this
# file yields null off Linux, leaving no package or package-* check there.
{
  lib,
  stdenv,
  writers,
}:
if stdenv.hostPlatform.isLinux then
  (writers.writePython3Bin "host-sampler" {
    flakeIgnore = [ "E501" ];
  } (builtins.readFile ./host_sampler.py)).overrideAttrs
    {
      meta = {
        description = "Send one sample a second of a host to a receiver that records it off the host";
        license = lib.licenses.asl20;
        mainProgram = "host-sampler";
        platforms = lib.platforms.linux;
      };
    }
else
  null

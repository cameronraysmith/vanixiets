# A Sparkle auto-install (SUAutomaticallyUpdate) replaces an app's bundle
# mid-session and forces a full Gatekeeper re-assessment, which can compound
# a lockup of another app such as Logi Options+; update checks stay on, only
# unattended installation is off.
#
# VoiceInk's other settings are in ./voiceink-settings.json, imported by hand
# (VoiceInk → Settings → Import); its export omits the recording sounds.
{
  flake.modules.homeManager.mac-defaults =
    { lib, ... }:
    {
      targets.darwin.defaults = {
        "net.imput.helium".SUAutomaticallyUpdate = lib.mkDefault false;
        "com.openai.codex".SUAutomaticallyUpdate = lib.mkDefault false;
        "com.steipete.codexbar".SUAutomaticallyUpdate = lib.mkDefault false;
        "com.prakashjoshipax.VoiceInk" = lib.mapAttrs (_: lib.mkDefault) {
          SUAutomaticallyUpdate = false;
          selectedStartSoundSelection = "none";
          selectedStopSoundSelection = "none";
        };
      };
    };
}

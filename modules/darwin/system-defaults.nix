# The Mac's system-wide settings, written as root for whoever logs in: the
# login window, macOS update installation and the startup chime. Every
# per-account preference is each person's own, in home/mac-defaults.
{
  flake.modules.darwin.base-system-defaults = {
    system.defaults = {
      loginwindow = {
        autoLoginUser = null;
        DisableConsoleAccess = false;
        GuestEnabled = false;
        LoginwindowText = null;
        PowerOffDisabledWhileLoggedIn = false;
        RestartDisabled = false;
        RestartDisabledWhileLoggedIn = false;
        SHOWFULLNAME = false;
        ShutDownDisabled = false;
        ShutDownDisabledWhileLoggedIn = false;
        SleepDisabled = false;
      };
      SoftwareUpdate.AutomaticallyInstallMacOSUpdates = false;
    };
    system.startup.chime = false;
  };
}

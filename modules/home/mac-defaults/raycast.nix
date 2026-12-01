# Raycast reads these keys at its first launch in an account and keeps its
# settings in its own database afterwards, so they set a new account's
# starting point and a person's later changes in Raycast stay theirs.
# SkipInitialSetup and ReplaceDefaultLauncher skip the walkthrough and move
# the launcher to ⌘Space, taking it from Spotlight, once per account.
# Hotkeys beyond the launcher, extensions, snippets and quicklinks are not
# declarable (see modules/home/README.md).
{
  flake.modules.homeManager.mac-defaults =
    { lib, ... }:
    {
      targets.darwin.defaults."com.raycast.macos" = lib.mapAttrs (_: lib.mkDefault) {
        SkipInitialSetup = true;
        ReplaceDefaultLauncher = true;
        popToRootTimeout = 90;
        raycastShouldFollowSystemAppearance = true;
        raycastPreferredWindowMode = "default";
        navigationCommandStyleIdentifierKey = "macos";
        showFavoritesInCompactMode = true;
        quicklinks_enableAutoFillLink = false;
        quicklinks_enableQuickSearch = false;
        fileSearch_fileSearchScope = "kMDQueryScopeComputer";
        mainWindowCaptureCopyToClipboard = true;
        mainWindowCaptureOpenQuickAccessOverlay = false;
        mainWindowCaptureShowInFinder = false;
        useHyperKeyIcon = false;
        raycastAlternativeEscape = false;
        raycastWindowEscapeKeyBehavior = 0;
        raycastWindowPresentationMode = 0;
        keepWindowVisibleOnResignKey = false;
        raycast_ShowWindowsImmediately = false;
        raycast_NotesHideWhileScreenSharing = false;
        raycast_WindowCacheMode_v2 = "auto";
        showGettingStartedLink = false;
        faviconProvider = "legacy";
      };
    };
}

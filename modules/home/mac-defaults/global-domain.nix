# The global domain. home-manager types AppleMetricUnits as a bool, and the
# store holds the integer 0, so that key is written under "-g", the same
# store under another name.
{
  flake.modules.homeManager.mac-defaults =
    { lib, ... }:
    {
      targets.darwin.defaults = {
        NSGlobalDomain = lib.mapAttrs (_: lib.mkDefault) {
          _HIHideMenuBar = true;
          "com.apple.keyboard.fnState" = false;
          "com.apple.mouse.tapBehavior" = 1;
          "com.apple.sound.beep.feedback" = 0;
          "com.apple.sound.beep.volume" = 0.0;
          "com.apple.springing.delay" = 1.0;
          "com.apple.swipescrolldirection" = false;
          "com.apple.trackpad.enableSecondaryClick" = true;
          "com.apple.trackpad.forceClick" = false;
          AppleEnableMouseSwipeNavigateWithScrolls = true;
          AppleEnableSwipeNavigateWithScrolls = true;
          AppleICUForce24HourTime = false;
          AppleInterfaceStyle = "Dark";
          AppleInterfaceStyleSwitchesAutomatically = false;
          AppleMeasurementUnits = "Inches";
          ApplePressAndHoldEnabled = false;
          AppleScrollerPagingBehavior = true;
          AppleShowAllExtensions = true;
          AppleShowAllFiles = false;
          AppleShowScrollBars = "WhenScrolling";
          AppleSpacesSwitchOnActivate = true;
          AppleTemperatureUnit = "Fahrenheit";
          AppleWindowTabbingMode = "always";
          InitialKeyRepeat = 15; # slider values: 120, 94, 68, 35, 25, 15
          KeyRepeat = 2; # slider values: 120, 90, 60, 30, 12, 6, 2
          NSAutomaticCapitalizationEnabled = false;
          NSAutomaticDashSubstitutionEnabled = false;
          NSAutomaticPeriodSubstitutionEnabled = false;
          NSAutomaticQuoteSubstitutionEnabled = false;
          NSAutomaticSpellingCorrectionEnabled = false;
          NSAutomaticWindowAnimationsEnabled = true;
          NSCloseAlwaysConfirmsChanges = false;
          NSDocumentSaveNewDocumentsToCloud = false;
          NSNavPanelExpandedStateForSaveMode = true;
          NSNavPanelExpandedStateForSaveMode2 = true;
          NSScrollAnimationEnabled = true;
          NSTableViewDefaultSizeMode = 2;
          NSTextShowsControlCharacters = false;
          NSUseAnimatedFocusRing = true;
          NSWindowResizeTime = 2.0e-2;
          PMPrintingExpandedStateForPrint = true;
          PMPrintingExpandedStateForPrint2 = true;
        };
        "-g".AppleMetricUnits = lib.mkDefault 0;
      };
    };
}

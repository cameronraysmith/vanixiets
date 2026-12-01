{
  flake.users.crs58.zenBrowser = {
    extensions = {
      "{a4c4eda4-fb84-4a84-b4a1-f7c1cbf2a1ad}" = "refined-github-";
      "{aecec67f-0d10-4fa7-b7c7-609a2db280cf}" = "violentmonkey";
      "d1b33d6a57c463f0daef4abfb625edddd1c2d5d9@mergify.com" = "mergify";
      "{f8793186-e9da-4332-aa1e-dc3d9f7bb04c}" = "hackertab-dev";
      "extension@bitly.com" = "bitly-shorten";
    };

    settings = {
      "browser.urlbar.maxRichResults" = 100;
      "zen.urlbar.behavior" = "float";
      "browser.urlbar.trimURLs" = false;

      "zen.view.compact.enable-at-startup" = false;
      "zen.theme.accent-color" = "#a0d490";
      "zen.view.window.scheme" = 0;
      "browser.theme.toolbar-theme" = 0;
      "layout.css.prefers-color-scheme.content-override" = 0;
      "font.name.serif.x-western" = "Latin Modern Sans";
      "zen.glance.enabled" = false;
      "zen.glance.activation-method" = "none";
      "zen.view.show-newtab-button-top" = false;
      "zen.tabs.show-newtab-vertical" = false;
      "zen.tabs.vertical.right-side" = true;
      "zen.workspaces.continue-where-left-off" = true;
      "zen.workspaces.separate-essentials" = false;
      "zen.workspaces.show-workspace-indicator" = false;
      "zen.workspaces.indicator-name-center" = false;
      "zen.pinned-tab-manager.restore-pinned-tabs-to-pinned-url" = true;
      "zen.swipe.is-fast-swipe" = false;
      "browser.tabs.hoverPreview.enabled" = true;
      "browser.tabs.warnOnClose" = true;
      "browser.ctrlTab.sortByRecentlyUsed" = true;
      "browser.link.open_newwindow.override.external" = 7;
      "findbar.highlightAll" = true;
      "media.videocontrols.picture-in-picture.enable-when-switching-tabs.enabled" = true;
      "browser.download.useDownloadDir" = false;
      "browser.aboutConfig.showWarning" = false;
      "browser.ml.enable" = true;
      "devtools.chrome.enabled" = true;
      "devtools.debugger.remote-enabled" = true;

      # Save to PDF: no headers, footers or backgrounds, at 93 %.
      "print.printer_Mozilla_Save_to_PDF.print_bgcolor" = false;
      "print.printer_Mozilla_Save_to_PDF.print_bgimages" = false;
      "print.printer_Mozilla_Save_to_PDF.print_headerleft" = "";
      "print.printer_Mozilla_Save_to_PDF.print_headercenter" = "";
      "print.printer_Mozilla_Save_to_PDF.print_headerright" = "";
      "print.printer_Mozilla_Save_to_PDF.print_footerleft" = "";
      "print.printer_Mozilla_Save_to_PDF.print_footercenter" = "";
      "print.printer_Mozilla_Save_to_PDF.print_footerright" = "";
      "print.printer_Mozilla_Save_to_PDF.print_scaling" = "0.93";
      "print.printer_Mozilla_Save_to_PDF.print_shrink_to_fit" = false;
    };

    search = {
      default = "google";
      aliases = {
        google = "g";
        ddg = "d";
        wikipedia = "wp";
      };
      hidden = [ "ebay" ];
      engines = {
        youtube = {
          name = "YouTube";
          url = "https://www.youtube.com/results?search_query={searchTerms}";
          alias = "yt";
        };
        wiktionary = {
          name = "wiktionary";
          url = "https://en.wiktionary.org/w/index.php?search={searchTerms}&title=Special%3ASearch&ns0=1";
          alias = "wt";
        };
        github = {
          name = "github";
          url = "https://github.com/search?q={searchTerms}";
          alias = "gh";
        };
        google-maps = {
          name = "google maps";
          url = "https://www.google.com/maps/search/{searchTerms}";
          alias = "gm";
        };
        npm = {
          name = "npm node packages";
          url = "https://www.npmjs.com/search?q={searchTerms}";
          alias = "npm";
        };
        google-scholar = {
          name = "google scholar";
          url = "https://scholar.google.com/scholar?&q={searchTerms}";
          alias = "gs";
        };
        amazon = {
          name = "amazon";
          url = "https://www.amazon.com/s?k={searchTerms}";
          alias = "aa";
        };
      };
    };

    keyboardShortcuts = [
      {
        id = "key_savePage";
        key = "S";
        modifiers = [ "accel" ];
      }
      {
        id = "key_openAddons";
        key = "A";
        modifiers = [
          "accel"
          "shift"
        ];
      }
      # meta, not accel: accel with control collapses to Ctrl on Linux and
      # shadows Copy and Save, while meta stays the physical Cmd key.
      {
        id = "zen-compact-mode-toggle";
        key = "C";
        modifiers = [
          "meta"
          "control"
        ];
      }
      {
        id = "zen-compact-mode-show-sidebar";
        key = "S";
        modifiers = [
          "meta"
          "control"
        ];
      }
      {
        id = "zen-workspace-forward";
        key = "E";
        modifiers = [
          "accel"
          "alt"
        ];
      }
      {
        id = "zen-workspace-backward";
        key = "Q";
        modifiers = [
          "accel"
          "alt"
        ];
      }
      {
        id = "zen-split-view-unsplit";
        key = "X";
        modifiers = [
          "accel"
          "alt"
        ];
      }
      {
        id = "zen-toggle-sidebar";
        key = "B";
        modifiers = [ "alt" ];
      }
    ]
    ++ map (n: {
      id = "zen-workspace-switch-${toString n}";
      disabled = true;
    }) (builtins.genList (n: n + 1) 10);

    userChrome = ''
      #urlbar[open][zen-floating-urlbar="true"] {
        top: 1vh !important;
      }

      #urlbar-results {
        max-height: 1000px !important;
      }
    '';
  };
}

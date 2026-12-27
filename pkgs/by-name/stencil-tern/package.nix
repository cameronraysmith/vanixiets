# Tern, Stencil's terminal multiplexer, from Stencil's own Linux build.
# Named stencil-tern because nixpkgs' tern is an unrelated tool. The download
# address names a build id as well as the version, so pin.json holds the id
# and the archive's sha256 as two values realize-pin reads from Stencil's
# record of that version. Null on every other system: the Macs run Tern.app,
# which updates itself. A copy in the read-only store cannot.
{
  lib,
  stdenv,
  fetchurl,
  makeWrapper,
  patchelf,
  glib,
  glib-networking,
  gsettings-desktop-schemas,
  gst_all_1,
  gtk3,
  libglvnd,
  libpulseaudio,
  libwpe,
  libwpe-fdo,
  libxcb,
  libxkbcommon,
  perf,
  pipewire,
  vulkan-loader,
  wayland,
  webkitgtk_4_1,
  zenity,
}:
let
  inherit
    ((import ../../../modules/lib/_pins.nix { inherit lib; }).load ./pin.json {
      name = "stencil-tern";
    })
    pin
    pinPlan
    ;
  inherit (pin) version;
  build = pin.artifacts.build.fileValue.value;

  # The name under which a Tern window runs, and that of the program's icon.
  appId = "so.stencil.tern";

  runtimeLibraryPath = lib.makeLibraryPath [
    stdenv.cc.cc.lib
    vulkan-loader
    libglvnd
    wayland
    libxkbcommon
    libxcb
    glib
    gtk3
    webkitgtk_4_1
    libwpe
    libwpe-fdo
    pipewire
    libpulseaudio
  ];

  # zenity: file and confirmation dialogs; glib.bin: gsettings for the desktop
  # clock setting; perf: the `perf since` marks.
  runtimePrograms = [
    zenity
    glib.bin
    perf
  ];
in
if stdenv.hostPlatform.system != "x86_64-linux" then
  null
else
  stdenv.mkDerivation {
    pname = "stencil-tern";
    inherit version;

    src = fetchurl {
      url = "https://build.stencil.so/d/tern/${build}/Tern-${version}-linux-x86_64.tar.gz";
      sha256 = pin.artifacts.sha256.fileValue.value;
    };

    sourceRoot = "tern";

    nativeBuildInputs = [
      makeWrapper
      patchelf
    ];

    dontConfigure = true;
    dontBuild = true;
    # Fixup's patchelf shrink would drop the rpath entries set below, which no
    # DT_NEEDED entry names.
    dontPatchELF = true;

    installPhase = ''
      runHook preInstall
      install -Dm755 tern "$out/libexec/tern/tern"
      patchelf \
        --set-interpreter "$(cat ${stdenv.cc}/nix-support/dynamic-linker)" \
        --set-rpath ${runtimeLibraryPath} \
        "$out/libexec/tern/tern"
      # WebKitGTK reaches TLS through glib-networking's GIO module and media
      # through gstreamer, and Tern reads the GNOME interface schema itself.
      makeWrapper "$out/libexec/tern/tern" "$out/bin/tern" \
        --prefix PATH : ${lib.makeBinPath runtimePrograms} \
        --prefix GIO_EXTRA_MODULES : ${glib-networking}/lib/gio/modules \
        --prefix XDG_DATA_DIRS : ${gsettings-desktop-schemas}/share/gsettings-schemas/${gsettings-desktop-schemas.name} \
        --prefix GST_PLUGIN_SYSTEM_PATH_1_0 : ${lib.getLib gst_all_1.gst-plugins-base}/lib/gstreamer-1.0

      # Started from the store, Tern writes no icon and leaves that to the
      # package. The archive holds the icon only inside the program, which
      # writes it out on `register`, with a desktop entry that says the names.
      env -i PATH="$PATH" HOME="$TMPDIR/home" XDG_DATA_HOME="$TMPDIR/data" \
        "$out/libexec/tern/tern" register >/dev/null
      for line in Icon=${appId} StartupWMClass=${appId}; do
        grep -qxF "$line" "$TMPDIR/data/applications/${appId}.desktop" || {
          echo "Tern's own desktop entry has no line $line any more; appId is wrong" >&2
          exit 1
        }
      done
      mkdir -p "$out/share"
      cp -r "$TMPDIR/data/icons" "$out/share/icons"
      runHook postInstall
    '';

    passthru = { inherit appId pin pinPlan; };

    meta = {
      description = "Multiplexing terminal with remote sessions";
      homepage = "https://github.com/stencil-hq/tern";
      license = lib.licenses.mit;
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
      platforms = [ "x86_64-linux" ];
      mainProgram = "tern";
    };
  }

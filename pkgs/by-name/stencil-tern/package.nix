# Tern, Stencil's closed-beta terminal, from an archive added to the store by
# hand: version and hashes only, never a download address or build id. It is
# excluded from the per-package checks and held out of every package list
# (lib/tern.nix), because a closure holding it would reach the public cache.
# Named stencil-tern because nixpkgs' tern is an unrelated tool. Only Linux is
# built; the Macs run the self-updating Tern.app, and passthru.archives keeps
# the macOS archive's hash as data. Null on every other system. A Linux copy
# lives in the read-only store and cannot update itself, so each Stencil
# release is a version bump here and a tern-install run on each Linux host.
{
  lib,
  stdenv,
  requireFile,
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
  version = "0.9.53";

  archives = {
    x86_64-linux = {
      name = "Tern-${version}-linux-x86_64.tar.gz";
      hash = "sha256-iLKeXxsBcy1SotTjKrf4/fREqhFShepuzXWLNtCo1vM=";
    };
    aarch64-darwin = {
      name = "Tern-${version}-macos-arm64.zip";
      hash = "sha256-0+h9E6/Zsej4mfME0A8st0v26wnZzqahw52kGUvL2Yk=";
    };
  };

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

    src = requireFile {
      inherit (archives.x86_64-linux) name hash;
      message = ''
        Tern ${version} is a closed-beta build with no public download.
        Download ${archives.x86_64-linux.name} into ~/Downloads/installers/tern/
        while signed in to Stencil, then install it on a host, which adds it to
        that host's store:

          just host tern-install <host> ~/Downloads/installers/tern/${archives.x86_64-linux.name}
      '';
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
      runHook postInstall
    '';

    passthru = { inherit archives; };

    meta = {
      description = "Multiplexing terminal with remote sessions (Stencil closed beta)";
      homepage = "https://stencil.so/tern";
      license = lib.licenses.unfree;
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
      platforms = [ "x86_64-linux" ];
      mainProgram = "tern";
    };
  }

# reclaim-recorder: record what the kernel does while memory is reclaimed. Its
# kernel part is a BPF program that finds the fields it reads on the running
# kernel, so the package depends on no kernel. This file yields null off Linux.
{
  lib,
  stdenv,
  bpftools,
  elfutils,
  libbpf,
  linuxHeaders,
  llvmPackages,
  zlib,
}:
if stdenv.hostPlatform.isLinux then
  stdenv.mkDerivation {
    name = "reclaim-recorder";
    src = ./src;
    nativeBuildInputs = [
      bpftools
      llvmPackages.clang-unwrapped
    ];
    buildInputs = [
      elfutils
      libbpf
      zlib
    ];
    buildPhase = ''
      runHook preBuild
      clang -target bpf -D__TARGET_ARCH_${
        if stdenv.hostPlatform.isx86_64 then "x86" else "arm64"
      } -g -O2 -Wall -Werror -I. \
        -I${lib.getDev libbpf}/include -I${linuxHeaders}/include \
        -c reclaim-recorder.bpf.c -o reclaim-recorder.bpf.o
      bpftool gen skeleton reclaim-recorder.bpf.o name reclaim_recorder_bpf > reclaim-recorder.skel.h
      $CC -O2 -Wall -Werror -o reclaim-recorder reclaim-recorder.c -lbpf -lelf -lz
      runHook postBuild
    '';
    installPhase = ''
      runHook preInstall
      install -D reclaim-recorder $out/bin/reclaim-recorder
      runHook postInstall
    '';
    meta = {
      description = "Record what the kernel does while memory is reclaimed";
      license = lib.licenses.gpl2Only;
      mainProgram = "reclaim-recorder";
      platforms = lib.platforms.linux;
    };
  }
else
  null

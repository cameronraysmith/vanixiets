# xsra - SRA sequence extraction tool
#
# Performant CLI to extract sequences from NCBI SRA archives
# with support for FASTA, FASTQ, and BINSEQ output formats.
# Depends on ncbi-vdb-sys which builds a vendored C library
# via configure/make during the cargo build phase.
#
# Source: https://github.com/ArcInstitute/xsra
{
  lib,
  stdenv,
  rustPlatform,
  fetchFromGitHub,
  cmake,
  perl,
  which,
  pkg-config,
  aws-lc,
  zstd,
}:
rustPlatform.buildRustPackage (finalAttrs: {
  pname = "xsra";
  # renovate: datasource=github-releases depName=ArcInstitute/xsra extractVersion=^xsra-(?<version>.+)$
  version = "0.2.29";

  src = fetchFromGitHub {
    owner = "ArcInstitute";
    repo = "xsra";
    tag = "xsra-${finalAttrs.version}";
    hash = "sha256-I3qOZtRmfEm88rgUs8StBofDFF1A6SsnH6a+pTwldkk=";
  };

  cargoLock.lockFile = ./Cargo.lock;

  postPatch = ''
    cp ${./Cargo.lock} Cargo.lock
  '';

  nativeBuildInputs = [
    cmake
    perl
    which
    pkg-config
  ];

  buildInputs = [
    aws-lc
    zstd
  ];

  # The vendored ncbi-vdb calls `install( SCRIPT CODE ... )`, which CMake 4.4
  # read as `install( CODE ... )` and CMake 4.5 rejects ("SCRIPT: missing
  # required value"); ncbi/ncbi-vdb master still has the call. Remove once the
  # vendored ncbi-vdb no longer contains it (--replace-fail then fails).
  # ncbi-vdb-sys vendors an old zlib whose zutil.h defines fdopen as a macro,
  # conflicting with macOS SDK stdio.h. Both are patched after cargo sets up
  # the writable vendor directory.
  preBuild = ''
    for f in ../cargo-vendor-dir/ncbi-vdb-sys-*/vendor/ncbi-vdb/{build/env.cmake,libs/kfg/CMakeLists.txt}; do
      substituteInPlace "$f" --replace-fail 'install( SCRIPT CODE' 'install( CODE'
    done
  ''
  + lib.optionalString stdenv.hostPlatform.isDarwin ''
    sed -i '/define fdopen.*NULL/d' \
      ../cargo-vendor-dir/ncbi-vdb-sys-*/vendor/ncbi-vdb/libs/ext/zlib/zutil.h
  '';

  doCheck = false;

  passthru.updateScript = ./update.sh;

  meta = {
    homepage = "https://github.com/ArcInstitute/xsra";
    description = "Performant CLI tool to extract sequences from SRA archives";
    changelog = "https://github.com/ArcInstitute/xsra/releases/tag/xsra-${finalAttrs.version}";
    license = lib.licenses.mit;
    mainProgram = "xsra";
    maintainers = with lib.maintainers; [ cameronraysmith ];
  };
})

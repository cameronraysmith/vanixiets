{
  lib,
  stdenvNoCC,
  makeWrapper,
  runCommand,
  python3,
  jujutsu,
  git,
  gh,
  openssh,
}:
let
  tools = [
    jujutsu
    git
    gh
    openssh
  ];
in
stdenvNoCC.mkDerivation {
  pname = "vanixiets-publish";
  version = "0.1.0";
  src = lib.fileset.toSource {
    root = ./.;
    fileset = ./publish.py;
  };
  nativeBuildInputs = [ makeWrapper ];
  installPhase = ''
    install -Dm644 publish.py $out/libexec/vanixiets-publish/publish.py
    for command in publish rebuild-join; do
      makeWrapper ${lib.getExe python3} $out/bin/$command \
        --add-flags "$out/libexec/vanixiets-publish/publish.py $command" \
        --prefix PATH : ${lib.makeBinPath tools}
    done
  '';

  passthru.tests.self-test =
    runCommand "vanixiets-publish-self-test"
      {
        nativeBuildInputs = [ python3 ] ++ tools;
        src = lib.fileset.toSource {
          root = ./.;
          fileset = lib.fileset.unions [
            ./publish.py
            ./test_publish.py
            ./fake_gh.py
            ./fixtures
          ];
        };
      }
      ''
        cp -r $src tests
        chmod -R u+w tests
        HOME=$TMPDIR python3 tests/test_publish.py
        touch $out
      '';

  meta = {
    description = "Publish a jj change of vanixiets as a pull request and enqueue it, and rebuild a development join";
    license = lib.licenses.mit;
    mainProgram = "publish";
    platforms = lib.platforms.unix;
  };
}

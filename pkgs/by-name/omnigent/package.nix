{
  lib,
  fetchFromGitHub,
  fetchPypi,
  python3Packages,
  runCommand,
}:
let
  # renovate: datasource=pypi depName=omnigent
  version = "0.24.0";
  # Held back: omnigent caps mcp<2, still in 0.27.0, and 0.24.0 imports
  # mcp.client.streamable_http.streamablehttp_client and
  # mcp.shared.exceptions.McpError; nixpkgs' mcp 2.3.0 has neither. mcp stays
  # at 1.29.0, nixpkgs' previous release, in omnigent's package set only, so
  # claude-agent-sdk (mcp>=1.23.0,<3) resolves the same mcp.
  # Open: when omnigent accepts mcp 2.
  # Next: read its requirements at every omnigent update.
  python = python3Packages.python.override {
    self = python;
    packageOverrides = pyFinal: pyPrev: {
      mcp = pyPrev.mcp.overridePythonAttrs (_: {
        version = "1.29.0";
        src = fetchFromGitHub {
          owner = "modelcontextprotocol";
          repo = "python-sdk";
          tag = "v1.29.0";
          hash = "sha256-lRlj5RT/R5zrYL5XpdQR2l9t99G94WTsubN0gSQekMc=";
        };
        pythonRelaxDeps = [ "pydantic-settings" ];
        dependencies = [
          pyFinal.anyio
          pyFinal.httpx
          pyFinal.httpx-sse
          pyFinal.jsonschema
          pyFinal.pydantic
          pyFinal.pydantic-settings
          pyFinal.pyjwt
          pyFinal.python-multipart
          pyFinal.sse-starlette
          pyFinal.starlette
          pyFinal.uvicorn
        ];
        # The inherited check inputs, preCheck and disabledTests describe the
        # 2.x suite; nixpkgs ran the 1.29.0 suite before moving to 2.
        doCheck = false;
      });
    };
  };
  py = python.pkgs;
  omnigent-client = py.callPackage ./omnigent-client.nix { inherit version; };
  omnigent-ui-sdk = py.callPackage ./omnigent-ui-sdk.nix {
    inherit version omnigent-client;
  };
  # omnigent requires frizbee for the host's fuzzy workspace search; nixpkgs
  # does not package it.
  frizbee = py.callPackage ./frizbee.nix { };

  omnigent = py.buildPythonPackage {
    pname = "omnigent";
    inherit version;
    format = "wheel";

    src = fetchPypi {
      pname = "omnigent";
      inherit version;
      format = "wheel";
      python = "py3";
      dist = "py3";
      platform = "any";
      hash = "sha256-bJ1y9NOVa8F+KRkSZ4QKLBW1aLArZfjN3uI7Gjc3JUA=";
    };

    # openai<2.45 is upstream's transitive cap on openai-agents, not on omnigent's
    # own openai surface. Upstream holds it only because its websockets<15 macOS
    # pin blocks openai-agents 0.18.2. We already relax websockets, so the cap
    # does not bind, and nixpkgs carries openai 3.
    #
    # certifi>=2026.10.19 (0.21.0) exists to drop the emSign ECC Root CA - G3
    # root (compromised eMudhra intermediates, upstream #11203). The version floor
    # has no effect here: nixpkgs certifi serves nixpkgs cacert's bundle, and
    # omnigent prefers the OpenSSL default bundle over certifi in any case.
    #
    # python-dateutil<3: omnigent uses only dateutil.rrule, private parts
    # included. What it calls there works the same in 4.0, except that
    # rrulestr ignores an unknown part that begins with X- instead of refusing
    # the rule.
    pythonRelaxDeps = [
      "certifi"
      "openai"
      "python-dateutil"
      "websockets"
    ];
    # omnigent imports openai-agents only inside its OpenAI Agents SDK
    # executor, which serves the openai-agents harness. That harness is not
    # configured here, so the package is left out, and selecting it fails
    # with omnigent's own ImportError message.
    pythonRemoveDeps = [ "openai-agents" ];

    dependencies = [
      frizbee
      omnigent-client
      omnigent-ui-sdk
      py.alembic
      py.anyio
      py.argon2-cffi
      py.cachetools
      py.cel-python
      py.certifi
      py.claude-agent-sdk
      py.click
      py.fastapi
      py.filelock
      py.ftfy
      py.httpx
      py.jsonschema
      py.json5
      py.keyring
      py.mcp
      py.openai
      py.opentelemetry-api
      py.packaging
      py.pexpect
      py.pillow
      py.prompt-toolkit
      py.protobuf
      py.psutil
      py.psycopg
      py.pydantic
      py.pyjwt
      py.pyte
      py.python-dateutil
      py.pyyaml
      py.rich
      py.sqlalchemy
      py.starlette
      py.tiktoken
      py.tomlkit
      py.uvicorn
      py.websockets
      py.zstandard
    ]
    ++ py.pyjwt.optional-dependencies.crypto
    ++ py.uvicorn.optional-dependencies.standard;

    dontWrapPythonPrograms = true;

    postInstall = ''
      (cd "$out/${py.python.sitePackages}" && patch -p1 < ${./acp-readiness.patch})
    '';

    pythonImportsCheck = [
      "omnigent"
      "omnigent.cli"
      "omnigent.harness_plugins"
      "omnigent.host.connect"
      "omnigent.inner.acp_harness"
      "omnigent.server.app"
      "omnigent.harnesses.claude_native.hook"
      "omnigent_client"
      "omnigent_ui_sdk"
      "psycopg"
    ];

    meta = {
      description = "Common orchestration layer for AI coding agents";
      homepage = "https://omnigent.ai";
      license = lib.licenses.asl20;
      mainProgram = "omnigent";
      platforms = lib.platforms.unix;
    };
  };
  pythonEnv = py.python.withPackages (_: [ omnigent ]);
in
runCommand "omnigent-${version}"
  {
    pname = "omnigent";
    inherit version;
    inherit (omnigent) meta;
    passthru = {
      python = pythonEnv;
      inherit omnigent;
    };
  }
  ''
    mkdir -p "$out/bin"
    for program in omni omnigent; do
      cp "${omnigent}/bin/$program" "$out/bin/$program"
      chmod u+w "$out/bin/$program"
      substituteInPlace "$out/bin/$program" \
        --replace-fail '#!${py.python.interpreter}' '#!${pythonEnv.interpreter}'
    done
    env -i HOME="$TMPDIR" ${pythonEnv.interpreter} -I ${./test_acp_readiness.py}
    env -i ${pythonEnv.interpreter} -I -c '
    import omnigent, omnigent.harnesses.claude_native.hook, subprocess, sys
    subprocess.run([sys.executable, "-I", "-m", "omnigent.harnesses.claude_native.hook", "--help"], env={}, check=True)
    '
    env -i HOME="$TMPDIR" "$out/bin/omnigent" --version | grep -F "omnigent ${version} ("
    env -i HOME="$TMPDIR" "$out/bin/omnigent" --help > omnigent-help.txt
    cat omnigent-help.txt
    grep -w server omnigent-help.txt
    grep -w host omnigent-help.txt
    echo "omnigent-help-ok"
  ''

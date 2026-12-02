{
  lib,
  buildPythonPackage,
  fetchPypi,
  pytestCheckHook,
  rustPlatform,
}:
buildPythonPackage rec {
  pname = "frizbee";
  version = "0.13.0";
  pyproject = true;

  src = fetchPypi {
    inherit pname version;
    hash = "sha256-NCMn3b+hbr4w2+zdZaw7Bd2WGulR/ALwu0rYSpQc81Y=";
  };

  cargoDeps = rustPlatform.fetchCargoVendor {
    inherit pname version src;
    hash = "sha256-ds+T2FEIwTo5khCe39L7JiHfi/oJR48tETsnUtx1A88=";
  };

  nativeBuildInputs = [
    rustPlatform.cargoSetupHook
    rustPlatform.maturinBuildHook
  ];

  nativeCheckInputs = [ pytestCheckHook ];
  enabledTestPaths = [ "bindings/frizbee-py/tests" ];

  pythonImportsCheck = [ "frizbee" ];

  meta = {
    description = "Typo-resistant SIMD fuzzy string matching";
    homepage = "https://github.com/saghen/frizbee";
    license = lib.licenses.mit;
  };
}

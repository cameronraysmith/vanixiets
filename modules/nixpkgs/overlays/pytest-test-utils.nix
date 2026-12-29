# pytest-test-utils 0.1.0 subclasses ApproxBase from pytest's private module
# _pytest.python_api. pytest 9.2 has the class as pytest.Approx, whose
# constructor has no defaults. The tests fail, and with them the packages that
# test with it: dvc, dvc-render, dvc-task and gto. Neither nixpkgs nor the
# project has a repair yet.
#
# The substitutions fail the build once the code changes; then delete this
# file and its overlayOrder entry.
{ ... }:
{
  nixpkgsOverlaysByName.pytest-test-utils = [
    (_final: prev: {
      pythonPackagesExtensions = prev.pythonPackagesExtensions ++ [
        (_pyfinal: pyprev: {
          pytest-test-utils = pyprev.pytest-test-utils.overridePythonAttrs (old: {
            postPatch = (old.postPatch or "") + ''
              substituteInPlace pytest_test_utils/_approx.py \
                --replace-fail 'from _pytest.python_api import ApproxBase' \
                  'from pytest import Approx as ApproxBase' \
                --replace-fail 'super().__init__(expected, abs=abs)' \
                  'super().__init__(expected, rel=None, abs=abs, nan_ok=False)'
            '';
          });
        })
      ];
    })
  ];
}

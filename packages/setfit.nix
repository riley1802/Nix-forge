# SetFit (Hugging Face): few-shot text classification on top of a
# sentence-transformers model. Not in nixpkgs 26.05, so the wheel from PyPI
# is built here against nixpkgs' own torch, transformers and
# sentence-transformers. Used by services/message-router.
# https://pypi.org/project/setfit/1.2.0/
{
  lib,
  python3Packages,
}:

python3Packages.buildPythonPackage rec {
  pname = "setfit";
  version = "1.2.0";
  format = "wheel";

  # A dependency (torch) brings in ninja's setup hook, which would take over
  # the build phase; a wheel has nothing to build.
  dontUseNinjaBuild = true;
  dontUseNinjaInstall = true;
  dontUseNinjaCheck = true;

  src = python3Packages.fetchPypi {
    inherit pname version format;
    dist = "py3";
    python = "py3";
    # sha256 dcf9292f... from PyPI's own listing of setfit-1.2.0-py3-none-any.whl.
    hash = "sha256-3PkpLwc/RyUsP+pzsUHE9D3B0BeJ4Mji3gFzN+BCjjQ=";
  };

  # accelerate and datasets are sentence-transformers[train], which setfit asks for.
  dependencies = with python3Packages; [
    accelerate
    datasets
    evaluate
    huggingface-hub
    packaging
    scikit-learn
    sentence-transformers
    transformers
  ];

  pythonImportsCheck = [ "setfit" ];

  meta = {
    description = "Efficient few-shot learning with sentence transformers";
    homepage = "https://github.com/huggingface/setfit";
    license = lib.licenses.asl20;
  };
}

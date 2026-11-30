# TODO(nix-forge): delete this file — it was only the GitOps end-to-end test marker
# Proof that staging -> check -> main -> Comin deploys on its own. Safe to delete later.
_: {
  environment.etc."nix-forge-e2e".text = "deployed by Comin from main\n";
}

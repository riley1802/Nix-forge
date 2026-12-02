# Home Manager for the login user. Activated by nixctl apply.
_: {
  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    backupFileExtension = "backup";
  };
}

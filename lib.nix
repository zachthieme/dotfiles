{lib}: let
  # Unfree packages allowed on all hosts (vault has a BSL license)
  unfreePackages = ["vault"];

  # Single source of truth for supported platforms — consumed by host
  # validation (validSystems), the flake's checks (linux only), and the
  # formatter (all). Add a platform here, not in three places.
  #
  # x86_64-darwin is intentionally absent: nixpkgs 26.11 dropped support for it
  # (the whole package set throws, so nothing evaluates), and 26.05 is the last
  # release that carries it. Listing it would let a host be declared that cannot
  # possibly build; validateHost now rejects it with the valid values instead.
  supportedSystems = ["aarch64-darwin" "aarch64-linux" "x86_64-linux"];
  linuxSystems = builtins.filter (lib.strings.hasSuffix "-linux") supportedSystems;

  # Get the home directory path based on the OS
  # user: string - username
  # system: string - system identifier (e.g., "aarch64-darwin", "x86_64-linux")
  # returns: string - full path to user's home directory
  getHomeDirectory = user: system:
    if lib.strings.hasSuffix "-darwin" system
    then "/Users/${user}"
    else "/home/${user}";
in {
  inherit unfreePackages getHomeDirectory supportedSystems linuxSystems;

  # Predicate for nixpkgs.config.allowUnfreePredicate — single source of truth
  # for unfree packages across darwin and standalone Home Manager builders
  allowUnfreePredicate = pkg: builtins.elem (lib.getName pkg) unfreePackages;

  # Home Manager module wiring the per-host facts from definitions.nix into
  # the user configuration — shared by both builders so they can't drift.
  # Accepts a validated host attrset (validateHost guarantees the fields).
  mkUserModule = {
    user,
    system,
    vcs,
    packageProfile,
    packages,
    gui,
    transcribeVoiceMemos,
    homeRepo,
    ...
  }: {
    home.username = user;
    home.homeDirectory = getHomeDirectory user system;
    # Host-specific packages install at the user level on both platforms
    home.packages = packages;
    dotfiles.vcs = vcs;
    dotfiles.packageProfile = packageProfile;
    dotfiles.gui = gui;
    dotfiles.voiceMemos.enable = transcribeVoiceMemos;
    dotfiles.homeRepo.enable = homeRepo;
  };

  # Check if the system is Darwin (macOS)
  # system: string - system identifier
  # returns: bool
  isDarwin = system: lib.strings.hasSuffix "-darwin" system;

  # Check if the system is Linux
  # system: string - system identifier
  # returns: bool
  isLinux = system: lib.strings.hasSuffix "-linux" system;

  # Select the appropriate context module based on work flag
  # isWork: bool - whether this is a work machine
  # homeModule: path - path to home context module
  # workModule: path - path to work context module
  # returns: path - selected module path
  selectContextModule = isWork: homeModule: workModule:
    if isWork
    then workModule
    else homeModule;
}

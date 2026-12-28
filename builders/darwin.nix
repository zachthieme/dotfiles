{
  nix-darwin,
  home-manager,
  catppuccin,
  helpers,
  customOverlays,
  authorizedKeys,
}: hostname: host @ {
  # All fields are guaranteed by validateHost in hosts/definitions.nix —
  # defaults live there, not here
  system,
  user,
  isWork,
  ...
}: let
  systemModule = ../system/darwin.nix;
  contextSystemModule =
    helpers.selectContextModule
    isWork
    ../contexts/system/home.nix
    ../contexts/system/work.nix;
  contextHomeModule =
    helpers.selectContextModule
    isWork
    ../contexts/home-manager/home.nix
    ../contexts/home-manager/work.nix;
in
  nix-darwin.lib.darwinSystem {
    modules = [
      {
        nixpkgs.hostPlatform = system;
        nixpkgs.overlays = customOverlays;
        nixpkgs.config.allowUnfreePredicate = helpers.allowUnfreePredicate;
      }
      systemModule
      contextSystemModule
      {
        local.hostname = hostname;
        local.username = user;
        local.isWork = isWork;
        local.startOnPower = host.startOnPower;
        local.wifi = host.wifi;
        # Host-specific formulae from definitions.nix. Merges with the shared
        # list in system/darwin.nix and the context list in contexts/system/;
        # the cleanup step in system/darwin.nix removes anything absent from the
        # union, so this is the only place to declare a one-host brew.
        homebrew.brews = host.brews;
        # Every nix host's key (hosts/definitions.nix). nix-darwin writes these
        # to /etc/ssh/nix_authorized_keys.d/<user>, which sshd reads in addition
        # to ~/.ssh/authorized_keys — hand-added keys there keep working.
        users.users.${user}.openssh.authorizedKeys.keys = authorizedKeys;
      }
      home-manager.darwinModules.home-manager
      {
        home-manager.useGlobalPkgs = true;
        home-manager.useUserPackages = true;
        home-manager.backupFileExtension = "backup";
        home-manager.users.${user} = {
          imports = [
            catppuccin.homeModules.catppuccin
            contextHomeModule
            # Per-host user wiring (username, homeDirectory, packages, vcs,
            # packageProfile) — shared with builders/home-manager.nix
            (helpers.mkUserModule host)
          ];
        };
      }
    ];
  }

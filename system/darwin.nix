# System configuration shared by all nix-darwin machines
# (packages, users, hostname, Homebrew, macOS defaults)
# Note: Linux Home Manager-only configs use home-manager/base.nix instead
{
  pkgs,
  lib,
  config,
  ...
}: {
  imports = [./voice-memos.nix ./hotkeys.nix];

  # Accept arguments for user-specific settings with defaults
  options = {
    local = {
      # No defaults: the builder (builders/darwin.nix) always sets these
      # from definitions.nix, and a missing value should fail loudly at eval time
      username = lib.mkOption {
        type = lib.types.str;
        description = "The primary user's username";
      };

      isWork = lib.mkOption {
        type = lib.types.bool;
        description = "Whether this is a work machine";
      };

      hostname = lib.mkOption {
        type = lib.types.str;
        description = "The hostname of the machine";
      };

      startOnPower = lib.mkOption {
        type = lib.types.bool;
        description = "Start up whenever power is connected (Energy settings, 'Always')";
      };

      wifi = lib.mkOption {
        type = lib.types.bool;
        description = "Leave Wi-Fi alone; false turns it off on every rebuild";
      };
    };
  };

  config = {
    # System-level packages (most packages go in home-manager/base.nix to avoid duplication)
    # Only include packages that must be system-level (e.g., login shell)
    environment.systemPackages = with pkgs; [
      helix
      vault
    ];
    programs.fish.enable = true;

    # Set primary user based on configuration
    system.primaryUser = config.local.username;

    # Define user based on configuration
    users.users.${config.local.username} = {
      home = "/Users/${config.local.username}";
      shell = pkgs.fish;
    };

    # Set networking hostname
    networking.hostName = config.local.hostname;

    # System activation script
    system.activationScripts.postActivation.text = lib.mkMerge [
      ''
        echo "${
          if config.local.isWork
          then "Work"
          else "Home"
        } system configuration for ${config.local.hostname} activated"
      ''
      # Energy → "Start up when power is connected: Always". nix-darwin's
      # power.restartAfterPowerFailure is a different setting (pmset
      # autorestart), and has no option for this one, so set it directly.
      # Runs as root. Hosts without the flag are left as they are.
      (lib.mkIf config.local.startOnPower ''
        echo >&2 "Energy: start up when power is connected..."
        /usr/bin/pmset -a autorestartatconnect 1
      '')
      # Wired Macs: turn Wi-Fi off. nix-darwin has no option for this. The
      # device is looked up, not hard-coded (en1 on a Mac mini, en0 on a
      # laptop). Turning it back on is manual: flip the flag and use the menu
      # bar or `networksetup -setairportpower <dev> on`.
      (lib.mkIf (!config.local.wifi) ''
        wifi_dev=$(/usr/sbin/networksetup -listallhardwareports | /usr/bin/awk '/Hardware Port: Wi-Fi/{getline; print $2}')
        if [ -n "$wifi_dev" ]; then
          echo >&2 "Wi-Fi: turning off $wifi_dev..."
          /usr/sbin/networksetup -setairportpower "$wifi_dev" off
        fi
      '')
    ];

    # `sudo brew services start tailscale` chowns the keg's bin/ and tailscaled
    # to root (sticky bit set). The next upgrade then leaves a keg the
    # user-run `brew cleanup` cannot delete, and its exit 1 aborts activation.
    # Hand every tailscale keg back to the user first — extraActivation runs as
    # root, before the homebrew step. The running daemon is unaffected; the
    # next `sudo brew services restart` re-chowns only the current keg.
    system.activationScripts.extraActivation.text = lib.mkIf (lib.any (b: b.name == "tailscale") config.homebrew.brews) ''
      if [ -d "${config.homebrew.prefix}/Cellar/tailscale" ]; then
        chown -R ${config.local.username}:admin "${config.homebrew.prefix}/Cellar/tailscale"
      fi
    '';

    # Uninstall every formula, cask and tap that isn't declared here or in
    # contexts/system/ — without that the Homebrew layer is append-only. NOTE:
    # this also removes manually `brew install`ed packages; declare them instead.
    # --no-mas keeps App Store apps, which Homebrew would otherwise delete even
    # though it never installed them (Xcode, Slack, ...). A flag rather than
    # HOMEBREW_BUNDLE_CLEANUP_NO_MAS so a brew that doesn't know it fails instead
    # of deleting apps. mkAfter: runs once nix-darwin's `brew bundle` is done.
    system.activationScripts.homebrew.text = lib.mkAfter ''
      if [ -f "${config.homebrew.prefix}/bin/brew" ]; then
        echo >&2 "Homebrew cleanup..."
        PATH="${config.homebrew.prefix}/bin:$PATH" sudo --preserve-env=PATH --user=${lib.escapeShellArg config.homebrew.user} --set-home env HOMEBREW_NO_AUTO_UPDATE=1 brew bundle cleanup --file='${pkgs.writeText "Brewfile" config.homebrew.brewfile}' --force --no-mas
      fi
    '';

    # Common system settings
    system.stateVersion = 6;
    # Determinate Nix owns Nix itself (flakes + nix-command are enabled out of
    # the box), so nix-darwin must not manage it. With nix.enable = false,
    # nix-darwin writes no nix.conf — nix.package / nix.settings.* would be dead,
    # so they are intentionally not set here.
    nix.enable = false;

    # Homebrew packages and casks shared by all macOS machines
    # (context-specific casks live in contexts/system/{home,work}.nix)
    homebrew = {
      enable = true;
      # Undeclared packages are still uninstalled, but by the separate cleanup
      # step in activationScripts.homebrew below, not by nix-darwin: its
      # "uninstall" runs `brew bundle --force-cleanup`, which also deletes every
      # App Store app missing from masApps and has no way to opt out
      # (nix-darwin/nix-darwin#1860).
      onActivation.cleanup = "none";
      # Upgrade declared packages on every rebuild, rather than only installing
      # missing ones — otherwise the Homebrew layer drifts silently the way
      # brew itself did (pinned at 5.1.7 from April until 2026-07-26).
      onActivation.upgrade = true;
      # Refresh the formula index (and brew itself) on every rebuild. Off by
      # default in nix-darwin, which is how brew sat at 5.1.7 from April until
      # 2026-07-26 and broke activation once nix-darwin started emitting
      # 6.x-only flags. Note the tradeoff: brew is not pinned by flake.lock, so
      # a rebuild's Homebrew result now depends on when it ran.
      onActivation.autoUpdate = true;
      # Homebrew 6.0.0 turned on HOMEBREW_REQUIRE_TAP_TRUST, which skips
      # non-official taps unless trusted — silently for casks, fatally for
      # formulae. Every third-party tap needs `trusted = true`; official taps
      # are always trusted. (Fully-qualified brews/casks default to trusted,
      # so only the taps themselves need declaring here.)
      taps = [
        # Home of the aerospace cask below — declare it or cleanup untaps it
        # while the cask that came from it is still installed.
        {
          name = "nikitabobko/tap";
          trusted = true;
        }
      ];
      brews = [
        "spotify_player"
      ];
      casks = [
        "bartender"
        "dropbox"
        "etcher"
        "ghostty"
        "homerow"
        "keycastr"
        "logi-options+"
        "nikitabobko/tap/aerospace"
        "spotify"
      ];
      # Mac App Store apps, by App Store ID (find one with:
      # mdls -name kMDItemAppStoreAdamID /Applications/<App>.app).
      # Installed with `mas`; needs this Mac signed in to the App Store with an
      # Apple ID that owns the app. App Store apps not listed here are left
      # alone (see --no-mas in activationScripts.homebrew).
      masApps = {
        HazeOver = 430798174; # dims every window except the focused one
      };
    };

    # macOS defaults
    system.defaults = {
      dock.autohide = true;
      dock.expose-group-apps = true;
      dock.expose-animation-duration = 0.1;
      dock.mru-spaces = false;
      finder.AppleShowAllExtensions = true;
      finder.FXPreferredViewStyle = "clmv";
      finder.ShowPathbar = true;
      NSGlobalDomain.NSWindowShouldDragOnGesture = true;
      screencapture.location = "~/Pictures/screenshots";
      screensaver.askForPasswordDelay = 10;
      # true = "Displays have separate Spaces" off, as AeroSpace recommends.
      # Takes effect after logging out and back in.
      spaces.spans-displays = true;
    };

    # Keyboard settings
    system.keyboard = {
      enableKeyMapping = true;
      remapCapsLockToEscape = true;
    };

    # Enable Touch ID for sudo
    security.pam.services.sudo_local.touchIdAuth = true;

    # Passwordless sudo for the primary user. Written to
    # /etc/sudoers.d/10-nix-darwin-extra-config, read after /etc/sudoers'
    # "%admin ALL = (ALL) ALL", so this NOPASSWD rule wins. (Touch ID above
    # then only matters for other accounts.) Not on work Macs: their sudo
    # policy belongs to the employer (a later sudoers.d file overrides it anyway).
    security.sudo.extraConfig = lib.mkIf (!config.local.isWork) ''
      ${config.local.username} ALL=(ALL) NOPASSWD: ALL
    '';

    # Unfree packages are allowed via helpers.allowUnfreePredicate,
    # set by the builder in builders/darwin.nix

    # Block todesk — unapproved remote-access software (security policy)
    nixpkgs.overlays = [
      (_self: _super: {
        todesk = throw "Blocked package: todesk";
      })
    ];
  };
}

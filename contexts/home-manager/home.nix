# Home-specific Home Manager configuration
# (work counterpart: work.nix — add context overrides only when they diverge
# from the shared base: shellAbbrs, home.file, packages, etc.)
{
  config,
  lib,
  pkgs,
  ...
}: {
  imports = [
    ../../home-manager/base.nix
    ../../home-manager/programs/claude.nix
  ];

  home.packages = with pkgs;
    [
      claude-code
      # Pi coding agent (binary: `pi`). From nixpkgs rather than
      # `npm install -g @earendil-works/pi-coding-agent`, so it stays pinned by
      # flake.lock like the rest of the toolchain.
      pi-coding-agent
    ]
    # HEY email CLI (`hey`); see dotfiles.hey.
    ++ lib.optional config.dotfiles.hey hey-cli
    # Kubernetes TUI. Off the core-profile Pis. The *ctl clients it sits beside
    # come from Homebrew on macs; see contexts/system/home.nix.
    ++ lib.optional (config.dotfiles.packageProfile != "core") k9s;

  # Omni login for omnictl/talosctl. Macs only: the key comes from the Keychain.
  xdg.configFile."fish/conf.d/omni.fish" = lib.mkIf pkgs.stdenv.isDarwin {
    source = ../../config/fish/conf.d/omni.fish;
  };

  # Home context only, and full profile only, which keeps it off the Pis.
  dotfiles.hey = config.dotfiles.packageProfile == "full";
}

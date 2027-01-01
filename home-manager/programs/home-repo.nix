# The home repo: personal Claude Code skills and a map of the other repos.
# Enabled per host by `homeRepo = true` in hosts/definitions.nix.
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.dotfiles.homeRepo;
  # Activation runs with a minimal PATH: `make setup` needs bash and git, and
  # git needs gh (its credential helper, see git.nix) or ssh to clone.
  path = lib.makeBinPath (with pkgs; [bash coreutils gh git gnumake openssh]);
in {
  options.dotfiles.homeRepo = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Clone the home repo and run its `make setup` on every switch. Set per-host via homeRepo in hosts/definitions.nix.";
    };
    remote = lib.mkOption {
      type = lib.types.str;
      default = "zachthieme/home";
      description = "GitHub owner/name of the home repo. Private, so cloning needs a `gh` login.";
    };
    dir = lib.mkOption {
      type = lib.types.str;
      default = "${config.home.homeDirectory}/code/home";
      description = "Where the home repo is cloned.";
    };
  };

  # Never fails the switch: a new machine has no gh login yet, and a later
  # switch picks it up. An existing clone is set up again but never pulled, so
  # a switch can't touch work in progress.
  config.home.activation.homeRepo = lib.mkIf cfg.enable (
    lib.hm.dag.entryAfter ["writeBoundary" "linkGeneration"] ''
      homeRepoDir=${lib.escapeShellArg cfg.dir}
      if [ ! -e "$homeRepoDir" ]; then
        run mkdir -p "$(dirname "$homeRepoDir")"
        if ! PATH="${path}:$PATH" GIT_TERMINAL_PROMPT=0 run gh repo clone ${lib.escapeShellArg cfg.remote} "$homeRepoDir" -- --quiet </dev/null; then
          warnEcho "home repo: could not clone ${cfg.remote}; run 'gh auth login', then switch again"
        fi
      fi
      if [ -d "$homeRepoDir/.git" ]; then
        if PATH="${path}:$PATH" run make --silent -C "$homeRepoDir" setup </dev/null >/dev/null; then
          verboseEcho "home repo: skills linked and publish hook on"
        else
          warnEcho "home repo: setup failed; run 'make -C $homeRepoDir setup' to see why"
        fi
      fi
    ''
  );
}

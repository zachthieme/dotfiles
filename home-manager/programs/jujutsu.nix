# Jujutsu (jj) VCS configuration
#
# User identity is configured in hosts/definitions.nix per host.
# Most hosts use the default identity; override per-host if needed.
{config, ...}: {
  programs.jujutsu = {
    enable = true;
    settings = {
      aliases = {
        b = ["bookmark" "move" "main" "--to" "@-"];
        c = ["commit" "-m"];
        d = ["diff"];
        ds = ["diff" "--stat"];
        e = ["edit"];
        l = ["log" "-r" "::" "--limit" "10"];
        ll = ["log" "-r" "::" "--limit" "25"];
        lll = ["log" "-r" "::" "--limit" "50"];
        n = ["new"];
        r = ["rebase" "-d"];
        # Fetch, then rebase the current change onto the fetched main
        # (trunk() = main@origin).
        sync = ["util" "exec" "--" "sh" "-c" "jj git fetch && jj rebase -d 'trunk()'"];
        s = ["show" "--name-only"];
        sq = ["squash"];
        ab = ["abandon"];
        desc = ["describe" "-m"];
        gf = ["git" "fetch"];
        gp = ["git" "push"];
      };
      user = {
        name = config.dotfiles.vcs.name;
        email = config.dotfiles.vcs.email;
      };
      ui = {
        default-command = "log";
        pager = "delta";
      };
      diff = {
        format = "git";
      };
      colors = {
        added = "green";
        removed = "red";
      };
    };
  };
}

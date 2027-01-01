{
  lib,
  helpers,
}: let
  # Required fields for each host definition. sshPublicKey is required (but may
  # be null) so a new host can't be added without deciding on its key: every
  # non-null key is authorized for login on every host (see authorizedKeys).
  requiredFields = ["system" "sshPublicKey"];

  # Defaults applied to every host (any field can be overridden per-host)
  hostDefaults = {
    user = "zach";
    isWork = false;
    packages = [];
    # Host-specific Homebrew formulae (macOS only). Formulae shared by every mac
    # live in system/darwin.nix, context-specific ones in contexts/system/.
    brews = [];
    # Whether the host has a graphical environment. Gates GUI apps (ghostty)
    # off headless hosts. Default true; set false on Pis/servers.
    gui = true;
    # Transcribe new Apple Voice Memos to Markdown with a local whisper.cpp
    # launchd agent (system/voice-memos.nix). macOS only.
    transcribeVoiceMemos = false;
    # Clone the private home repo and link its Claude Code skills
    # (home-manager/programs/home-repo.nix). Opt-in: workstations only, so
    # servers and work machines don't get a copy.
    homeRepo = false;
    # macOS only: Energy → "Start up when power is connected: Always"
    # (pmset autorestartatconnect). For Macs that live in the rack and should
    # come back on their own after the power is cut.
    startOnPower = false;
    # macOS only: false turns Wi-Fi off on every rebuild, for wired Macs.
    # true leaves Wi-Fi alone (it isn't forced on).
    wifi = true;
    # When false, install.sh refuses -f/--flake-update on this host:
    # lock bumps must land on a dev machine first, get committed, and
    # arrive here via a plain rebuild of the committed flake.lock.
    allowFlakeUpdate = true;
    # How install-remote.sh reaches the host over SSH. null = the host's name.
    sshHost = null;
  };

  # Default VCS identity for git/jj (can be overridden per-host)
  defaultVcs = {
    name = "Zach Thieme";
    email = "zach@techsage.org";
  };

  # Valid package profiles
  validProfiles = ["core" "core+dev" "full"];

  # Valid system identifiers. A typo here would otherwise pass validation and
  # then match neither darwinHosts nor linuxHosts — the host silently vanishes
  # from the flake outputs while install.sh still reports it as existing.
  validSystems = helpers.supportedSystems;

  # Validate and apply defaults to a host definition
  validateHost = name: host: let
    missingFields = builtins.filter (f: !(host ? ${f})) requiredFields;
    hasMissing = builtins.length missingFields > 0;
    profile = host.packageProfile or "full";
    validProfile = builtins.elem profile validProfiles;
    validSystem = builtins.elem (host.system or null) validSystems;
    # Catch a pasted private key, fingerprint or file path; a public key line
    # starts with its algorithm ("ssh-ed25519 AAAA...")
    key = host.sshPublicKey or null;
    validKey = key == null || builtins.match "(ssh-|ecdsa-|sk-).+ .+" key != null;
  in
    if hasMissing
    then throw "Host '${name}' is missing required fields: ${builtins.concatStringsSep ", " missingFields}"
    else if !validSystem
    then throw "Host '${name}' has invalid system '${toString host.system}'. Valid values: ${builtins.concatStringsSep ", " validSystems}"
    else if !validProfile
    then throw "Host '${name}' has invalid packageProfile '${profile}'. Valid values: ${builtins.concatStringsSep ", " validProfiles}"
    else if !validKey
    then throw "Host '${name}' has an invalid sshPublicKey: expected the one-line contents of a .pub file (e.g. 'ssh-ed25519 AAAA... user@host') or null"
    else
      hostDefaults
      // host
      // {
        # Merge onto the default identity so a partial override (e.g. only
        # `vcs.email`) keeps the default name instead of clobbering it and
        # leaving `dotfiles.vcs.name` undefined.
        vcs = defaultVcs // (host.vcs or {});
        # Apply default package profile if not specified
        packageProfile = profile;
      };

  # Raw host definitions (validated below; hostDefaults fills user/isWork/packages)
  rawHosts = {
    "cortex" = {
      system = "aarch64-darwin";
      sshPublicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIE/CfkhBi12be3bZ0L0fV+mk2Au/M+V5r2Mo+jDeQneU zach@cortex";
      homeRepo = true;
    };
    "MacMini" = {
      system = "aarch64-darwin";
      sshPublicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMeqdteh9gtIk93QHV7HkAolw5w82DSiOhq04R46uQIA zach@MacMini";
      # Homebrew rather than nixpkgs: the formula ships the same signed binaries
      # and launch daemon Tailscale distributes, so the CLI stays in step with
      # the tailscaled it talks to.
      brews = ["tailscale"];
      transcribeVoiceMemos = true;
      homeRepo = true;
      # Lives in the server rack: boot whenever power returns.
      startOnPower = true;
      # Wired on SW-Rack port 19; the KVM and Tailscale still reach it.
      wifi = false;
    };
    "zthieme34911" = {
      system = "aarch64-darwin";
      sshPublicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIEO5OJoC3Ixw+43gtPpXD5YAUCknuHGIKCluydWR3toq zthieme@zthieme34911";
      user = "zthieme";
      isWork = true;
    };
    "prod" = {
      system = "x86_64-linux";
      sshHost = "prod.jjforge.cloud";
      sshPublicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPVUpDapb6r7dzMIbZgJGTip4mfYprp6dugJEmX9fb+t zach@prod";
    };
    "dev" = {
      system = "x86_64-linux";
      sshHost = "dev.jjforge.cloud";
      sshPublicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOJSxoTxg6xKlclHTQLI7PrxB1ttxHkwJ5Hu93Ndovxx zach@dev";
    };
    "util" = {
      system = "x86_64-linux";
      sshHost = "util.jjforge.cloud";
      sshPublicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKZ+Vew2Q8hRK/78HGTOYuCfSX/rFsiSnRU7lq/sfjCY zach@util";
    };
    "claude" = {
      system = "x86_64-linux";
      sshHost = "claude.jjforge.cloud";
      sshPublicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFQ6h2oKGMb/JcDgyGWLFxodKbkowliqeT4ybw24epq3 zach@claude";
    };
    "omarchy" = {
      system = "x86_64-linux";
      sshPublicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOpObx836qcRYbuzuuqa85anQIaujQJOUigSaMLxiTHR zach@omarchy";
      homeRepo = true;
    };
    "omni" = {
      system = "aarch64-linux";
      sshPublicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIL68e09fHEm3b39vvB2QgOLlCfS2k4cTyYQ/fKotiSyk zach@omni";
      packageProfile = "core";
      gui = false;
    };
  };

  # Apply validation to all hosts
  hosts = lib.mapAttrs validateHost rawHosts;

  # Use shared helper functions to avoid duplication
  isDarwin = host: helpers.isDarwin host.system;
  isLinux = host: helpers.isLinux host.system;

  # Devices that SSH into the hosts but aren't built from this repo (phone,
  # tablet). Their keys are authorized everywhere, like the hosts' own keys.
  clientKeys = {
    ipad = "ecdsa-sha2-nistp256 AAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTYAAABBBFYppk+YIaZBfbKEm4wsUalIA5uV+23wILWUlTMm4BtKCxu5pPSQUyGdkY4q3dtmlVry8/1aaQdZEeoOQ1c5pPo= zach@ipad";
    duo = "ecdsa-sha2-nistp256 AAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTYAAABBBLOfRy1QHAtLTIrcv4H92A3iuxnsZGP/hhC7MmBZp21JwHkv2Tcl8/wWUctuVl0r12220Z1gVO7C6Ri/4drlnV0= zach@duo";
  };
  validClientKey = name: key:
    if builtins.match "(ssh-|ecdsa-|sk-).+ .+" key != null
    then key
    else throw "Client key '${name}' is invalid: expected the one-line contents of a .pub file";
in {
  inherit hosts;
  # Every host's public key, authorized on every host: any nix-managed machine
  # can SSH into any other. Hosts with sshPublicKey = null contribute nothing.
  # The client-only keys (clientKeys, above) are authorized everywhere too.
  authorizedKeys =
    lib.filter (k: k != null) (lib.mapAttrsToList (_: h: h.sshPublicKey) hosts)
    ++ lib.mapAttrsToList validClientKey clientKeys;
  darwinHosts = lib.filterAttrs (_: host: isDarwin host) hosts;
  linuxHosts = lib.filterAttrs (_: host: isLinux host) hosts;
}

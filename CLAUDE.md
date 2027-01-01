# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

This is a Nix flake-based dotfiles repository that manages macOS (via nix-darwin) and Linux (via Home Manager) configurations across multiple machines. The architecture uses a layered approach: base system defaults, OS-specific settings (Darwin), and context modules (home/work) that compose together to produce machine-specific configurations.

## Version Control

This repository uses **jujutsu (jj)** for version control, not git. All VCS commands should use jj:

```bash
jj status          # Show working copy status
jj diff            # Show changes
jj log             # Show commit history
jj commit -m "msg" # Create a commit
jj new             # Start new change
jj squash          # Squash into parent
```

Note: jj is git-compatible and maintains a `.git` directory, so git commands will technically work, but jj is the preferred interface.

## Commands

### Initial Setup
```bash
./install.sh  # Auto-detects host and applies appropriate configuration
```

### Rebuilding Configurations

**macOS (nix-darwin):**
```bash
darwin-rebuild switch --flake .#<hostname>
darwin-rebuild switch --dry-run --flake .#<hostname>  # Preview changes
darwin-rebuild switch --show-trace --flake .#<hostname>  # Debug errors
```

**Linux (Home Manager):**
```bash
home-manager switch --flake .#<hostname>
home-manager switch --dry-run --flake .#<hostname>  # Preview changes
```

### Validation
```bash
nix flake check  # Run before every commit — builds the fish-functions test suite
nix build .#checks.x86_64-linux.fish-functions  # Run just the notes/fish tests
nix build .#darwinConfigurations.<hostname>.system  # Build system derivation
```

There is no remote CI; all validation is local. `scripts/check-eval.sh` evaluates every host matching the current machine's system. The flake checks (including the fish tests) are defined for Linux only, so `nix flake check` on a Mac does not run them — run it on a Linux host after changing fish functions or `install.sh`.

### Formatting
```bash
nix fmt  # Format Nix files (if available)
alejandra .  # Alternative formatter
```

## Architecture

### Flake Structure

The `flake.nix` orchestrates everything:
1. Imports shared helper functions from `lib.nix`
2. Imports host metadata from `hosts/definitions.nix`
3. Splits hosts into `darwinHosts` and `linuxHosts` based on system attribute
4. Applies appropriate builder: `builders/darwin.nix` (macOS) or `builders/home-manager.nix` (Linux)
5. Passes `helpers` to both builders for shared utilities
6. Exports `darwinConfigurations` and `homeConfigurations`

Hostname resolution is handled by the tools themselves: `darwin-rebuild switch --flake .` resolves the local hostname to a `darwinConfigurations` attribute, and `install.sh` always passes the detected hostname explicitly.

### Shared Helper Functions

`lib.nix` provides utilities used across the configuration:
- **`getHomeDirectory user system`**: Returns the appropriate home directory path (`/Users/` for Darwin, `/home/` for Linux)
- **`selectContextModule isWork homeModule workModule`**: Selects the appropriate context module based on the `isWork` flag
- **`isDarwin system`**: Boolean check if system is Darwin/macOS
- **`isLinux system`**: Boolean check if system is Linux

These helpers eliminate code duplication and provide a single source of truth for OS-specific logic.

### Layer Composition

**macOS hosts** (`builders/darwin.nix`) stack these modules:
1. `system/darwin.nix` - System settings shared by all macs (packages, users, hostname, Homebrew, macOS defaults, keyboard)
2. `contexts/system/{home,work}.nix` - Context system overrides
3. Inline module with host-specific `local.hostname`, `local.username`, packages
4. Home Manager as Darwin module, importing `contexts/home-manager/{home,work}.nix`

**Linux hosts** (`builders/home-manager.nix`) load:
1. `contexts/home-manager/{home,work}.nix` (which imports `home-manager/base.nix`)
2. Inline module setting `home.username`, `home.homeDirectory`, `home.packages`

### Context Modules

Context modules (`contexts/`) determine home vs work environments. The appropriate module is selected by the builder using `helpers.selectContextModule` based on the `isWork` flag from `definitions.nix`.

- **System context**: `contexts/system/home.nix` and `work.nix` - Context-specific system packages and settings. The `local.isWork` value is set by the builder from `definitions.nix`.
- **User context**: `contexts/home-manager/home.nix` and `work.nix` - User-level context differences.

Both home-manager context modules import `home-manager/base.nix`, which contains shared user settings (fish, fzf, program imports, dotfile symlinks). This base module is a Home Manager module, so it receives `config.home.username` and `config.home.homeDirectory` from the host wiring (set via `helpers.getHomeDirectory`).

### Host Definitions

All host metadata lives in `hosts/definitions.nix`:
```nix
{
  "cortex" = {
    system = "aarch64-darwin";
    sshPublicKey = "ssh-ed25519 AAAA... zach@cortex";  # Required; null until the host has a key
    # user = "zach";  # Optional: defaults to "zach"
    # isWork = false;  # Optional: defaults to false
    # packages = [ ];  # Optional: host-specific packages (defaults to [ ])
    # brews = [ ];  # Optional: host-specific Homebrew formulae, macOS only (defaults to [ ])
    # packageProfile = "full";  # Optional: "core", "core+dev", or "full" (default)
    # allowFlakeUpdate = true;  # Optional: false blocks install.sh -f (prod-like hosts)
    # transcribeVoiceMemos = false;  # Optional: Voice Memos transcription agent, macOS only
    # homeRepo = false;  # Optional: clone the home repo and link its Claude Code skills
    # vcs = { name = "..."; email = "..."; };  # Optional: override default identity
  };
  # ... more hosts
}
```

**Required fields** (validated at eval time - missing fields cause build failure):
- `system`
- `sshPublicKey`: the host's user public key (one line of `~/.ssh/id_ed25519.pub`), or `null`. Every non-null key is authorized on every host, so any nix machine can SSH into any other. Required-but-nullable so adding a host forces the decision. See "SSH Authorized Keys" below.

**Optional fields** (defaults applied by `validateHost`):
- `user`: Username (default: `"zach"`)
- `isWork`: Work context flag (default: `false`)
- `packageProfile`: Controls which package tier to install (default: `"full"`)
- `allowFlakeUpdate`: Whether `install.sh -f`/`-t` may update `flake.lock` on this host (default: `true`). Set to `false` on prod-like hosts (prod, the nomad Pis) so lock bumps are tested on a dev machine and arrive via a committed `flake.lock`.
- `vcs`: Override default VCS identity for git/jj
- `packages`: Host-specific additional packages (default: `[ ]`)
- `brews`: Host-specific Homebrew formulae, macOS only (default: `[ ]`). Merged by the Darwin builder with the shared list in `system/darwin.nix` and the context list in `contexts/system/`
- `transcribeVoiceMemos`: Run the local Voice Memos transcription agent (default: `false`; macOS only, enabled on MacMini). See "Voice Memo Transcription" below.
- `homeRepo`: Clone the private home repo and set it up (default: `false`; enabled on cortex, MacMini and omarchy). See "Home Repo" below.

The `isWork` flag selects which context modules to load. Add packages here rather than scattering conditionals throughout modules.

### Package Profiles

`packages/common.nix` exports tiered package profiles for different use cases:

| Profile | Contents | Use Case |
|---------|----------|----------|
| `core` | Essential CLI tools (bat, fish, helix, git, jj, etc.) | Raspberry Pi, minimal servers |
| `core+dev` | Core + development tools (LSPs, compilers, formatters) | Development without heavy packages |
| `full` | Everything (core + dev + heavy packages like pandoc) | Workstations (default) |

Profiles are selected per-host via `packageProfile` in `definitions.nix`. The `home-manager/base.nix` module reads this option and installs the appropriate package set.

### Program Configurations

Program-specific Home Manager configurations live in `home-manager/programs/`:
- `bat.nix`, `btop.nix` - Terminal utilities
- `fish/` - Shell configuration (settings, abbreviations, plugins in `default.nix`; function symlinking in `functions.nix`)
- `git.nix` - Git settings and delta pager
- `ghostty.nix`, `helix.nix` - Terminal and editor
- `jujutsu.nix`, `lazygit.nix` - VCS tools
- `ssh.nix` - SSH configuration

These are imported by `home-manager/base.nix` and apply to all hosts.

### Fish Functions

Fish functions live as real `.fish` files in `config/fish/functions/` (macOS-only functions in `config/fish/functions/darwin/`), NOT as Nix string literals. `home-manager/programs/fish/functions.nix` symlinks every file in that directory into fish's autoload path.

- **Add/edit a function**: Edit the `.fish` file directly — no Nix changes needed. Use `fish -n <file>` to syntax-check and `fish_indent` to format.
- **Do not** add function bodies to `programs.fish.functions` in Nix — that reintroduces the `''` escaping trap and makes functions untestable.
- **Tests**: `config/fish/functions/notes-test.fish` is the notes-system test suite. It runs hermetically as the `fish-functions` flake check (`nix flake check`, on Linux hosts only). Run it directly with `notes-test` in a shell, or `nix build .#checks.x86_64-linux.fish-functions`.
- **Keep `aliases` current**: `config/fish/functions/aliases.fish` is the user's cheat sheet for every abbreviation and user-facing function. Whenever you add, rename, or remove an abbreviation (`shellAbbrs` in `home-manager/programs/fish/default.nix`) or a public function (any `.fish` file not prefixed with `_`, including `darwin/`), update `aliases.fish` in the same change. macOS-only functions go in its `Darwin`-guarded section.
- Functions that need Nix-interpolated values (store paths, config options) are the exception — keep those in Nix, but prefer reading environment variables (like `$NOTES`, set from `dotfiles.notesDir`) so the function can stay a plain file.

### Claude Code Plugins (Mods)

`claude/` is a local Claude Code plugin marketplace (`claude/.claude-plugin/marketplace.json`, named `dotfiles`), one folder per mod under `claude/plugins/`. `home-manager/programs/claude.nix` links it to `~/.local/share/claude-marketplace` (a stable path — Claude Code records it in `~/.claude/settings.json`, so it must not be a store path) and an activation step installs each listed plugin at user scope.

- **Home context only**: `claude.nix` is imported by `contexts/home-manager/home.nix` (alongside the `claude-code` package), so work machines get neither claude nor the mods.
- **Only where `claude` exists**: the step looks for a `claude` binary (Nix profile, `~/.local/bin`, Homebrew) and is a no-op on hosts without one.
- **Add a mod**: copy its folder into `claude/plugins/`, list it in `marketplace.json` and in `plugins` in `claude.nix`. Don't copy the engine-generated `tsconfig.json` or `.claude-plugin/types/`.
- **Bump `version` in the mod's `plugin.json` for edits to land.** Claude Code runs installed mods from a per-version cache, so the next switch runs `claude plugin update` only when the folder's version differs from the installed one; then restart claude. Iterate on a mod in a dev-mods folder or with `claude --plugin-dir claude/plugins/<mod>` first.
- Already-installed plugins are only updated, never re-enabled, so `claude plugin disable` sticks across switches.
- `$.store` data (e.g. next-steps' lists) is per machine; it does not sync.

### Home Repo

On hosts with `homeRepo = true`, `home-manager/programs/home-repo.nix` clones `zachthieme/home` to `~/code/home` if it's missing, then runs its `make setup`, which links its Claude Code skills into `~/.claude/skills` and turns on its git hook.

- **Needs a `gh` login**: the repo is private. Without one the switch warns and carries on; run `gh auth login` and switch again.
- **Never pulls**: an existing clone is only set up again, so update it with `git pull`.
- **Opt-in per host**: leave it off servers and work machines. This repo is public, so don't describe the home repo's contents here.
- `gitleaks`, which its hook needs, is in the core packages.

### Voice Memo Transcription

On hosts with `transcribeVoiceMemos = true` (MacMini only), a launchd agent turns each new Apple Voice Memo into Markdown in `~/Documents/Voice Memo Transcripts/`. It runs fully locally: whisper.cpp (built with Metal on Apple Silicon) and the `large-v3-turbo` model. No cloud and no Homebrew.

- **Where things live**: the logic is `config/transcribe-memos/transcribe-memos.sh`, a real file. `packages/transcribe-memos.nix` wraps it with `writeShellApplication`, so its dependencies are store paths and shellcheck runs at build time. `home-manager/programs/voice-memos.nix` holds the option, the model, and the package; `system/voice-memos.nix` holds the launchd agent (nix-darwin, not Home Manager — see below). The `transcribe-memos` flake check shellchecks the script on Linux.
- **Model**: a `fetchurl` of `ggml-large-v3-turbo.bin` (1.6 GB), pinned to a commit of `ggerganov/whisper.cpp` on Hugging Face and verified against the file's Git LFS sha256. To change models, update the URL and the hash together.
- **Agent**: `org.nixos.transcribe-memos` (nix-darwin `launchd.user.agents`). It runs at load, whenever the Recordings folder changes (`WatchPaths`), and every 15 minutes as a fallback.
- **Idempotent**: a memo counts as done when some transcript's front matter has `source: "<file>.m4a"`. Deleting a transcript re-queues its memo. Renaming a memo afterwards does not create a duplicate.
- **Read-only on the container**: each memo is copied to a temp dir before ffmpeg reads it (see Full Disk Access below). `CloudRecordings.db` is copied to a temp dir before the title query, because even a `mode=ro` connection to a WAL database opens its `-shm` file.
- **Full Disk Access goes to `/bin/bash`, and only bash may open container files.** Measured under launchd, not assumed: TCC judges the binary that opens a file; children do *not* inherit the job's grant (a Nix `ls` under granted bash was denied); and the grant only counts for the binary launchd spawned (through `/bin/sh -c "exec /bin/bash …"` even bash was denied). So the plist is exactly `/bin/bash <store path>` — which is why the agent is nix-darwin's: Home Manager's `launchd.agents` always wraps in `/bin/sh -c "/bin/wait4path … && exec …"`. The script does every open in the container itself (globs, `<` redirects) and the Nix tools only see copies; metadata (`stat`, `date -r`) isn't gated. Consequences: the script must stay **bash 3.2 compatible** (no `mapfile`, `declare -A`, `${var,,}`), and must not hand a container path to any tool. Test under launchd, not a terminal (terminals have their own grant): `launchctl submit -l test -- /bin/bash <script>`, then `launchctl remove test`. Tradeoff: any launchd job that runs as you and starts `/bin/bash` also gets Full Disk Access.
- **Log**: `~/Library/Logs/transcribe-memos.log`. Run by hand with `transcribe-memos`, or trigger the agent with `launchctl kickstart gui/$(id -u)/org.nixos.transcribe-memos`.
- **Disable**: set `transcribeVoiceMemos = false` (or remove the line) and rebuild. nix-darwin unloads the agent and removes its plist. Transcripts, the log, and `~/.local/state/transcribe-memos/` stay; delete them by hand if you want. Also remove `/bin/bash` from Full Disk Access if nothing else needs it. The model stays in the store until the next GC.

### SSH Authorized Keys

`hosts/definitions.nix` exports `authorizedKeys` (every host's non-null `sshPublicKey`); the flake passes it to both builders. Both paths are additive — keys added by hand keep working:

- **macOS**: `builders/darwin.nix` sets `users.users.<user>.openssh.authorizedKeys.keys`. nix-darwin writes `/etc/ssh/nix_authorized_keys.d/<user>`, which sshd reads alongside `~/.ssh/authorized_keys`. Remote Login must be on (`services.openssh.enable`, home context).
- **Linux**: `home-manager/programs/ssh.nix` rewrites a marked `# BEGIN dotfiles` … `# END dotfiles` block inside a real `~/.ssh/authorized_keys` (mode 600) at activation. Not a `home.file` symlink: sshd's StrictModes rejects key files reached through the group-writable `/nix/store`. Lines outside the block are preserved.

Add a machine's key: `cat ~/.ssh/id_ed25519.pub` on it (`ssh-keygen -t ed25519` first if missing), paste into its `sshPublicKey`, commit, then rebuild every host that should accept it. Revoke: set it back to `null` and rebuild.

### Application Configs

Static dotfiles are organized under `config/<tool>/` and symlinked via `home.file` in `home-manager/base.nix`:
```nix
home.file = {
  ".config/aerospace".source = ../config/aerospace;
  ".config/jrnl".source = ../config/jrnl;
  ".config/ripgrep".source = ../config/ripgrep;
  # ...
};
```

### Shared Rust Build Cache (sccache)

Non-core hosts set `RUSTC_WRAPPER` to sccache, with `SCCACHE_DIR` (`dotfiles.sccacheDir`, default `~/.cache/sccache`) and `SCCACHE_CACHE_SIZE` (`dotfiles.sccacheSize`, default 20G). Compiled dependencies are reused across projects, and because sccache LRU-evicts at the size cap the cache is bounded — the shared `CARGO_TARGET_DIR` it replaced was not, which is how that reached 51 GiB.

**Do not reintroduce a shared `CARGO_TARGET_DIR`.** Cargo takes an exclusive lock on the build directory, so builds sharing one serialize (`Blocking waiting for file lock on build directory`) even across unrelated crates. sccache shares a *cache*, not a *lock*: builds stay parallel.

**Containers on this host share the cache by bind-mounting `SCCACHE_DIR`.** Verified end-to-end: a second container reached a 100% hit rate on a warm cache, and three concurrent containers all hit 100% with zero read/write errors.

```bash
docker run --user "$(id -u):$(id -g)" \
  -v "$HOME/.cache/sccache:/sccache" \
  -e SCCACHE_DIR=/sccache \
  -e RUSTC_WRAPPER=/usr/bin/sccache \
  -e CARGO_INCREMENTAL=0 \
  <image> cargo build
```

Three requirements, each of which silently costs you the cache if missed:

1. **`--user $(id -u):$(id -g)`** — without it the container writes root-owned files into the mount and the host's own sccache can no longer manage its cache. `home.activation.sccacheDir` pre-creates the directory so a `-v` against a missing path can't create it as `root:root` first.
2. **Identical build paths across containers.** The cache key includes the build paths, so a container building at `/w` will not reuse entries produced at `/build`. Containers from one image agree automatically; this is also why host builds from different worktree paths do not share with each other.
3. **`CARGO_INCREMENTAL=0`.** sccache does not cache incremental compilations. Dependencies are unaffected (cargo builds those non-incrementally regardless), but your own crates only get cached with it off.

Known limit: sccache does not coalesce *concurrent* identical compiles. N containers cold-starting together each compile the same crate once; prime the cache with a single build first if that matters.

`clean-disk --deep` drops the cache (stopping the server first, since it holds its LRU index in memory). It is deliberately not in the default tier — it is already bounded, and clearing it costs a cold recompile for everything sharing it.

## Nix Multiline String Escaping (`''...''`)

> **Note**: Fish functions no longer live in Nix strings (see "Fish Functions" above), which eliminated the main source of this pitfall. These rules still apply to the shell fragments that remain in Nix (`shellInit`, `interactiveShellInit`, activation scripts).

Nix indented strings (`''...''`) have **non-intuitive escaping** for single quotes. The rules:

| Nix source (inside `''...''`) | Output | Explanation |
|-------------------------------|--------|-------------|
| `'''` | `''` | Escape sequence for two single quotes |
| `''''` | `'''` | `'''` (escape → `''`) + `'` (literal) |
| `'''''` | `''''` | `'''` (escape → `''`) + `''` (ends string!) — **usually a bug** |

**Key rule**: `'''` is the escape sequence that produces a literal `''` in output. Each additional `'` after the escape adds one more literal quote.

**Common pitfall — empty strings in fish/shell code**:
When a fish function needs an empty string `''` as an argument (e.g., `string replace -r 'pattern' '' -- "$var"`), use exactly `'''` in the Nix source:
```nix
# CORRECT — ''' produces '' (fish empty string)
body = ''
  set -l result (string replace -r 'pattern' ''' -- "$var")
'';

# WRONG — '''' produces ''' (three quotes, causes fish glob error)
body = ''
  set -l result (string replace -r 'pattern' '''' -- "$var")
'';
```

**Other escape sequences in `''...''`**:
- `''$` → literal `$` (prevents interpolation)
- `''\` → literal `\` (prevents escape interpretation)

**When in doubt**, test with: `nix eval --expr "''your content here''"` to verify output.

## Code Style

- **Indentation**: Two spaces in Nix files
- **Attribute ordering**: Alphabetize attribute sets where practical
- **Module naming**: Follow existing patterns (`builders/<platform>.nix`, `contexts/<layer>/<context>.nix`)
- **Host keys**: Use short lowercase names in `definitions.nix`
- **Formatting**: Run `nix fmt` or `alejandra .` before committing
- **Commit messages**: Concise, lowercase subject lines describing the change (e.g., `adding uv`, `fix fish path on linux`)

## Key Principles

1. **Single Source of Truth**: Host facts (username, system, isWork) are declared only in `hosts/definitions.nix`. Downstream modules consume them via `config.local.username` or `config.home.username`. Never re-declare these values in overlay modules.

2. **No Duplication**: Use shared helper functions from `lib.nix` for any logic that appears in multiple places. OS detection, path resolution, and module selection should use helpers rather than inline logic.

3. **Layer Separation**: Keep system-level logic in `system/`, shared user config in `home-manager/base.nix`, and deltas in `contexts/`. Avoid repeating base settings in context modules.

4. **Host-Specific Packages**: Prefer adding packages to a host's `packages` list in `definitions.nix` over adding conditionals inside modules.

5. **Idempotent Modules**: Wrap side effects in `lib.mkIf` guards so they only activate on intended systems.

6. **Home Manager Integration**: On macOS, Home Manager runs as a nix-darwin module. On Linux, it's standalone. Both paths converge on the same context modules.

7. **Platform-Specific System Configs**: The `system/darwin.nix` module contains macOS system configuration (nix-darwin options). Linux hosts use standalone Home Manager without a system module.

## Adding New Hosts

1. Add entry to `hosts/definitions.nix`:
   ```nix
   "newhostname" = {
     system = "aarch64-darwin";  # or x86_64-linux, aarch64-linux
     sshPublicKey = null;        # required: the host's ~/.ssh/id_ed25519.pub, or null
     # Only override the defaults you need:
     # user = "username";        # default: "zach"
     # isWork = true;            # default: false
     # packageProfile = "core";  # default: "full"; "core" for Pi/minimal
   };
   ```
2. Hostname must match the machine's actual hostname
3. Set `sshPublicKey` to the machine's public key (or `null` until it has one)
4. Run `./install.sh` or the appropriate rebuild command

## Adding Software

**For all machines (full profile)**: Add to appropriate tier in `packages/common.nix`:
- `corePackages`: Essential CLI tools (installed on all hosts including Pi)
- `devPackages`: Development tools (LSPs, compilers, formatters)
- `heavyPackages`: Resource-intensive packages (pandoc, imagemagick, etc.)

**For one host**: Add to that host's `packages` list in `definitions.nix`

**For resource-constrained hosts**: Set `packageProfile = "core"` in `definitions.nix` to skip dev and heavy packages

**Homebrew casks/formulas** (macOS only): For a single host, add the formula to that host's `brews` list in `definitions.nix`. Otherwise add to the appropriate context module in `contexts/system/` for context-specific apps (e.g., different browsers for home vs work), or add directly to `system/darwin.nix` for all macOS machines. Note: any formula, cask or tap not declared (including manual `brew install`s) is uninstalled on the next rebuild — declare everything. App Store apps are left alone.

**Keep `homebrew.onActivation.cleanup = "none"`.** Cleanup runs as a separate `brew bundle cleanup --force --no-mas` step in `system/darwin.nix`. nix-darwin's own `"uninstall"` uses `brew bundle --force-cleanup`, which deletes every App Store app not in `masApps` and ignores `HOMEBREW_BUNDLE_CLEANUP_NO_MAS` (nix-darwin/nix-darwin#1860).

`onActivation.autoUpdate = true` and `onActivation.upgrade = true` (both off by default in nix-darwin) keep Homebrew current: every rebuild refreshes brew and its formula index, then upgrades declared packages rather than only installing missing ones. Without them the Homebrew layer drifts silently — brew itself sat at 5.1.7 from April until 2026-07-26, which is what broke activation. Tradeoff: brew is not pinned by `flake.lock`, so a rebuild's Homebrew result depends on when it ran. `brew outdated` can still list transitive dependencies of declared packages; upgrades target Brewfile entries, not their deps.

**Third-party taps need `trusted = true`.** Homebrew 6.0.0 enabled `HOMEBREW_REQUIRE_TAP_TRUST`, which skips non-official taps unless trusted — silently for casks, fatally for formulae. Declare them in submodule form:
```nix
homebrew.taps = [
  {
    name = "siderolabs/tap";
    trusted = true;
  }
];
```
Official taps are always trusted, and fully-qualified brews/casks (`user/repo/name`) default to `trusted = true`, so only the taps themselves need this.

## Common Patterns

**Access host username in system module**:
```nix
config.local.username
```

**Access username in Home Manager module**:
```nix
config.home.username
```

**Conditional logic based on work context**:
```nix
lib.mkIf config.local.isWork {
  # work-specific settings
}
```

**Use helper functions in builders** (when creating new builders or modifying existing ones):
```nix
{ helpers, ... }:  # Accept helpers as parameter
# ...
let
  homeDir = helpers.getHomeDirectory user system;
  contextModule = helpers.selectContextModule isWork homeModule workModule;
in
# ...
```

**OS detection in modules** (use standard library functions):
```nix
lib.mkIf pkgs.stdenv.isDarwin {
  # Darwin-specific settings
}

lib.mkIf pkgs.stdenv.isLinux {
  # Linux-specific settings
}
```

**Add dotfiles for a new tool**:
1. Create `config/<tool>/` directory for static configs
2. Add symlink in `home-manager/base.nix` or context module:
   ```nix
   home.file.".config/<tool>".source = ../config/<tool>;
   ```

**Add a new program module** (for tools with Home Manager options):
1. Create `home-manager/programs/<tool>.nix`
2. Import it in `home-manager/base.nix`:
   ```nix
   imports = [
     ./programs/<tool>.nix
   ];
   ```

**Configure Fish shell** (prefer declarative Home Manager options over shell scripts):
```nix
programs.fish = {
  enable = true;

  # Shell-level initialization (runs in all fish shells)
  shellInit = ''
    set -g fish_greeting
  '';

  # Interactive shell initialization only
  interactiveShellInit = ''
    fish_vi_key_bindings
    set -g fish_term24bit 1
  '';

  # Abbreviations (preferred over inline abbr commands)
  shellAbbrs = {
    vi = "hx";
    gs = "git status";
  };
};

# Functions do NOT go here — add a .fish file to config/fish/functions/
# instead (see "Fish Functions" above); functions.nix symlinks it automatically.

# Use native integrations for tools
programs.carapace.enable = true;
programs.carapace.enableFishIntegration = true;
programs.fzf.enableFishIntegration = true;
programs.zoxide.enableFishIntegration = true;
```

## Platform Differences

### Home Manager Backup File Extension

When Home Manager encounters existing files that would be clobbered, the backup mechanism differs by platform:

**macOS (nix-darwin module)**: Use `home-manager.backupFileExtension` in the darwin module config:
```nix
# In builders/darwin.nix
home-manager.backupFileExtension = "backup";
```

**Linux (standalone Home Manager)**: The `home.backupFileExtension` option does NOT exist. Instead, use the `-b` flag in the command line:
```bash
home-manager switch -b backup --flake .#hostname
```

This is handled automatically in `install.sh` for Linux hosts.

### Linux Home Manager PATH

On standalone Home Manager (Linux), packages are installed to a different location than macOS:

**Linux**: `~/.local/state/nix/profiles/home-manager/home-path/bin`
**macOS**: Managed by nix-darwin, packages available system-wide

The `install.sh` script automatically:
1. Configures `~/.bashrc` with the Home Manager PATH
2. Sources `hm-session-vars.sh` for environment variables

Fish shell has this path added via `fish_add_path` in `home-manager/programs/fish/default.nix`.

### Default Shell Change (Linux)

On Linux, changing the default shell to fish requires manual steps after installation:

```bash
echo "$HOME/.local/state/nix/profiles/home-manager/home-path/bin/fish" | sudo tee -a /etc/shells
chsh -s "$HOME/.local/state/nix/profiles/home-manager/home-path/bin/fish"
```

Then log out and back in. This cannot be automated because:
- Adding to `/etc/shells` requires sudo
- `chsh` requires the user's password interactively

The `install.sh` script prints a reminder with the exact commands to run.

### Determinate Nix

This repository uses [Determinate Nix](https://determinate.systems/nix-installer) instead of the official Nix installer:

**Why Determinate Nix?**
- Better defaults: Flakes and nix-command enabled out of the box
- Improved error messages and user experience
- Automatic garbage collection configuration
- Reliable uninstall process
- Commercial support available

**Impact on Configuration:**
The `system/darwin.nix` module sets `nix.enable = false` to prevent nix-darwin from managing Nix itself:
```nix
# Disable nix-darwin's Nix management when using Determinate Nix
nix.enable = false;
# Required even with nix.enable = false for nix.conf generation
nix.package = pkgs.nix;
```

This avoids conflicts between nix-darwin's Nix management and Determinate's own management.

### Nix Performance Optimization

The `home-manager/base.nix` configures optimal Nix settings for both platforms:

**Automatic settings** (applied via Home Manager):
- `max-jobs = "auto"` - Use all CPU cores for parallel builds
- `auto-optimise-store = true` - Deduplicate files via hard links (Linux only)
- `extra-substituters` - nix-community binary cache for faster installs
- `extra-trusted-public-keys` - Keys for the community cache

**Automatic trusted-users setup** (handled by `install.sh`):

The install script automatically adds the current user to `trusted-users` and restarts the nix-daemon. This allows using extra substituters without warnings.

- **Determinate Nix**: Writes to `/etc/nix/nix.custom.conf` (detected via include directive in `nix.conf`). This file persists across `nix.conf` rewrites.
- **Standard Nix**: Writes directly to `/etc/nix/nix.conf`.

### Nix Experimental Features

The `install.sh` script uses explicit `--extra-experimental-features` flags rather than the `NIX_CONFIG` environment variable because:
- Standard Nix installations (non-Determinate) don't enable flakes/nix-command by default
- The `NIX_CONFIG` env var isn't reliably respected across all Nix versions (discovered on Raspberry Pi with Nix 2.25.3)
- Explicit flags work consistently across Nix 2.4+ and Determinate Nix

The script defines a `NIX_FLAGS` array and uses it for all `nix` commands:
```bash
NIX_FLAGS=(--extra-experimental-features nix-command --extra-experimental-features flakes)
nix "${NIX_FLAGS[@]}" profile add nixpkgs#home-manager
```

### Updating Dependencies (flake.lock)

**Update only the personal tools and rebuild (the common case):**
```bash
./install.sh --tools  # or -t
```

This runs `nix flake update pike tick wen grove claude-code hey-cli`, which leaves
`nixpkgs` pinned. Because those tools `follows` the pinned nixpkgs, nothing but
the changed tools rebuilds — no full-world recompile. Use this to pick up a new
`claude`/`wen`/`pike`. It shows a diff and prompts before rebuilding, just like `-f`.

**Update all inputs and rebuild (periodic full update):**
```bash
./install.sh --flake-update  # or -f
```

This will:
1. Run `nix flake update` to update all inputs in `flake.lock` (including nixpkgs and the personal tools)
2. Show a diff of changes for review
3. Prompt for confirmation before rebuilding
4. If you decline, the lock file changes remain (use `jj restore flake.lock` to revert)

Because `-f` bumps `nixpkgs` (unstable), expect a large rebuild. Prefer `-t` unless
you specifically want nixpkgs/home-manager security updates.

Without `-t` or `-f`, `./install.sh` never touches `flake.lock` — rebuilds are reproducible from the committed lock.

**Prod-like hosts** (prod) set `allowFlakeUpdate = false` in `definitions.nix`; both `install.sh -f` and `-t` refuse to run there. Update the lock on a dev machine, commit, then rebuild those hosts from the committed lock.

**Manual update workflow:**
```bash
# Update all inputs
nix flake update

# Preview changes before applying
darwin-rebuild switch --dry-run --flake .#<hostname>  # macOS
home-manager switch --dry-run --flake .#<hostname>    # Linux

# Apply if satisfied
darwin-rebuild switch --flake .#<hostname>

# Rollback if something breaks
darwin-rebuild switch --rollback  # macOS
home-manager generations           # Linux: list generations
# Then activate a previous generation
```

**Update strategy:**
- Run `./install.sh -f` periodically (weekly/monthly) to get security updates
- Always review the diff before confirming
- Test on a dev machine first — enforced for hosts with `allowFlakeUpdate = false`
- Commit `flake.lock` changes after successful rebuild

### Home Manager Option Naming (as of 2025)

Some Home Manager options have been renamed. Use the new names:
- `programs.git.userName` → `programs.git.settings.user.name`
- `programs.git.userEmail` → `programs.git.settings.user.email`
- `programs.git.extraConfig` → merge into `programs.git.settings`
- `programs.git.delta.enable` → `programs.delta.enable`
- `programs.git.delta.options` → `programs.delta.options`
- `programs.ssh` requires `enableDefaultConfig = false` to suppress deprecation warnings

## Recent Refactorings

### 2025-11-04: Code Deduplication and Helper Library

**Motivation**: Eliminate duplication, establish single source of truth, prepare for multi-OS support (Ubuntu, Arch, Raspbian).

**Changes**:
1. **Created `modules/lib.nix`**: Shared helper functions for path resolution, OS detection, and module selection
2. **Eliminated home directory path duplication**: Removed identical logic from both `darwin/mk-config.nix` and `home-manager/mk-config.nix`, replaced with `helpers.getHomeDirectory`
3. **Standardized context module selection**: Replaced repeated if-then-else with `helpers.selectContextModule`
4. **Removed redundant isWork assignments**: Context system modules no longer re-set `local.isWork` since it's already defined in `definitions.nix`
5. **Made base module OS-agnostic**: Updated darwin system module to use `pkgs.stdenv.isDarwin` for conditional paths, removed "MacBook" reference.

**Impact**:
- Zero code duplication for OS detection and path resolution
- Single source of truth for all host metadata
- Easier to add support for new Linux distributions
- More maintainable and consistent codebase

### 2025-11-26: Fish Shell Configuration Modernization

**Motivation**: Migrate from zsh to fish, convert shell functions properly, and use declarative Home Manager options instead of imperative shell scripts.

**Changes**:
1. **Converted zsh functions to fish**: Migrated core functions to fish syntax (gff, k, logg, mkdd, fif, fifs, clean-disk, _fif_common)
2. **Adopted `programs.fish.functions`**: Moved all function definitions from `interactiveShellInit` string blocks to structured `programs.fish.functions` attributes with descriptions
3. **Migrated to `programs.fish.shellAbbrs`**: Converted inline `abbr -a` commands to declarative `shellAbbrs` attribute set
4. **Standardized environment variables**: Moved `COLORTERM` from fish config to `home.sessionVariables` for global availability
5. **Consolidated PATH management**: Eliminated redundant `fish_add_path` calls by using `home.sessionPath` with conditional Darwin paths via `lib.optionals`
6. **Native tool integrations**: Replaced manual carapace sourcing with `programs.carapace.enableFishIntegration`
7. **Separated shell initialization**: Distinguished between `shellInit` (all shells) and `interactiveShellInit` (interactive only)

**Impact**:
- Cleaner, more maintainable fish configuration following Home Manager best practices
- Functions are properly structured with descriptions and metadata
- Better separation between declarative config and imperative shell code
- Easier to selectively enable/disable functions or abbreviations
- Reduced code in string blocks, more native Nix attributes
- Tool integrations managed by Home Manager instead of manual sourcing

### 2025-12-21: Architecture Improvements

**Motivation**: Address issues identified in architectural review - fix bugs, improve validation, centralize identity, and clarify naming.

**Changes**:
1. **Renamed `base/` to `system/`**: The name "base" implied a shared foundation, but `darwin.nix` was macOS-specific. "system" accurately describes its role as system-level (nix-darwin) configuration.
2. **Fixed isWork bug in Darwin builder**: The `local.isWork` option was never set in the inline module, causing `config.local.isWork` to always be `false` even for work machines. Now explicitly passed from host definition.
3. **Added host validation**: `definitions.nix` now validates required fields (`system`, `user`, `isWork`) at eval time, failing fast with helpful error messages for misconfigured hosts.
4. **Centralized VCS identity**: User identity (name/email) moved from hardcoded values in `git.nix`/`jujutsu.nix` to `definitions.nix`. Default identity applied automatically; can be overridden per-host.
5. **Added `--flake-update` flag**: `install.sh` now supports `-f`/`--flake-update` to update `flake.lock` before rebuilding, with diff review and confirmation prompt.
6. **Documented Determinate Nix**: Added explanation of why Determinate Nix is used and its impact on the `nix.enable = false` setting.

**Impact**:
- Clearer module naming that reflects actual purpose
- Work machines now correctly report "Work system configuration" in activation
- Invalid host definitions fail immediately with actionable errors
- Git identity configurable per-host from single source of truth
- Simplified dependency update workflow
- Better documentation for contributors

### 2026-07-08: Fish Function Extraction, contexts/ Rename, Test/CI Hardening

**Motivation**: Address principal-engineer review findings — a 1,100-line fish application living in Nix strings, CI that masked Darwin failures, tests that never ran, an installer that silently mutated flake.lock, and the overlays/ naming collision.

**Changes**:
1. **Extracted fish functions to real files**: All function bodies moved from `programs.fish.functions` Nix strings to `config/fish/functions/*.fish` (macOS-only functions in `darwin/`). `home-manager/programs/fish/functions.nix` symlinks them into fish's autoload path. Files were generated from the existing Home Manager output, so behavior is byte-identical.
2. **Tests run everywhere**: `notes-test` executes hermetically as the `fish-functions` flake check, so `nix flake check` and CI both run the suite.
3. **CI stopped masking Darwin failures**: Darwin configs evaluate on a macOS runner and fail loudly (they use import-from-derivation and cannot be fully evaluated on Linux). CI also enforces alejandra formatting.
4. **install.sh no longer mutates flake.lock on plain runs**: The unconditional pike/tick/wen/grove update loop was folded into `-f`; `--help` documents the manual recipe for updating only the personal tools.
5. **Prod-like hosts pin the lock**: New `allowFlakeUpdate` host field (false for prod and pi-nomad1-3) makes `install.sh -f` refuse there — lock bumps must be tested on a dev machine and committed first.
6. **Renamed `overlays/` to `contexts/`**: Removed the collision with the nixpkgs-overlay meaning of "overlay" (which the flake also uses). `overlays/os/darwin.nix` merged into `system/darwin.nix` — both applied to every mac, so the split bought nothing.
7. **Consistency fixes**: `.moxide.toml` placement derives from `dotfiles.notesDir` instead of a hardcoded path; dead `packageProfile`/`packages` fallbacks removed from the builders (validateHost guarantees them).

**Impact**:
- Fish functions are editable with highlighting, lintable (`fish -n`), formattable (`fish_indent`), and tested in CI
- The Nix `'''` escaping trap is gone from day-to-day work
- A broken Darwin config now fails CI instead of passing silently
- Rebuilds without `-f` are reproducible from the committed lock
- prod and the nomad Pis can no longer take untested dependency bumps

### 2026-07-08: Bootstrap Fix, Security Defaults, Layout Flattening

**Motivation**: Second review round — a broken first-install path on macOS, an insecure-by-default TLS fallback, misleading installer diagnostics, dev dependencies leaking into the core profile, and the `modules/` layout inconsistency.

**Changes**:
1. **Fixed macOS first-install bootstrap**: `install.sh` now falls back to `nix run github:nix-darwin/nix-darwin#darwin-rebuild` when `darwin-rebuild` isn't on PATH yet (it doesn't exist until nix-darwin has activated once).
2. **Removed the `VAULT_SKIP_VERIFY` fallback**: TLS verification is on unless `secrets.fish` explicitly opts out. An absent secrets file no longer silently downgrades security.
3. **Installer surfaces eval errors**: `fetch_host_info` no longer swallows flake evaluation failures as "hostname not found" — a broken `definitions.nix` dies with the real error. Host lookup also switched from `--impure --expr getFlake` to pure `nix eval .#lib.hosts --apply`.
4. **Dev vars gated on profile**: `CARGO_TARGET_DIR`, `OPENSSL_DIR`, `OPENSSL_LIB_DIR`, and the `~/.cargo/bin` PATH entry only apply when `packageProfile != "core"` — the openssl store-path references were pulling openssl into the closure of core-profile Pis.
5. **Flattened `modules/`**: `modules/lib.nix` → `lib.nix`, `modules/hosts/definitions.nix` → `hosts/definitions.nix`, `modules/{darwin,home-manager}/mk-config.nix` → `builders/{darwin,home-manager}.nix`. Every top-level directory now names its role directly.
6. **Deleted `detect.nix`**: `builtins.getEnv` returns `""` under pure evaluation, so the `darwinConfigurations.default` alias never materialized in any real workflow — `darwin-rebuild` resolves the hostname itself and `install.sh` passes it explicitly.
7. **`NIX_FLAGS` is a bash array**: proper quoting throughout `install.sh` instead of relying on word splitting.
8. **`install.sh` linted in CI**: new `install-script` flake check runs shellcheck at warning severity via `nix flake check`.
9. **Context modules trimmed**: empty placeholder blocks (`shellAbbrs = {}`, empty package lists) removed; header comments document the extension points instead.

**Impact**:
- A fresh Mac can bootstrap from a bare `./install.sh` run
- No machine skips TLS verification unless told to, explicitly and per-machine
- Installer failures diagnose the actual problem instead of a misleading one
- Core-profile hosts (the Pis) no longer carry openssl/cargo baggage
- The 303-line bootstrap script finally has automated coverage

### 2026-07-08: Review Round 3 — Validation Gaps, macOS Portability, Declarative Drift

**Motivation**: Third review round — a typo'd `system` silently dropped a host from the flake outputs, `\s`/`\b` regexes silently no-op on BSD sed/grep, bare `hostname` breaks bootstrap when DHCP hands back an FQDN, and several layers had drifted from fully-declarative (append-only Homebrew, unmanaged GC, duplicated builder wiring).

**Changes**:
1. **`system` validated against known platforms**: `validateHost` now rejects anything outside `{aarch64,x86_64}-{darwin,linux}`. Previously a typo passed validation, matched neither `darwinHosts` nor `linuxHosts`, and the host silently vanished while `install.sh` still reported it as existing.
2. **POSIX character classes in `install.sh`**: `\s` and `\b` are GNU extensions that BSD sed/grep on macOS silently fail to match — the trusted-users sed could no-op and still report success. All regexes now use `[[:space:]]`, and `append_trusted_user` verifies the edit landed (a sed that matches nothing exits 0).
3. **Short-hostname detection**: `scutil --get LocalHostName` on macOS, `hostname -s` elsewhere. Bare `hostname` can return an FQDN (`cortex.local`) on a fresh machine — before nix-darwin has pinned the hostname, which is exactly when bootstrap runs.
4. **`install.sh -f` dies on update failure**: a failed `nix flake update` no longer degrades into a warning plus a rebuild of the stale lock the user explicitly asked to replace.
5. **Homebrew is fully declarative**: `homebrew.onActivation.cleanup = "uninstall"` — removing a cask from config now uninstalls it. Caveat: manually `brew install`ed packages are removed on the next rebuild; declare them instead.
6. **One Nix formatter**: `nixfmt` dropped from `devPackages` in favor of `alejandra` (the formatter CI enforces); stray `zsh` dropped from `corePackages`.
7. **Vault endpoint out of the repo**: the hardcoded `VAULT_ADDR` default is gone from fish config — `secrets.fish` owns `VAULT_ADDR`/`VAULT_CACERT` per machine. Machines using vault must set `VAULT_ADDR` there.
8. **Automatic GC on Linux**: `nix.gc` weekly with `--delete-older-than 30d` (Determinate Nix already handles GC on macOS). Matters most on the Pis' SD cards.
9. **Shared user-module wiring**: new `helpers.mkUserModule` replaces the duplicated inline block in both builders (username, homeDirectory, packages, vcs, packageProfile) so they can't drift.
10. **Dead CI filter removed**: the darwin eval loop no longer filters a `"default"` host that stopped existing when `detect.nix` was deleted.

**Impact**:
- Misconfigured hosts fail at eval time with the valid values listed, instead of disappearing
- `install.sh` behaves the same on BSD and GNU userlands, and proves its trusted-users edit worked
- The Homebrew layer converges to the config instead of accumulating
- Pi disk usage is bounded without manual `nix-cleanup` runs
- No internal endpoints published in the repo

### 2026-08-16: Dropped the Shared Cargo Target Dir; clean-disk Blind Spot

**Motivation**: `clean-disk` reclaimed almost nothing while the disk filled. Root cause was an interaction between two features that had never been reconciled: `base.nix` set `CARGO_TARGET_DIR` to a shared `~/.cache/cargo-target`, while `clean-disk` looked for per-project `target/` dirs under `~/code`. With the env var set, cargo never creates a project-local `target/`, so the scan matched nothing — and the shared dir grew to 51 GiB of artifacts, none touched in 14 days.

**Changes**:
1. **Removed `CARGO_TARGET_DIR` from `home-manager/base.nix`**: cargo takes an *exclusive lock on the build directory*, so two builds pointed at one shared dir serialize — `Blocking waiting for file lock on build directory` — even for entirely unrelated crates. Measured: two independent crates took 3.89s shared vs 1.70s/1.60s concurrent with separate dirs. This silently halved throughput for parallel agents and jj worktrees. It also made the cache unreclaimable, since no project owned it. `OPENSSL_DIR`/`OPENSSL_LIB_DIR` stay profile-gated as before.
2. **`clean-disk` honors `$CARGO_TARGET_DIR`** in addition to scanning `--root`, so a shared dir is still reclaimable on any host that sets one.
3. **`clean-disk` reaps abandoned `/tmp` build scratch**: `CACHEDIR.TAG`-stamped cargo dirs and `go-build*`/`go-link*`, guarded by ownership, shape, and a `--tmp-age` staleness probe that looks *inside* each dir (a directory's own mtime does not move while files within it are rewritten, so an active build can look stale from outside).
4. **`--deep` drops unbuilt Helix grammar sources**, skipping them when compiled `.so` files exist.
5. **Closing report** lists remaining consumers over 1 GiB, so drift is visible instead of silent.
6. **Replaced it with sccache**: `RUSTC_WRAPPER` + `SCCACHE_DIR`/`SCCACHE_CACHE_SIZE` on non-core hosts, with `sccache` added to `devPackages` and the cache dir pre-created at activation. Containers on this host share it by bind-mounting `SCCACHE_DIR` — see "Shared Rust Build Cache (sccache)" above for the mount recipe and its three requirements.

**Portability note**: GNU's relative `-newermt "-N days"` is not portable — `bfs` (the `find` on the Linux host) rejects it and BSD find parses it differently. With stderr silenced the failure reads as "no recent files", i.e. delete a live build dir. Use POSIX `-mtime -N`. Same class of trap as the `\s`/`\b` BSD-sed issue in `install.sh`.

**Impact**:
- Reclaimed 51 GiB on the machine that prompted this (137 GiB used → 69 GiB)
- Parallel Rust builds across agents/worktrees no longer serialize on one lock
- Build-cache growth is attributable to a project again, so it can be cleaned

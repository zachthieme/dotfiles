# Dotfiles for Multiple Machines

Automated dotfiles for macOS and Linux hosts (including Raspberry Pi), powered by Nix flakes. The repo layers system defaults, OS-specific settings, and context modules (home/work) so each machine receives the right configuration with minimal duplication.

For contributor-specific technical details, see [Repository Guidelines](./CLAUDE.md).

## Features

- **Cross-platform**: macOS via nix-darwin, Linux via standalone Home Manager
- **Fish shell**: Primary shell with vi keybindings, custom functions, and abbreviations
- **Catppuccin theming**: Consistent mocha theme across terminal, editor, and tools
- **Notes system**: Plain-markdown notes with tmux workspace, task tracking, and jj sync
- **Helix editor**: Modal editor with LSP support for Go, Nix, Zig, C/C++, Bash, Markdown, and more
- **Modern CLI tools**: eza, bat, fzf, zoxide, ripgrep, fd, jujutsu, lazygit

## Quick Start

```bash
# Clone and run install script (auto-detects host)
./install.sh
```

The script will:

1. Install Nix (via Determinate Systems installer) if needed
2. Install Homebrew on macOS if needed
3. Apply the appropriate flake configuration
4. Configure shell PATH for Home Manager on Linux

## Repository Layout

```
system/              # Platform-specific system configs (darwin.nix for macOS)
config/              # Static dotfiles symlinked into the home directory
  aerospace/         # macOS tiling window manager
  jrnl/              # Journal CLI config
  moxide/            # Markdown-oxide LSP config (symlinked into the notes vault)
  terminfo/          # Terminal capabilities (ghostty)
docs/                # Plans and design notes
home-manager/        # Home Manager modules
  base.nix           # Shared user config (programs, dotfiles, env vars)
  programs/          # Per-program configs (fish, git, helix, etc.)
config/fish/functions/ # Fish functions as real .fish files (autoloaded)
lib.nix              # Shared helper functions
hosts/               # Host definitions (definitions.nix)
builders/            # Configuration builders (darwin.nix, home-manager.nix)
contexts/            # home vs work overrides (system + home-manager)
packages/            # Shared package profiles
scripts/             # check-eval.sh (local eval gate), review.sh (rubric checker)
docs/                # Design notes + review-rubric.md
flake.nix            # Entry point
install.sh           # Bootstrap script
install-remote.sh    # Run install.sh on every host, in tmux
```

## Supported Hosts

Hosts are defined in `hosts/definitions.nix`. Current hosts include:

| Host                 | System         | Context | Profile |
| -------------------- | -------------- | ------- | ------- |
| cortex               | aarch64-darwin | home    | full    |
| MacMini              | aarch64-darwin | home    | full    |
| zthieme34911         | aarch64-darwin | work    | full    |
| prod, dev, util      | x86_64-linux   | home    | full    |
| claude               | x86_64-linux   | home    | full    |
| omarchy              | x86_64-linux   | home    | full    |
| omni                 | aarch64-linux  | home    | core    |

## Common Tasks

### Rebuild after edits

**macOS:**

```bash
darwin-rebuild switch --flake .#<hostname>
darwin-rebuild switch --flake .          # Uses detected hostname
```

**Linux:**

```bash
home-manager switch -b backup --flake .#<hostname>
```

### Update every host

`install-remote.sh` runs `install.sh` on every host in `hosts/definitions.nix`
(or just the ones named), except work hosts (`isWork = true`). On each host it opens a detached tmux session,
`install-remote`, pulls the latest dotfiles (jj or git), runs `./install.sh`,
then watches all the sessions and flags any that are waiting for input.

```bash
./install-remote.sh                 # all hosts
./install-remote.sh -t dev omni     # install.sh -t, on two hosts
./install-remote.sh status -w       # watch the sessions again
./install-remote.sh attach omni     # answer a prompt; detach with Ctrl-b d
./install-remote.sh clean           # close finished sessions
```

Hosts are reached at their `sshHost` (default: the host's name), with key
login. The runs keep going if the watcher stops or the Mac sleeps.

### Add a new host

1. Add entry to `hosts/definitions.nix`:
   ```nix
   "myhostname" = {
     system = "aarch64-darwin";  # or aarch64-linux, x86_64-linux
     user = "myuser";
     isWork = false;
     packages = [ ];
     # gui = false;  # headless hosts: skip GUI apps (e.g. ghostty)
   };
   ```
2. Ensure hostname matches the machine's actual hostname
3. Run `./install.sh`

### Add software

- **All machines**: Add to the appropriate tier in `packages/common.nix` (`corePackages`, `devPackages`, or `heavyPackages`)
- **One host**: Add to that host's `packages` list in `definitions.nix`
- **macOS Homebrew**: Add to `system/darwin.nix` or context modules in `contexts/system/`

### Add dotfiles for a tool

1. Create `config/<tool>/` with your config files
2. Add symlink in `home-manager/base.nix`:
   ```nix
   home.file.".config/<tool>".source = ../config/<tool>;
   ```

### Add a program module

For tools with Home Manager options:

1. Create `home-manager/programs/<tool>.nix`
2. Import in `home-manager/base.nix`

## Notes System

A plain-markdown notes system built around [pike](https://github.com/zachthieme/pike), [wen](https://github.com/zachthieme/wen), helix, fish functions, and tmux. Notes live in `~/CloudDocs/Notes` (set via `$NOTES`) and are synced with jujutsu.

The tools each handle a different part of the workflow:

- **Pike** extracts tasks from markdown files and displays them in a live dashboard with preconfigured views (priority, overdue, upcoming, delegated, etc.)
- **Wen** shows a terminal calendar with due dates from pike highlighted inline
- **Helix** provides keybindings for toggling task checkboxes and creating linked notes from selected text
- **Fish functions** create templated notes and handle search, sync, and workspace management
- **Tmux** ties everything into a multi-pane workspace via `nw`

### Workspace

Run `nw` to open a tmux workspace with four windows:

| Window | Contents |
| --- | --- |
| **daily** | Pike priority view + wen calendar (top), daily note in editor + tick countdown (bottom) |
| **tasks** | Full pike dashboard with all configured views |
| **ssh** | Shell for ssh sessions |
| **shell** | General-purpose shell |

A small pane in the daily window runs `notes-sync` hourly while the session is open, and `nw` runs a final sync on exit (`nwk` kills the session).

### Tasks

Tasks are plain markdown checkboxes annotated with `@tags` and `@due()` dates:

```markdown
- [ ] Implement feature @due(2026-03-15) @weekly
- [x] Fix bug @due(2026-02-28) @completed(2026-02-27)
```

Pike queries these across all notes. Views are configured in `home-manager/programs/pike.nix`:

| View | Query | Purpose |
| --- | --- | --- |
| Priority | `open and ((@weekly or @today) or (@due <= today))` | Tasks to focus on now |
| Overdue | `open and @due < today` | Past-due tasks |
| Next 3 Days | `open and @due >= today and @due <= today+3d` | Upcoming deadlines |
| Talk | `open and @talk` | Items to discuss with someone |
| Delegated | `open and @delegated` | Waiting on others |
| Horizon | `@risk or @horizon` | Longer-term concerns |

### Helix Integration

Keybindings for working with notes in helix (`home-manager/programs/helix.nix`):

| Binding | Action |
| --- | --- |
| `space x` | Toggle task completion — checks/unchecks the box and stamps `@completed(YYYY-MM-DD)` |
| `space t` | Toggle checkbox formatting on a line (list item ↔ task) |
| `space T` | Insert pike task list scoped to the current file |
| `space o p` | Create a person note from the `[[wikilink]]` under the cursor |
| `space o j` | Create a project note |
| `space o c` | Create a company note |
| `space o a` | Create an ADR |
| `space o d` | Create a decision document |
| `space o i` | Create an incident report |
| `space o t` | Create or open today's daily note |

Each wikilink-based `space o` binding is a single keyboard macro (helix does not allow macros inside command sequences), e.g. for projects:

```
"@mi[:pipe<space>_hx_ensure_note<space>project<ret>;:write<ret>"
```

The macro replays `mi[` to select the contents of the innermost `[...]` pair around the cursor, so the bindings work from anywhere inside a `[[wikilink]]` — no manual selection needed; with no surrounding brackets, the current selection is used instead. The selected text is then piped through `_hx_ensure_note`, which creates the note from a template if it doesn't exist and echoes the text back unchanged, leaving the buffer untouched. The trailing `;` collapses the selection, and `:write` saves the buffer so the LSP re-indexes and the new note's reference resolves immediately.

### Note Templates

Fish functions create markdown files with YAML frontmatter (UUID id, aliases, tags) in organized subdirectories:

| Function | Directory | Purpose |
| --- | --- | --- |
| `daily` | `daily/` | Today's daily note (creates or opens existing) |
| `weekly` | `reviews/` | Weekly review (wins, challenges, priorities) |
| `monthly` | `monthly/` | Monthly review (highlights, completed, priorities) |
| `quarterly` | `quarterly/` | Quarterly review (goals, accomplishments, learnings) |
| `person <name>` | `people/` | Person profile |
| `project <name>` | `projects/` | Project with goals, stakeholders, decisions, risks |
| `company <name>` | `companies/` | Company research (leadership, culture, tech stack) |
| `adr <title>` | `decisions/` | Architecture decision record |
| `decision <title>` | `decisions/` | Decision document with options and tradeoffs |
| `incident <title>` | `incidents/` | Incident report with timeline and action items |
| `review [weekly\|monthly\|quarterly]` | `reviews/` | Review pre-filled with completed/overdue tasks for LLM analysis |

### Search and Navigation

| Command | Description |
| --- | --- |
| `notes` (or `n`) | Fuzzy-find notes with bat preview, or create a new note from the search query |
| `sn [-n]` | Full-text search inside notes with ripgrep, jump to matching line (`-n` disables preview) |
| `pike -q "query"` | One-shot task query to stdout (e.g. `pike -q "open and @talk"`) |

### Abbreviations

| Alias | Expands to | Description |
| ----- | --- | --- |
| `n` | `notes` | Fuzzy-find/create notes |
| `fw` | `pike -w Priority` | Priority tasks (weekly + today) |
| `fo` | `pike -w Overdue` | Overdue tasks |
| `fu` | `pike -w 'Next 3 Days'` | Upcoming deadlines |
| `td` | `pike --summary` | Task count summary |

### Syncing

`notes-sync` keeps the vault in sync both ways with jujutsu: it fetches the remote, rebases your local edits onto `main@origin` (a 3-way merge — non-overlapping changes, even within one file, combine automatically), commits your changes with a timestamp, and pushes. A true line-level conflict stops the sync **without pushing** and leaves the working copy with markers for `jj resolve`; the unattended hourly run also refuses to commit over an unresolved conflict. The `nw` workspace calls it automatically every hour and on exit.

## Fish Shell Functions

Other fish functions beyond the notes system:

| Function              | Description                        |
| --------------------- | ---------------------------------- |
| `logg`                | Interactive git log explorer       |
| `gff <file>`          | Git file history browser           |
| `fif`, `fifs`        | Find-in-files with fzf             |
| `k`                   | Interactive process killer         |
| `mkdd`                | Create directory with today's date |
| `clean-disk`          | Reclaim root-disk space (Nix GC + caches) |

Run `aliases` to see all abbreviations and functions in the shell.

## Validation

```bash
nix flake check                                    # Schema + fish/notes test suite + shellcheck
./scripts/check-eval.sh                            # Local eval gate: evaluate this host's config before committing
darwin-rebuild switch --dry-run --flake .#host    # Preview macOS changes
home-manager switch --dry-run --flake .#host      # Preview Linux changes
```

## Troubleshooting

- **Rebuild fails**: Re-run with `--show-trace` for detailed errors
- **Shell not fish after install**: Run the commands printed by install.sh to change default shell
- **`notes-sync` reports a conflict**: The remote and your local edits changed the same lines. `cd $NOTES`, run `jj resolve --list`, fix the file, `jj squash --into @-`, then re-run `notes-sync`

## Key Design Principles

1. **Single source of truth**: Host metadata only in `definitions.nix`
2. **Layer separation**: System settings in `system/`, deltas in `contexts/`
3. **No duplication**: Shared logic in `lib.nix`
4. **Declarative config**: Prefer Home Manager options over shell scripts

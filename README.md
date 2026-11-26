# dotfiles

One declarative description of the machine, applied by
[`mise bootstrap`](https://mise.jdx.dev/bootstrap.html): system packages,
dotfile symlinks, services, login shell and tools.

| File | Role |
|---|---|
| [`mise.toml`](mise.toml) → [`home/.config/mise/config.toml`](home/.config/mise/config.toml) | the cross-platform half: tools, env, packages, dotfiles |
| [`config.linux.toml`](home/.config/mise/config.linux.toml) | the Linux-only half: the openchamber web UI, the 1Password apt source, the `op-ssh-agent` systemd unit, script and directories. mise loads it only on Linux |
| [`config.macos.toml`](home/.config/mise/config.macos.toml) | the macOS-only half: the `~/.1password/agent.sock` symlink to the 1Password app's socket. mise loads it only on macOS |
| [`miserc.toml`](home/.config/mise/miserc.toml) | `auto_env = true` — the switch that activates `config.<os>.toml` by platform. It must live here, not under `[settings]`: these settings are read *before* any config file |
| `home/` | everything that lands in `$HOME`, at the path it has there |
| [`systemd/`](systemd/) | the op-ssh-agent unit and its script, deployed by `config.linux.toml` |
| [`.mise/tasks/`](.mise/tasks/) | project tasks; today just `set-op-service-account-token` |

Requires mise 2026.11.4 or newer.

## Setup

The same three steps on every machine, after a clone:

```sh
make install                                                # 1. the whole machine, ending with the openchamber server (Linux only)
mise run set-op-service-account-token <token>               # 2. the 1Password token
# 3. close the terminal, open a new one
```

Step 2 is the only per-machine secret (see *Secrets* below), and step 3 is not
ritual: the `opencode` alias and `SSH_AUTH_SOCK` are read when the shell
starts, so a tab opened before the install cannot know about them. On Linux,
`make install` finishes by starting the openchamber server in the background
(`make serve` does just that): it listens on <http://localhost:52000>, logs to
`~/.local/state/openchamber/serve.log`, and is stopped with
`pkill -f 'openchamber serve'`. It is the one setup step that is WSL-only — the
package behind it is declared in `config.linux.toml`, so on macOS `make serve`
says there is nothing to start.

### 0. Prerequisites, per OS

**Linux (WSL Ubuntu).** Nothing beyond `git`, `curl` and `make` — Ubuntu's
WSL image has all three; otherwise `sudo apt install git curl make`. On the
first WSL boot answer the useradd prompts before starting.

**macOS.** Xcode Command Line Tools first — on a clean mac `git` and `curl`
are stubs whose first call pops up the GUI installer, so launch it explicitly
and wait:

```sh
xcode-select --install
```

Homebrew and mise then install themselves via `make install` (the Makefile
installs brew, then mise through brew; on Linux it uses the official mise
install script).

**GitHub token (both OSes, recommended).** `[tools]` is almost entirely on
`latest`, so mise hits `api.github.com` for version lists, where anonymous
access gets 60 requests per hour. Normally the token comes from an
authenticated `gh` (`github.credential_command` in `[settings]`); on a fresh
machine export `GITHUB_TOKEN` yourself before step 1. Without it bootstrap
does not fail, it just drowns in `429`s and retries.

### 1. Clone over https

There are no ssh keys on a fresh machine yet, so not `git@`:

```sh
git clone https://git.netcracker.com/mako0216/dotfiles.git ~/dotfiles
cd ~/dotfiles
```

(The GitHub mirror <https://github.com/mako0000/dotfiles.git> is a plain
mirror; if it is in sync it clones anonymously. Later, once the keys work:
`git remote set-url origin git@git.netcracker.com:mako0216/dotfiles.git`.)

### 2. `make install`

Run it **from `~/dotfiles`** — the `[dotfiles]` sources are relative and mise
resolves them against whichever config file it loaded through; see *What
lives where*. What happens, in order:

| | Linux | macOS |
|---|---|---|
| Makefile | mise via the install script, then `make serve` starts the openchamber server | Homebrew (**asks for a password**), then `brew install mise`; `make serve` reports nothing to start |
| `[bootstrap.packages]` | `apt:` entries install — zsh, `1password-cli` (its apt source is declared in `config.linux.toml`), `openssh-client`. `brew:` entries there are skipped, not failed | the reverse: `brew:` entries install, every `apt:` row is reported `skipped` |
| `config.linux.toml` | loaded: the openchamber web UI in `[tools]`, the apt source, `~/.config/systemd/user`, the op-ssh-agent unit + script, the service enabled and started | not read at all |
| `config.macos.toml` | not read at all | loaded: `~/.1password/agent.sock` linked to the 1Password app's socket |
| `[bootstrap.repos]` | oh-my-zsh clone — only its plugin files are used | same |
| `[dotfiles]` | symlinks `~/.config/mise/*`, `~/.config/zsh/rc.zsh` (+ the one `source` line in `.zshrc`), `~/.gitconfig`, `~/.local/bin/opencode`, …, and renders `~/.config/opencode/opencode.jsonc` (`mode = "template"`): its `mcp` block is `{% if os() == "linux" %}`, so the SharePoint MCP server is declared here only | same, except the rendered `opencode.jsonc` has no `mcp` block at all — on a Mac the SharePoint server does not exist, rather than being there and disabled |
| `[bootstrap.user]` | login shell set to zsh | same |
| `mise install` | the whole toolset — the longest part | same |

A single command, if mise is already on the machine:

```sh
mise bootstrap --from https://git.netcracker.com/mako0216/dotfiles.git \
  --from-dir ~/dotfiles --config-dir home/.config/mise --yes
```

### 3. The service account token

```sh
mise run set-op-service-account-token <token>
# then: fc -R -1   — drops the line from zsh history
```

The task verifies the token against the `work` vault and only then writes it
to `~/.config/op/ssh-agent.env` (0600). This file is deliberately **not in the
repo** — it is the one thing every machine gets by hand. Nothing has to be
restarted: `op-ssh-agent` retries every 3 seconds (`StartLimitIntervalSec=0`),
so the agent comes up on its own the moment the file appears. Until it does,
the unit sits in `activating` and its journal names this exact command:

```sh
systemctl --user is-active op-ssh-agent    # → active
ssh-add -l                                 # → your work key
```

### 4. A new terminal

Close the tab and open a new one (or `exec zsh -l`). If the install was run
from bash — a fresh Ubuntu's default — that shell never reads `rc.zsh` at
all; any zsh from now on gets everything.

Check-up afterwards: `mise bootstrap status` — every declarative line should
read `installed`/`applied`.

## Secrets — one 1Password service account

Everything sensitive comes from the **`work` vault** through the `op` CLI with
a **dedicated service account token**, never a personal `op` session (a
personal session needs interactive 2FA, which no service or wrapper can
answer). `OP_SERVICE_ACCOUNT_TOKEN` in the environment beats any session, and
the machine stays `op signout`ed.

| Secret | How it arrives |
|---|---|
| SSH key `gitlab-work-ssh-key` | **Linux:** the `op-ssh-agent` systemd user service — a real ssh-agent on the conventional socket `~/.1password/agent.sock`, fed by `op` with the token. **macOS:** nothing to install — the 1Password desktop app is the agent, and does not even need `op`; it serves its socket inside its group container, so `config.macos.toml` symlinks `~/.1password/agent.sock` to it. `SSH_AUTH_SOCK` is exported by `rc.zsh` on both |
| LiteLLM API key (`op://work/LiteLLM/credential`) | [`home/.local/bin/opencode`](home/.local/bin/opencode) — a wrapper that reads the key with the token and execs the mise shim with `--standalone`. `rc.zsh` aliases `opencode` to it (an alias, not PATH shadowing: `mise activate` fronts the real tool paths) |
| NetCracker domain login (`op://work/Nc domain/username`, `/password`) | [`home/.local/bin/sharepoint-mcp`](home/.local/bin/sharepoint-mcp) — the SharePoint MCP server is started by this launcher instead of `npx`: `mcp.servers.*.environment` only expands `{env:NAME}`, never a command substitution, so the process that starts the server has to inject `SP_USERNAME`/`SP_PASSWORD` itself |

The token itself lives only in `~/.config/op/ssh-agent.env`. Rotate it in
1Password, then re-run the step-3 task on each machine.

`fnox` and its `op` provider are no longer part of any flow: the provider
authenticates through a personal session, which no longer exists, so
`fnox exec -- opencode` asks for `op signin` — use plain `opencode` instead.

On Linux the `op` CLI comes from `apt:1password-cli`. On macOS install the
1Password app plus `brew install 1password-cli` (the `brew-cask:` line in
`[bootstrap.packages]` is commented until the Mac is the machine in use).

## What is left to do by hand

The repo describes the machine, not the accounts:

- logins: `gh auth login`, `glab auth login`, claude, codex
- `~/.config/zsh/local.zsh` — the one shell file deliberately untracked,
  sourced last by `rc.zsh`; it holds exports like
  `CODEX_GITHUB_PERSONAL_ACCESS_TOKEN` and `YANDEX_TRACKER_MCP_TOKEN`. This
  repo is public, so nothing secret can live in it
- `~/.kube`, `~/.docker` and the rest of the client state
- first launch of Docker and 1Password — they ask for permissions

## Commands

```sh
make install                                   # mise (and brew on macOS), then bootstrap
make serve                                     # the openchamber server on :52000 (Linux; a notice on macOS)
mise bootstrap --yes                           # apply the config
mise bootstrap --dry-run                       # see what would change
mise bootstrap plan                            # what apply would do, by part
mise bootstrap status                          # state of every declarative part
mise bootstrap --only tools                    # apply just one part
mise upgrade                                   # update the [tools] half
mise run set-op-service-account-token <token>  # step 2 of the setup
mise tasks log <task>                          # saved output of the last run
```

To add a tool — a line in `[tools]`, then `mise install`. To add a system
package — `mise bootstrap packages use apt:foo` (or `brew:`). To pull a
changed dotfile into the repo — `mise bootstrap dotfiles add ~/.foo`, and
look at what arrived before committing: the command copies the whole file and
this repo is public. Nothing secret belongs in it — that is what 1Password is
for.

## The shell

`~/.zshrc` is generated and holds exactly one line — it sources
[`rc.zsh`](home/.config/zsh/rc.zsh), where the whole config lives, `mise
activate` included. Two things it exports matter for the above:
`SSH_AUTH_SOCK` (the 1Password agent socket) and the `opencode` alias for the
wrapper. Both are read at shell start, hence setup step 3.

There is no oh-my-zsh framework here, but its plugins are still used: `git`,
`vi-mode` and `eza` are ordinary zsh scripts sourced straight out of the clone
(`[bootstrap.repos]`); what is skipped is themes, `plugins=()` and the
updater. The prompt is [starship](home/.config/starship.toml), configured to
look like the `robbyrussell` theme it replaced.

## What lives where

`~/.config/mise` is a directory of symlinks into `home/.config/mise`
(`--config-dir`), so the tools are global from any directory. But `mise
bootstrap` has to run **from `~/dotfiles`**: the `[dotfiles]` sources are
relative, and from elsewhere mise resolves them against the wrong root and
every source "disappears". Absolute paths do not help either — CI does not
live in `~/dotfiles`.

The repo-root `mise.toml`, `mise.linux.toml`, `mise.macos.toml` and `.miserc.toml`
symlinks exist so a run from `~/dotfiles` finds every piece of the config on its very
first bootstrap, before `~/.config/mise` exists.

| Section | What it describes |
|---|---|
| `[tools]` | Languages and CLI utilities: registry, `npm:`, `pipx:`, `github:`, `http:` backends |
| `[env]` | `SSH_AUTH_SOCK`; the corporate CA paths, `os = "linux"` guarded (they are `/mnt/c` mounts) |
| `[bootstrap.packages]` | System packages, keyed by manager — a manager absent on the host is skipped, which is what lets one file serve both OSes |
| `[dotfiles]` | The symlink list into `home/`, plus the one `.zshrc` line |
| `[bootstrap.services.mise-tool-update]` | builtin hourly tool check |
| `config.linux.toml` | everything Linux-only: the openchamber `[tools]` entry, the 1password apt source, the systemd directories/files and the `op-ssh-agent` service |
| `config.macos.toml` | everything macOS-only: the `~/.1password/agent.sock` symlink |

## Agent skills

Two sources feed OpenCode, and only one of them is this repo.

The **own** skills — the NetCracker workflows — live in a separate repo
(`~/mako-agent-workflows`), whose `install.sh` symlinks `skills/`, `agents/`,
`commands/` and `tools/` into `~/.config/opencode`. Nothing here touches them.

The **borrowed** skills are [mattpocock/skills](https://github.com/mattpocock/skills),
vendored by the [skills CLI](https://skills.sh) into `.agents/skills/` — real
files, not a submodule, so they can be edited in place. `skills-lock.json`
beside them pins every skill by content hash, and it is committed: that is what
makes the vendor tree reviewable and `npx skills update` a diff instead of a
surprise.

```bash
cd ~/dotfiles
npx skills add mattpocock/skills --skill '*' -a opencode -y   # add or re-vendor
npx skills update -y                                          # bump to upstream
npx skills list                                               # what is installed
```

`.agents/skills` would be auto-discovered **only inside this repo** — it is a
*project* source. The `"skills"` array in
[home/.config/opencode/opencode.jsonc](home/.config/opencode/opencode.jsonc)
registers the same directory as a named source, which is merged across configs
and wins precedence, so every project sees these files. It is a `~/dotfiles`
path, so the clone has to stay where `make install` put it.

`setup-matt-pocock-skills` is meant to be run once **per project** before the
engineering skills it configures (issue tracker, triage labels, doc layout).

## Neovim

The LazyVim config under `home/.config/nvim/` is kept in the repo but not
currently linked — `~/.vimrc` is the tracked file today.

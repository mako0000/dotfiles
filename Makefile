.PHONY: install serve brew mise

# The Makefile exists only to install mise, the one piece mise cannot install
# for itself — and, on macOS, its dependency, Homebrew. Everything else is
# declared in mise.toml, and the commands are mise's own: `mise bootstrap`,
# `mise upgrade`, `mise run lint` (defined in .mise.toml, so it only exists
# inside this repo).
#
# macOS: install Homebrew if missing, then mise via brew.
# Linux: install mise with the official install script.
#
# `install` ends by starting the openchamber server (`make serve`), the last
# step of the setup — on Linux only: the package behind it is declared in
# config.linux.toml, so on macOS the target has nothing to run.

OS := $(shell uname -s)

install: mise
	mise bootstrap --yes
	$(MAKE) serve

# `mise exec` rather than a bare `openchamber`: the recipe is a separate shell
# that never sources rc.zsh, so it has no `mise activate` — mise has to put the
# npm:@openchamber/web shim on PATH itself.
#
# Started as a daemon so `make install` returns instead of holding the terminal:
# `nohup` + `&` detach it from the recipe's shell (which make kills the moment
# the line finishes), the log takes its output, /dev/null its stdin. It is not a
# supervised service: stop it with `pkill -f 'openchamber serve'`. A second
# `make serve` is a no-op rather than a second server failing to bind, and the
# `[0]` in the pgrep pattern keeps it from matching this very recipe's shell,
# whose command line contains the same text.
#
# On macOS the target is only a message: the npm:@openchamber/web package is
# declared in config.linux.toml, so no shim is installed to run and the check
# below would fail the install for something that was never meant to be here.
ifeq ($(OS),Darwin)
serve:
	@echo "make serve: openchamber is Linux-only (config.linux.toml) — nothing to start"
else
SERVE_LOG := $(HOME)/.local/state/openchamber/serve.log

serve:
	@mise exec -- command -v openchamber >/dev/null || { \
	  echo "make serve: no openchamber on the mise PATH — run 'make install' (or 'mise install') first"; exit 1; }
	@mkdir -p $(dir $(SERVE_LOG))
	@if pgrep -f 'openchamber serve --port 5200[0]' >/dev/null 2>&1; then \
	  echo "openchamber serve: already running (log $(SERVE_LOG))"; \
	else \
	  nohup mise exec -- openchamber serve --port 52000 >>$(SERVE_LOG) 2>&1 </dev/null & \
	  echo "openchamber serve: http://localhost:52000 (pid $$!, log $(SERVE_LOG))"; \
	fi
endif

ifeq ($(OS),Darwin)
# On a fresh mac Homebrew's prefix is not on PATH — the installer only prints
# the shellenv line, it never writes it anywhere — and every recipe line below
# is a separate shell that inherits make's environment. Without this both `brew`
# and the `mise` it installs are unresolvable. The prefix is derived from the
# arch rather than probed, because at parse time brew does not exist yet.
BREW_PREFIX := $(shell [ "$$(uname -m)" = arm64 ] && echo /opt/homebrew || echo /usr/local)
export PATH := $(BREW_PREFIX)/bin:$(PATH)

# The same installer, and the same NONINTERACTIVE=1, as
# [bootstrap.hooks.pre-packages] in mise.toml — that hook covers the path where
# bootstrap is run without the Makefile. Whichever runs first wins and the other
# sees brew and does nothing. It still asks for a sudo password.
brew:
	@command -v brew >/dev/null 2>&1 || \
	  NONINTERACTIVE=1 /bin/bash -c "$$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"

mise: brew
	brew install mise
else
# The install script drops mise in $(HOME)/.local/bin and only updates shell
# profiles, which the separate shell of the `install` recipe never sources —
# so put it on PATH here, the same way the Darwin branch handles brew.
export PATH := $(HOME)/.local/bin:$(PATH)

mise:
	@command -v mise >/dev/null 2>&1 || \
	  curl -fsSL https://mise.run/bash | sh
endif

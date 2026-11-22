#!/usr/bin/env bash
# Body of op-ssh-agent.service: serves the 1Password SSH key to a real
# ssh-agent. Authentication is the dedicated service account, not a personal
# session — a session needs interactive 2FA, which a systemd service cannot
# answer. The token comes from ~/.config/op/ssh-agent.env, machine account
# data that is deliberately untracked. The private key exists on disk only as
# a 0600 mktemp file between op and ssh-add; after that it lives in the
# agent's memory. The agent is forked into this service's cgroup, so stopping
# the service kills it with the sleep below.
set -euo pipefail

: "${OP_SERVICE_ACCOUNT_TOKEN:?create ~/.config/op/ssh-agent.env — mise run set-op-service-account-token <token>}"
export OP_SERVICE_ACCOUNT_TOKEN

# The service account was created for the work vault's key; override in
# ~/.config/op/ssh-agent.env if this machine ever gets a different one.
vault="${OP_SSH_VAULT:-work}"
item="${OP_SSH_ITEM:-gitlab-work-ssh-key}"

socket="$HOME/.1password/agent.sock"
mkdir -p "$HOME/.1password"
rm -f "$socket"

key_file="$(mktemp)"
chmod 600 "$key_file"
trap 'rm -f "$key_file"' EXIT
op read "op://${vault}/${item}/private key?ssh-format=openssh" > "$key_file"

# -a pins the socket: OpenSSH 10 no longer reads SSH_AUTH_SOCK when choosing
# its own path (the default moved to ~/.ssh/agent/s.*).
eval "$(ssh-agent -a "$socket")"
ssh-add "$key_file"
rm -f "$key_file"
trap - EXIT

exec sleep infinity

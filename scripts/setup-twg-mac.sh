#!/usr/bin/env bash
# Set up the Teamwork Graph CLI (twg) for Claude Code on macOS, unattended.
# The only manual step is approving Atlassian sign-in in the browser, and only
# when you are not signed in yet. Safe to re-run; it also updates twg.
#
# Usage:
#   scripts/setup-twg-mac.sh                 # twg, skills, Claude env
#   scripts/setup-twg-mac.sh --with-lean     # also install lean-skills-for-atlassian
#   scripts/setup-twg-mac.sh --with-lean ~/Projects/lean-skills-for-atlassian
#                                            # install the plugin from a local checkout
set -euo pipefail

LEAN=0
LEAN_SOURCE="serj1408/lean-skills-for-atlassian"
while [ $# -gt 0 ]; do
  case "$1" in
    --with-lean) LEAN=1; if [ $# -gt 1 ] && [ "${2#-}" = "$2" ]; then LEAN_SOURCE="$2"; shift; fi ;;
    -h|--help) sed -n '2,10p' "$0"; exit 0 ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done

# Never set up the optional Bitbucket connection (no Bitbucket token prompt).
export TWG_SKIP_BITBUCKET=1
export NONINTERACTIVE=1 HOMEBREW_NO_AUTO_UPDATE=1

say()  { printf '\n==> %s\n' "$*"; }
warn() { printf 'WARN: %s\n' "$*" >&2; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

[ "$(uname -s)" = "Darwin" ] || die "This script is for macOS."
command -v curl >/dev/null || die "curl is required."
if ! command -v jq >/dev/null; then
  command -v brew >/dev/null || die "jq is required. Install Homebrew (https://brew.sh) or jq, then re-run."
  say "Installing jq"
  brew install jq
fi

say "Installing or updating twg"
# The official installer replaces an existing twg and adds ~/.local/bin to your
# shell profile. --yes answers its questions; sign-in and skills run below.
curl -fsSL --retry 2 https://teamwork-graph.atlassian.com/cli/install \
  | bash -s -- --plugin claude-code --yes --skip-login --skip-skills
export PATH="$HOME/.local/bin:$PATH"
command -v twg >/dev/null || die "twg not found after install. Open a new terminal and re-run."

say "Checking sign-in"
if twg doctor >/dev/null 2>&1; then
  echo "Already signed in."
else
  echo "Approve the sign-in in the browser window."
  twg login --force
fi

say "Installing the official twg agent skills"
twg skills install --yes

if command -v claude >/dev/null; then
  say "Setting TWG_AGENT_DEFAULTS=1 for Claude Code"
  SETTINGS="$HOME/.claude/settings.json"
  mkdir -p "$HOME/.claude"
  [ -s "$SETTINGS" ] || echo '{}' > "$SETTINGS"
  if [ "$(jq -r '.env.TWG_AGENT_DEFAULTS // empty' "$SETTINGS")" = "1" ]; then
    echo "Already set."
  else
    cp "$SETTINGS" "$SETTINGS.bak.$(date +%Y%m%d%H%M%S)"
    tmp="$(mktemp)"
    jq '.env = ((.env // {}) + {"TWG_AGENT_DEFAULTS": "1"})' "$SETTINGS" > "$tmp" && mv "$tmp" "$SETTINGS"
    echo "Done (backup saved next to $SETTINGS)."
  fi

  if [ "$LEAN" = 1 ]; then
    say "Installing lean-skills-for-atlassian from $LEAN_SOURCE"
    claude plugin marketplace add "$LEAN_SOURCE" || warn "Marketplace already added or unreachable."
    claude plugin install lean-skills-for-atlassian@lean-skills-for-atlassian
  fi
else
  warn "claude CLI not on PATH; skipped Claude Code settings and plugin."
fi

say "Final check"
twg doctor
echo
echo "Done. Start a new Claude Code session to pick up the skills and settings."

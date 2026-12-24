#!/usr/bin/env bash
set -euo pipefail
mkdir -p ~/.config/herdr ~/.omp/agent
rmdir ~/.omp/agent/skills 2>/dev/null || true
ln -sfn /devbox/skills ~/.omp/agent/skills
ln -sfn /devbox/rules.md ~/.omp/agent/RULES.md
cp /devbox/herdr-config.toml ~/.config/herdr/config.toml

curl -fsSL https://herdr.dev/install.sh | sh
curl -fsSL https://omp.sh/install | sh
herdr integration install omp
herdr plugin link /devbox/herdr-plugin

export BROWSER=echo # no browser in the box: gh prints the URL to open on the Mac
gh auth status --hostname github.com >/dev/null 2>&1 ||
  gh auth login --hostname github.com --git-protocol ssh --skip-ssh-key --web

login=$(gh api user --jq .login)
name=$(gh api user --jq '.name // .login')
email=$(gh api user --jq '.email // "\(.id)+\(.login)@users.noreply.github.com"')
key=$1 # chosen on the Mac by `just setup`
ssh-add -L | grep -qxF "$key" || { echo "the forwarded agent does not offer the Mac's key" >&2; exit 1; }
read -r type blob _ <<<"$key"

# Upload the Touch ID public key if GitHub lacks it. The admin scopes this
# needs would let anything in the box add keys, so drop them straight after.
registered() { gh api --paginate "users/$login/$1" --jq '.[].key' | grep -qxF "$type $blob"; }
missing=()
registered keys || missing+=(authentication)
registered ssh_signing_keys || missing+=(signing)
if [ ${#missing[@]} -gt 0 ]; then
  drop_scopes() {
    echo "Removing the key admin permission: approve once more"
    gh auth refresh --hostname github.com --reset-scopes
  }
  echo "Adding your key to GitHub needs a temporary extra permission"
  gh auth refresh --hostname github.com --scopes admin:public_key,admin:ssh_signing_key
  trap drop_scopes EXIT
  for kind in "${missing[@]}"; do
    printf '%s\n' "$key" | gh ssh-key add - --type "$kind" --title "devbox (Touch ID)"
  done
  trap - EXIT
  drop_scopes
fi
if gh api -i user | grep -i '^x-oauth-scopes:' | grep -q 'admin:'; then
  echo "WARNING: the box's GitHub token still has admin scopes." >&2
  echo "Revoke GitHub CLI at https://github.com/settings/applications and run setup again." >&2
  exit 1
fi

# Trust GitHub's SSH host keys, fetched over HTTPS
mkdir -p -m 700 ~/.ssh
ssh-keygen -F github.com >/dev/null 2>&1 ||
  gh api meta --jq '.ssh_keys[] | "github.com \(.)"' >> ~/.ssh/known_hosts

git config --global user.name "$name"
git config --global user.email "$email"
git config --global gpg.format ssh
git config --global user.signingkey "key::$key"
git config --global commit.gpgsign true
git config --global tag.gpgsign true
echo "$email namespaces=\"git\" $type $blob" > ~/.ssh/allowed_signers
git config --global gpg.ssh.allowedSignersFile ~/.ssh/allowed_signers
git config --global core.hooksPath /devbox/git-hooks
git config --global url."git@github.com:".pushInsteadOf "https://github.com/"

# First run: omp's own wizard for the model provider and preferences
has_model() { omp models --json | jq -e '.models | length > 0' >/dev/null; }
if ! has_model; then
  echo "Configure omp now. When the wizard is done, type /exit to finish setup."
  omp setup || true
  has_model || echo "warning: omp has no model yet; run 'just setup' again or /login in omp" >&2
fi

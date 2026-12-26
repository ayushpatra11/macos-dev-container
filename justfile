# lets `just` in the box reach its own recipes from this checkout
set fallback := true

# macOS's own tool and agent; the Touch ID key lives in the Secure Enclave
ssh_add := "/usr/bin/ssh-add"
mem := "4G"
key := ""
run := "container exec -it -u dev -w /work/git -e TERM=xterm-256color devbox"
# A new exec terminal reports size 0x0 for a moment, which full-screen programs reject
sized := '''bash -c 'for i in {1..50}; do [ "$(stty size)" = "0 0" ] || break; sleep 0.1; done; exec "$@"' sized'''

# List every command (also what plain `just` does)
help:
    @echo "On your Mac: just <command>"
    @just -f "{{justfile()}}" --list --unsorted --list-heading ''
    @echo
    @echo "In a herdr pane: just <command>"
    @just -f "{{justfile_directory()}}/container/justfile" --list --unsorted --list-heading ''
    @echo
    @echo "herdr keys, after ctrl+b:"
    @echo "    shift+a  review panel   shift+v  diff        shift+c  code review"
    @echo "    shift+f  findings       shift+g  new worktree"
    @echo "    shift+o  open worktree  shift+k  remove worktree"
    @echo "    shift+u  pull request"

# Build, create and configure the box (safe to re-run)
setup: _assert-host _rosetta
    #!/usr/bin/env bash
    set -euo pipefail
    keys=$(just key="{{key}}" _key)
    container system start
    container build --build-arg HOST_UID=$(id -u) -t devbox:latest -f Containerfile .
    container builder stop

    container volume list --quiet | grep -qx devbox-home || container volume create devbox-home
    if ! container list --all --quiet | grep -qx devbox; then
      container run -d --init --name devbox --ssh -c 4 -m {{mem}} \
        -v "$HOME/dev/git:/work/git" -v devbox-home:/home/dev \
        --mount "type=bind,source={{justfile_directory()}}/container,target=/devbox,readonly" \
        devbox:latest sleep infinity
    fi
    just _start
    container exec -u root devbox chown dev:dev /home/dev
    {{run}} {{sized}} bash /devbox/setup.sh "$keys"
    echo "done: run 'just herdr'"

# Pull this repo from GitHub, then rebuild the box and reinstall everything
upgrade: _assert-host
    #!/usr/bin/env bash
    set -euo pipefail
    [ -z "$(git status --porcelain)" ] || { echo "commit or stash your changes first"; exit 1; }
    git pull --ff-only
    # a new just process, so the pulled justfile is the one that runs
    just mem="{{mem}}" key="{{key}}" _reinstall

# Replace the container, keeping repos, sessions, logins and herdr layout
refresh: _assert-host _rosetta
    #!/usr/bin/env bash
    set -euo pipefail
    just key="{{key}}" _key >/dev/null
    container system start
    # build first, so a failed build leaves the current box untouched
    container build --build-arg HOST_UID=$(id -u) -t devbox:latest -f Containerfile .
    container builder stop
    just _remove
    just mem="{{mem}}" key="{{key}}" setup

# Build first, so a failed build leaves the current box untouched
_reinstall: _rosetta
    #!/usr/bin/env bash
    set -euo pipefail
    just key="{{key}}" _key >/dev/null
    container system start
    container build --pull --no-cache --build-arg HOST_UID=$(id -u) -t devbox:latest -f Containerfile .
    container builder stop
    just _remove
    just mem="{{mem}}" key="{{key}}" setup

# /devbox only exists in the box
_assert-host:
    @[ ! -d /devbox ] || { echo "run this on your Mac, not in the box" >&2; exit 1; }

# The image builder needs Rosetta, even for arm64 images
_rosetta:
    @arch -x86_64 /usr/bin/true 2>/dev/null || { echo "install Rosetta first: softwareupdate --install-rosetta --agree-to-license" >&2; exit 1; }

# Print the Touch ID public key to use; the private key stays on the Mac
_key:
    #!/usr/bin/env bash
    set -euo pipefail
    mkdir -p "$HOME/dev/git/repos" "$HOME/dev/git/worktrees"
    # the box can write ~/dev/git, so nothing the Mac runs may live there
    dir=$(cd {{quote(justfile_directory())}} && pwd -P)
    while [ -n "$dir" ]; do
      if [ "$dir" -ef "$HOME/dev/git" ]; then
        echo "move this repo out of ~/dev/git: the box can write there" >&2; exit 1
      fi
      dir=${dir%/*}
    done
    just _agent >&2
    keys=$({{ssh_add}} -L | grep '^sk-' || true)
    want="{{key}}"
    [ -z "$want" ] || keys=$(grep -F -- "$want" <<<"$keys" || true)
    if [ "$(grep -c . <<<"$keys" || true)" != 1 ]; then
      echo "choose one Touch ID key with: just key='<text from its line>' setup" >&2
      {{ssh_add}} -L >&2
      exit 1
    fi
    printf '%s\n' "$keys"

# Delete the container if there is one; the volume and repos stay
_remove:
    #!/usr/bin/env bash
    set -euo pipefail
    container list --all --quiet | grep -qx devbox || exit 0
    # lets herdr save its layout; fails harmlessly if the box or server is down
    container exec -u dev devbox herdr server stop || true
    container stop devbox
    container delete devbox

# Load the Touch ID key after a reboot. The box gets every key in the agent.
_agent:
    #!/usr/bin/env bash
    set -euo pipefail
    {{ssh_add}} -L 2>/dev/null | grep -q '^sk-' || {{ssh_add}} -K -S /usr/lib/ssh-keychain.dylib
    {{ssh_add}} -L | grep -q '^sk-' || { echo "no Touch ID key in the SSH agent"; exit 1; }
    if {{ssh_add}} -L | grep -qv '^sk-'; then
      echo "warning: the agent also holds keys without Touch ID, and the box can use them"
    fi

# The forwarded agent socket is owned by root after every start
_start: _agent
    container system start
    container start devbox
    container exec -u root devbox chown dev /var/host-services/ssh-auth.sock

# Open the herdr session inside the box, starting the box if needed
herdr: _assert-host _start
    {{run}} {{sized}} herdr

# Clone a repo into the box and open its workspace
add-repo url: _assert-host _start
    {{run}} {{sized}} just -f /devbox/justfile add {{quote(url)}}

# Close a repo's workspace and move the repo to .trash
remove-repo name: _assert-host _start
    {{run}} {{sized}} just -f /devbox/justfile remove {{quote(name)}}

# Update herdr workspaces after changing repos by hand
sync-repos: _assert-host _start
    {{run}} {{sized}} just -f /devbox/justfile sync

# Check the key, GitHub login and workspace access
check: _assert-host _start
    {{run}} ssh-add -L
    -{{run}} ssh -T git@github.com
    {{run}} bash -c 'ls -ld /work/git/repos && touch /work/git/.write-test && rm /work/git/.write-test && echo "workspace is writable"'

# Stop the box
down: _assert-host
    container stop devbox

# Delete the container, keeping repos and logins; run setup to recreate it
destroy: _assert-host down
    container delete devbox

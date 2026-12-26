#!/usr/bin/env bash
# Terminal UI behind the herdr buttons. Everything clickable is an fzf list or header.
set -uo pipefail
H=${HERDR_BIN_PATH:-herdr}
SELF=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/ui.sh
WT_ROOT=${DEVBOX_WT_ROOT:-/work/git/worktrees}
export SHELL=$BASH

ctx() {
  local json=${HERDR_PLUGIN_CONTEXT_JSON:-}
  [ -n "$json" ] && jq -r "$1 // empty" <<<"$json"
}
pause() { printf '\n%s\nPress Enter to close.' "$*"; read -r _; }
enter_repo() {
  local top
  top=$(git rev-parse --show-toplevel 2>/dev/null) || { pause "Not a git repository: $PWD"; exit 0; }
  cd "$top" || exit 1
}
# Where the branch left the default branch; HEAD when there is no such branch
base() {
  local ref
  for ref in origin/HEAD main master; do
    git rev-parse -q --verify "$ref" >/dev/null && { git merge-base HEAD "$ref" && return; }
  done
  git rev-parse HEAD
}
changed() {
  {
    git -c core.quotePath=false diff --no-renames --name-only "$1"
    git -c core.quotePath=false ls-files --others --exclude-standard
  } | sort -u
}
# Like changed HEAD, but never takes the index lock from under the agent
uncommitted() {
  git --no-optional-locks status --porcelain --no-renames -uall -z | tr '\0' '\n' | cut -c4- | sort -u
}
file_diff() {
  if [ -n "$(git ls-files --others --exclude-standard -- "$2")" ]; then
    git diff --no-index -- /dev/null "$2"
  else
    git diff --no-renames "$1" -- "$2"
  fi
}
pretty() {
  if command -v delta >/dev/null; then delta --paging=never --width="${FZF_PREVIEW_COLUMNS:-${COLUMNS:-100}}"; else cat; fi
}
PANEL='Review panel'
open_pane() { # entrypoint, directory
  "$H" plugin pane open --plugin devbox --entrypoint "$1" --cwd "$2" --focus >/dev/null
}
# A tab's panel view and fzf port, so keys can switch the view from outside
mode_file() { echo "${TMPDIR:-/tmp}/devbox-mode-$1"; }
port_file() { echo "${TMPDIR:-/tmp}/devbox-port-$1"; }
# Add a panel unless there is one in the tab, or in the workspace when no tab is given
ensure_panel() { # workspace [tab pane]
  local panes pane dir lock=${TMPDIR:-/tmp}/devbox-panel-$1
  # a killed run leaves its lock behind
  find "$lock" -maxdepth 0 -mmin +1 -exec rmdir {} \; 2>/dev/null
  mkdir "$lock" 2>/dev/null || return 0
  panes=$("$H" pane list --workspace "$1" |
    jq -c --arg t "${2:-}" '[.result.panes[] | select($t == "" or .tab_id == $t)]')
  if ! jq -e --arg l "$PANEL" 'any(.[]; .label == $l)' <<<"$panes" >/dev/null; then
    read -r pane dir < <(jq -r --arg p "${3:-}" \
      '(map(select(.pane_id == $p))[0] // .[0]) | "\(.pane_id) \(.cwd)"' <<<"$panes")
    if git -C "${dir:-/nonexistent}" rev-parse >/dev/null 2>&1; then
      "$H" plugin pane open --plugin devbox --entrypoint panel --cwd "$dir" \
        --target-pane "$pane" --direction right --no-focus >/dev/null &&
        "$H" pane resize --pane "$pane" --direction right --amount 0.12 >/dev/null
    fi
  fi
  rmdir "$lock"
}
findings_file() { echo "$(git rev-parse --absolute-git-dir)/devbox-findings.json"; }

# Reload the panel when the working tree changes
state() {
  {
    git rev-parse HEAD
    git --no-optional-locks status --porcelain
    git -c diff.autoRefreshIndex=false diff
    git ls-files --others --exclude-standard -z | xargs -0 -r cksum
  } 2>/dev/null | cksum
}

case "${1:-}" in
open)
  dir=$(ctx '.focused_pane_cwd // .workspace_cwd')
  ws=$(ctx .workspace_id)
  tab=$(ctx .tab_id)
  if [ "$2" = worktree ]; then
    open_pane worktree "${dir:-$PWD}"
    exit
  fi
  # written first, so that a panel opened now starts in this view
  if [ "$2" = panel ]; then
    rm -f "$(mode_file "$tab")"
  else
    echo "$2" >"$(mode_file "$tab")"
  fi
  ensure_panel "$ws" "$tab" "$(ctx .focused_pane_id)"
  [ "$2" = panel ] && exit 0
  curl -s "localhost:$(cat "$(port_file "$tab")" 2>/dev/null)" -d 'print(switch)+accept' >/dev/null
  ;;

ensure)
  event=${HERDR_PLUGIN_EVENT_JSON:-}
  [ -n "$event" ] || event='{}'
  ws=$(jq -r '.data.workspace.workspace_id // .data.workspace_id // empty' <<<"$event")
  [ -n "$ws" ] || ws=$(ctx .workspace_id)
  [ -n "$ws" ] && ensure_panel "$ws"
  ;;

# after a restart or refresh: restored panels are plain shells, so replace them
startup)
  "$H" pane list | jq -r --arg l "$PANEL" '.result.panes[] | select(.label == $l) | .pane_id' |
    while read -r pane; do "$H" pane close "$pane" >/dev/null; done
  "$H" workspace list | jq -r '.result.workspaces[].workspace_id' |
    while read -r ws; do ensure_panel "$ws"; done
  ;;

list) uncommitted ;;

watch)
  me=$(printf %q "$SELF")
  seen=$(state)
  while sleep 2; do
    curl -s "localhost:$FZF_PORT" >/dev/null || break
    now=$(state)
    [ "$now" = "$seen" ] && continue
    seen=$now
    curl -s "localhost:$FZF_PORT" -d "reload(bash $me list)+refresh-preview" >/dev/null || break
  done
  ;;

preview) file_diff HEAD "$2" | pretty ;;

panel)
  enter_repo
  me=$(printf %q "$SELF")
  ws=${HERDR_WORKSPACE_ID:-none}
  tab=${HERDR_TAB_ID:-none}
  json=$(findings_file)
  # an old request must not start a review by surprise
  mode=$(find "$(mode_file "$tab")" -mmin -1 -exec cat {} + 2>/dev/null)
  mode=${mode:-diff}
  rm -f "$(mode_file "$tab")"
  # send text to this tab's agent, else the workspace's; never guess between two
  tell() {
    local agent
    agent=$("$H" agent list | jq -r --arg ws "$ws" --arg t "$tab" '
      [.result.agents[] | select(.workspace_id == $ws)]
      | (map(select(.tab_id == $t)) | if . == [] then null else . end) // .
      | if length == 1 then .[0].pane_id else empty end')
    [ -n "$agent" ] || { pause "Found no agent, or more than one. Run exactly one omp in this tab, then try again."; return 1; }
    "$H" agent prompt "$agent" "$1" >/dev/null || { pause "Could not send it to the agent."; return 1; }
  }
  verdict() { jq --arg v "$1" '.verdict = $v' "$json" >"$json.tmp" && mv "$json.tmp" "$json"; }
  # one screen: the buttons stay on top, the view below them changes
  screen() { # extra header rows, then fzf options
    local rows=$1 click
    shift
    # shellcheck disable=SC2016  # fzf's shell expands it
    click='case $FZF_CLICK_HEADER_WORD in'
    for word in Diff Review Findings Worktree Approve Reject Open Dismiss; do
      click+=" '[$word]') echo 'print($(tr '[:upper:]' '[:lower:]' <<<"$word"))+accept';;"
    done
    click+=' esac'
    fzf --layout=reverse --no-info --listen \
      --header "[Diff]  [Review]  [Findings]  [Worktree]
$rows" \
      --bind "click-header:transform:$click" \
      --bind "start:execute-silent(echo \$FZF_PORT >$(port_file "$tab"))" \
      --bind 'esc:ignore' "$@"
  }
  while true; do
    action=
    line=
    case $mode in
      diff)
        result=$(screen "$(git branch --show-current) · uncommitted files" --track \
          --preview "bash $me preview {}" --preview-window 'down,75%,wrap' \
          --bind "start:+execute-silent(bash $me watch >/dev/null 2>&1 &)" \
          --bind "enter:execute(bash $me preview {} | less -R)" < <(uncommitted))
        ;;
      review)
        clear
        printf '[Diff]  [Review]  [Findings]  [Worktree]\n\n'
        bash "$SELF" review && mode=findings || mode='diff'
        continue
        ;;
      findings)
        if [ ! -f "$json" ]; then
          pause "No review yet. Press Review first."
          mode='diff'
          continue
        fi
        list=$(jq -r '.findings | to_entries[] | select(.value.status != "dismissed") |
          "\(.key) \(.value.severity)  \(.value.file):\(.value.line)  \(.value.title)"' "$json")
        result=$(screen '[Approve]  [Reject]  [Open]  [Dismiss]' --with-nth 2.. \
          --preview "bash $me show {1}" --preview-window 'down,65%,wrap' \
          --bind 'enter:print(open)+accept' \
          --bind 'ctrl-x:print(dismiss)+accept' \
          <<<"${list:--1 No open findings.}")
        ;;
    esac
    action=$(sed -n 1p <<<"$result")
    line=$(sed -n 2p <<<"$result")
    i=${line%% *}
    case "$action" in
      diff | review | findings) mode=$action ;;
      switch)
        mode=$(cat "$(mode_file "$tab")" 2>/dev/null || echo "$mode")
        rm -f "$(mode_file "$tab")"
        ;;
      worktree) open_pane worktree "$PWD" ;;
      open)
        [ "${i:--1}" -ge 0 ] || continue
        # -- keeps a file name such as +!cmd from running as a less command
        less -N "+$(jq -r --argjson i "$i" '.findings[$i].line' "$json")g" \
          -- "$(jq -r --argjson i "$i" '.findings[$i].file' "$json")"
        ;;
      dismiss)
        [ "${i:--1}" -ge 0 ] || continue
        jq --argjson i "$i" '.findings[$i].status = "dismissed"' "$json" >"$json.tmp" && mv "$json.tmp" "$json"
        ;;
      approve)
        verdict approved
        clear
        pause "Approved. Nothing was committed: commit it yourself or ask the agent to."
        mode='diff'
        ;;
      reject)
        clear
        printf 'What should change? Finish with an empty line.\n'
        notes=
        while IFS= read -r text && [ -n "$text" ]; do notes+="$text"$'\n'; done
        found=$(jq -r '.findings[] | select(.status != "dismissed") |
          "- \(.file):\(.line) \(.title). \(.detail)"' "$json")
        [ -n "$notes$found" ] || continue
        if tell "I reviewed your changes and reject them. Do not commit or push. Fix the following, then stop so I can review again.
$notes
$found"; then
          verdict rejected
          mode='diff'
        fi
        ;;
      *) sleep 0.3 ;;
    esac
  done
  ;;

review)
  enter_repo
  from=$(base)
  diff=$(changed "$from" | while IFS= read -r f; do file_diff "$from" "$f"; done)
  [ -n "$diff" ] || { pause "No changes to review."; exit 1; }
  echo "Reviewing with omp (read-only tools)..."
  out=$(mktemp)
  # the diff is untrusted: review.yml stops it from having URLs fetched
  if printf '%s\n' "$diff" | omp -p --no-session --no-tools --tools read,grep,glob \
      --config "$(dirname "$SELF")/review.yml" \
      --output-schema "$(dirname "$SELF")/schema.json" \
      "Review the diff in this message by the rules below. Give each file path relative to the repository root and the line number in the new version.

$(cat "$(dirname "$SELF")/../skills/code-review/SKILL.md")" >"$out" &&
    jq -e '.findings | type == "array"' "$out" >/dev/null 2>&1; then
    mv "$out" "$(findings_file)"
    exit 0
  fi
  pause "The review failed; see the error above. If it is about login, run omp, then /login."
  exit 1
  ;;

show)
  # -1 is the "No open findings" row; jq would read it as the last finding
  [ "$2" -ge 0 ] || exit 0
  jq -r --argjson i "$2" '.findings[$i] | "\(.severity | ascii_upcase)  \(.file):\(.line)\n\n\(.title)\n\n\(.detail)\n"' "$(findings_file)" | fold -s -w "${FZF_PREVIEW_COLUMNS:-80}"
  IFS=$'\t' read -r file line < <(jq -r --argjson i "$2" '.findings[$i] | "\(.file)\t\(.line)"' "$(findings_file)")
  [ -f "$file" ] && awk -v n="$line" 'NR >= n-6 && NR <= n+6 { printf "%s %4d  %s\n", (NR == n ? ">" : " "), NR, $0 }' "$file"
  ;;

worktree)
  enter_repo
  root=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
  # Enter takes the typed text, so a new name is not replaced by a fuzzy match
  # shellcheck disable=SC2016  # fzf's shell expands it
  branch=$(git branch --format='%(refname:short)' |
    fzf --layout=reverse --header 'Type a new branch name, or pick one (Tab copies it), then Enter' \
      --bind 'tab:replace-query' \
      --bind 'enter:transform:[ -n "$FZF_QUERY" ] && echo print-query || echo accept')
  [ -n "$branch" ] || exit 0
  "$H" worktree create --cwd "$root" --branch "$branch" \
    --path "$WT_ROOT/$(basename "$root")-wt/${branch//\//-}" --focus >/dev/null || pause "Could not create the worktree."
  ;;

*) echo "usage: ui.sh open|ensure|startup|panel|review|worktree" >&2; exit 2 ;;
esac

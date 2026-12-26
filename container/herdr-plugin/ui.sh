#!/usr/bin/env bash
# Terminal UI behind the herdr actions. Everything clickable is an fzf list or header.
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
    git diff --no-color --no-ext-diff --no-index -- /dev/null "$2"
  else
    git diff --no-color --no-ext-diff --no-renames "$1" -- "$2"
  fi
}
pretty() {
  if command -v delta >/dev/null; then
    delta --paging=never --line-numbers --hunk-header-style=omit --width="${FZF_PREVIEW_COLUMNS:-${COLUMNS:-100}}"
  else
    cat
  fi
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
# The lines around a finding as syntax-highlighted code; delta only reads diffs, so
# make one in which the flagged line is the single added line
snippet() { # file name, line, width; the file on stdin
  local from=$(($2 > 6 ? $2 - 6 : 1))
  if ! command -v delta >/dev/null; then
    sed -n "$from,$(($2 + 6))p"
    return
  fi
  # padded so that the background is a block; 7 columns go to the line numbers
  sed -n "$from,$(($2 + 6))p" | expand -t 4 |
    awk -v file="$1" -v from="$from" -v n="$2" -v width="$(($3 - 7))" '
      { flag = from + NR - 1 == n; added += flag; rows[NR] = sprintf("%s%-*s", flag ? "+" : " ", width, $0) }
      END {
        if (!NR) exit
        printf "--- a/%s\n+++ b/%s\n@@ -%d,%d +%d,%d @@\n", file, file, from, NR - added, from, NR
        for (i = 1; i <= NR; i++) print rows[i]
      }' |
    delta --no-gitconfig --dark --paging=never --width="$3" \
      --file-style=omit --hunk-header-style=omit \
      --line-numbers --line-numbers-left-format='' --line-numbers-right-format='{np:>4} │ ' \
      --line-numbers-plus-style='bold red' --whitespace-error-style='syntax "#5c2733"' \
      --zero-style='syntax "#11111b"' --plus-style='syntax "#5c2733"'
}
# The revision a review's line numbers belong to; empty for the working tree
review_rev() { jq -r '.rev // empty' "$(findings_file)"; }
# Whether a finding's line numbers hold in the working tree
in_checkout() { # revision, file
  [ -z "$1" ] ||
    { [ -f "$2" ] && [ "$(git rev-parse -q --verify "$1:$2")" = "$(git hash-object -- "$2")" ]; }
}
comments_file() { echo "$(git rev-parse --absolute-git-dir)/devbox-comments"; }
pr_file() { echo "$(git rev-parse --absolute-git-dir)/devbox-pr.json"; }
# What a draft was written against
stamp() { echo "$(git rev-parse HEAD) $(git branch --show-current)"; }
# What a comment on a file is written against: the branch, and the file as committed
# and as it is now
version() { # file
  echo "$(git branch --show-current) $(git rev-parse -q --verify "HEAD:$1") $([ ! -f "$1" ] || git hash-object -- "$1")"
}
# The comments that still apply: those on a file that has changed since are dropped
pending() {
  local file at text
  [ -f "$(comments_file)" ] || return 0
  while IFS=$'\t' read -r file at text; do
    [ "$at" != "$(version "$file")" ] || printf '%s\n' "$text"
  done <"$(comments_file)"
}
edit_findings() { # jq arguments
  local file
  file=$(findings_file)
  jq "$@" "$file" >"$file.tmp" && mv "$file.tmp" "$file"
}
tick() { # finding index; -1 is the "No open findings" row
  # shellcheck disable=SC2016  # jq expands it
  [ "$1" -lt 0 ] || edit_findings --argjson i "$1" '.findings[$i].picked |= not'
}
# Findings still to deal with: neither dismissed nor sent to the agent
open_findings() { # [jq filter on them]
  jq -r "[(.findings // [])[] | select(.status == null)] | ${1:-length}" "$(findings_file)" 2>/dev/null
}
findings_list() {
  local rows='' none='No review yet. Press Run Review above.'
  if [ -f "$(findings_file)" ]; then
    none='No open findings.'
    rows=$(jq -r '{high: 31, medium: 33, low: 36} as $color |
      .findings | to_entries[] | select(.value.status == null) |
      "\(.key) \(if .value.picked then "\u001b[1;32m[✓]\u001b[0m" else "[ ]" end) " +
      "\u001b[1;\($color[.value.severity])m\(.value.severity)\u001b[0m  \(.value.file):\(.value.line)  \(.value.title)"' "$(findings_file)")
  fi
  echo "${rows:--1 $none}"
}
# The default branch's name; empty when the repository has none
trunk() {
  local ref
  ref=$(git symbolic-ref -q --short refs/remotes/origin/HEAD) && { echo "${ref#origin/}"; return; }
  for ref in main master; do
    git rev-parse -q --verify "$ref" >/dev/null && { echo "$ref"; return; }
  done
}
# A diff can steer the model, so drop what could hide its text on screen: control and
# invisible format characters, such as color codes and bidi overrides
CLEAN='walk(if type == "string" then gsub("(?![\\n\\t])[\\p{Cc}\\p{Cf}]"; "") else . end)'
# A review runs in the background, one per worktree: its pid, and its output, which is
# removed when it succeeds
review_pid() { echo "$(git rev-parse --absolute-git-dir)/devbox-review.pid"; }
review_log() { echo "$(git rev-parse --absolute-git-dir)/devbox-review.log"; }
review_running() {
  local pid
  # a restart or a killed review leaves the file, and the pid may be reused
  read -r pid _ 2>/dev/null <"$(review_pid)" &&
    [[ $(ps -p "$pid" -o args= 2>/dev/null) == *'ui.sh review'* ]]
}
# How a review target reads on screen
target_name() { # kind, [base branch | commit | PR number]
  case $1 in
    uncommitted) echo 'uncommitted changes' ;;
    base) echo "this branch against $2" ;;
    commit) echo "commit $2" ;;
    pr) echo "pull request #$2" ;;
    custom) echo "everything since $(trunk), with your instructions" ;;
    *) echo "everything since $(trunk)" ;;
  esac
}
start_review() { # kind, [argument]
  review_running && return
  nohup bash "$SELF" review "$@" >"$(review_log)" 2>&1 </dev/null &
  echo "$! $(target_name "$@")" >"$(review_pid)"
}
# One line picked from stdin by a click or Enter; nothing on Esc
menu() { # header, fzf options
  local header=$1
  shift
  fzf --layout=reverse --no-info --header "$header" --bind 'left-click:accept' "$@"
}
# Ask what to review, as omp's /review does, then start it
choose_review() {
  local kind arg='' main
  review_running && return
  main=$(trunk)
  kind=$(printf '%s\t%s\n' \
    all "Everything since $main, committed or not" \
    uncommitted 'Uncommitted changes' \
    base 'This branch against a base branch (PR style)' \
    commit 'A specific commit' \
    pr 'An open pull request' \
    custom 'Everything, with your own instructions' |
    menu 'What should be reviewed? Click one, or press Esc to go back' \
      --no-input --delimiter '\t' --with-nth 2 | cut -f1)
  case $kind in
    '') return ;;
    base)
      arg=$(git for-each-ref --format='%(refname:short)' refs/remotes/origin refs/heads |
        grep -vx -e origin -e origin/HEAD -e "$(git branch --show-current)" |
        menu 'Which base branch? Type to filter, Esc to go back')
      ;;
    commit)
      arg=$(git log -n 100 --no-show-signature --format='%h %s' |
        menu 'Which commit? Type to filter, Esc to go back' | cut -d' ' -f1)
      ;;
    pr)
      echo 'Loading pull requests...'
      arg=$(gh pr list --limit 50 --json number,title -q '.[] | "\(.number) \(.title)"') ||
        { pause 'Could not list pull requests; see the error above.'; return; }
      [ -n "$arg" ] || { pause 'There are no open pull requests.'; return; }
      arg=$(menu 'Which pull request? Type to filter, Esc to go back' <<<"$arg" | cut -d' ' -f1)
      ;;
    custom)
      clear
      read -rp 'What should the review focus on? (Enter alone goes back) ' arg
      ;;
  esac
  case $kind in
    base | commit | pr | custom) [ -n "$arg" ] || return 0 ;;
  esac
  start_review "$kind" "$arg"
}
# Changes when a review starts or ends, and when findings are written
review_state() {
  review_running && echo running
  cat "$(findings_file)" "$(review_log)" 2>/dev/null | cksum
}
# omp with read-only tools: review.yml stops an untrusted diff from having URLs fetched
ask_omp() { # schema, prompt; material on stdin
  omp -p --no-session --no-tools --tools read,grep,glob \
    --config "$(dirname "$SELF")/review.yml" \
    --output-schema "$(dirname "$SELF")/$1" "$2"
}
TABS='Diff Findings PR Worktree Run_Review'
# What can be done with what a view shows; nothing when it shows nothing
actions() { # view
  local n
  case $1 in
    diff)
      [ -z "$(uncommitted)" ] || echo 'Approve Reject Comment'
      [ -z "$(pending)" ] || echo 'Clear'
      ;;
    findings)
      n=$(open_findings)
      # empty before the first review
      ((!n)) || echo 'Work_on_findings Reject Open Clear_all'
      ;;
    pr) echo 'Approve Reject' ;;
  esac
}
# "row column width name" for names side by side, wrapping at the width
place() { # width, first row, gap, names
  local width=$1 y=$2 gap=$3 name x=0 w
  shift 3
  for name; do
    w=$((${#name} + 2))
    ((x && x + w > width)) && x=0 y=$((y + 1))
    echo "$y $x $w $name"
    x=$((x + w + gap))
  done
}
# Tabs on top, then a rule and a blank line, then the view's actions
layout() { # width, view, [tabs: leave the actions out]
  local tabs last names
  # shellcheck disable=SC2086  # one word per tab
  tabs=$(place "$1" 0 1 $TABS)
  echo "$tabs"
  last=${tabs##*$'\n'}
  [ -z "${3:-}" ] || return 0
  names=$(actions "$2")
  # shellcheck disable=SC2086  # one word per action
  place "$1" $((${last%% *} + 3)) 3 $names
}
bar() { # width, view, [tabs]
  local y x w name text gap rule last=0 end
  local -a out=() used=()
  while read -r y x w name; do
    case $name in
      Approve) text=$'\e[32m✓' ;;
      Reject) text=$'\e[31m✗' ;;
      Comment) text=$'\e[34m✎' ;;
      Clear) text=$'\e[90m⌫' ;;
      Work_on_findings) text=$'\e[35m▶' ;;
      Open) text=$'\e[36m↗' ;;
      Clear_all) text=$'\e[90m⌫' ;;
      *) text='' last=$y ;;
    esac
    if [ -n "$text" ]; then
      text+=$'\e[0m '${name//_/ }
    elif [ "$name" = Run_Review ]; then
      # not a view: green to start a review, red while one runs
      if review_running; then text=$'\e[1;97;41m'; else text=$'\e[1;30;42m'; fi
      text+=" ${name//_/ } "$'\e[0m'
    elif [ "${name,,}" = "$2" ]; then
      text=$'\e[1;30;44m '$name$' \e[0m'
    else
      text=$'\e[37;100m '$name$' \e[0m'
    fi
    printf -v gap '%*s' $((x - ${used[y]:-0})) ''
    out[y]+=$gap$text
    used[y]=$((x + w))
  done < <(layout "$@")
  printf -v rule '%*s' "$(($1 - 2))" ''
  out[last + 1]=$'\e[90m'${rule// /─}$'\e[0m'
  for end in "${!out[@]}"; do :; done
  for ((y = 0; y <= end || y <= last + 2; y++)); do printf '%s\n' "${out[y]:-}"; done
}
# The tab or action on this header line and column, both from 1
button_at() { # width line column view
  local line=$(($2 - 1)) col=$(($3 - 1)) y x w name
  while read -r y x w name; do
    ((line == y && col >= x && col < x + w)) && echo "$name"
  done < <(layout "$1" "$4")
}
# The panel's header: tabs and actions, then a line about the view
header() { # width view
  local n old picked
  bar "$1" "$2"
  if review_running; then
    printf '\e[31mReviewing %s\e[0m\n' "$(cut -d' ' -f2- "$(review_pid)")"
    printf '\e[31mThe results will appear under Findings\e[0m\n'
  elif [ -s "$(review_log)" ]; then
    printf '\e[31mThe last review failed:\e[0m\n'
    grep . "$(review_log)" | tail -n 3 | fold -s -w "$1"
  fi
  case $2 in
    diff)
      n=$(uncommitted | wc -l)
      if ((n)); then
        picked=$(pending | wc -l)
        echo "$(git branch --show-current) · files changed: $n$( ((picked)) && echo " · your comments: $picked")"
        printf '\e[90mClick a line to comment: Enter saves, Esc cancels\e[0m\n'
        printf '\e[90mNumbers: line before / after. \e[32mGreen\e[90m added, \e[31mred\e[90m removed\e[0m\n'
      else
        echo "$(git branch --show-current) · no uncommitted changes"
      fi
      ;;
    findings)
      n=$(open_findings)
      picked=$(open_findings 'map(select(.picked)) | length')
      old=$(jq '[.findings[] | select(.status == "sent")] | length' "$(findings_file)" 2>/dev/null)
      jq -r '.target // empty | "Review of \(.)"' "$(findings_file)" 2>/dev/null
      ((!old)) || echo "Sent to the agent, so no longer listed: $old"
      if ((n)); then
        echo 'Select findings to work on: click or Tab'
        if ((picked)); then
          printf '\e[1;32m✓ %s of %s selected\e[0m\n' "$picked" "$n"
        else
          echo 'None selected yet'
        fi
        printf '\e[90mReject drops the ticked findings, or else the highlighted one\e[0m\n'
      fi
      ;;
    pr)
      n=$(uncommitted | wc -l)
      echo "Draft pull request: $(git branch --show-current) into $(trunk)"
      ((!n)) || echo "Not part of it, because uncommitted: $n files"
      ;;
  esac
  echo
}
# Syntax colors and line backgrounds for a diff, line for line
highlight() {
  if ! command -v delta >/dev/null; then
    cat
    return
  fi
  delta --no-gitconfig --dark --paging=never --color-only \
    --minus-style='syntax "#4a2329"' --minus-emph-style='syntax "#6e2f38"' \
    --plus-style='syntax "#1f3d2a"' --plus-emph-style='syntax "#2b5c3b"' \
    --zero-style=syntax --whitespace-error-style='syntax "#1f3d2a"' | sed 's/\x1b\[0K//g'
}
# The uncommitted changes as one review page with the comments under their lines:
# "file<TAB>key<TAB>text" rows, where the key names what a comment on the row is about
review_rows() { # width
  local file plain kind
  # 4 columns go to the pointer and scrollbar and 10 to the line numbers
  local width=$(($1 - 14))
  uncommitted | {
    while IFS= read -r file; do
      kind=changed
      git cat-file -e "HEAD:$file" 2>/dev/null || kind='new file'
      [ -e "$file" ] || kind=deleted
      printf 'F\t%s\t%s\n' "$file" "$kind"
      plain=$(file_diff HEAD "$file" | expand -t 4 |
        awk -v w="$width" '/^@@/ { hunk = 1 } hunk && /^[ +-]/ { printf "%-*s\n", w, $0; next } { print }')
      paste -d $'\002' <(printf '%s\n' "$plain") <(printf '%s\n' "$plain" | highlight) | sed 's/^/L\t/'
    done
  } | NOTES=$(pending) awk '
    function load(text,    n, i, line, at, key) {
      n = split(text, line, "\n")
      for (i = 1; i <= n; i++) {
        at = index(line[i], ": ")
        if (!at) continue
        key = substr(line[i], 3, at - 3)
        notes[key] = notes[key] substr(line[i], at + 2) "\n"
      }
    }
    function comments(file, key,    n, i, text) {
      if (!(key in notes)) return
      n = split(notes[key], text, "\n")
      for (i = 1; i < n; i++) printf "%s\t%s\t          \033[34m┃ You:\033[0m %s\n", file, key, text[i]
      delete notes[key]
    }
    BEGIN { load(ENVIRON["NOTES"]) }
    /^F\t/ {
      split($0, head, "\t")
      file = head[2]
      hunk = 0
      if (files++) print "\t\t"
      printf "%s\t%s\t\033[1;97;100m %s \033[0m \033[90m%s\033[0m\n", file, file, file, head[3]
      comments(file, file)
      next
    }
    {
      at = index($0, "\002")
      plain = substr($0, 3, at - 3)
      color = substr($0, at + 1)
    }
    plain ~ /^@@/ {
      split(plain, range, " ")
      old = substr(range[2], 2) + 0
      new = substr(range[3], 2) + 0
      count = split(range[3], size, ",") > 1 ? size[2] + 0 : 1
      hunk = 1
      # "@@ -1,2 +3,4 @@ context" in words
      label = count ? "Lines " new " to " (new + count - 1) : "Removed lines"
      context = plain
      sub(/^@@[^@]*@@ ?/, "", context)
      sub(/ +$/, "", context)
      if (context != "") label = label ", inside: " context
      printf "%s\t\t\033[36m%s\033[0m\n\t\t\033[90m old  new\033[0m\n", file, label
      next
    }
    !hunk {
      if (plain ~ /^Binary/) printf "%s\t%s\tBinary file\n", file, file
      next
    }
    plain ~ /^\\/ { next }
    {
      sign = substr(plain, 1, 1)
      if (sign == "+") { key = file ":" new; a = ""; b = new++ }
      else if (sign == "-") { key = file ":" old " (removed line)"; a = old++; b = "" }
      else { key = file ":" new; a = old++; b = new++ }
      printf "%s\t%s\t\033[90m%4s %4s\033[0m %s\n", file, key, a, b, color
      comments(file, key)
    }
    END {
      if (!files) print "\t\t\033[90mNo changes to review.\033[0m"
      for (key in notes) {
        n = split(notes[key], text, "\n")
        for (i = 1; i < n; i++) printf "\t\t\033[34m┃ You:\033[0m %s: %s\n", key, text[i]
      }
    }'
}
# Open the comment line for a row; the page stays on screen while typing
pick() { # target file, file, key
  [ -n "$3" ] || return 0
  # the version on screen now, not when Enter is pressed
  printf '%s\t%s\t%s\n' "$2" "$(version "$2")" "$3" >"$1"
  echo "show-input+clear-query+change-prompt:✎ $3 › "
}

# Reload the panel when the working tree changes
state() {
  {
    git rev-parse HEAD
    git --no-optional-locks status --porcelain
    git -c diff.autoRefreshIndex=false diff
    git -c diff.autoRefreshIndex=false diff --cached
    git ls-files --others --exclude-standard -z | xargs -0 -r cksum
  } 2>/dev/null | cksum
}
# The branch and tree the Diff view shows, for Approve to compare
snapshot() { echo "$(git branch --show-current) $(state)"; }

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

rows) review_rows "${FZF_COLUMNS:-$(tput cols)}" ;;

pick) pick "$2" "${3:-}" "${4:-}" ;;

# Enter opens the comment line, and on it saves the comment
enter) # target file, file, key
  if [ "${FZF_INPUT_STATE:-hidden}" = hidden ]; then
    pick "$2" "${3:-}" "${4:-}"
  else
    me=$(printf %q "$SELF")
    IFS=$'\t' read -r file at key <"$2"
    [ -z "$FZF_QUERY" ] ||
      printf '%s\t%s\t- %s: %s\n' "$file" "$at" "$key" "$FZF_QUERY" >>"$(comments_file)"
    echo "hide-input+clear-query+reload(bash $me rows)+transform-header(bash $me header diff)"
  fi
  ;;

# Redraw a view when what it shows changes
watch) # view, review state on screen, file holding the shown diff
  me=$(printf %q "$SELF")
  review=$3
  seen=
  [ "$2" != diff ] || seen=$(cat "$4")
  while sleep 2; do
    curl -s "localhost:$FZF_PORT" >/dev/null || break
    state=$(review_state)
    now=
    [ "$2" != diff ] || now=$(snapshot)
    [ "$state $now" != "$review $seen" ] || continue
    action="transform-header(bash $me header $2)"
    case $2 in
      diff) [ "$now" = "$seen" ] || action="reload(bash $me rows)+$action" ;;
      findings) action="reload(bash $me findings-list)+refresh-preview+$action" ;;
    esac
    curl -s "localhost:$FZF_PORT" -d "$action" >/dev/null || break
    review=$state seen=$now
    # the state from before the reload: a later edit must not count as shown
    [ "$2" != diff ] || echo "$now" >"$4"
  done
  ;;

findings-list) findings_list ;;

tick) tick "$2" ;;

pr-preview) # draft, kind, file
  if [ "$3" = text ]; then
    jq -r '"\(.title)\n\n\(.body)"' "$2" | fold -s -w "${FZF_PREVIEW_COLUMNS:-80}"
  else
    git diff --no-renames "$(base)" HEAD -- "$4" | pretty
  fi
  ;;

# fzf keeps two columns for its pointer, left of the header
header) header $((FZF_COLUMNS - 2)) "$2" ;;

click) # view, [target file, file, key]
  label=$(button_at $((FZF_COLUMNS - 2)) "$FZF_CLICK_HEADER_LINE" "$FZF_CLICK_HEADER_COLUMN" "$2")
  case $label in
    '') ;;
    # the review runs in the background: after the menu, the view on screen is back
    Run_Review)
      me=$(printf %q "$SELF")
      review_running || echo "execute(bash $me choose)+transform-header(bash $me header $2)"
      ;;
    # commenting happens on the page itself
    Comment) pick "$3" "${4:-}" "${5:-}" ;;
    *) echo "print(${label,,})+accept" ;;
  esac
  ;;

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
  comments=$(comments_file)
  shown=${TMPDIR:-/tmp}/devbox-shown-$tab
  # this panel's copy of the draft on screen: another panel may rewrite the draft itself
  viewed=${TMPDIR:-/tmp}/devbox-pr-$tab
  confirm() {
    local answer
    printf '%s [y/N] ' "$1"
    read -r answer
    [[ $answer == [yY]* ]]
  }
  # lines typed up to an empty one
  ask_notes() {
    local text
    printf '%s Finish with an empty line.\n' "$1" >&2
    while IFS= read -r text && [ -n "$text" ]; do echo "$text"; done
  }
  # hand the change back to the agent with the comments
  reject() {
    local notes written
    clear
    written=$(pending)
    [ -z "$written" ] || printf 'Your comments:\n%s\n\n' "$written"
    notes=$(ask_notes 'What should change?')
    [ -n "$notes$written" ] || return 0
    tell "I reviewed your changes and reject them. Do not commit or push. Fix the following, then stop so I can review again.
$notes
$written" || return 0
    rm -f "$comments"
  }
  # drop the findings you disagree with: the ticked ones, or the highlighted one
  reject_findings() { # highlighted index; -1 is the "No open findings" row
    # shellcheck disable=SC2016  # jq expands it
    edit_findings --argjson i "$1" 'any(.findings[]; .picked and .status == null) as $ticked |
      .findings |= (to_entries | map(
        if .value.status == null and (if $ticked then .value.picked else .key == $i end)
        then .value.status = "dismissed" | .value.picked = false
        else . end | .value))'
  }
  approve_diff() {
    local branch files
    clear
    branch=$(git branch --show-current)
    files=$(uncommitted)
    [ -n "$files" ] || { pause "Nothing to approve: there are no uncommitted files."; return; }
    [ -n "$branch" ] || { pause "Check out a branch first: HEAD is detached."; return; }
    [ "$(snapshot)" = "$(cat "$shown")" ] ||
      { pause "The files changed since they were shown. Look again, then Approve."; return; }
    [ -z "$(pending)" ] || echo "This drops your pending comments."
    confirm "Approve these files, and have the agent commit and push them to $branch?
$files
" || return 0
    # the agent may have edited while the question was open
    [ "$(snapshot)" = "$(cat "$shown")" ] ||
      { pause "The files changed while the question was open. Look again, then Approve."; return; }
    tell "I reviewed your changes and approve them. Commit exactly these files and push them to the branch $branch, following the git-boundaries rules: tell me before each Touch ID prompt.
$files" || return 0
    rm -f "$comments"
    pause "Sent to the agent. Approve the Touch ID prompts on your Mac when it asks."
  }
  work_on_findings() {
    local found rev of
    clear
    found=$(open_findings '.[] | select(.picked) | "- \(.file):\(.line) \(.title). \(.detail)"')
    [ -n "$found" ] || { pause "Tick at least one finding first: click it, or press Tab."; return; }
    of=$(jq -r '.target // empty' "$json")
    rev=$(review_rev)
    [ -z "$rev" ] || rev="
The line numbers are those of revision ${rev:0:9}, which may not be what is checked out. If it is not, ask me before changing anything."
    tell "Fix these review findings and no others. Do not commit or push; stop when done so I can review again.
${of:+They are from a review of $of.}$rev
$found" || return 0
    edit_findings '.findings |= map(if .picked and .status == null then .status = "sent" | .picked = false else . end)'
    pause "Sent to the agent."
  }
  # have omp write the pull request text for HEAD; with comments, rewrite the last draft
  draft() { # [comments]
    local file from at out template prompt n
    file=$(pr_file)
    from=$(base)
    at=$(stamp)
    clear
    bar "$(tput cols)" pr tabs
    echo
    [ -n "$(git branch --show-current)" ] || { pause "Check out a branch first: HEAD is detached."; return 1; }
    if [ "${at%% *}" = "$from" ]; then
      n=$(uncommitted | wc -l)
      pause "No commits to open a pull request for.$( ((!n)) || echo " Uncommitted files: $n. Commit them first.")"
      return 1
    fi
    [ "$(git branch --show-current)" != "$(trunk)" ] || { pause "You are on the default branch."; return 1; }
    prompt="Write the title and description of a pull request for the commits and diff in this message, by the rules below. Only write them: do not push or open anything.

$(cat "$(dirname "$SELF")/../skills/pull-request/SKILL.md")"
    template=$(git ls-files | grep -iE '(^|/)pull_request_template\.md$' | head -n 1)
    [ -z "$template" ] || prompt+="

The repository's template:
$(cat "$template")"
    [ -z "${1:-}" ] || prompt+="

Your previous draft:
$(jq -r '"\(.title)\n\n\(.body)"' "$viewed")

Rewrite it for these comments:
$1"
    echo "Drafting the pull request with omp..."
    out=$(mktemp)
    if { git log --no-show-signature --format='%s%n%n%b' "$from..HEAD"; git diff "$from" HEAD; } |
      ask_omp pr-schema.json "$prompt" >"$out" &&
      jq -e --arg at "$at" "$CLEAN"' | select(.title and .body) | .title |= gsub("[\\n\\t]+"; " ") | .at = $at' \
        "$out" >"$file.tmp"; then
      mv "$file.tmp" "$file"
      rm -f "$out"
      return 0
    fi
    rm -f "$out" "$file.tmp"
    pause "The draft failed; see the error above."
    return 1
  }
  # push and open the draft pull request with exactly the text on screen
  open_pr() {
    local branch url into at files question
    branch=$(git branch --show-current)
    into=$(trunk)
    at=$(jq -r .at "$viewed")
    clear
    [ "$(stamp)" = "$at" ] || { pause "The branch moved since this draft. It will be written again."; return; }
    url=$(gh pr view "$branch" --json url,state -q 'select(.state == "OPEN").url' 2>/dev/null)
    [ -z "$url" ] || { pause "This branch already has a pull request: $url"; return; }
    question="Push $branch and open this draft pull request?"
    files=$(uncommitted)
    [ -z "$files" ] || question="You have uncommitted changes, which will not be part of the pull request:
$files
Push $branch and open the draft pull request without them?"
    confirm "$question" || return 0
    # the agent may have committed while the question was open
    [ "$(stamp)" = "$at" ] || { pause "The branch moved since this draft. It will be written again."; return; }
    echo "Approve the Touch ID prompt on your Mac to push $branch."
    # the commit the draft covers, even if the branch moves during the push
    git push origin "${at%% *}:refs/heads/$branch" || { pause "The push failed; see the error above."; return; }
    git branch -q --set-upstream-to="origin/$branch" "$branch"
    url=$(gh pr create --draft --head "$branch" ${into:+--base "$into"} \
      --title "$(jq -r .title "$viewed")" --body "$(jq -r .body "$viewed")") ||
      { pause "Pushed, but could not open the pull request; see the error above."; return; }
    rm -f "$(pr_file)" "$viewed"
    mode='diff'
    pause "Opened $url"
  }
  # one screen: the buttons stay on top, the view below them changes
  screen() { # view, then fzf options
    local view=$1 seen
    shift
    seen=$(printf %q "$(review_state)")
    fzf --layout=reverse --no-info --no-input --listen --ansi --gutter ' ' \
      --header "$(header $(($(tput cols) - 2)) "$view")" \
      --bind "resize:transform-header:bash $me header $view" \
      --bind "click-header:transform:bash $me click $view" \
      --bind "start:execute-silent(echo \$FZF_PORT >$(port_file "$tab"))" \
      --bind "start:+execute-silent(bash $me watch $view $seen $(printf %q "$shown") >/dev/null 2>&1 &)" \
      --bind 'esc:ignore' "$@"
  }
  last='diff'
  while true; do
    action=
    line=
    [ "$mode" = review ] || last=$mode
    case $mode in
      diff)
        snapshot >"$shown"
        target=$(printf %q "${TMPDIR:-/tmp}/devbox-target-$tab")
        # --disabled: what is typed is a comment, not a search
        result=$(screen diff --disabled --header-first --wrap --delimiter '\t' --with-nth 3.. \
          --bind "resize:transform-header(bash $me header diff)+reload(bash $me rows)" \
          --bind "click-header:transform:bash $me click diff $target {1} {2}" \
          --bind "left-click:transform:bash $me pick $target {1} {2}" \
          --bind "enter:transform:bash $me enter $target {1} {2}" \
          --bind 'double-click:ignore' \
          --bind 'esc:hide-input+clear-query' < <(review_rows "$(tput cols)"))
        ;;
      pr)
        if [ "$(jq -r .at "$(pr_file)" 2>/dev/null)" != "$(stamp)" ]; then
          draft || { mode='diff'; continue; }
        fi
        cp "$(pr_file)" "$viewed"
        list=$(
          printf 'text\t\e[1m%s\e[0m\n' "$(jq -r .title "$viewed")"
          git -c core.quotePath=false diff --no-renames --name-only "$(base)" HEAD | sed 's/^/file\t/'
        )
        result=$(screen pr --delimiter '\t' --with-nth 2.. \
          --preview "bash $me pr-preview $(printf %q "$viewed") {1} {2}" --preview-window 'down,60%,wrap' <<<"$list")
        ;;
      review) # the keyboard shortcut
        choose_review
        mode=$last
        continue
        ;;
      findings)
        tick="execute-silent(bash $me tick {1})+reload(bash $me findings-list)+transform-header(bash $me header findings)"
        result=$(screen findings --with-nth 2.. \
          --preview "bash $me show {1}" --preview-window 'down,60%,wrap' \
          --bind "left-click:$tick" \
          --bind "tab:$tick" \
          --bind 'enter:print(open)+accept' \
          --bind 'ctrl-x:print(reject)+accept' < <(findings_list))
        ;;
    esac
    action=$(sed -n 1p <<<"$result")
    line=$(sed -n 2p <<<"$result")
    i=${line%% *}
    case "$action" in
      diff | findings | pr) mode=$action ;;
      clear)
        clear
        [ ! -f "$comments" ] || ! confirm 'Delete all your pending comments?' || rm -f "$comments"
        ;;
      work_on_findings) work_on_findings ;;
      switch)
        mode=$(cat "$(mode_file "$tab")" 2>/dev/null || echo "$mode")
        rm -f "$(mode_file "$tab")"
        ;;
      worktree) open_pane worktree "$PWD" ;;
      open)
        [ "${i:--1}" -ge 0 ] || continue
        at=$(jq -r --argjson i "$i" '.findings[$i].line' "$json")
        file=$(jq -r --argjson i "$i" '.findings[$i].file' "$json")
        rev=$(review_rev)
        if in_checkout "$rev" "$file"; then
          # -- keeps a file name such as +!cmd from running as a less command
          less -N "+${at}g" -- "$file"
        elif git cat-file -e "$rev:$file" 2>/dev/null; then
          git show "$rev:$file" | less -N "+${at}g"
        else
          clear
          pause "$file at the reviewed revision is not in this checkout."
        fi
        ;;
      clear_all)
        clear
        ! confirm "Clear all $(open_findings) open findings?" ||
          edit_findings '.findings |= map(if .status == null then .status = "dismissed" | .picked = false else . end)'
        ;;
      approve)
        case $mode in
          diff) approve_diff ;;
          pr) open_pr ;;
        esac
        ;;
      reject)
        case $mode in
          diff) reject ;;
          findings) reject_findings "${i:--1}" ;;
          pr)
            clear
            notes=$(ask_notes 'What should change in the pull request text?')
            [ -z "$notes" ] || draft "$notes"
            ;;
        esac
        ;;
      *) sleep 0.3 ;;
    esac
  done
  ;;

choose)
  enter_repo
  choose_review
  ;;

review) # kind, [base branch | commit | PR number | instructions]
  enter_repo
  # shellcheck disable=SC2064  # the path is fixed now
  trap "rm -f $(printf %q "$(review_pid)")" EXIT
  kind=${2:-all}
  arg=${3:-}
  # the revision the line numbers belong to; empty when it is the working tree
  rev=
  case $kind in
    uncommitted) diff=$(uncommitted | while IFS= read -r f; do file_diff HEAD "$f"; done) ;;
    base)
      rev=$(git rev-parse HEAD)
      diff=$(git diff --no-color --no-ext-diff "$arg...$rev" --)
      ;;
    commit)
      rev=$(git rev-parse --verify "$arg^{commit}") || exit 1
      diff=$(git show --no-color --no-ext-diff --no-show-signature "$rev" --)
      ;;
    pr)
      rev=$(gh pr view "$arg" --json headRefOid -q .headRefOid) || exit 1
      diff=$(gh pr diff "$arg" --color never)
      ;;
    *)
      from=$(base)
      diff=$(changed "$from" | while IFS= read -r f; do file_diff "$from" "$f"; done)
      ;;
  esac
  [ -n "$diff" ] || { echo "No changes to review." >&2; exit 1; }
  prompt="Review the diff in this message by the rules below. Give each file path relative to the repository root and the line number in the new version. Write each detail as short paragraphs separated by blank lines: the problem, then one starting 'Failure:' and one starting 'Fix:'. Put code in backticks, and code of more than one line in a fenced block.

$(cat "$(dirname "$SELF")/../skills/code-review/SKILL.md")"
  case $kind in
    commit | pr) prompt+="

The checkout may not be at the revision under review." ;;
    custom) prompt+="

The user asks you to focus on this: $arg" ;;
  esac
  out=$(mktemp)
  if printf '%s\n' "$diff" | ask_omp schema.json "$prompt" >"$out" &&
    # a title or file name is one row of the list: a line break would forge another
    jq -e --arg target "$(target_name "$kind" "$arg")" --arg rev "$rev" \
      "$CLEAN"' | select(.findings | type == "array") | (.findings[] | .title, .file) |= gsub("[\\n\\t]+"; " ") | .target = $target | .rev = $rev' \
      "$out" >"$out.clean" 2>/dev/null; then
    mv "$out.clean" "$(findings_file)"
    rm -f "$out" "$(review_log)"
    exit 0
  fi
  rm -f "$out" "$out.clean"
  echo "If this is about login, run omp, then /login." >&2
  exit 1
  ;;

show)
  # -1 is the "No open findings" row; jq would read it as the last finding
  [ "$2" -ge 0 ] || exit 0
  width=${FZF_PREVIEW_COLUMNS:-80}
  IFS=$'\t' read -r severity file line < <(jq -r --argjson i "$2" '.findings[$i] | "\(.severity)\t\(.file)\t\(.line)"' "$(findings_file)")
  case $severity in
    high) color='97;41' ;;
    medium) color='30;43' ;;
    *) color='30;46' ;;
  esac
  printf '\e[1;%sm %s \e[0m  \e[36m%s:%s\e[0m\n\n' "$color" "${severity^^}" "$file" "$line"
  jq -r --argjson i "$2" '.findings[$i].title' "$(findings_file)" | fold -s -w "$width" |
    awk '{ print "\033[1m" $0 "\033[0m" }'
  echo
  # a heading for each part of the detail, then wrap, then color `code`
  jq -r --argjson i "$2" '.findings[$i].detail' "$(findings_file)" |
    awk 'NR == 1 && !/^(Failure|Fix):/ { print "\001Problem" }
      /^(Failure|Fix):/ { part = $0; sub(/:.*/, "", part); print "\001" part; sub(/^[^:]*: */, "") }
      { print }' |
    fold -s -w "$width" |
    awk -v width="$width" '/^\001/ {
        color = /Failure/ ? 31 : /Fix/ ? 32 : 34
        print "\033[1;" color "m▍" substr($0, 2) "\033[0m"
        next
      }
      /^ *```/ { block = !block; next }
      block { printf "\033[48;5;236;38;5;223m  %-*s\033[0m\n", width - 2, $0; next }
      {
        if ($0 == "") code = 0
        n = split($0, part, "`")
        out = ""
        for (i = 1; i <= n; i++) {
          if (i > 1) code = !code
          out = out (code ? "\033[48;5;237;38;5;223m" : "\033[0m") part[i]
        }
        print out "\033[0m"
      }'
  rev=$(review_rev)
  code='' as_of=''
  if in_checkout "$rev" "$file"; then
    # shellcheck disable=SC2094  # the name is only printed
    [ ! -f "$file" ] || code=$(snippet "$file" "$line" "$width" <"$file")
  elif git cat-file -e "$rev:$file" 2>/dev/null; then
    as_of=" as of ${rev:0:9}, which differs from your files"
    code=$(git show "$rev:$file" | snippet "$file" "$line" "$width")
  else
    printf '\n\e[2mCode not shown: the reviewed revision is not in this checkout\e[0m\n'
  fi
  [ -z "$code" ] || printf '\n\e[1;35m▍Code%s\e[0m\n%s\n' "$as_of" "$code"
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

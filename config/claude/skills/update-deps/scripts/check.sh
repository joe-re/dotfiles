#!/usr/bin/env bash
# Report outdated dependencies managed by ~/dotfiles. Read-only: nothing in the
# repo or the installed environment is changed (git fetch only updates remote
# refs inside lazy.nvim plugin clones).
#
# Usage: check.sh [nix|lazy|mason|mise ...]   (default: all sections)
set -uo pipefail

DOTFILES="${DOTFILES:-$HOME/dotfiles}"
export PATH="/nix/var/nix/profiles/default/bin:$PATH"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/update-deps.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

sections=("$@")
[ ${#sections[@]} -eq 0 ] && sections=(nix lazy mason mise)

# ---------------------------------------------------------------------------
check_nix() {
  echo "## nix flake inputs ($DOTFILES/nix/flake.lock)"
  if ! command -v nix >/dev/null; then echo "SKIP: nix not found"; return; fi
  local lock="$DOTFILES/nix/flake.lock" new="$WORK/flake.lock.new"
  if ! (cd "$DOTFILES/nix" && nix flake update --output-lock-file "$new" >"$WORK/nix.log" 2>&1); then
    echo "ERROR: nix flake update failed"; tail -20 "$WORK/nix.log"; return
  fi

  # Direct inputs only (transitive ones follow automatically).
  jq -r --slurpfile n "$new" '
    def info($l; $name): $l.nodes[$l.nodes.root.inputs[$name]].locked;
    .nodes.root.inputs | keys[] as $k
    | [ $k,
        (info($root; $k).rev[0:7]),
        (info($n[0]; $k).rev[0:7]),
        (info($root; $k).lastModified | strftime("%Y-%m-%d")),
        (info($n[0]; $k).lastModified | strftime("%Y-%m-%d")),
        (if info($root; $k).rev == info($n[0]; $k).rev then "up-to-date" else "OUTDATED" end),
        "\(info($root; $k).owner)/\(info($root; $k).repo)"
      ] | @tsv' --argjson root "$(cat "$lock")" "$lock" \
    | (printf 'input\tcurrent\tlatest\tcur_date\tnew_date\tstatus\trepo\n'; cat) | column -t -s $'\t'

  # Package version changes for nixpkgs-provided home.packages.
  local old_rev new_rev
  old_rev=$(jq -r '.nodes[.nodes.root.inputs.nixpkgs].locked.rev' "$lock")
  new_rev=$(jq -r '.nodes[.nodes.root.inputs.nixpkgs].locked.rev' "$new")
  if [ "$old_rev" != "$new_rev" ]; then
    echo
    echo "### nixpkgs package versions (home.nix)"
    local pkgs
    pkgs=$(sed -n '/home.packages/,/];/p' "$DOTFILES/nix/home.nix" \
      | sed 's/#.*//' | grep -oE '^\s+[a-z][A-Za-z0-9_-]+\s*$' | tr -d ' ' \
      | grep -vE 'Pkg$' | sort -u)
    {
      printf 'package\tcurrent\tlatest\n'
      for p in $pkgs; do
        o=$(nix eval --raw "github:NixOS/nixpkgs/$old_rev#$p.version" 2>/dev/null || echo "?")
        n=$(nix eval --raw "github:NixOS/nixpkgs/$new_rev#$p.version" 2>/dev/null || echo "?")
        mark=""; [ "$o" != "$n" ] && mark=" *"
        printf '%s\t%s\t%s%s\n' "$p" "$o" "$n" "$mark"
      done
    } | column -t -s $'\t'
  fi
}

# ---------------------------------------------------------------------------
check_lazy() {
  echo "## lazy.nvim plugins ($DOTFILES/config/nvim/lazy-lock.json)"
  local lock="$DOTFILES/config/nvim/lazy-lock.json"
  local dir="${XDG_DATA_HOME:-$HOME/.local/share}/nvim/lazy"
  # Plugins whose spec has `version = ...` follow release tags, not the branch
  # head. Approximation: the first "owner/repo" string in a spec file that
  # contains `version =` is treated as tag-pinned.
  local pinned
  pinned=$(grep -l 'version *=' "$DOTFILES"/config/nvim/lua/plugins/*.lua 2>/dev/null \
    | xargs -I{} grep -m1 -oE '"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+"' {} \
    | tr -d '"' | sed 's#.*/##')
  jq -r 'to_entries[] | "\(.key)\t\(.value.branch)\t\(.value.commit)"' "$lock" \
    | { while IFS=$'\t' read -r name branch commit; do
        (
          d="$dir/$name"
          if [ ! -d "$d/.git" ]; then printf '%s\t%s\t-\tNOT-INSTALLED\n' "$name" "${commit:0:7}"; exit; fi
          if grep -qxF "$name" <<<"$pinned"; then
            git -C "$d" fetch --quiet --tags origin 2>/dev/null
            tag=$(git -C "$d" tag --sort=-v:refname | grep -E '^v?[0-9]' | head -1)
            tagc=$(git -C "$d" rev-parse "$tag^{commit}" 2>/dev/null || echo "")
            if [ -z "$tagc" ]; then printf '%s\t%s\t?\tFETCH-FAILED\n' "$name" "${commit:0:7}"
            elif [ "$tagc" = "$commit" ]; then printf '%s\t%s\t%s\tup-to-date(%s)\n' "$name" "${commit:0:7}" "${tagc:0:7}" "$tag"
            else printf '%s\t%s\t%s\tOUTDATED(release %s)\n' "$name" "${commit:0:7}" "${tagc:0:7}" "$tag"
            fi
            exit
          fi
          git -C "$d" fetch --quiet origin "$branch" 2>/dev/null
          latest=$(git -C "$d" rev-parse FETCH_HEAD 2>/dev/null || echo "")
          if [ -z "$latest" ]; then printf '%s\t%s\t?\tFETCH-FAILED\n' "$name" "${commit:0:7}"; exit; fi
          if [ "$latest" = "$commit" ]; then
            printf '%s\t%s\t%s\tup-to-date\n' "$name" "${commit:0:7}" "${latest:0:7}"
          else
            behind=$(git -C "$d" rev-list --count "$commit..$latest" 2>/dev/null || echo "?")
            printf '%s\t%s\t%s\tOUTDATED(+%s)\n' "$name" "${commit:0:7}" "${latest:0:7}" "$behind"
          fi
        ) &
      done; wait; } > "$WORK/lazy.tsv"
  (printf 'plugin\tlocked\tlatest\tstatus\n'; sort "$WORK/lazy.tsv") | column -t -s $'\t'
}

# ---------------------------------------------------------------------------
check_mason() {
  echo "## mason packages (LSP servers etc.)"
  if ! command -v nvim >/dev/null; then echo "SKIP: nvim not found"; return; fi
  (cd "$HOME" && nvim --headless "+Lazy! load mason.nvim" +'lua
    local r = require("mason-registry")
    r.refresh(function()
      for _, p in ipairs(r.get_installed_packages()) do
        local cur = p:get_installed_version() or "?"
        local ok, latest = pcall(p.get_latest_version, p)
        latest = ok and latest or "?"
        io.stdout:write(table.concat({ p.name, cur, latest,
          cur == latest and "up-to-date" or "OUTDATED" }, "\t") .. "\n")
      end
      vim.cmd("qa!")
    end)' 2>/dev/null) > "$WORK/mason.tsv"
  (printf 'package\tcurrent\tlatest\tstatus\n'; cat "$WORK/mason.tsv") | column -t -s $'\t'
}

# ---------------------------------------------------------------------------
check_mise() {
  echo "## mise tools (activated from config/zsh/zshrc)"
  if ! command -v mise >/dev/null; then echo "SKIP: mise not found"; return; fi
  (cd "$HOME" && mise outdated 2>&1)
}

for s in "${sections[@]}"; do
  case "$s" in
    nix|lazy|mason|mise) "check_$s"; echo ;;
    *) echo "unknown section: $s" >&2 ;;
  esac
done

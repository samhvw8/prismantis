#!/usr/bin/env bash
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
CLAUDE="${CLAUDE_BIN:-$(ls -d "$HOME"/.local/share/mise/installs/claude/latest/claude 2>/dev/null || command -v claude)}"
[ -z "$(git status --porcelain --untracked-files=no)" ] || { echo "build-local: commit or stash your changes first" >&2; exit 1; }
start=$(git branch --show-current)
trap 'git switch -q "$start" 2>/dev/null || true' EXIT
git fetch -q origin
git switch -q fork-install
git rebase -q -X theirs origin/main || { git rebase --abort; echo "build-local: fork-install conflicts with origin/main; fix it by hand" >&2; exit 1; }
patches=()
while read -r branch pr; do
  [ -z "$branch" ] || [ "${branch:0:1}" = "#" ] && continue
  if [ -n "${pr:-}" ] && [ "$(gh pr view "$pr" -R NahumLitvin/prismantis --json state -q .state 2>/dev/null)" = "MERGED" ]; then
    echo "build-local: skip $branch, PR #$pr is merged; delete its line in scripts/local-patches"
    continue
  fi
  patches+=("$branch")
done < scripts/local-patches
git switch -q -C local fork-install
for branch in "${patches[@]}"; do
  git merge -q --no-edit "$branch" || { git merge --abort; echo "build-local: $branch conflicts; rebase it on origin/main, then run again" >&2; exit 1; }
done
base=$(sed -n 's/^  "version": "\([^"-]*\).*/\1/p' plugin/.claude-plugin/plugin.json)
version="$base-local.$(date +%Y%m%d%H%M)"
sed -i '' "s/^  \"version\": \"[^\"]*\"/  \"version\": \"$version\"/" plugin/.claude-plugin/plugin.json
git commit -q -am "Local build $version"
git push -q -f fork fork-install local "${patches[@]}"
if "$CLAUDE" plugin marketplace list | grep -q samhvw8-prismantis; then
  "$CLAUDE" plugin marketplace update samhvw8-prismantis
  "$CLAUDE" plugin update prismantis@samhvw8-prismantis
else
  "$CLAUDE" plugin marketplace add "https://github.com/samhvw8/prismantis.git#local"
  "$CLAUDE" plugin install prismantis@samhvw8-prismantis
fi
echo "build-local: installed $version from $(git rev-parse --short local); restart Claude Code to load it"

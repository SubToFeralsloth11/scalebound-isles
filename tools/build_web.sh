#!/bin/bash
# Exports the web build to build/web.  --deploy also publishes it to the gh-pages branch.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
rm -rf build/web && mkdir -p build/web && touch build/.gdignore
~/.agents/bin/heavy 400 godot --headless --path . --export-release "Web" build/web/index.html
cp web/* build/web/ 2>/dev/null || true
touch build/web/.nojekyll
ls -la build/web
if [[ "${1:-}" == "--deploy" ]]; then
	TMP=$(mktemp -d)
	git worktree prune
	if git ls-remote --exit-code origin gh-pages >/dev/null 2>&1; then
		git fetch -q origin gh-pages:refs/remotes/origin/gh-pages
		git worktree add -f --detach "$TMP" origin/gh-pages
	else
		git worktree add -f --detach "$TMP"
		(cd "$TMP" && git checkout -q --orphan gh-pages && git rm -rfq .)
	fi
	(cd "$TMP" && find . -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} + && cp -R "$ROOT/build/web/." . \
		&& git add -A && git commit -qm "Deploy web build $(date -u +%Y-%m-%dT%H:%MZ)" && git push -q origin HEAD:gh-pages)
	git worktree remove --force "$TMP"
	echo "Deployed to gh-pages"
fi

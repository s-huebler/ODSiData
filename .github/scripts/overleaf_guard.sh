#!/usr/bin/env bash
# Refuse to push manuscript/ to Overleaf when Overleaf holds edits that were
# never pulled into GitHub.
#
# Usage: overleaf_guard.sh <overleaf_clone_dir> [manuscript_dir]
# Run from the root of a FULL-history checkout (actions/checkout fetch-depth: 0).
#
# For every file in the Overleaf clone that the push would overwrite:
#   * identical to manuscript/<file>                        -> fine
#   * Overleaf's version appears in manuscript/<file>'s
#     git history (an older version GitHub has superseded)  -> fine to overwrite
#   * Overleaf's version never appears in GitHub's history  -> unpulled Overleaf
#                                                              edit: FAIL
# Files the push never touches (.bib, build artifacts, files that exist only in
# Overleaf) are skipped, because rsync without --delete leaves them alone.
# Files that exist only in Overleaf are listed as a warning so they get pulled.

set -euo pipefail

overleaf_dir="${1:?usage: overleaf_guard.sh <overleaf_clone_dir> [manuscript_dir]}"
manuscript_dir="${2:-manuscript}"

if [[ "$(git rev-parse --is-shallow-repository)" == "true" ]]; then
  echo "::error::Guard needs full git history. Set fetch-depth: 0 on actions/checkout."
  exit 2
fi

# Same exclusions as the rsync in overleaf-push.yml. Keep these two in step.
is_excluded() {
  case "$1" in
    .gitignore|*.bib|*.aux|*.log|*.out|*.toc|*.synctex.gz|*.fls|*.fdb_latexmk|*.blg|*.bbl|*.bcf|*.run.xml) return 0 ;;
    */.gitignore) return 0 ;;
  esac
  return 1
}

unpulled=()
overleaf_only=()
checked=0

while IFS= read -r -d '' abs; do
  rel="${abs#"$overleaf_dir"/}"
  base="$(basename "$rel")"
  if is_excluded "$base"; then continue; fi

  gh_file="$manuscript_dir/$rel"
  if [[ ! -f "$gh_file" ]]; then
    overleaf_only+=("$rel")
    continue
  fi

  checked=$((checked + 1))
  ol_blob="$(git hash-object --no-filters "$abs")"
  gh_blob="$(git hash-object --no-filters "$gh_file")"
  [[ "$ol_blob" == "$gh_blob" ]] && continue

  # Every blob this path has ever held on any branch (both sides of each change).
  if git log --all --format= --raw --no-abbrev --no-renames -- "$gh_file" \
       | awk '{print $3; print $4}' | grep -qx "$ol_blob"; then
    continue
  fi
  unpulled+=("$rel")
done < <(find "$overleaf_dir" -path "$overleaf_dir/.git" -prune -o -type f -print0)

echo "Guard checked $checked file(s) shared by Overleaf and $manuscript_dir/."

if (( ${#overleaf_only[@]} )); then
  echo "::warning::These files exist only in Overleaf and are not in GitHub yet (the push will not touch them; run 'Pull from Overleaf' to bring them in):"
  printf '  %s\n' "${overleaf_only[@]}"
fi

if (( ${#unpulled[@]} )); then
  echo "::error::Overleaf has edits that were never pulled into GitHub. Pushing would overwrite them, so nothing was sent."
  printf '  %s\n' "${unpulled[@]}"
  echo "Fix: run the 'Pull from Overleaf' action, then 'git pull' locally, merge your changes, and push again."
  exit 1
fi

echo "No unpulled Overleaf edits. Safe to push."

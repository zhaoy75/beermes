#!/usr/bin/env bash
set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
fixture_root=$(mktemp -d)
trap 'rm -rf "$fixture_root"' EXIT

mkdir -p "$fixture_root/scripts" "$fixture_root/DB" "$fixture_root/beeradmin_tail"
cp "$script_dir/deploy_remote.sh" "$fixture_root/scripts/deploy_remote.sh"
chmod +x "$fixture_root/scripts/deploy_remote.sh"

git -C "$fixture_root" init -q
git -C "$fixture_root" config user.email deploy-test@example.invalid
git -C "$fixture_root" config user.name deploy-test
printf "fixture\n" > "$fixture_root/beeradmin_tail/marker.txt"
printf '{"status":"fixture"}\n' > "$fixture_root/scripts/localtest_version"
git -C "$fixture_root" add .
git -C "$fixture_root" commit -qm "base"
printf "second commit\n" > "$fixture_root/README.md"
git -C "$fixture_root" add README.md
git -C "$fixture_root" commit -qm "target"

# Generated deployment history is not a build input and must not block deployment.
printf '{"status":"generated"}\n' >> "$fixture_root/scripts/localtest_version"
"$fixture_root/scripts/deploy_remote.sh" \
  --dry-run \
  --env localtest \
  --host 127.0.0.1 \
  --current HEAD~1 \
  --target HEAD >/dev/null

printf "select 1;\n" > "$fixture_root/DB/uncommitted.sql"
if "$fixture_root/scripts/deploy_remote.sh" \
  --dry-run \
  --env localtest \
  --host 127.0.0.1 \
  --current HEAD~1 \
  --target HEAD >"$fixture_root/untracked.out" 2>&1; then
  printf "error: untracked DB deploy input was accepted\n" >&2
  exit 1
fi
grep -q "DB/uncommitted.sql" "$fixture_root/untracked.out"
rm -f "$fixture_root/DB/uncommitted.sql"

printf "dirty\n" >> "$fixture_root/beeradmin_tail/marker.txt"
if "$fixture_root/scripts/deploy_remote.sh" \
  --dry-run \
  --env localtest \
  --host 127.0.0.1 \
  --current HEAD~1 \
  --target HEAD >"$fixture_root/tracked.out" 2>&1; then
  printf "error: modified Vue deploy input was accepted\n" >&2
  exit 1
fi
grep -q "beeradmin_tail/marker.txt" "$fixture_root/tracked.out"

printf "deploy dirty-tree contract: passed\n"

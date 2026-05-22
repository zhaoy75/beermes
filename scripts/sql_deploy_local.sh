#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  scripts/sql_deploy_local.sh [--dry-run] <git-hash>

Arguments:
  git-hash  Base commit/hash used by git diff.

Options:
  -n, --dry-run  Print changed SQL files and psql commands without executing them.
  -h, --help     Show this help.

Environment:
  DB_CONTAINER  Local Docker database container. Default: supabase_db_beer
  DB_USER       PostgreSQL user. Default: postgres
  DB_NAME       PostgreSQL database. Default: postgres
  DRY_RUN       Set to 1/true/yes to print commands without executing them.

Examples:
  scripts/sql_deploy_local.sh 6967546d2925acaafcbbde34ee6b52778064b5b3
  scripts/sql_deploy_local.sh --dry-run HEAD
  DB_CONTAINER=supabase-db scripts/sql_deploy_local.sh HEAD~1
USAGE
}

quote() {
  local value=${1-}
  printf "'"
  printf "%s" "$value" | sed "s/'/'\\\\''/g"
  printf "'"
}

dry_run=${DRY_RUN:-"0"}

while [[ $# -gt 0 ]]; do
  case $1 in
    -h|--help)
      usage
      exit 0
      ;;
    -n|--dry-run)
      dry_run=1
      shift
      ;;
    --)
      shift
      break
      ;;
    -*)
      printf "error: unknown option: %s\n" "$1" >&2
      usage >&2
      exit 1
      ;;
    *)
      break
      ;;
  esac
done

if [[ $# -ne 1 ]]; then
  usage >&2
  exit 1
fi

case $dry_run in
  1|true|TRUE|yes|YES)
    dry_run=1
    ;;
  0|false|FALSE|no|NO|"")
    dry_run=0
    ;;
  *)
    printf "error: DRY_RUN must be 1, true, yes, 0, false, or no\n" >&2
    exit 1
    ;;
esac

base_hash=$1
db_container=${DB_CONTAINER:-"supabase_db_beer"}
db_user=${DB_USER:-"postgres"}
db_name=${DB_NAME:-"postgres"}

if ! git rev-parse --verify --quiet "${base_hash}^{commit}" >/dev/null; then
  printf "error: git hash is not a valid commit: %s\n" "$base_hash" >&2
  exit 1
fi

sql_files=$(git diff --name-only --diff-filter=ACMR "$base_hash" -- '*.sql' '*.SQL')

if [[ -z $sql_files ]]; then
  printf "# No changed SQL files found since %s\n" "$base_hash"
  exit 0
fi

printf "# SQL files changed since %s\n" "$base_hash"
printf "%s\n" "$sql_files" | sed 's/^/# - /'
printf "\n"
printf "# Local deploy target\n"
printf "# - container: %s\n" "$db_container"
printf "# - database: %s\n" "$db_name"
printf "# - user: %s\n" "$db_user"
printf "\n"

if [[ $dry_run == 1 ]]; then
  printf "# Dry run: SQL files will not be executed\n"
else
  if ! command -v docker >/dev/null 2>&1; then
    printf "error: docker command not found\n" >&2
    exit 1
  fi
  if ! docker container inspect "$db_container" >/dev/null 2>&1; then
    printf "error: Docker container not found: %s\n" "$db_container" >&2
    exit 1
  fi
fi

while IFS= read -r sql_file; do
  if [[ $dry_run == 1 ]]; then
    printf "docker exec -i %s psql -v ON_ERROR_STOP=1 -U %s -d %s < %s\n" \
      "$(quote "$db_container")" \
      "$(quote "$db_user")" \
      "$(quote "$db_name")" \
      "$(quote "$sql_file")"
    continue
  fi

  printf "# Executing %s\n" "$sql_file"
  docker exec -i "$db_container" psql -v ON_ERROR_STOP=1 -U "$db_user" -d "$db_name" < "$sql_file"
done <<< "$sql_files"

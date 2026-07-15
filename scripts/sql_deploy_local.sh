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

Notes:
  SQL files under scripts/ are operator/helper scripts and are never included.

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

check_sql_file_safety() {
  local sql_file=$1
  local blocked=0
  local line
  local lower_line

  while IFS= read -r line || [[ -n $line ]]; do
    lower_line=$(printf "%s" "$line" | tr '[:upper:]' '[:lower:]' | sed 's/[[:space:]][[:space:]]*/ /g')
    if [[ $lower_line =~ ^[[:space:]]*-- ]]; then
      continue
    fi
    if [[ $lower_line == *"drop table"* && $lower_line != *"pg_temp"* ]]; then
      printf "error: high-risk SQL blocked in %s: DROP TABLE\n" "$sql_file" >&2
      blocked=1
    fi
    if [[ $lower_line == *"drop "*"cascade"* ]]; then
      printf "error: high-risk SQL blocked in %s: DROP ... CASCADE\n" "$sql_file" >&2
      blocked=1
    fi
    if [[ $lower_line == *"disable row level security"* ]]; then
      printf "error: high-risk SQL blocked in %s: DISABLE ROW LEVEL SECURITY\n" "$sql_file" >&2
      blocked=1
    fi
    if [[ $lower_line == *"grant all"* && ($lower_line == *" to anon"* || $lower_line == *" to authenticated"*) ]]; then
      printf "error: high-risk SQL blocked in %s: GRANT ALL to app role\n" "$sql_file" >&2
      blocked=1
    fi
  done < "$sql_file"

  return "$blocked"
}

is_deployable_sql_file() {
  local sql_file=$1
  [[ $sql_file != scripts/* && $sql_file != DB/test/* ]]
}

sql_deploy_sort_key() {
  local sql_file=$1
  case $sql_file in
    DB/ddl/*)
      printf "10"
      ;;
    DB/dml/registry_def/*)
      printf "20"
      ;;
    DB/dml/*)
      printf "30"
      ;;
    DB/function/*)
      printf "40"
      ;;
    *)
      printf "90"
      ;;
  esac
}

check_sql_files_safety() {
  local blocked=0
  local sql_file
  while IFS= read -r sql_file; do
    [[ -z $sql_file ]] && continue
    check_sql_file_safety "$sql_file" || blocked=1
  done <<< "$sql_files"
  if [[ $blocked == 1 ]]; then
    printf "error: SQL deploy blocked. Replace destructive DDL with migrations or run manually after review.\n" >&2
    exit 1
  fi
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

sql_files=$(
  git diff --name-only --diff-filter=ACMR "$base_hash" -- '*.sql' '*.SQL' |
    while IFS= read -r sql_file; do
      [[ -z $sql_file ]] && continue
      is_deployable_sql_file "$sql_file" || continue
      printf "%s\t%s\n" "$(sql_deploy_sort_key "$sql_file")" "$sql_file"
    done |
    sort -t $'\t' -k1,1 -k2,2 |
    cut -f2-
)

if [[ -z $sql_files ]]; then
  printf "# No changed SQL files found since %s\n" "$base_hash"
  exit 0
fi

check_sql_files_safety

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
    printf "docker exec -i %s psql --single-transaction -v ON_ERROR_STOP=1 -v skip_root_lot_concurrent_index=1 -U %s -d %s < %s\n" \
      "$(quote "$db_container")" \
      "$(quote "$db_user")" \
      "$(quote "$db_name")" \
      "$(quote "$sql_file")"
    continue
  fi

  printf "# Executing %s\n" "$sql_file"
  docker exec -i "$db_container" psql --single-transaction -v ON_ERROR_STOP=1 -v skip_root_lot_concurrent_index=1 -U "$db_user" -d "$db_name" < "$sql_file"
done <<< "$sql_files"

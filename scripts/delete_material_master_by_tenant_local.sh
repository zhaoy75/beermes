#!/usr/bin/env bash
set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo_root=$(cd "$script_dir/.." && pwd)
sql_file="$repo_root/scripts/delete_material_master_by_tenant.sql"

usage() {
  cat <<'USAGE'
Usage:
  scripts/delete_material_master_by_tenant_local.sh [options] <tenant-id>

Arguments:
  tenant-id  Tenant UUID whose material master rows will be deleted.

Options:
  -n, --dry-run              Execute the SQL in dry-run mode and roll back.
  --allow-reference-cleanup  Clear nullable material references before delete.
  --yes                     Skip confirmation prompt for real deletes.
  -h, --help                Show this help.

Environment:
  DB_CONTAINER  Local Docker database container. Default: supabase_db_beer
  DB_USER       PostgreSQL user. Default: postgres
  DB_NAME       PostgreSQL database. Default: postgres

Examples:
  scripts/delete_material_master_by_tenant_local.sh --dry-run 2a231822-aa8d-452a-aa5f-9f5e4293cdaa
  scripts/delete_material_master_by_tenant_local.sh 2a231822-aa8d-452a-aa5f-9f5e4293cdaa
  scripts/delete_material_master_by_tenant_local.sh --allow-reference-cleanup 2a231822-aa8d-452a-aa5f-9f5e4293cdaa
USAGE
}

quote() {
  local value=${1-}
  printf "'"
  printf "%s" "$value" | sed "s/'/'\\\\''/g"
  printf "'"
}

print_command() {
  local first=1
  local arg
  for arg in "$@"; do
    if [[ $first == 1 ]]; then
      first=0
    else
      printf " "
    fi
    quote "$arg"
  done
  printf " < %s\n" "$(quote "$sql_file")"
}

validate_uuid() {
  local value=$1

  if [[ ! $value =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]]; then
    printf "error: tenant-id must be a UUID: %s\n" "$value" >&2
    exit 1
  fi

  if [[ $value == "00000000-0000-0000-0000-000000000000" ]]; then
    printf "error: refusing all-zero tenant id\n" >&2
    exit 1
  fi
}

dry_run=0
allow_reference_cleanup=false
yes=0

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
    --allow-reference-cleanup)
      allow_reference_cleanup=true
      shift
      ;;
    --yes)
      yes=1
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

tenant_id=$1
validate_uuid "$tenant_id"

db_container=${DB_CONTAINER:-"supabase_db_beer"}
db_user=${DB_USER:-"postgres"}
db_name=${DB_NAME:-"postgres"}

if [[ ! -f $sql_file ]]; then
  printf "error: SQL file not found: %s\n" "$sql_file" >&2
  exit 1
fi

printf "# Material master cleanup target\n"
printf "# - tenant_id: %s\n" "$tenant_id"
printf "# - container: %s\n" "$db_container"
printf "# - database: %s\n" "$db_name"
printf "# - user: %s\n" "$db_user"
printf "# - SQL file: %s\n" "$sql_file"
printf "# - SQL dry_run: %s\n" "$dry_run"
printf "# - allow_reference_cleanup: %s\n" "$allow_reference_cleanup"
printf "\n"

if [[ $yes != 1 && $dry_run != 1 ]]; then
  printf "This will DELETE material master rows for tenant %s in the local database.\n" "$tenant_id"
  printf "Type the tenant id again to continue: "
  read -r confirmation
  if [[ $confirmation != "$tenant_id" ]]; then
    printf "aborted: confirmation did not match tenant id\n" >&2
    exit 1
  fi
fi

if ! command -v docker >/dev/null 2>&1; then
  printf "error: docker command not found\n" >&2
  exit 1
fi

if ! docker container inspect "$db_container" >/dev/null 2>&1; then
  printf "error: Docker container not found: %s\n" "$db_container" >&2
  exit 1
fi

cmd=(
  docker exec -i "$db_container"
  psql
  -v ON_ERROR_STOP=1
  -U "$db_user"
  -d "$db_name"
  -v "tenant_id=$tenant_id"
  -v "dry_run=$dry_run"
  -v "allow_reference_cleanup=$allow_reference_cleanup"
)

printf "# Executing:\n"
printf "# "
print_command "${cmd[@]}"
printf "\n"

"${cmd[@]}" < "$sql_file"

if [[ $dry_run == 1 ]]; then
  printf "Dry run completed. No rows were changed.\n"
else
  printf "Completed material master cleanup for tenant %s.\n" "$tenant_id"
fi

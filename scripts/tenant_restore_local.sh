#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  scripts/tenant_restore_local.sh [options] <tenant-id> <backup-dir>

Arguments:
  tenant-id   Tenant UUID to restore. Must match backup.env tenant_id.
  backup-dir  Transaction backup directory created by scripts/tenant_backup_local.sh.

Options:
  -n, --dry-run  Validate backup files and print restore actions without connecting to PostgreSQL.
  -h, --help     Show this help.

Environment:
  DB_CONTAINER  Local Docker database container. Default: supabase_db_beer
  DB_USER       PostgreSQL user. Default: postgres
  DB_NAME       PostgreSQL database. Default: postgres
  DRY_RUN       Set to 1/true/yes to print restore actions without changing data.

Notes:
  Restore runs with session_replication_role=replica inside one transaction, so DB_USER must be allowed to set it.
  The root public.tenants row is not restored; it must already exist for tenant-id.
  Restore deletes only rows matching each manifest row_filter before reloading that table data.

Examples:
  scripts/tenant_restore_local.sh 2a231822-aa8d-452a-aa5f-9f5e4293cdaa backups/tenant/2a231822-aa8d-452a-aa5f-9f5e4293cdaa_20260101_000000
  scripts/tenant_restore_local.sh --dry-run 2a231822-aa8d-452a-aa5f-9f5e4293cdaa backups/tenant/demo
USAGE
}

normalize_bool() {
  local name=$1
  local value=$2

  case $value in
    1|true|TRUE|yes|YES)
      printf "1"
      ;;
    0|false|FALSE|no|NO|"")
      printf "0"
      ;;
    *)
      printf "error: %s must be 1, true, yes, 0, false, or no\n" "$name" >&2
      exit 1
      ;;
  esac
}

validate_uuid() {
  local value=$1

  if [[ ! $value =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]]; then
    printf "error: tenant-id must be a UUID: %s\n" "$value" >&2
    exit 1
  fi
}

metadata_value() {
  local file=$1
  local key=$2

  awk -F= -v key="$key" '$1 == key { sub(/^[^=]*=/, ""); print; exit }' "$file"
}

db_container=${DB_CONTAINER:-"supabase_db_beer"}
db_user=${DB_USER:-"postgres"}
db_name=${DB_NAME:-"postgres"}
dry_run=$(normalize_bool "DRY_RUN" "${DRY_RUN:-"0"}")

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

if [[ $# -ne 2 ]]; then
  usage >&2
  exit 1
fi

tenant_id=$1
backup_dir=${2%/}
validate_uuid "$tenant_id"
tenant_id_sql="'$tenant_id'::uuid"

manifest_file="$backup_dir/manifest.tsv"
metadata_file="$backup_dir/backup.env"

if [[ ! -d $backup_dir ]]; then
  printf "error: backup directory not found: %s\n" "$backup_dir" >&2
  exit 1
fi

if [[ ! -f $manifest_file ]]; then
  printf "error: manifest not found: %s\n" "$manifest_file" >&2
  exit 1
fi

if [[ ! -f $metadata_file ]]; then
  printf "error: backup metadata not found: %s\n" "$metadata_file" >&2
  exit 1
fi

backup_tenant_id=$(metadata_value "$metadata_file" "tenant_id")
if [[ $backup_tenant_id != "$tenant_id" ]]; then
  printf "error: tenant-id does not match backup metadata\n" >&2
  printf "backup tenant_id: %s\n" "$backup_tenant_id" >&2
  printf "input tenant_id:  %s\n" "$tenant_id" >&2
  exit 1
fi

printf "# Tenant restore target\n"
printf "# - tenant_id: %s\n" "$tenant_id"
printf "# - container: %s\n" "$db_container"
printf "# - database: %s\n" "$db_name"
printf "# - user: %s\n" "$db_user"
printf "# - backup_dir: %s\n" "$backup_dir"
printf "\n"

table_count=0

while IFS=$'\t' read -r schema_name table_name data_file qualified_name column_list row_filter; do
  if [[ $schema_name == "schema" || -z ${schema_name:-} ]]; then
    continue
  fi

  case $data_file in
    /*|*../*)
      printf "error: unsafe data_file path in manifest: %s\n" "$data_file" >&2
      exit 1
      ;;
  esac

  if [[ -z ${qualified_name:-} || -z ${column_list:-} ]]; then
    printf "error: malformed manifest row for %s.%s\n" "$schema_name" "$table_name" >&2
    exit 1
  fi

  if [[ -z ${row_filter:-} ]]; then
    row_filter="tenant_id = $tenant_id_sql"
  fi

  if [[ ! -f "$backup_dir/$data_file" ]]; then
    printf "error: backup data file not found: %s\n" "$backup_dir/$data_file" >&2
    exit 1
  fi

  table_count=$((table_count + 1))
done < "$manifest_file"

if [[ $dry_run == 1 ]]; then
  printf "# Dry run: restore will not change PostgreSQL data\n"
  printf "# Runtime behavior: delete existing transaction rows from %s table(s), then COPY backup rows back\n" "$table_count"
  while IFS=$'\t' read -r schema_name table_name data_file qualified_name column_list row_filter; do
    if [[ $schema_name == "schema" || -z ${schema_name:-} ]]; then
      continue
    fi

    if [[ -z ${row_filter:-} ]]; then
      row_filter="tenant_id = $tenant_id_sql"
    fi

    printf "delete from %s where %s;\n" "$qualified_name" "$row_filter"
    printf "copy %s (%s) from %s with (format text);\n" "$qualified_name" "$column_list" "$data_file"
  done < "$manifest_file"
  exit 0
fi

if ! command -v docker >/dev/null 2>&1; then
  printf "error: docker command not found\n" >&2
  exit 1
fi

if ! docker container inspect "$db_container" >/dev/null 2>&1; then
  printf "error: Docker container not found: %s\n" "$db_container" >&2
  exit 1
fi

tenant_exists_sql="select exists(select 1 from public.tenants where id = $tenant_id_sql)"
tenant_exists=$(docker exec -i "$db_container" psql -v ON_ERROR_STOP=1 -U "$db_user" -d "$db_name" -AtX -c "$tenant_exists_sql")
if [[ $tenant_exists != "t" ]]; then
  printf "error: public.tenants row does not exist for tenant_id=%s\n" "$tenant_id" >&2
  printf "hint: create the tenant before restoring tenant-scoped rows\n" >&2
  exit 1
fi

restore_sql_file=$(mktemp)
trap 'rm -f "$restore_sql_file"' EXIT

{
  printf "\\set ON_ERROR_STOP on\n"
  printf "begin;\n"
  printf "set local session_replication_role = replica;\n"
  printf "\n"

  while IFS=$'\t' read -r schema_name table_name data_file qualified_name column_list row_filter; do
    if [[ $schema_name == "schema" || -z ${schema_name:-} ]]; then
      continue
    fi

    if [[ -z ${row_filter:-} ]]; then
      row_filter="tenant_id = $tenant_id_sql"
    fi

    printf "delete from %s where %s;\n" "$qualified_name" "$row_filter"
  done < "$manifest_file"

  printf "\n"

  while IFS=$'\t' read -r schema_name table_name data_file qualified_name column_list row_filter; do
    if [[ $schema_name == "schema" || -z ${schema_name:-} ]]; then
      continue
    fi

    printf "copy %s (%s) from stdin with (format text);\n" "$qualified_name" "$column_list"
    cat "$backup_dir/$data_file"
    printf "\\.\n"
  done < "$manifest_file"

  printf "\n"
  printf "commit;\n"
} > "$restore_sql_file"

docker exec -i "$db_container" psql -v ON_ERROR_STOP=1 -U "$db_user" -d "$db_name" < "$restore_sql_file"

printf "\n"
printf "# Tenant restore completed\n"
printf "# - tables: %s\n" "$table_count"

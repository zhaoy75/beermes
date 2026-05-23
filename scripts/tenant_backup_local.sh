#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  scripts/tenant_backup_local.sh [options] <tenant-id>

Arguments:
  tenant-id  Tenant UUID whose transaction rows will be backed up.

Options:
  -o, --output-dir DIR  Backup directory. Default: backups/tenant/<tenant-id>_<timestamp>
  -f, --force           Allow writing into an existing output directory.
  -n, --dry-run         Print the backup target without connecting to PostgreSQL.
  -h, --help            Show this help.

Environment:
  DB_CONTAINER  Local Docker database container. Default: supabase_db_beer
  DB_USER       PostgreSQL user. Default: postgres
  DB_NAME       PostgreSQL database. Default: postgres
  BACKUP_DIR    Parent directory when --output-dir is not specified. Default: backups/tenant
  DRY_RUN       Set to 1/true/yes to print the target without creating a backup.

Notes:
  Backs up configured transaction tables only, not tenant master/configuration tables.
  public.entity_attr and public.entity_attr_set are limited to entity_type in ('batch', 'lot').

Examples:
  scripts/tenant_backup_local.sh 2a231822-aa8d-452a-aa5f-9f5e4293cdaa
  scripts/tenant_backup_local.sh --output-dir backups/tenant/demo 2a231822-aa8d-452a-aa5f-9f5e4293cdaa
  scripts/tenant_backup_local.sh --dry-run 2a231822-aa8d-452a-aa5f-9f5e4293cdaa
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

timestamp() {
  date -u +"%Y%m%d_%H%M%S"
}

validate_uuid() {
  local value=$1

  if [[ ! $value =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]]; then
    printf "error: tenant-id must be a UUID: %s\n" "$value" >&2
    exit 1
  fi
}

sql_literal() {
  local value=${1-}
  printf "'"
  printf "%s" "$value" | sed "s/'/''/g"
  printf "'"
}

db_container=${DB_CONTAINER:-"supabase_db_beer"}
db_user=${DB_USER:-"postgres"}
db_name=${DB_NAME:-"postgres"}
backup_parent_dir=${BACKUP_DIR:-"backups/tenant"}
dry_run=$(normalize_bool "DRY_RUN" "${DRY_RUN:-"0"}")
output_dir=""
force=0

while [[ $# -gt 0 ]]; do
  case $1 in
    -h|--help)
      usage
      exit 0
      ;;
    -o|--output-dir)
      if [[ $# -lt 2 ]]; then
        printf "error: %s requires a directory path\n" "$1" >&2
        exit 1
      fi
      output_dir=$2
      shift 2
      ;;
    -f|--force)
      force=1
      shift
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

if [[ $# -ne 1 ]]; then
  usage >&2
  exit 1
fi

tenant_id=$1
validate_uuid "$tenant_id"
tenant_id_sql="'$tenant_id'::uuid"
tenant_filter="tenant_id = $tenant_id_sql"
transaction_table_specs=()

add_transaction_table() {
  transaction_table_specs+=("$1"$'\t'"$2"$'\t'"$3")
}

add_transaction_table public tax_batch_corrections "$tenant_filter"
add_transaction_table public tax_report_movement_refs "$tenant_filter"
add_transaction_table public tax_report_cumulative_amount_audit "$tenant_filter"
add_transaction_table public tax_reports "$tenant_filter"

add_transaction_table mes batch_equipment_assignment "$tenant_filter"
add_transaction_table mes batch_material_actual "$tenant_filter"
add_transaction_table mes batch_material_plan "$tenant_filter"
add_transaction_table mes batch_execution_log "$tenant_filter"
add_transaction_table mes batch_deviation "$tenant_filter"
add_transaction_table mes equipment_reservation "$tenant_filter"
add_transaction_table mes batch_step "$tenant_filter"
add_transaction_table public mes_batch_steps "$tenant_filter"
add_transaction_table public mes_batch_relation "$tenant_filter"

add_transaction_table public lot_edge "$tenant_filter"
add_transaction_table public inv_movement_lines "$tenant_filter"
add_transaction_table public inv_movements "$tenant_filter"
add_transaction_table public inv_inventory "$tenant_filter"

add_transaction_table public entity_attr "$tenant_filter and entity_type in ('batch', 'lot')"
add_transaction_table public entity_attr_set "$tenant_filter and entity_type in ('batch', 'lot')"

add_transaction_table public lot "$tenant_filter"
add_transaction_table public mes_batches "$tenant_filter"

if [[ -z $output_dir ]]; then
  output_dir="${backup_parent_dir%/}/${tenant_id}_$(timestamp)"
fi

printf "# Tenant backup target\n"
printf "# - tenant_id: %s\n" "$tenant_id"
printf "# - container: %s\n" "$db_container"
printf "# - database: %s\n" "$db_name"
printf "# - user: %s\n" "$db_user"
printf "# - output_dir: %s\n" "$output_dir"
printf "\n"

if [[ $dry_run == 1 ]]; then
  printf "# Dry run: backup will not be created and PostgreSQL will not be queried\n"
  printf "# Runtime behavior: back up %s configured transaction table(s), skipping tables that do not exist\n" "${#transaction_table_specs[@]}"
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

if [[ -e $output_dir && $force != 1 ]]; then
  printf "error: output directory already exists: %s\n" "$output_dir" >&2
  printf "hint: use --force to write into it\n" >&2
  exit 1
fi

mkdir -p "$output_dir"

manifest_file="${output_dir%/}/manifest.tsv"
metadata_file="${output_dir%/}/backup.env"

{
  printf "tenant_id=%s\n" "$tenant_id"
  printf "created_at=%s\n" "$(date -u +"%Y-%m-%dT%H:%M:%SZ")"
  printf "db_container=%s\n" "$db_container"
  printf "db_name=%s\n" "$db_name"
  printf "db_user=%s\n" "$db_user"
} > "$metadata_file"

printf "schema\ttable\tdata_file\tqualified_name\tcolumns\trow_filter\n" > "$manifest_file"

table_count=0
total_rows=0

for table_spec in "${transaction_table_specs[@]}"; do
  IFS=$'\t' read -r schema_name table_name row_filter <<< "$table_spec"

  if [[ -z ${schema_name:-} ]]; then
    continue
  fi

  metadata_query="
select
  format('%I.%I', n.nspname, c.relname) as qualified_name,
  (
    select string_agg(format('%I', a.attname), ', ' order by a.attnum)
    from pg_attribute a
    where a.attrelid = c.oid
      and a.attnum > 0
      and not a.attisdropped
  ) as column_list
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
where c.relkind = 'r'
  and n.nspname = $(sql_literal "$schema_name")
  and c.relname = $(sql_literal "$table_name");
"
  metadata_row=$(docker exec -i "$db_container" psql -v ON_ERROR_STOP=1 -U "$db_user" -d "$db_name" -AtX -F $'\t' -c "$metadata_query")

  if [[ -z $metadata_row ]]; then
    printf "# Skipped %s.%s, table does not exist\n" "$schema_name" "$table_name"
    continue
  fi

  IFS=$'\t' read -r qualified_name column_list <<< "$metadata_row"

  data_file="${schema_name}.${table_name}.tsv"
  data_path="${output_dir%/}/$data_file"
  copy_sql="copy (select $column_list from $qualified_name where $row_filter) to stdout with (format text)"
  count_sql="select count(*) from $qualified_name where $row_filter"

  docker exec -i "$db_container" psql -v ON_ERROR_STOP=1 -U "$db_user" -d "$db_name" -AtX -c "$copy_sql" > "$data_path"
  row_count=$(docker exec -i "$db_container" psql -v ON_ERROR_STOP=1 -U "$db_user" -d "$db_name" -AtX -c "$count_sql")

  printf "%s\t%s\t%s\t%s\t%s\t%s\n" "$schema_name" "$table_name" "$data_file" "$qualified_name" "$column_list" "$row_filter" >> "$manifest_file"
  printf "# Backed up %s row(s) from %s\n" "$row_count" "$qualified_name"

  table_count=$((table_count + 1))
  total_rows=$((total_rows + row_count))
done

printf "\n"
printf "# Tenant backup completed\n"
printf "# - tables: %s\n" "$table_count"
printf "# - rows: %s\n" "$total_rows"
printf "# - manifest: %s\n" "$manifest_file"
printf "# - metadata: %s\n" "$metadata_file"

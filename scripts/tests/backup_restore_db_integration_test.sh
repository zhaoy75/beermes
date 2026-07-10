#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
# shellcheck source=scripts/backup_restore_common.sh
source "$REPO_ROOT/scripts/backup_restore_common.sh"

DB_CONTAINER=${DB_CONTAINER:-supabase_db_beer}
DB_USER=${DB_USER:-postgres}
DB_MAINTENANCE_NAME=${DB_MAINTENANCE_NAME:-template1}
suffix="$$-$(date -u +%s)"
DB_NAME="beer_restore_test_${suffix//-/_}"
old_database_name="beer_restore_old_${suffix//-/_}"
work_dir=$(mktemp -d "${TMPDIR:-/tmp}/beer-db-restore-test.XXXXXX")

cleanup() {
  trap - EXIT INT TERM
  backup_restore_terminate_database_sessions_for "$DB_NAME" >/dev/null 2>&1 || true
  backup_restore_drop_database "$DB_NAME" >/dev/null 2>&1 || true
  backup_restore_terminate_database_sessions_for "$old_database_name" >/dev/null 2>&1 || true
  backup_restore_drop_database "$old_database_name" >/dev/null 2>&1 || true
  rm -rf "$work_dir"
}
trap cleanup EXIT INT TERM

docker container inspect "$DB_CONTAINER" >/dev/null
docker exec -i "$DB_CONTAINER" createdb -U "$DB_USER" \
  --maintenance-db="$DB_MAINTENANCE_NAME" --template=template0 "$DB_NAME"
docker exec -i "$DB_CONTAINER" psql -X -v ON_ERROR_STOP=1 -U "$DB_USER" -d "$DB_NAME" <<'SQL' >/dev/null
create table public.restore_kept (id integer primary key, value text not null);
insert into public.restore_kept values (1, 'from-backup');
SQL

backup_restore_generate_catalog "$work_dir/source-catalog.json" '' "$work_dir/source-catalog.sql" "$DB_NAME"
docker exec -i "$DB_CONTAINER" pg_dump -U "$DB_USER" -d "$DB_NAME" \
  --format=custom > "$work_dir/database.dump"
backup_restore_validate_dump_stream "$work_dir/database.dump"

docker exec -i "$DB_CONTAINER" psql -X -v ON_ERROR_STOP=1 -U "$DB_USER" -d "$DB_NAME" \
  -c 'create table public.newer_only (id integer)' >/dev/null
backup_restore_terminate_database_sessions_for "$DB_NAME"
backup_restore_rename_database "$DB_NAME" "$old_database_name"
backup_restore_create_database_from_catalog "$work_dir/source-catalog.json" "$DB_NAME"
backup_restore_apply_dump "$work_dir/database.dump" "$DB_NAME"
backup_restore_generate_catalog "$work_dir/restored-catalog.json" '' "$work_dir/restored-catalog.sql" "$DB_NAME"

cmp -s "$work_dir/source-catalog.json" "$work_dir/restored-catalog.json" || {
  printf 'FAIL: restored catalog does not match source catalog\n' >&2
  exit 1
}
[[ $(docker exec -i "$DB_CONTAINER" psql -X -qAt -U "$DB_USER" -d "$DB_NAME" \
  -c "select value from public.restore_kept where id = 1") == from-backup ]] || {
  printf 'FAIL: restored row is missing\n' >&2
  exit 1
}
[[ $(docker exec -i "$DB_CONTAINER" psql -X -qAt -U "$DB_USER" -d "$DB_NAME" \
  -c "select to_regclass('public.newer_only') is null") == t ]] || {
  printf 'FAIL: object created after backup survived exact restore\n' >&2
  exit 1
}

printf 'ok 1 - exact restore removes objects created after backup\n'

backup_restore_terminate_database_sessions_for "$DB_NAME"
backup_restore_drop_database "$DB_NAME" >/dev/null
backup_restore_rename_database "$old_database_name" "$DB_NAME"
[[ $(docker exec -i "$DB_CONTAINER" psql -X -qAt -U "$DB_USER" -d "$DB_NAME" \
  -c "select to_regclass('public.newer_only') is not null") == t ]] || {
  printf 'FAIL: retained pre-restore database could not be reinstated\n' >&2
  exit 1
}
printf 'ok 2 - retained database supports automatic rollback\n'
printf '1..2\n'

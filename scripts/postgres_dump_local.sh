#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  scripts/postgres_dump_local.sh [options]

Options:
  -o, --output FILE       Dump output file. Default: backups/postgres/<db>_<timestamp>.<ext>
  --dir DIR              Output directory when --output is not specified. Default: backups/postgres
  --format FORMAT        Dump format: custom, plain, or tar. Default: custom
  --schema SCHEMA        Dump only one schema. Can be repeated.
  --schema-only          Dump schema only.
  --data-only            Dump data only.
  --with-owner           Include ownership commands. Default omits owners.
  --with-privileges      Include privilege commands. Default omits privileges.
  -f, --force            Overwrite output file if it already exists.
  -n, --dry-run          Print the pg_dump command without creating a dump.
  -h, --help             Show this help.

Environment:
  DB_CONTAINER  Local Docker database container. Default: supabase_db_beer
  DB_USER       PostgreSQL user. Default: postgres
  DB_NAME       PostgreSQL database. Default: postgres
  DUMP_DIR      Output directory when --output is not specified. Default: backups/postgres
  DUMP_FORMAT   Dump format: custom, plain, or tar. Default: custom
  DRY_RUN       Set to 1/true/yes to print the command without creating a dump.

Examples:
  scripts/postgres_dump_local.sh
  scripts/postgres_dump_local.sh --schema public
  scripts/postgres_dump_local.sh --format plain --output backups/postgres/dev.sql
  scripts/postgres_dump_local.sh --dry-run
USAGE
}

quote() {
  local value=${1-}
  printf "'"
  printf "%s" "$value" | sed "s/'/'\\\\''/g"
  printf "'"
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
  date +"%Y%m%d_%H%M%S"
}

format_flag() {
  case $1 in
    custom)
      printf "c"
      ;;
    plain)
      printf "p"
      ;;
    tar)
      printf "t"
      ;;
    *)
      printf "error: dump format must be custom, plain, or tar\n" >&2
      exit 1
      ;;
  esac
}

format_extension() {
  case $1 in
    custom)
      printf "dump"
      ;;
    plain)
      printf "sql"
      ;;
    tar)
      printf "tar"
      ;;
    *)
      printf "error: dump format must be custom, plain, or tar\n" >&2
      exit 1
      ;;
  esac
}

db_container=${DB_CONTAINER:-"supabase_db_beer"}
db_user=${DB_USER:-"postgres"}
db_name=${DB_NAME:-"postgres"}
dump_dir=${DUMP_DIR:-"backups/postgres"}
dump_format=${DUMP_FORMAT:-"custom"}
dry_run=$(normalize_bool "DRY_RUN" "${DRY_RUN:-"0"}")
output_file=""
force=0
include_owner=0
include_privileges=0
schema_only=0
data_only=0
schemas=()

while [[ $# -gt 0 ]]; do
  case $1 in
    -h|--help)
      usage
      exit 0
      ;;
    -o|--output)
      if [[ $# -lt 2 ]]; then
        printf "error: %s requires a file path\n" "$1" >&2
        exit 1
      fi
      output_file=$2
      shift 2
      ;;
    --dir)
      if [[ $# -lt 2 ]]; then
        printf "error: %s requires a directory path\n" "$1" >&2
        exit 1
      fi
      dump_dir=$2
      shift 2
      ;;
    --format)
      if [[ $# -lt 2 ]]; then
        printf "error: %s requires a format\n" "$1" >&2
        exit 1
      fi
      dump_format=$2
      shift 2
      ;;
    --schema)
      if [[ $# -lt 2 ]]; then
        printf "error: %s requires a schema name\n" "$1" >&2
        exit 1
      fi
      schemas+=("$2")
      shift 2
      ;;
    --schema-only)
      schema_only=1
      shift
      ;;
    --data-only)
      data_only=1
      shift
      ;;
    --with-owner)
      include_owner=1
      shift
      ;;
    --with-privileges)
      include_privileges=1
      shift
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
      printf "error: unexpected argument: %s\n" "$1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

if [[ $schema_only == 1 && $data_only == 1 ]]; then
  printf "error: --schema-only and --data-only cannot be used together\n" >&2
  exit 1
fi

dump_flag=$(format_flag "$dump_format")
dump_ext=$(format_extension "$dump_format")

if [[ -z $output_file ]]; then
  output_file="${dump_dir%/}/${db_name}_$(timestamp).${dump_ext}"
fi

dump_args=(-U "$db_user" -d "$db_name" "-F$dump_flag")

if [[ $include_owner == 0 ]]; then
  dump_args+=(--no-owner)
fi

if [[ $include_privileges == 0 ]]; then
  dump_args+=(--no-privileges)
fi

if [[ $schema_only == 1 ]]; then
  dump_args+=(--schema-only)
fi

if [[ $data_only == 1 ]]; then
  dump_args+=(--data-only)
fi

if [[ ${#schemas[@]} -gt 0 ]]; then
  for schema in "${schemas[@]}"; do
    dump_args+=(--schema "$schema")
  done
fi

printf "# PostgreSQL dump target\n"
printf "# - container: %s\n" "$db_container"
printf "# - database: %s\n" "$db_name"
printf "# - user: %s\n" "$db_user"
printf "# - format: %s\n" "$dump_format"
printf "# - output: %s\n" "$output_file"
printf "\n"

if [[ $dry_run == 1 ]]; then
  printf "# Dry run: dump will not be created\n"
  printf "docker exec -i %s pg_dump" "$(quote "$db_container")"
  for arg in "${dump_args[@]}"; do
    printf " %s" "$(quote "$arg")"
  done
  printf " > %s\n" "$(quote "$output_file")"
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

if [[ -e $output_file && $force != 1 ]]; then
  printf "error: output file already exists: %s\n" "$output_file" >&2
  printf "hint: use --force to overwrite it\n" >&2
  exit 1
fi

mkdir -p "$(dirname "$output_file")"
docker exec -i "$db_container" pg_dump "${dump_args[@]}" > "$output_file"
printf "# Dump saved: %s\n" "$output_file"

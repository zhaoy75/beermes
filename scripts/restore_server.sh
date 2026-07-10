#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/backup_restore_settings.sh
source "$SCRIPT_DIR/backup_restore_settings.sh"
if [[ -n ${BACKUP_RESTORE_SETTINGS_FILE:-} ]]; then
  # shellcheck disable=SC1090
  source "$BACKUP_RESTORE_SETTINGS_FILE"
fi
# shellcheck source=scripts/backup_restore_common.sh
source "$SCRIPT_DIR/backup_restore_common.sh"

usage() {
  cat <<'USAGE'
Usage:
  scripts/restore_server.sh --env stage|localtest|prod --archive ARCHIVE \
    --mode in-place|disaster [options]

Options:
  --verify-only          Verify compatibility, checksums, roles, and DB stream; do not restore.
  --accept-data-loss     Required for every real restore.
  --yes                  Skip the final interactive confirmation.
  --dry-run              Validate arguments and print the operation plan.
  -h, --help             Show this help.

ARCHIVE must be an absolute local path beneath BACKUP_RESTORE_SOURCE_DIR or
an S3 URI beneath the configured environment prefix. A checksum sidecar is
required. Restore never applies database globals or role passwords.
USAGE
}

environment=''
archive_input=''
restore_mode=''
verify_only=0
accept_data_loss=0
assume_yes=0
dry_run=0

while [[ $# -gt 0 ]]; do
  case $1 in
    --env)
      [[ $# -ge 2 ]] || backup_restore_die '--env requires a value'
      environment=$2
      shift 2
      ;;
    --archive)
      [[ $# -ge 2 ]] || backup_restore_die '--archive requires a value'
      archive_input=$2
      shift 2
      ;;
    --mode)
      [[ $# -ge 2 ]] || backup_restore_die '--mode requires a value'
      restore_mode=$2
      shift 2
      ;;
    --verify-only)
      verify_only=1
      shift
      ;;
    --accept-data-loss)
      accept_data_loss=1
      shift
      ;;
    --yes)
      assume_yes=1
      shift
      ;;
    --dry-run)
      dry_run=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      backup_restore_die "unknown argument: $1"
      ;;
  esac
done

[[ -n $environment ]] || backup_restore_die '--env is required'
[[ -n $archive_input ]] || backup_restore_die '--archive is required'
[[ -n $restore_mode ]] || backup_restore_die '--mode is required'
backup_restore_validate_env "$environment"
configure_backup_environment "$environment"
case $restore_mode in
  in-place|disaster) ;;
  *) backup_restore_die '--mode must be in-place or disaster' ;;
esac

if [[ $verify_only != 1 && $dry_run != 1 && $accept_data_loss != 1 ]]; then
  backup_restore_die '--accept-data-loss is required for a real restore'
fi

backup_restore_validate_root BACKUP_WORK_DIR "$BACKUP_WORK_DIR"
backup_restore_validate_root BACKUP_RESTORE_SOURCE_DIR "$BACKUP_RESTORE_SOURCE_DIR"
backup_restore_validate_bool BACKUP_S3_VERSIONING_REQUIRED "$BACKUP_S3_VERSIONING_REQUIRED"
backup_restore_validate_bool BACKUP_S3_REQUIRE_BLOCK_PUBLIC_ACCESS "$BACKUP_S3_REQUIRE_BLOCK_PUBLIC_ACCESS"
backup_restore_validate_bool BACKUP_REQUIRE_RESTORE_VERIFICATION "$BACKUP_REQUIRE_RESTORE_VERIFICATION"
backup_restore_validate_bool RESTORE_REQUIRE_COMPONENT_HTTP_HEALTH "$RESTORE_REQUIRE_COMPONENT_HTTP_HEALTH"
if [[ $RESTORE_REQUIRE_COMPONENT_HTTP_HEALTH == 1 ]]; then
  [[ -n $VUE_HEALTH_URL ]] || backup_restore_die 'VUE_HEALTH_URL is required by this environment'
  [[ -n $EDGE_FUNCTION_HEALTH_URL ]] || backup_restore_die 'EDGE_FUNCTION_HEALTH_URL is required by this environment'
  [[ $STORAGE_BACKEND == disabled || -n $STORAGE_HEALTH_URL ]] || \
    backup_restore_die 'STORAGE_HEALTH_URL is required when Storage is enabled'
fi
[[ $DB_MAINTENANCE_NAME != "$DB_NAME" ]] || backup_restore_die 'DB_MAINTENANCE_NAME must differ from DB_NAME'
[[ $RESTORE_HEALTHCHECK_TIMEOUT_SECONDS =~ ^[1-9][0-9]*$ ]] || backup_restore_die 'RESTORE_HEALTHCHECK_TIMEOUT_SECONDS must be a positive integer'
[[ $RESTORE_HEALTHCHECK_ATTEMPTS =~ ^[1-9][0-9]*$ ]] || backup_restore_die 'RESTORE_HEALTHCHECK_ATTEMPTS must be a positive integer'
[[ $RESTORE_HEALTHCHECK_INTERVAL_SECONDS =~ ^[0-9]+$ ]] || backup_restore_die 'RESTORE_HEALTHCHECK_INTERVAL_SECONDS must be a non-negative integer'
backup_restore_validate_disjoint_roots BACKUP_WORK_DIR "$BACKUP_WORK_DIR" BACKUP_RESTORE_SOURCE_DIR "$BACKUP_RESTORE_SOURCE_DIR"
backup_restore_validate_disjoint_roots BACKUP_WORK_DIR "$BACKUP_WORK_DIR" VUE_ROOT "$VUE_ROOT"
backup_restore_validate_disjoint_roots BACKUP_WORK_DIR "$BACKUP_WORK_DIR" EDGE_FUNCTIONS_ROOT "$EDGE_FUNCTIONS_ROOT"
backup_restore_validate_disjoint_roots BACKUP_RESTORE_SOURCE_DIR "$BACKUP_RESTORE_SOURCE_DIR" VUE_ROOT "$VUE_ROOT"
backup_restore_validate_disjoint_roots BACKUP_RESTORE_SOURCE_DIR "$BACKUP_RESTORE_SOURCE_DIR" EDGE_FUNCTIONS_ROOT "$EDGE_FUNCTIONS_ROOT"
backup_restore_validate_disjoint_roots VUE_ROOT "$VUE_ROOT" EDGE_FUNCTIONS_ROOT "$EDGE_FUNCTIONS_ROOT"
[[ ${DEPLOYMENT_HISTORY_FILE%/*} == "${VUE_ROOT%/}" ]] || \
  backup_restore_die 'DEPLOYMENT_HISTORY_FILE must be a direct child of VUE_ROOT'
case $STORAGE_BACKEND in
  local|disabled) ;;
  s3) backup_restore_die 'STORAGE_BACKEND=s3 restore is not supported yet; refusing a partial restore' ;;
  *) backup_restore_die 'STORAGE_BACKEND must be local or disabled' ;;
esac
if [[ $STORAGE_BACKEND == local ]]; then
  backup_restore_validate_disjoint_roots BACKUP_WORK_DIR "$BACKUP_WORK_DIR" STORAGE_LOCAL_ROOT "$STORAGE_LOCAL_ROOT"
  backup_restore_validate_disjoint_roots BACKUP_RESTORE_SOURCE_DIR "$BACKUP_RESTORE_SOURCE_DIR" STORAGE_LOCAL_ROOT "$STORAGE_LOCAL_ROOT"
  backup_restore_validate_disjoint_roots VUE_ROOT "$VUE_ROOT" STORAGE_LOCAL_ROOT "$STORAGE_LOCAL_ROOT"
  backup_restore_validate_disjoint_roots EDGE_FUNCTIONS_ROOT "$EDGE_FUNCTIONS_ROOT" STORAGE_LOCAL_ROOT "$STORAGE_LOCAL_ROOT"
fi

archive_name=$(basename "$archive_input")
backup_restore_validate_archive_name "$environment" "$archive_name"

if [[ $archive_input == s3://* ]]; then
  backup_restore_validate_s3_uri "$archive_input"
  archive_source=s3
else
  [[ $archive_input == /* ]] || backup_restore_die 'local archive path must be absolute'
  archive_source=local
  source_root=$(realpath -e "$BACKUP_RESTORE_SOURCE_DIR" 2>/dev/null || true)
  archive_real=$(realpath -e "$archive_input" 2>/dev/null || true)
  [[ -n $source_root && -n $archive_real ]] || backup_restore_die "local archive does not exist: $archive_input"
  [[ -f $archive_real && ! -L $archive_input ]] || backup_restore_die "local archive is not a safe regular file: $archive_input"
  [[ $archive_real == "$source_root/"* ]] || backup_restore_die "local archive must be beneath $source_root"
  archive_input=$archive_real
fi

if [[ $dry_run == 1 ]]; then
  cat <<PLAN
# Server restore dry run
# - environment: $environment
# - archive: $archive_input
# - source: $archive_source
# - mode: $restore_mode
# - database: $DB_CONTAINER/$DB_NAME
# - Vue target: $VUE_ROOT
# - Edge Functions target: $EDGE_FUNCTIONS_ROOT
# - Storage target: $STORAGE_BACKEND${STORAGE_LOCAL_ROOT:+:$STORAGE_LOCAL_ROOT}
# - restore verification required: $BACKUP_REQUIRE_RESTORE_VERIFICATION
# Planned: resolve exact archive, verify all checksums and compatibility, validate roles and
#          full DB stream, stage files, lock, quiesce, safety backup, replace DB, compare
#          catalog, swap Storage/Functions/Vue, restart, health check, append history.
PLAN
  exit 0
fi

if [[ $verify_only != 1 && $EUID -ne 0 ]]; then
  backup_restore_die 'restore must run as root to preserve filesystem ownership'
fi
backup_restore_require_commands docker jq tar zstd sha256sum find stat awk sed realpath cut cmp grep
if [[ -n $VUE_HEALTH_URL || -n $EDGE_FUNCTION_HEALTH_URL || -n $STORAGE_HEALTH_URL ]]; then
  backup_restore_require_commands curl
fi
if [[ $archive_source == s3 ]]; then
  backup_restore_require_commands aws
  backup_restore_validate_s3_bucket
fi
docker container inspect "$DB_CONTAINER" >/dev/null 2>&1 || backup_restore_die "database container not found: $DB_CONTAINER"

umask 077
mkdir -p "$BACKUP_WORK_DIR"
work_dir=$(mktemp -d "${BACKUP_WORK_DIR%/}/restore-${environment}.XXXXXX")
extract_dir="$work_dir/extracted"
services_file="$work_dir/running-services"
archive_path="$archive_input"
sidecar_path="${archive_input}.sha256"
verification_report_path="${archive_input}.restore-verification.json"
verification_sidecar_path="${verification_report_path}.sha256"
lock_acquired=0
services_stopped=0
database_replaced=0
old_database_name=''
restore_succeeded=0
staged_paths=()
swapped_targets=()
swapped_old_paths=()

cleanup() {
  local exit_code=$?
  local path index old_path rollback_failed=0
  trap - EXIT INT TERM
  if [[ $restore_succeeded != 1 && ($database_replaced == 1 || ${#swapped_targets[@]} -gt 0) ]]; then
    backup_restore_log 'restore failed; rolling back database and filesystem replacements'
    backup_restore_stop_writers "$services_file" >/dev/null 2>&1 || true
    services_stopped=1
    for ((index = ${#swapped_targets[@]} - 1; index >= 0; index--)); do
      path=${swapped_targets[$index]}
      old_path=${swapped_old_paths[$index]}
      rm -rf "$path" || rollback_failed=1
      if [[ -n $old_path && -e $old_path ]]; then
        mv "$old_path" "$path" || rollback_failed=1
      fi
    done
    if [[ $database_replaced == 1 ]]; then
      backup_restore_terminate_database_sessions_for "$DB_NAME" >/dev/null 2>&1 || true
      backup_restore_drop_database "$DB_NAME" >/dev/null 2>&1 || rollback_failed=1
      if backup_restore_database_exists "$old_database_name"; then
        backup_restore_rename_database "$old_database_name" "$DB_NAME" >/dev/null 2>&1 || rollback_failed=1
      else
        rollback_failed=1
      fi
    fi
  fi
  if [[ $services_stopped == 1 && $rollback_failed == 0 ]]; then
    backup_restore_start_recorded_services "$services_file" || true
  elif [[ $rollback_failed == 1 ]]; then
    backup_restore_log 'automatic rollback was incomplete; application services remain stopped'
  fi
  [[ $lock_acquired == 1 ]] && backup_restore_release_lock
  for path in "${staged_paths[@]}"; do
    [[ -e $path ]] && rm -rf "$path"
  done
  rm -rf "$work_dir"
  exit "$exit_code"
}
trap cleanup EXIT INT TERM

if [[ $archive_source == s3 ]]; then
  s3_key=${archive_input#"s3://${BACKUP_S3_BUCKET}/"}
  head_result=$(aws s3api head-object --bucket "$BACKUP_S3_BUCKET" --key "$s3_key" --region "$BACKUP_S3_REGION")
  s3_version_id=$(jq -r '.VersionId // ""' <<< "$head_result")
  if [[ $BACKUP_S3_VERSIONING_REQUIRED == 1 && -z $s3_version_id ]]; then
    backup_restore_die 'S3 archive does not have the required immutable version ID'
  fi
  [[ $(jq -r '.ServerSideEncryption // ""' <<< "$head_result") == AES256 ]] || \
    backup_restore_die 'S3 archive does not report AES256 server-side encryption'
  s3_metadata_sha=$(jq -r '.Metadata.sha256 // ""' <<< "$head_result")
  archive_path="$work_dir/$archive_name"
  sidecar_path="${archive_path}.sha256"
  verification_report_path="${archive_path}.restore-verification.json"
  verification_sidecar_path="${verification_report_path}.sha256"
  version_args=()
  [[ -n $s3_version_id ]] && version_args=(--version-id "$s3_version_id")
  aws s3api get-object --bucket "$BACKUP_S3_BUCKET" --key "$s3_key" \
    --region "$BACKUP_S3_REGION" "${version_args[@]}" "$archive_path" >/dev/null
  aws s3api get-object --bucket "$BACKUP_S3_BUCKET" --key "${s3_key}.sha256" \
    --region "$BACKUP_S3_REGION" "$sidecar_path" >/dev/null
  if [[ $BACKUP_REQUIRE_RESTORE_VERIFICATION == 1 ]]; then
    aws s3api get-object --bucket "$BACKUP_S3_BUCKET" --key "${s3_key}.restore-verification.json" \
      --region "$BACKUP_S3_REGION" "$verification_report_path" >/dev/null
    aws s3api get-object --bucket "$BACKUP_S3_BUCKET" --key "${s3_key}.restore-verification.json.sha256" \
      --region "$BACKUP_S3_REGION" "$verification_sidecar_path" >/dev/null
  fi
else
  [[ ! -L $sidecar_path ]] || backup_restore_die 'local checksum sidecar must not be a symlink'
  sidecar_real=$(realpath -e "$sidecar_path" 2>/dev/null || true)
  [[ -n $sidecar_real && $sidecar_real == "$source_root/"* ]] || \
    backup_restore_die 'local checksum sidecar is missing or outside the approved source directory'
  sidecar_path=$sidecar_real
  if [[ $BACKUP_REQUIRE_RESTORE_VERIFICATION == 1 ]]; then
    [[ ! -L $verification_report_path && ! -L $verification_sidecar_path ]] || \
      backup_restore_die 'restore-verification report and checksum must not be symlinks'
    verification_report_real=$(realpath -e "$verification_report_path" 2>/dev/null || true)
    verification_sidecar_real=$(realpath -e "$verification_sidecar_path" 2>/dev/null || true)
    [[ -n $verification_report_real && $verification_report_real == "$source_root/"* ]] || \
      backup_restore_die 'restore-verification report is missing or outside the approved source directory'
    [[ -n $verification_sidecar_real && $verification_sidecar_real == "$source_root/"* ]] || \
      backup_restore_die 'restore-verification checksum is missing or outside the approved source directory'
    verification_report_path=$verification_report_real
    verification_sidecar_path=$verification_sidecar_real
  fi
fi

backup_restore_log 'verifying external checksum and archive paths'
backup_restore_verify_sidecar "$archive_path" "$sidecar_path"
if [[ $archive_source == s3 ]]; then
  [[ $s3_metadata_sha == "$(sha256sum "$archive_path" | awk '{print $1}')" ]] || \
    backup_restore_die 'S3 archive checksum metadata does not match downloaded bytes'
fi
if [[ $BACKUP_REQUIRE_RESTORE_VERIFICATION == 1 ]]; then
  backup_restore_verify_sidecar "$verification_report_path" "$verification_sidecar_path"
fi
backup_restore_extract_archive "$archive_path" "$extract_dir" "$work_dir/archive-entries"
bundle_root="$extract_dir/bundle"
manifest="$bundle_root/manifest.json"
jq -e . "$manifest" >/dev/null || backup_restore_die 'manifest is not valid JSON'

[[ $(jq -r '.bundle_schema_version' "$manifest") == 1 ]] || backup_restore_die 'unsupported bundle schema version'
[[ $(jq -r '.status' "$manifest") == complete ]] || backup_restore_die 'bundle status is not complete'
[[ $(jq -r '.environment' "$manifest") == "$environment" ]] || backup_restore_die 'manifest environment mismatch'
backup_id=$(jq -r '.backup_id' "$manifest")
[[ "beer-${backup_id}.tar.zst" == "$archive_name" ]] || backup_restore_die 'manifest backup ID does not match archive filename'
if [[ $BACKUP_REQUIRE_RESTORE_VERIFICATION == 1 ]]; then
  bundle_sha=$(sha256sum "$archive_path" | awk '{print $1}')
  jq -e --arg backup_id "$backup_id" --arg bundle_sha "$bundle_sha" --arg s3_version_id "${s3_version_id:-}" '
    .result == "success" and .full_restore_verified == true and
    .backup_id == $backup_id and .bundle_sha256 == $bundle_sha and
    (($s3_version_id == "") or .bundle_s3_version_id == $s3_version_id) and
    .components.database == true and .components.vue == true and
    .components.edge_functions == true and .components.storage == true
  ' "$verification_report_path" >/dev/null || \
    backup_restore_die 'restore-verification report is missing required successful component results'
fi
[[ $(jq -r '.server_compatibility_id' "$manifest") == "$SERVER_COMPATIBILITY_ID" ]] || \
  backup_restore_die 'server compatibility ID mismatch'
if [[ $restore_mode == disaster ]]; then
  [[ $SERVER_IMAGE_BUILD_ID != unknown ]] || backup_restore_die 'disaster restore requires configured SERVER_IMAGE_BUILD_ID'
  [[ $(jq -r '.server_image_build_id' "$manifest") == "$SERVER_IMAGE_BUILD_ID" ]] || \
    backup_restore_die 'disaster restore requires the exact server image build ID'
fi

for component in database vue edge_functions deployment_history; do
  [[ $(jq -r --arg component "$component" '.components[$component].included' "$manifest") == true ]] || \
    backup_restore_die "required component is absent: $component"
done
bundle_storage_backend=$(jq -r '.components.storage.backend' "$manifest")
[[ $bundle_storage_backend == "$STORAGE_BACKEND" ]] || backup_restore_die 'Storage backend mismatch'
if [[ $STORAGE_BACKEND == local ]]; then
  [[ $(jq -r '.components.storage.included' "$manifest") == true ]] || backup_restore_die 'local Storage bytes are absent'
fi

source_catalog_sha=$(jq -r '.postgres.catalog_sha256' "$manifest")
[[ $(sha256sum "$bundle_root/database/catalog.json" | awk '{print $1}') == "$source_catalog_sha" ]] || \
  backup_restore_die 'database catalog checksum mismatch'
[[ $(jq -r '.catalog_schema_version' "$bundle_root/database/catalog.json") == 2 ]] || \
  backup_restore_die 'database catalog is too old for exact database replacement; create a new backup first'

if [[ $STORAGE_BACKEND == local ]]; then
  : > "$work_dir/storage-actual.ndjson"
  while IFS= read -r -d '' object_file; do
    object_path=${object_file#"$bundle_root/storage/objects/"}
    jq -cn --arg path "$object_path" --arg sha256 "$(sha256sum "$object_file" | awk '{print $1}')" \
      --argjson size "$(stat -c %s "$object_file")" \
      '{path:$path,size:$size,sha256:$sha256}' >> "$work_dir/storage-actual.ndjson"
  done < <(find "$bundle_root/storage/objects" -type f -print0)
  jq -s 'sort_by(.path)' "$work_dir/storage-actual.ndjson" > "$work_dir/storage-actual.json"
  jq -S . "$bundle_root/storage/object-manifest.json" > "$work_dir/storage-expected.json"
  cmp -s "$work_dir/storage-actual.json" "$work_dir/storage-expected.json" || \
    backup_restore_die 'Storage object manifest does not match bundled bytes'
fi

backup_restore_log 'validating PostgreSQL roles, version, and complete dump stream'
source_pg_major=$(jq -r '.postgres.major_version' "$manifest")
target_pg_major=$(backup_restore_db_major)
[[ $source_pg_major == "$target_pg_major" ]] || backup_restore_die 'PostgreSQL major version mismatch'
backup_restore_validate_required_roles "$bundle_root/database/required_roles.json" \
  "$work_dir/target-roles.json" "$work_dir/target-roles.sql"
backup_restore_validate_dump_stream "$bundle_root/database/database.dump"

if [[ $verify_only == 1 ]]; then
  backup_restore_log "bundle verification complete: $archive_input"
  exit 0
fi

if [[ $assume_yes != 1 ]]; then
  if [[ ! -t 0 ]]; then
    backup_restore_die 'restore requires --yes when stdin is not interactive'
  fi
  printf 'Restore %s into %s (%s), replacing current data? [y/N] ' "$archive_name" "$environment" "$restore_mode"
  read -r answer
  [[ $answer == y || $answer == Y ]] || backup_restore_die 'restore cancelled'
fi

backup_restore_validate_root VUE_ROOT "$VUE_ROOT"
backup_restore_validate_root EDGE_FUNCTIONS_ROOT "$EDGE_FUNCTIONS_ROOT"
[[ $STORAGE_BACKEND != local ]] || backup_restore_validate_root STORAGE_LOCAL_ROOT "$STORAGE_LOCAL_ROOT"

stage_tree() {
  local source=$1
  local target=$2
  local owner=$3
  local stage="${target}.restore-${backup_id}"
  [[ ! -e $stage ]] || backup_restore_die "staging path already exists: $stage"
  mkdir -p "$stage"
  backup_restore_copy_tree "$source" "$stage"
  chown -R "$owner" "$stage"
  staged_paths+=("$stage")
}

stage_tree "$bundle_root/vue" "$VUE_ROOT" "$VUE_OWNER"
stage_tree "$bundle_root/edge-functions" "$EDGE_FUNCTIONS_ROOT" "$EDGE_FUNCTIONS_OWNER"
if [[ $STORAGE_BACKEND == local ]]; then
  stage_tree "$bundle_root/storage/objects" "$STORAGE_LOCAL_ROOT" "$STORAGE_OWNER"
fi

backup_restore_acquire_lock "$environment"
lock_acquired=1
backup_restore_record_running_services "$services_file"
services_stopped=1
backup_restore_stop_writers "$services_file"
backup_restore_terminate_database_sessions

# Revalidate state that could have changed before the lock was acquired.
docker container inspect "$DB_CONTAINER" >/dev/null 2>&1 || backup_restore_die 'database container disappeared after preflight'
[[ $(backup_restore_db_major) == "$source_pg_major" ]] || backup_restore_die 'PostgreSQL version changed after preflight'
backup_restore_validate_required_roles "$bundle_root/database/required_roles.json" \
  "$work_dir/locked-target-roles.json" "$work_dir/locked-target-roles.sql"

safety_dir="${BACKUP_LOCAL_DIR%/}/safety"
safety_destination=local
[[ $environment == prod ]] && safety_destination=both
backup_restore_log 'creating pre-restore safety bundle'
BACKUP_RESTORE_LOCK_HELD=1 BACKUP_SKIP_QUIESCE=1 BACKUP_SAFETY_CAPTURE=1 \
  "$SCRIPT_DIR/backup_server.sh" --env "$environment" --consistency quiesced \
  --destination "$safety_destination" --output-dir "$safety_dir" --yes >/dev/null

old_database_name="beer_pre_restore_${backup_id##*-}"
backup_restore_database_exists "$old_database_name" && \
  backup_restore_die "temporary pre-restore database already exists: $old_database_name"
backup_restore_log "replacing PostgreSQL database; retained current database as $old_database_name"
backup_restore_rename_database "$DB_NAME" "$old_database_name"
database_replaced=1
backup_restore_create_database_from_catalog "$bundle_root/database/catalog.json" "$DB_NAME"
backup_restore_apply_dump "$bundle_root/database/database.dump" "$DB_NAME"

backup_restore_generate_catalog "$work_dir/restored-catalog.json" '' "$work_dir/restored-catalog.sql"
restored_catalog_sha=$(sha256sum "$work_dir/restored-catalog.json" | awk '{print $1}')
[[ $restored_catalog_sha == "$source_catalog_sha" ]] || \
  backup_restore_die "restored database catalog mismatch: expected $source_catalog_sha, got $restored_catalog_sha"

swap_tree() {
  local target=$1
  local stage="${target}.restore-${backup_id}"
  local old="${target}.pre-restore-${backup_id}"
  [[ ! -e $old ]] || backup_restore_die "pre-restore path already exists: $old"
  if [[ -e $target ]]; then
    mv "$target" "$old"
  else
    old=''
  fi
  mv "$stage" "$target"
  swapped_targets+=("$target")
  swapped_old_paths+=("$old")
}

if [[ $STORAGE_BACKEND == local ]]; then
  swap_tree "$STORAGE_LOCAL_ROOT"
fi
swap_tree "$EDGE_FUNCTIONS_ROOT"
swap_tree "$VUE_ROOT"

if [[ $restore_mode == in-place && -f "${VUE_ROOT}.pre-restore-${backup_id}/$(basename "$DEPLOYMENT_HISTORY_FILE")" ]]; then
  cp -p "${VUE_ROOT}.pre-restore-${backup_id}/$(basename "$DEPLOYMENT_HISTORY_FILE")" "$DEPLOYMENT_HISTORY_FILE"
else
  cp -p "$bundle_root/deployment/version.jsonl" "$DEPLOYMENT_HISTORY_FILE"
fi
chown "$VUE_OWNER" "$DEPLOYMENT_HISTORY_FILE"

backup_restore_start_recorded_services "$services_file"
services_stopped=0
if ! docker exec -i "$DB_CONTAINER" psql -X -qAt -v ON_ERROR_STOP=1 \
  -U "$DB_USER" -d "$DB_NAME" -c 'select 1' | grep -qx 1; then
  backup_restore_die 'database health check failed'
fi
backup_restore_check_recorded_services "$services_file"
[[ -f $VUE_ROOT/index.html ]] || backup_restore_die 'Vue health check failed: index.html is missing'
[[ -d $EDGE_FUNCTIONS_ROOT ]] || backup_restore_die 'Edge Functions health check failed: source directory is missing'
[[ $STORAGE_BACKEND != local || -d $STORAGE_LOCAL_ROOT ]] || backup_restore_die 'Storage health check failed: object directory is missing'
backup_restore_check_http_endpoint Vue "$VUE_HEALTH_URL" "$VUE_HEALTH_AUTHORIZATION"
backup_restore_check_http_endpoint 'Edge Functions' "$EDGE_FUNCTION_HEALTH_URL" "$EDGE_FUNCTION_HEALTH_AUTHORIZATION"
backup_restore_check_http_endpoint Storage "$STORAGE_HEALTH_URL" "$STORAGE_HEALTH_AUTHORIZATION"

completed_at=$(date -u +'%Y-%m-%dT%H:%M:%SZ')
history_record=$(jq -cn --arg operation restore --arg result success --arg environment "$environment" \
  --arg backup_id "$backup_id" --arg archive "$archive_input" --arg mode "$restore_mode" \
  --arg completed_at "$completed_at" \
  '{operation:$operation,result:$result,environment:$environment,backup_id:$backup_id,
    archive:$archive,mode:$mode,completed_at:$completed_at}')
backup_restore_append_history "$history_record"

restore_succeeded=1
database_replaced=0
if ! backup_restore_drop_database "$old_database_name"; then
  backup_restore_log "warning: restored database is healthy, but retained old database could not be removed: $old_database_name"
fi
for old_path in "${swapped_old_paths[@]}"; do
  [[ -n $old_path ]] || continue
  rm -rf "$old_path"
done
swapped_targets=()
swapped_old_paths=()
backup_restore_release_lock
lock_acquired=0
backup_restore_log "restore complete: $backup_id"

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
  scripts/backup_server.sh --env stage|localtest|prod [options]

Options:
  --consistency MODE      quiesced or online. Default comes from settings.
  --destination TARGET   local, s3, or both. Default comes from settings.
  --output-dir DIR        Local bundle directory. Default comes from settings.
  --verify-only ARCHIVE   Verify an existing local bundle and exit.
  --yes                   Skip confirmation for a quiesced manual backup.
  --dry-run               Validate arguments and print the operation plan.
  -h, --help              Show this help.

The bundle contains PostgreSQL ownership/ACLs, Vue, Edge Functions,
deployment history, and local Supabase Storage bytes. S3-backed Supabase
Storage is rejected until its exact-version byte adapter is implemented.
USAGE
}

environment=''
consistency=''
destination=''
output_dir=''
verify_only=''
dry_run=0
assume_yes=0

while [[ $# -gt 0 ]]; do
  case $1 in
    --env)
      [[ $# -ge 2 ]] || backup_restore_die '--env requires a value'
      environment=$2
      shift 2
      ;;
    --consistency)
      [[ $# -ge 2 ]] || backup_restore_die '--consistency requires a value'
      consistency=$2
      shift 2
      ;;
    --destination)
      [[ $# -ge 2 ]] || backup_restore_die '--destination requires a value'
      destination=$2
      shift 2
      ;;
    --output-dir)
      [[ $# -ge 2 ]] || backup_restore_die '--output-dir requires a value'
      output_dir=$2
      shift 2
      ;;
    --verify-only)
      [[ $# -ge 2 ]] || backup_restore_die '--verify-only requires a value'
      verify_only=$2
      shift 2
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
backup_restore_validate_env "$environment"
configure_backup_environment "$environment"

consistency=${consistency:-$BACKUP_CONSISTENCY}
destination=${destination:-$BACKUP_DESTINATION}
output_dir=${output_dir:-$BACKUP_LOCAL_DIR}

case $consistency in
  quiesced|online) ;;
  *) backup_restore_die '--consistency must be quiesced or online' ;;
esac
case $destination in
  local|s3|both) ;;
  *) backup_restore_die '--destination must be local, s3, or both' ;;
esac

backup_restore_validate_bool BACKUP_S3_REQUIRED "$BACKUP_S3_REQUIRED"
backup_restore_validate_bool BACKUP_S3_VERIFY_DOWNLOAD "$BACKUP_S3_VERIFY_DOWNLOAD"
backup_restore_validate_bool BACKUP_S3_VERSIONING_REQUIRED "$BACKUP_S3_VERSIONING_REQUIRED"
backup_restore_validate_bool BACKUP_S3_REQUIRE_BLOCK_PUBLIC_ACCESS "$BACKUP_S3_REQUIRE_BLOCK_PUBLIC_ACCESS"
backup_restore_validate_bool RESTORE_REQUIRE_COMPONENT_HTTP_HEALTH "$RESTORE_REQUIRE_COMPONENT_HTTP_HEALTH"
if [[ $RESTORE_REQUIRE_COMPONENT_HTTP_HEALTH == 1 ]]; then
  [[ -n $VUE_HEALTH_URL ]] || backup_restore_die 'VUE_HEALTH_URL is required by this environment'
  [[ -n $EDGE_FUNCTION_HEALTH_URL ]] || backup_restore_die 'EDGE_FUNCTION_HEALTH_URL is required by this environment'
  [[ $STORAGE_BACKEND == disabled || -n $STORAGE_HEALTH_URL ]] || \
    backup_restore_die 'STORAGE_HEALTH_URL is required when Storage is enabled'
fi
[[ $RESTORE_HEALTHCHECK_TIMEOUT_SECONDS =~ ^[1-9][0-9]*$ ]] || backup_restore_die 'RESTORE_HEALTHCHECK_TIMEOUT_SECONDS must be a positive integer'
[[ $RESTORE_HEALTHCHECK_ATTEMPTS =~ ^[1-9][0-9]*$ ]] || backup_restore_die 'RESTORE_HEALTHCHECK_ATTEMPTS must be a positive integer'
[[ $RESTORE_HEALTHCHECK_INTERVAL_SECONDS =~ ^[0-9]+$ ]] || backup_restore_die 'RESTORE_HEALTHCHECK_INTERVAL_SECONDS must be a non-negative integer'
backup_restore_validate_root BACKUP_LOCAL_DIR "$output_dir"
backup_restore_validate_root BACKUP_WORK_DIR "$BACKUP_WORK_DIR"
backup_restore_validate_disjoint_roots output_dir "$output_dir" BACKUP_WORK_DIR "$BACKUP_WORK_DIR"
backup_restore_validate_disjoint_roots output_dir "$output_dir" VUE_ROOT "$VUE_ROOT"
backup_restore_validate_disjoint_roots output_dir "$output_dir" EDGE_FUNCTIONS_ROOT "$EDGE_FUNCTIONS_ROOT"
backup_restore_validate_disjoint_roots BACKUP_WORK_DIR "$BACKUP_WORK_DIR" VUE_ROOT "$VUE_ROOT"
backup_restore_validate_disjoint_roots BACKUP_WORK_DIR "$BACKUP_WORK_DIR" EDGE_FUNCTIONS_ROOT "$EDGE_FUNCTIONS_ROOT"
backup_restore_validate_disjoint_roots VUE_ROOT "$VUE_ROOT" EDGE_FUNCTIONS_ROOT "$EDGE_FUNCTIONS_ROOT"
[[ ${DEPLOYMENT_HISTORY_FILE%/*} == "${VUE_ROOT%/}" ]] || \
  backup_restore_die 'DEPLOYMENT_HISTORY_FILE must be a direct child of VUE_ROOT'

if [[ $STORAGE_BACKEND == s3 ]]; then
  backup_restore_die 'STORAGE_BACKEND=s3 is not supported yet; refusing an incomplete backup'
fi
case $STORAGE_BACKEND in
  local|disabled) ;;
  *) backup_restore_die 'STORAGE_BACKEND must be local or disabled' ;;
esac
if [[ $STORAGE_BACKEND == local ]]; then
  backup_restore_validate_disjoint_roots output_dir "$output_dir" STORAGE_LOCAL_ROOT "$STORAGE_LOCAL_ROOT"
  backup_restore_validate_disjoint_roots BACKUP_WORK_DIR "$BACKUP_WORK_DIR" STORAGE_LOCAL_ROOT "$STORAGE_LOCAL_ROOT"
  backup_restore_validate_disjoint_roots VUE_ROOT "$VUE_ROOT" STORAGE_LOCAL_ROOT "$STORAGE_LOCAL_ROOT"
  backup_restore_validate_disjoint_roots EDGE_FUNCTIONS_ROOT "$EDGE_FUNCTIONS_ROOT" STORAGE_LOCAL_ROOT "$STORAGE_LOCAL_ROOT"
  if [[ -z $verify_only && $consistency == online ]]; then
    backup_restore_die 'online backup cannot include consistent local Storage bytes; use --consistency quiesced'
  fi
fi

if [[ -z $verify_only && $environment == prod && $consistency != quiesced && ${BACKUP_SAFETY_CAPTURE:-0} != 1 ]]; then
  backup_restore_die 'prod backup requires --consistency quiesced'
fi
if [[ -z $verify_only && ($environment == prod || $BACKUP_S3_REQUIRED == 1) && \
  $destination == local && ${BACKUP_SAFETY_CAPTURE:-0} != 1 ]]; then
  backup_restore_die 'this environment requires an S3 destination'
fi
if [[ -z $verify_only && ($destination == s3 || $destination == both) ]]; then
  [[ -n $BACKUP_S3_BUCKET ]] || backup_restore_die 'BACKUP_S3_BUCKET is required for an S3 destination'
  [[ $BACKUP_S3_ENCRYPTION == AES256 ]] || backup_restore_die 'v1 supports BACKUP_S3_ENCRYPTION=AES256 only'
fi

if [[ -n $verify_only ]]; then
  [[ $verify_only == /* ]] || backup_restore_die '--verify-only requires an absolute local path'
  [[ -f $verify_only && ! -L $verify_only ]] || backup_restore_die "archive is missing or unsafe: $verify_only"
  backup_restore_validate_archive_name "$environment" "$(basename "$verify_only")"
  if [[ $dry_run == 1 ]]; then
    printf '# Backup verification dry run\n# - environment: %s\n# - archive: %s\n' "$environment" "$verify_only"
    exit 0
  fi
  backup_restore_require_commands zstd tar sha256sum jq
  backup_restore_verify_sidecar "$verify_only" "${verify_only}.sha256"
  verify_work=$(mktemp -d "${TMPDIR:-/tmp}/beer-backup-verify.XXXXXX")
  trap 'rm -rf "$verify_work"' EXIT
  backup_restore_extract_archive "$verify_only" "$verify_work" "$verify_work/entries"
  [[ $(jq -r '.environment' "$verify_work/bundle/manifest.json") == "$environment" ]] || \
    backup_restore_die 'manifest environment mismatch'
  backup_restore_log "verified archive: $verify_only"
  exit 0
fi

if [[ $dry_run == 1 ]]; then
  cat <<PLAN
# Server backup dry run
# - environment: $environment
# - consistency: $consistency
# - destination: $destination
# - output_dir: $output_dir
# - database: $DB_CONTAINER/$DB_NAME
# - Vue: $VUE_ROOT
# - Edge Functions: $EDGE_FUNCTIONS_ROOT
# - Storage: $STORAGE_BACKEND${STORAGE_LOCAL_ROOT:+:$STORAGE_LOCAL_ROOT}
# - S3 prefix: s3://${BACKUP_S3_BUCKET:-<not-configured>}/${BACKUP_S3_ENV_PREFIX#/}/
# Planned: lock, preflight, optional quiesce, exported DB snapshot, full dump validation,
#          filesystem capture, internal/external checksums, archive, optional S3 verification.
PLAN
  exit 0
fi

backup_restore_require_commands docker jq tar zstd sha256sum find stat awk sed od tr cut cmp grep
if [[ -n $VUE_HEALTH_URL || -n $EDGE_FUNCTION_HEALTH_URL || -n $STORAGE_HEALTH_URL ]]; then
  backup_restore_require_commands curl
fi
docker container inspect "$DB_CONTAINER" >/dev/null 2>&1 || backup_restore_die "database container not found: $DB_CONTAINER"
[[ -d $SUPABASE_DOCKER_DIR ]] || backup_restore_die "Supabase Docker directory not found: $SUPABASE_DOCKER_DIR"
backup_restore_assert_plain_tree Vue "$VUE_ROOT"
backup_restore_assert_plain_tree 'Edge Functions' "$EDGE_FUNCTIONS_ROOT"
if [[ $STORAGE_BACKEND == local ]]; then
  backup_restore_assert_plain_tree Storage "$STORAGE_LOCAL_ROOT"
fi
if [[ $destination == s3 || $destination == both ]]; then
  backup_restore_require_commands aws
  backup_restore_validate_s3_bucket
fi
if [[ $environment == prod && ($SERVER_IMAGE_ID == unknown || $SERVER_IMAGE_BUILD_ID == unknown) ]]; then
  backup_restore_die 'prod backup requires configured SERVER_IMAGE_ID and SERVER_IMAGE_BUILD_ID'
fi

if [[ $consistency == quiesced && $assume_yes != 1 && ${BACKUP_SAFETY_CAPTURE:-0} != 1 ]]; then
  if [[ ! -t 0 ]]; then
    backup_restore_die 'quiesced backup requires --yes when stdin is not interactive'
  fi
  printf 'Stop application services temporarily and create a %s backup? [y/N] ' "$environment"
  read -r answer
  [[ $answer == y || $answer == Y ]] || backup_restore_die 'backup cancelled'
fi

umask 077
mkdir -p "$output_dir" "$BACKUP_WORK_DIR"
work_dir=$(mktemp -d "${BACKUP_WORK_DIR%/}/backup-${environment}.XXXXXX")
bundle_root="$work_dir/capture/bundle"
services_file="$work_dir/running-services"
snapshot_file="$work_dir/snapshot-id"
exporter_pid=''
services_stopped=0
lock_acquired=0
archive_partial=''

cleanup() {
  local exit_code=$?
  if [[ -n $exporter_pid ]]; then
    kill "$exporter_pid" 2>/dev/null || true
    wait "$exporter_pid" 2>/dev/null || true
  fi
  if [[ $services_stopped == 1 ]]; then
    backup_restore_start_recorded_services "$services_file" || true
  fi
  [[ $lock_acquired == 1 ]] && backup_restore_release_lock
  [[ -n $archive_partial && -e $archive_partial ]] && rm -f "$archive_partial"
  rm -rf "$work_dir"
  exit "$exit_code"
}
trap cleanup EXIT INT TERM

if [[ ${BACKUP_RESTORE_LOCK_HELD:-0} != 1 ]]; then
  backup_restore_acquire_lock "$environment"
  lock_acquired=1
fi

started_at=$(date -u +'%Y-%m-%dT%H:%M:%SZ')
timestamp=$(date -u +'%Y%m%dT%H%M%SZ')
random_suffix=$(od -An -N6 -tx1 /dev/urandom | tr -d ' \n')
backup_id="${environment}-${timestamp}-${random_suffix}"
archive_name="beer-${backup_id}.tar.zst"
archive_path="${output_dir%/}/${archive_name}"
archive_partial="${archive_path}.partial"
[[ ! -e $archive_path && ! -e ${archive_path}.sha256 ]] || backup_restore_die "backup output already exists: $archive_path"

backup_restore_record_running_services "$services_file"
if [[ $consistency == quiesced && ${BACKUP_SKIP_QUIESCE:-0} != 1 ]]; then
  services_stopped=1
  backup_restore_stop_writers "$services_file"
  backup_restore_terminate_database_sessions
fi

mkdir -p "$bundle_root/database" "$bundle_root/vue" "$bundle_root/edge-functions" \
  "$bundle_root/deployment" "$bundle_root/storage/objects" "$bundle_root/config"

backup_restore_log 'opening exported PostgreSQL snapshot'
docker exec -i "$DB_CONTAINER" psql -X -qAt -v ON_ERROR_STOP=1 \
  -U "$DB_USER" -d "$DB_NAME" > "$snapshot_file" <<'SQL' &
begin isolation level repeatable read read only;
select pg_export_snapshot();
select pg_sleep(86400);
SQL
exporter_pid=$!

snapshot_id=''
for _ in {1..100}; do
  snapshot_id=$(awk 'NF {print; exit}' "$snapshot_file" 2>/dev/null || true)
  [[ -n $snapshot_id ]] && break
  kill -0 "$exporter_pid" 2>/dev/null || backup_restore_die 'PostgreSQL snapshot exporter exited unexpectedly'
  sleep 0.1
done
[[ -n $snapshot_id ]] || backup_restore_die 'timed out while exporting PostgreSQL snapshot'

backup_restore_log 'capturing PostgreSQL dump, catalog, roles, and globals'
docker exec -i "$DB_CONTAINER" pg_dump -U "$DB_USER" -d "$DB_NAME" \
  --format=custom --snapshot="$snapshot_id" > "$bundle_root/database/database.dump"
[[ -s $bundle_root/database/database.dump ]] || backup_restore_die 'PostgreSQL dump is empty'
backup_restore_generate_catalog "$bundle_root/database/catalog.json" "$snapshot_id" "$work_dir/catalog.sql"
backup_restore_generate_required_roles "$bundle_root/database/required_roles.json" "$snapshot_id" "$work_dir/roles.sql"
docker exec -i "$DB_CONTAINER" pg_dumpall -U "$DB_USER" --globals-only --no-role-passwords \
  > "$bundle_root/database/globals.sql"
sha256sum "$bundle_root/database/catalog.json" | awk '{print $1}' > "$bundle_root/database/catalog.sha256"
backup_restore_validate_dump_stream "$bundle_root/database/database.dump"

kill "$exporter_pid" 2>/dev/null || true
wait "$exporter_pid" 2>/dev/null || true
exporter_pid=''

backup_restore_log 'capturing Vue, Edge Functions, history, and Storage'
backup_restore_copy_tree "$VUE_ROOT" "$bundle_root/vue" "$(basename "$DEPLOYMENT_HISTORY_FILE")"
backup_restore_copy_tree "$EDGE_FUNCTIONS_ROOT" "$bundle_root/edge-functions"
if [[ -f $DEPLOYMENT_HISTORY_FILE ]]; then
  cp -p "$DEPLOYMENT_HISTORY_FILE" "$bundle_root/deployment/version.jsonl"
else
  : > "$bundle_root/deployment/version.jsonl"
fi

storage_included=false
if [[ $STORAGE_BACKEND == local ]]; then
  storage_included=true
  backup_restore_copy_tree "$STORAGE_LOCAL_ROOT" "$bundle_root/storage/objects"
  : > "$work_dir/storage.ndjson"
  while IFS= read -r -d '' object_file; do
    object_path=${object_file#"$bundle_root/storage/objects/"}
    jq -cn --arg path "$object_path" --arg sha256 "$(sha256sum "$object_file" | awk '{print $1}')" \
      --argjson size "$(stat -c %s "$object_file")" \
      '{path:$path,size:$size,sha256:$sha256}' >> "$work_dir/storage.ndjson"
  done < <(find "$bundle_root/storage/objects" -type f -print0)
  jq -s 'sort_by(.path)' "$work_dir/storage.ndjson" > "$bundle_root/storage/object-manifest.json"
else
  printf '[]\n' > "$bundle_root/storage/object-manifest.json"
fi
jq -n --arg backend "$STORAGE_BACKEND" --arg source "$STORAGE_LOCAL_ROOT" \
  '{backend:$backend,source_path:$source}' > "$bundle_root/storage/metadata.json"

compose_sha=''
if [[ -f $SUPABASE_DOCKER_DIR/docker-compose.yml ]]; then
  compose_sha=$(sha256sum "$SUPABASE_DOCKER_DIR/docker-compose.yml" | awk '{print $1}')
fi
jq -n --arg compatibility_id "$SERVER_COMPATIBILITY_ID" --arg compose_sha256 "$compose_sha" \
  '{server_compatibility_id:$compatibility_id,compose_file_sha256:$compose_sha256}' \
  > "$bundle_root/config/fingerprints.json"

postgres_major=$(backup_restore_db_major)
postgres_version=$(docker exec -i "$DB_CONTAINER" psql -X -qAt -U "$DB_USER" -d "$DB_NAME" -c 'show server_version')
pg_dump_version=$(docker exec -i "$DB_CONTAINER" pg_dump --version)
pg_restore_version=$(docker exec -i "$DB_CONTAINER" pg_restore --version)
catalog_sha=$(cat "$bundle_root/database/catalog.sha256")
captured_at=$(date -u +'%Y-%m-%dT%H:%M:%SZ')
deployment_target=$(tail -n 1 "$bundle_root/deployment/version.jsonl" 2>/dev/null || true)

jq -n \
  --arg backup_id "$backup_id" --arg environment "$environment" \
  --arg started_at "$started_at" --arg captured_at "$captured_at" \
  --arg hostname "$(hostname)" --arg image_id "$SERVER_IMAGE_ID" \
  --arg image_build_id "$SERVER_IMAGE_BUILD_ID" --arg compatibility_id "$SERVER_COMPATIBILITY_ID" \
  --arg tool_version "$BACKUP_TOOL_VERSION" --arg consistency "$consistency" \
  --arg deployment_target "$deployment_target" --arg postgres_version "$postgres_version" \
  --arg pg_dump_version "$pg_dump_version" --arg pg_restore_version "$pg_restore_version" \
  --arg catalog_sha "$catalog_sha" --arg storage_backend "$STORAGE_BACKEND" \
  --argjson postgres_major "$postgres_major" --argjson storage_included "$storage_included" \
  '{bundle_schema_version:1,backup_id:$backup_id,environment:$environment,status:"complete",
    started_at:$started_at,captured_at:$captured_at,hostname:$hostname,
    server_image_id:$image_id,server_image_build_id:$image_build_id,
    server_compatibility_id:$compatibility_id,backup_tool_version:$tool_version,
    consistency:$consistency,deployment_target:$deployment_target,
    postgres:{major_version:$postgres_major,server_version:$postgres_version,
      pg_dump_version:$pg_dump_version,pg_restore_version:$pg_restore_version,
      database_dump:"database/database.dump",acl_included:true,owner_commands_included:true,
      catalog_path:"database/catalog.json",catalog_sha256:$catalog_sha},
    components:{database:{included:true,path:"database/database.dump"},
      globals:{included:true,path:"database/globals.sql",role_passwords_included:false},
      vue:{included:true,path:"vue"},edge_functions:{included:true,path:"edge-functions"},
      deployment_history:{included:true,path:"deployment/version.jsonl"},
      storage:{included:$storage_included,backend:$storage_backend,path:"storage/objects",
        object_manifest_path:"storage/object-manifest.json"}},
    verification:{archive_stream_verified:true,isolated_restore_verified:false},warnings:[]}' \
  | jq -S . > "$bundle_root/manifest.json"

backup_restore_write_checksums "$bundle_root"
backup_restore_log "compressing bundle: $archive_path"
tar -C "$work_dir/capture" -cf - bundle | zstd -q -T0 -6 -o "$archive_partial"
mv "$archive_partial" "$archive_path"
archive_partial=''
archive_sha=$(sha256sum "$archive_path" | awk '{print $1}')
printf '%s  %s\n' "$archive_sha" "$archive_name" > "${archive_path}.sha256"
backup_restore_verify_sidecar "$archive_path" "${archive_path}.sha256"

s3_uri=''
s3_version_id=''
if [[ $destination == s3 || $destination == both ]]; then
  s3_key=$(backup_restore_s3_key "$archive_name")
  s3_uri="s3://${BACKUP_S3_BUCKET}/${s3_key}"
  if aws s3api head-object --bucket "$BACKUP_S3_BUCKET" --key "$s3_key" \
    --region "$BACKUP_S3_REGION" >/dev/null 2>&1; then
    backup_restore_die "S3 archive key already exists: $s3_uri"
  fi
  backup_restore_log "uploading verified bundle to $s3_uri"
  put_result=$(aws s3api put-object --bucket "$BACKUP_S3_BUCKET" --key "$s3_key" \
    --body "$archive_path" --region "$BACKUP_S3_REGION" \
    --server-side-encryption AES256 --checksum-algorithm SHA256 \
    --metadata "backup-id=$backup_id,sha256=$archive_sha")
  s3_version_id=$(jq -r '.VersionId // ""' <<< "$put_result")
  [[ -n $(jq -r '.ChecksumSHA256 // ""' <<< "$put_result") ]] || \
    backup_restore_die 'S3 upload did not return a provider SHA-256 checksum'
  if [[ $BACKUP_S3_VERSIONING_REQUIRED == 1 && -z $s3_version_id ]]; then
    backup_restore_die 'S3 upload did not return a version ID'
  fi
  aws s3api put-object --bucket "$BACKUP_S3_BUCKET" --key "${s3_key}.sha256" \
    --body "${archive_path}.sha256" --region "$BACKUP_S3_REGION" \
    --server-side-encryption AES256 --checksum-algorithm SHA256 >/dev/null
  version_args=()
  [[ -n $s3_version_id ]] && version_args=(--version-id "$s3_version_id")
  head_result=$(aws s3api head-object --bucket "$BACKUP_S3_BUCKET" --key "$s3_key" \
    --region "$BACKUP_S3_REGION" "${version_args[@]}")
  [[ $(jq -r '.ServerSideEncryption // ""' <<< "$head_result") == AES256 ]] || \
    backup_restore_die 'S3 object does not report AES256 server-side encryption'
  [[ $(jq -r '.Metadata.sha256 // ""' <<< "$head_result") == "$archive_sha" ]] || \
    backup_restore_die 'S3 object checksum metadata does not match local archive'
  [[ $(jq -r '.ContentLength' <<< "$head_result") == $(stat -c %s "$archive_path") ]] || \
    backup_restore_die 'S3 object size does not match local archive'
  if [[ $BACKUP_S3_VERIFY_DOWNLOAD == 1 ]]; then
    aws s3api get-object --bucket "$BACKUP_S3_BUCKET" --key "$s3_key" \
      --region "$BACKUP_S3_REGION" "${version_args[@]}" \
      "$work_dir/s3-verify.tar.zst" >/dev/null
    [[ $(sha256sum "$work_dir/s3-verify.tar.zst" | awk '{print $1}') == "$archive_sha" ]] || \
      backup_restore_die 'downloaded S3 archive checksum mismatch'
  fi
fi

if [[ $services_stopped == 1 ]]; then
  backup_restore_start_recorded_services "$services_file"
  services_stopped=0
  docker exec -i "$DB_CONTAINER" psql -X -qAt -v ON_ERROR_STOP=1 \
    -U "$DB_USER" -d "$DB_NAME" -c 'select 1' | grep -qx 1 || \
    backup_restore_die 'database health check failed after backup'
  backup_restore_check_recorded_services "$services_file"
  backup_restore_check_http_endpoint Vue "$VUE_HEALTH_URL" "$VUE_HEALTH_AUTHORIZATION"
  backup_restore_check_http_endpoint 'Edge Functions' "$EDGE_FUNCTION_HEALTH_URL" "$EDGE_FUNCTION_HEALTH_AUTHORIZATION"
  backup_restore_check_http_endpoint Storage "$STORAGE_HEALTH_URL" "$STORAGE_HEALTH_AUTHORIZATION"
fi

completed_at=$(date -u +'%Y-%m-%dT%H:%M:%SZ')
history_record=$(jq -cn --arg operation backup --arg result success --arg environment "$environment" \
  --arg backup_id "$backup_id" --arg archive "$archive_path" --arg sha256 "$archive_sha" \
  --arg s3_uri "$s3_uri" --arg s3_version_id "$s3_version_id" --arg completed_at "$completed_at" \
  '{operation:$operation,result:$result,environment:$environment,backup_id:$backup_id,
    archive:$archive,sha256:$sha256,s3_uri:$s3_uri,s3_version_id:$s3_version_id,completed_at:$completed_at}')
backup_restore_append_history "$history_record"

backup_restore_log "backup complete: $archive_path"
printf '%s\n' "$archive_path"

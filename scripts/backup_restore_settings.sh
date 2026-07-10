#!/usr/bin/env bash

# Non-secret defaults for server-side disaster recovery. Override these values
# from a root-owned file named by BACKUP_RESTORE_SETTINGS_FILE or via the
# environment before invoking backup_server.sh or restore_server.sh.

: "${BACKUP_LOCAL_DIR:=/home/ubuntu/backups/disaster}"
: "${BACKUP_WORK_DIR:=/home/ubuntu/backups/work}"
: "${BACKUP_RESTORE_SOURCE_DIR:=$BACKUP_LOCAL_DIR}"
: "${BACKUP_HISTORY_DIR:=/home/ubuntu/backups/history}"
: "${OPERATION_LOCK_DIR:=/home/ubuntu/deploy/locks}"

: "${SERVER_IMAGE_ID:=unknown}"
: "${SERVER_IMAGE_BUILD_ID:=unknown}"
: "${SERVER_COMPATIBILITY_ID:=beer-server-v1}"

: "${SUPABASE_DOCKER_DIR:=/home/ubuntu/supabase/docker}"
: "${DB_CONTAINER:=supabase-db}"
: "${DB_COMPOSE_SERVICE:=db}"
: "${DB_USER:=postgres}"
: "${DB_NAME:=postgres}"
: "${DB_MAINTENANCE_NAME:=template1}"
: "${VUE_ROOT:=/var/www/vue}"
: "${VUE_OWNER:=ubuntu:www-data}"
: "${DEPLOYMENT_HISTORY_FILE:=/var/www/vue/version}"
: "${EDGE_FUNCTIONS_ROOT:=/home/ubuntu/supabase/docker/volumes/functions}"
: "${EDGE_FUNCTIONS_OWNER:=ubuntu:ubuntu}"

# Set to disabled when Supabase Storage object bytes are not managed by this
# installation. The first implementation intentionally rejects s3 here.
: "${STORAGE_BACKEND:=local}"
: "${STORAGE_LOCAL_ROOT:=/home/ubuntu/supabase/docker/volumes/storage}"
: "${STORAGE_OWNER:=root:root}"

: "${BACKUP_S3_BUCKET:=}"
: "${BACKUP_S3_PREFIX:=beer}"
: "${BACKUP_S3_REGION:=ap-northeast-1}"
: "${BACKUP_S3_ENCRYPTION:=AES256}"
: "${BACKUP_S3_VERSIONING_REQUIRED:=1}"
: "${BACKUP_S3_REQUIRE_BLOCK_PUBLIC_ACCESS:=1}"
: "${BACKUP_LOCAL_RETAIN_COUNT:=2}"
: "${BACKUP_TOOL_VERSION:=1.1.0}"

: "${RESTORE_HEALTHCHECK_TIMEOUT_SECONDS:=10}"
: "${RESTORE_HEALTHCHECK_ATTEMPTS:=15}"
: "${RESTORE_HEALTHCHECK_INTERVAL_SECONDS:=2}"
: "${VUE_HEALTH_URL:=http://127.0.0.1/}"
: "${VUE_HEALTH_AUTHORIZATION:=}"
: "${EDGE_FUNCTION_HEALTH_URL:=}"
: "${EDGE_FUNCTION_HEALTH_AUTHORIZATION:=}"
: "${STORAGE_HEALTH_URL:=}"
: "${STORAGE_HEALTH_AUTHORIZATION:=}"

configure_backup_environment() {
  local environment=$1

  case $environment in
    stage)
      : "${BACKUP_CONSISTENCY:=quiesced}"
      : "${BACKUP_DESTINATION:=local}"
      : "${BACKUP_S3_REQUIRED:=0}"
      : "${BACKUP_S3_VERIFY_DOWNLOAD:=0}"
      : "${BACKUP_REQUIRE_RESTORE_VERIFICATION:=0}"
      : "${RESTORE_REQUIRE_COMPONENT_HTTP_HEALTH:=0}"
      ;;
    localtest)
      : "${BACKUP_CONSISTENCY:=quiesced}"
      : "${BACKUP_DESTINATION:=local}"
      : "${BACKUP_S3_REQUIRED:=0}"
      : "${BACKUP_S3_VERIFY_DOWNLOAD:=0}"
      : "${BACKUP_REQUIRE_RESTORE_VERIFICATION:=0}"
      : "${RESTORE_REQUIRE_COMPONENT_HTTP_HEALTH:=0}"
      ;;
    prod)
      : "${BACKUP_CONSISTENCY:=quiesced}"
      : "${BACKUP_DESTINATION:=both}"
      BACKUP_S3_REQUIRED=1
      BACKUP_S3_VERIFY_DOWNLOAD=1
      BACKUP_S3_VERSIONING_REQUIRED=1
      BACKUP_S3_REQUIRE_BLOCK_PUBLIC_ACCESS=1
      : "${BACKUP_REQUIRE_RESTORE_VERIFICATION:=0}"
      RESTORE_REQUIRE_COMPONENT_HTTP_HEALTH=1
      ;;
    *)
      printf 'error: environment must be stage, localtest, or prod\n' >&2
      return 1
      ;;
  esac

  BACKUP_HISTORY_FILE="${BACKUP_HISTORY_FILE:-${BACKUP_HISTORY_DIR%/}/${environment}.jsonl}"
  BACKUP_S3_ENV_PREFIX="${BACKUP_S3_PREFIX%/}/${environment}"
}

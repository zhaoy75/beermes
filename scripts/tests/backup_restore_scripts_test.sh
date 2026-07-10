#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
BACKUP_SCRIPT="$REPO_ROOT/scripts/backup_server.sh"
RESTORE_SCRIPT="$REPO_ROOT/scripts/restore_server.sh"
COMMON_SCRIPT="$REPO_ROOT/scripts/backup_restore_common.sh"
DEPLOY_SCRIPT="$REPO_ROOT/scripts/deploy_remote.sh"
tests_run=0

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

assert_contains() {
  local output=$1
  local expected=$2
  [[ $output == *"$expected"* ]] || fail "expected output to contain: $expected"
}

assert_fails() {
  local output
  if output=$("$@" 2>&1); then
    fail "command unexpectedly succeeded: $*"
  fi
  printf '%s' "$output"
}

run_test() {
  local name=$1
  shift
  "$@"
  tests_run=$((tests_run + 1))
  printf 'ok %d - %s\n' "$tests_run" "$name"
}

test_help() {
  local output
  output=$("$BACKUP_SCRIPT" --help)
  assert_contains "$output" 'stage|localtest|prod'
  assert_contains "$output" '--verify-only ARCHIVE'
  output=$("$RESTORE_SCRIPT" --help)
  assert_contains "$output" '--accept-data-loss'
  assert_contains "$output" 'in-place|disaster'
}

test_invalid_environment() {
  local output
  output=$(assert_fails "$BACKUP_SCRIPT" --env test --dry-run)
  assert_contains "$output" 'environment must be stage, localtest, or prod'
}

test_backup_dry_run() {
  local output
  output=$(BACKUP_LOCAL_DIR=/tmp/beer-test/backups \
    BACKUP_WORK_DIR=/tmp/beer-test/work \
    "$BACKUP_SCRIPT" --env localtest --dry-run)
  assert_contains "$output" 'environment: localtest'
  assert_contains "$output" 'consistency: quiesced'
  assert_contains "$output" 'destination: local'

  output=$(BACKUP_LOCAL_DIR=/tmp/beer-test/backups \
    BACKUP_WORK_DIR=/tmp/beer-test/work \
    BACKUP_S3_BUCKET=beer-private-backups \
    EDGE_FUNCTION_HEALTH_URL=http://127.0.0.1/functions-health \
    STORAGE_HEALTH_URL=http://127.0.0.1/storage-health \
    "$BACKUP_SCRIPT" --env prod --dry-run)
  assert_contains "$output" 'consistency: quiesced'
  assert_contains "$output" 'destination: both'
  assert_contains "$output" 's3://beer-private-backups/beer/prod/'
}

test_online_local_storage_rejected() {
  local output
  output=$(assert_fails env BACKUP_LOCAL_DIR=/tmp/beer-test/backups \
    BACKUP_WORK_DIR=/tmp/beer-test/work STORAGE_BACKEND=local \
    "$BACKUP_SCRIPT" --env localtest --consistency online --dry-run)
  assert_contains "$output" 'online backup cannot include consistent local Storage bytes'
}

test_unsupported_storage_rejected() {
  local output
  output=$(assert_fails env BACKUP_LOCAL_DIR=/tmp/beer-test/backups \
    BACKUP_WORK_DIR=/tmp/beer-test/work STORAGE_BACKEND=s3 \
    "$BACKUP_SCRIPT" --env localtest --dry-run)
  assert_contains "$output" 'STORAGE_BACKEND=s3 is not supported yet'
}

test_restore_acknowledgement() {
  local output archive
  archive=/tmp/beer-test/backups/beer-localtest-20260710T010203Z-012345abcdef.tar.zst
  output=$(assert_fails "$RESTORE_SCRIPT" --env localtest --archive "$archive" --mode in-place)
  assert_contains "$output" '--accept-data-loss is required'
}

test_restore_s3_dry_run() {
  local output
  output=$(BACKUP_WORK_DIR=/tmp/beer-test/work \
    BACKUP_RESTORE_SOURCE_DIR=/tmp/beer-test/backups \
    BACKUP_S3_BUCKET=beer-private-backups \
    "$RESTORE_SCRIPT" --env stage \
    --archive s3://beer-private-backups/beer/stage/beer-stage-20260710T010203Z-012345abcdef.tar.zst \
    --mode disaster --dry-run)
  assert_contains "$output" 'source: s3'
  assert_contains "$output" 'mode: disaster'
}

test_production_restore_policy_is_usable() {
  local output
  output=$(BACKUP_WORK_DIR=/tmp/beer-test/work \
    BACKUP_RESTORE_SOURCE_DIR=/tmp/beer-test/backups \
    BACKUP_S3_BUCKET=beer-private-backups \
    EDGE_FUNCTION_HEALTH_URL=http://127.0.0.1/functions-health \
    STORAGE_HEALTH_URL=http://127.0.0.1/storage-health \
    "$RESTORE_SCRIPT" --env prod \
    --archive s3://beer-private-backups/beer/prod/beer-prod-20260710T010203Z-012345abcdef.tar.zst \
    --mode in-place --dry-run)
  assert_contains "$output" 'restore verification required: 0'
}

test_production_health_probes_are_required() {
  local output
  output=$(assert_fails env BACKUP_LOCAL_DIR=/tmp/beer-test/backups \
    BACKUP_WORK_DIR=/tmp/beer-test/work BACKUP_S3_BUCKET=beer-private-backups \
    "$BACKUP_SCRIPT" --env prod --dry-run)
  assert_contains "$output" 'EDGE_FUNCTION_HEALTH_URL is required'
}

test_deploy_uses_shared_lock() {
  local acquire_line backup_line release_line
  acquire_line=$(rg -n '^acquire_remote_operation_lock$' "$DEPLOY_SCRIPT" | cut -d: -f1)
  backup_line=$(rg -n '^printf "\\n# Remote backup' "$DEPLOY_SCRIPT" | cut -d: -f1)
  release_line=$(rg -n '^release_remote_operation_lock$' "$DEPLOY_SCRIPT" | tail -n 1 | cut -d: -f1)
  [[ -n $acquire_line && -n $backup_line && -n $release_line ]] || fail 'deploy lock calls are missing'
  ((acquire_line < backup_line && release_line > backup_line)) || fail 'deploy lock does not cover remote mutation'
}

test_archive_name_and_s3_confinement() {
  local output
  output=$(assert_fails bash -c \
    'set -euo pipefail; source "$1"; backup_restore_validate_archive_name stage beer-prod-20260710T010203Z-012345abcdef.tar.zst' \
    test "$COMMON_SCRIPT")
  assert_contains "$output" 'archive filename does not match environment'

  output=$(assert_fails env BACKUP_S3_BUCKET=beer-private-backups BACKUP_S3_ENV_PREFIX=beer/stage \
    bash -c 'set -euo pipefail; source "$1"; backup_restore_validate_s3_uri "$2"' test "$COMMON_SCRIPT" \
    s3://beer-private-backups/beer/prod/beer-prod-20260710T010203Z-012345abcdef.tar.zst)
  assert_contains "$output" 'must be beneath'
}

test_archive_fixture_validation() {
  local fixture output
  fixture=$(mktemp -d "${TMPDIR:-/tmp}/beer-archive-test.XXXXXX")
  mkdir -p "$fixture/source/bundle/data"
  printf '{}\n' > "$fixture/source/bundle/manifest.json"
  printf 'fixture\n' > "$fixture/source/bundle/data/file with spaces.txt"
  bash -c 'set -euo pipefail; source "$1"; backup_restore_write_checksums "$2"' \
    test "$COMMON_SCRIPT" "$fixture/source/bundle"
  tar -C "$fixture/source" -cf - bundle | zstd -q -o "$fixture/valid.tar.zst"
  bash -c 'set -euo pipefail; source "$1"; backup_restore_extract_archive "$2" "$3" "$4"' \
    test "$COMMON_SCRIPT" "$fixture/valid.tar.zst" "$fixture/extracted" "$fixture/entries"
  [[ -f $fixture/extracted/bundle/data/file\ with\ spaces.txt ]] || fail 'valid archive was not extracted'

  mkdir -p "$fixture/unsafe/bundle"
  printf '{}\n' > "$fixture/unsafe/bundle/manifest.json"
  ln -s /etc/passwd "$fixture/unsafe/bundle/unsafe-link"
  tar -C "$fixture/unsafe" -cf - bundle | zstd -q -o "$fixture/unsafe.tar.zst"
  output=$(assert_fails bash -c \
    'set -euo pipefail; source "$1"; backup_restore_extract_archive "$2" "$3" "$4"' \
    test "$COMMON_SCRIPT" "$fixture/unsafe.tar.zst" "$fixture/rejected" "$fixture/unsafe-entries")
  assert_contains "$output" 'links or special file types'
  rm -rf "$fixture"
}

run_test 'help documents both commands' test_help
run_test 'invalid legacy environment is rejected' test_invalid_environment
run_test 'backup dry-run applies environment policy' test_backup_dry_run
run_test 'online local Storage backup is rejected' test_online_local_storage_rejected
run_test 'unsupported external Storage fails closed' test_unsupported_storage_rejected
run_test 'restore requires explicit data-loss acknowledgement' test_restore_acknowledgement
run_test 'restore S3 dry-run is confined and non-networked' test_restore_s3_dry_run
run_test 'production restore has no unavailable report dependency by default' test_production_restore_policy_is_usable
run_test 'production requires component HTTP health probes' test_production_health_probes_are_required
run_test 'deploy uses the shared remote operation lock' test_deploy_uses_shared_lock
run_test 'archive names and S3 prefixes are confined' test_archive_name_and_s3_confinement
run_test 'real archives preserve spaces and reject links' test_archive_fixture_validation

printf '1..%d\n' "$tests_run"

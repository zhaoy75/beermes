#!/usr/bin/env bash
set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo_root=$(cd "$script_dir/.." && pwd)
settings_file=${DEPLOY_SETTINGS_FILE:-"$script_dir/deploy_remote_settings.sh"}
ssh_key_args=()
ssh_key_arg_count=0

if [[ -f $settings_file ]]; then
  # shellcheck source=scripts/deploy_remote_settings.sh
  source "$settings_file"
fi

usage() {
  cat <<'USAGE'
Usage:
  scripts/deploy_remote.sh --env stage|localtest|prod --target <git-commit> [options]

Required:
  --env stage|localtest|prod
                         Deployment environment.
  --target <git-commit>  Target git commit to deploy.

Options:
  --current <git-commit> Current deployed version. If omitted, read from remote version file.
  -i, --pem-file, --ssh-key <path>
                         SSH PEM/key file override. If omitted and the selected
                         environment has no key configured, default SSH auth is used.
  --host <hostname>      Hostname override for the selected environment.
  --dry-run              Print actions without changing remote or local version files.
  --yes                  Skip confirmation prompt.
  -h, --help             Show this help.

Settings:
  scripts/deploy_remote_settings.sh is sourced when present.
  Expected settings include STAGE_HOST, STAGE_SSH_KEY, LOCALTEST_HOST,
  optional LOCALTEST_SSH_KEY, PROD_HOST, PROD_SSH_KEY,
  EDGE_FUNCTION_SOURCE_DIR, REMOTE_APP_ROOT, REMOTE_VERSION_FILE,
  REMOTE_SQL_DIR, REMOTE_BACKUP_DIR, REMOTE_SUPABASE_DOCKER_DIR,
  REMOTE_FUNCTIONS_DIR, REMOTE_OPERATION_LOCK_DIR, DB_CONTAINER, DB_USER, DB_NAME.

Notes:
  SQL files under scripts/ are operator/helper scripts and are never included.

Examples:
  scripts/deploy_remote.sh --dry-run --env stage --current HEAD~1 --target HEAD
  scripts/deploy_remote.sh --dry-run --env localtest --current HEAD~1 --target HEAD
  scripts/deploy_remote.sh --env prod --current <current-sha> --target <target-sha>
  scripts/deploy_remote.sh --env prod --target <target-sha> --pem-file ../production.pem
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
  printf "\n"
}

run_cmd() {
  if [[ $dry_run == 1 ]]; then
    printf "+ "
    print_command "$@"
    return 0
  fi
  "$@"
}

run_in_dir() {
  local dir=$1
  local arg
  shift
  if [[ $dry_run == 1 ]]; then
    printf "+ (cd %s &&" "$(quote "$dir")"
    for arg in "$@"; do
      printf " "
      quote "$arg"
    done
    printf ")\n"
    return 0
  fi
  (cd "$dir" && "$@")
}

run_ssh() {
  local remote_command=$1
  if [[ $ssh_key_arg_count -gt 0 ]]; then
    run_cmd ssh "${ssh_key_args[@]}" "$remote_target" "$remote_command"
  else
    run_cmd ssh "$remote_target" "$remote_command"
  fi
}

run_scp() {
  if [[ $ssh_key_arg_count -gt 0 ]]; then
    run_cmd scp "${ssh_key_args[@]}" "$@"
  else
    run_cmd scp "$@"
  fi
}

release_remote_operation_lock() {
  local release_command
  [[ ${deploy_lock_acquired:-0} == 1 ]] || return 0
  release_command="if [ \"\$(cat $(quote "$remote_operation_lock_path/token") 2>/dev/null || true)\" = $(quote "$deploy_lock_token") ]; then rm -f $(quote "$remote_operation_lock_path/token") && rmdir $(quote "$remote_operation_lock_path"); else printf '%s\n' 'error: deploy lock ownership changed; refusing to remove it' >&2; exit 1; fi"
  run_ssh "$release_command"
  deploy_lock_acquired=0
}

cleanup_remote_operation_lock() {
  local exit_code=$?
  trap - EXIT INT TERM
  if [[ ${deploy_lock_acquired:-0} == 1 ]]; then
    release_remote_operation_lock || printf 'warning: failed to release remote operation lock: %s\n' "$remote_operation_lock_path" >&2
  fi
  exit "$exit_code"
}

acquire_remote_operation_lock() {
  local lock_parent acquire_command
  lock_parent=${remote_operation_lock_path%/*}
  acquire_command="umask 077; mkdir -p $(quote "$lock_parent"); if ! mkdir $(quote "$remote_operation_lock_path") 2>/dev/null; then printf '%s\n' $(quote "error: another deploy, backup, or restore holds $remote_operation_lock_path") >&2; exit 1; fi; printf '%s\n' $(quote "$deploy_lock_token") > $(quote "$remote_operation_lock_path/token")"
  run_ssh "$acquire_command"
  deploy_lock_acquired=1
  trap cleanup_remote_operation_lock EXIT INT TERM
}

json_escape() {
  local value=${1-}
  value=${value//\\/\\\\}
  value=${value//\"/\\\"}
  value=${value//$'\n'/\\n}
  value=${value//$'\r'/\\r}
  value=${value//$'\t'/\\t}
  printf "%s" "$value"
}

json_deploy_row() {
  printf '{"deployed_at":"%s","env":"%s","previous":"%s","target":"%s","sql_backup":"%s","app_backup":"%s","functions_backup":"%s","status":"success"}' \
    "$(json_escape "$deployed_at")" \
    "$(json_escape "$env_name")" \
    "$(json_escape "$current_commit")" \
    "$(json_escape "$target_commit")" \
    "$(json_escape "$db_backup_path")" \
    "$(json_escape "$app_backup_path")" \
    "$(json_escape "$functions_backup_path")"
}

print_prefixed_list() {
  local item
  for item in "$@"; do
    printf "# - %s\n" "$item"
  done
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

check_sql_file_safety() {
  local sql_file=$1
  local path=$2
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
  done < "$path"

  return "$blocked"
}

check_sql_files_safety() {
  local sql_file
  local blocked=0
  for sql_file in "$@"; do
    [[ -z $sql_file ]] && continue
    check_sql_file_safety "$sql_file" "$deploy_source_dir/$sql_file" || blocked=1
  done
  if [[ $blocked == 1 ]]; then
    printf "error: SQL deploy blocked. Replace destructive DDL with migrations or run manually after review.\n" >&2
    exit 1
  fi
}

check_clean_deploy_inputs() {
  local dirty_inputs
  dirty_inputs=$(
    git -C "$repo_root" status --short --untracked-files=all -- \
      DB \
      beeradmin_tail \
      "$edge_function_source_dir" \
      scripts/deploy_remote.sh \
      scripts/deploy_remote_settings.sh \
      scripts/export_sql_deploy_commands.sh
  )
  if [[ -z $dirty_inputs ]]; then
    return 0
  fi

  printf "error: deploy inputs differ from target commit %s\n" "$target_commit" >&2
  printf "%s\n" "$dirty_inputs" | sed 's/^/  /' >&2
  printf "error: commit or stash these files before deploying; generated scripts/*_version files are ignored\n" >&2
  exit 1
}

resolve_remote_current_version() {
  local remote_command
  remote_command="if [ -f $(quote "$remote_version_file") ]; then awk '/\"status\"[[:space:]]*:[[:space:]]*\"success\"/ { line = \$0 } END { if (line != \"\") print line }' $(quote "$remote_version_file") | sed -n 's/.*\"target\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p'; fi"
  if [[ $ssh_key_arg_count -gt 0 ]]; then
    ssh "${ssh_key_args[@]}" "$remote_target" "$remote_command"
  else
    ssh "$remote_target" "$remote_command"
  fi
}

env_name=""
target_ref=""
current_ref=""
host_override=""
pem_override=""
dry_run=0
yes=0

while [[ $# -gt 0 ]]; do
  case $1 in
    -h|--help)
      usage
      exit 0
      ;;
    --env)
      if [[ $# -lt 2 || -z ${2-} ]]; then
        printf "error: --env requires stage, localtest, or prod\n" >&2
        usage >&2
        exit 1
      fi
      env_name=$2
      shift 2
      ;;
    --env=*)
      env_name=${1#*=}
      shift
      ;;
    --target)
      if [[ $# -lt 2 || -z ${2-} ]]; then
        printf "error: --target requires a git commit\n" >&2
        usage >&2
        exit 1
      fi
      target_ref=$2
      shift 2
      ;;
    --target=*)
      target_ref=${1#*=}
      shift
      ;;
    --current)
      if [[ $# -lt 2 || -z ${2-} ]]; then
        printf "error: --current requires a git commit\n" >&2
        usage >&2
        exit 1
      fi
      current_ref=$2
      shift 2
      ;;
    --current=*)
      current_ref=${1#*=}
      shift
      ;;
    --host)
      if [[ $# -lt 2 || -z ${2-} ]]; then
        printf "error: --host requires a hostname\n" >&2
        usage >&2
        exit 1
      fi
      host_override=$2
      shift 2
      ;;
    --host=*)
      host_override=${1#*=}
      shift
      ;;
    -i|--pem-file|--ssh-key)
      if [[ $# -lt 2 || -z ${2-} ]]; then
        printf "error: %s requires a key file path\n" "$1" >&2
        usage >&2
        exit 1
      fi
      pem_override=$2
      shift 2
      ;;
    --pem-file=*|--ssh-key=*)
      pem_override=${1#*=}
      shift
      ;;
    --dry-run)
      dry_run=1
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
      printf "error: unexpected argument: %s\n" "$1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

if [[ -z $env_name || -z $target_ref ]]; then
  usage >&2
  exit 1
fi

case $env_name in
  stage)
    host=${host_override:-${STAGE_HOST:-${TEST_HOST:-}}}
    pem_file=${pem_override:-${STAGE_SSH_KEY:-${TEST_SSH_KEY:-${SSH_KEY:-}}}}
    build_command=(npm run build:stage)
    local_version_file="$script_dir/stage_version"
    ;;
  localtest)
    host=${host_override:-${LOCALTEST_HOST:-}}
    pem_file=${pem_override:-${LOCALTEST_SSH_KEY-}}
    build_command=(npm run build:localtest)
    local_version_file="$script_dir/localtest_version"
    ;;
  prod)
    host=${host_override:-${PROD_HOST:-}}
    pem_file=${pem_override:-${PROD_SSH_KEY:-${SSH_KEY:-}}}
    build_command=(npm run build:prod)
    local_version_file="$script_dir/prod_version"
    ;;
  *)
    printf "error: --env must be stage, localtest, or prod\n" >&2
    exit 1
    ;;
esac

ssh_user=${SSH_USER:-ubuntu}
remote_target="${ssh_user}@${host}"
remote_app_root=${REMOTE_APP_ROOT:-/var/www/vue}
remote_version_file=${REMOTE_VERSION_FILE:-/var/www/vue/version}
remote_sql_dir=${REMOTE_SQL_DIR:-/home/ubuntu/sql_deploy}
remote_backup_dir=${REMOTE_BACKUP_DIR:-/home/ubuntu/deploy_backups}
remote_operation_lock_dir=${REMOTE_OPERATION_LOCK_DIR:-/home/ubuntu/deploy/locks}
remote_supabase_docker_dir=${REMOTE_SUPABASE_DOCKER_DIR:-"/home/${ssh_user}/supabase/docker"}
remote_functions_dir=${REMOTE_FUNCTIONS_DIR:-"${remote_supabase_docker_dir%/}/volumes/functions"}
edge_function_source_dir=${EDGE_FUNCTION_SOURCE_DIR:-supabase/supabase/functions}
edge_function_source_dir=${edge_function_source_dir%/}
edge_function_source_prefix="${edge_function_source_dir}/"
db_container=${DB_CONTAINER:-supabase-db}
db_user=${DB_USER:-postgres}
db_name=${DB_NAME:-postgres}
run_npm_ci=${RUN_NPM_CI:-1}
deploy_source_dir=$repo_root
remote_operation_lock_path="${remote_operation_lock_dir%/}/${env_name}.backup-restore.lock"
deploy_lock_token="deploy-$$-$(date -u +%s)-$RANDOM"
deploy_lock_acquired=0

if [[ -z $host ]]; then
  printf "error: no host configured for env %s\n" "$env_name" >&2
  exit 1
fi

if [[ -z $pem_file && $env_name != "localtest" ]]; then
  printf "error: no PEM/key file configured for env %s\n" "$env_name" >&2
  exit 1
fi

if [[ -n $pem_file ]]; then
  ssh_key_args=(-i "$pem_file")
  ssh_key_arg_count=${#ssh_key_args[@]}
fi

if ! git -C "$repo_root" rev-parse --verify --quiet "${target_ref}^{commit}" >/dev/null; then
  printf "error: target is not a valid commit: %s\n" "$target_ref" >&2
  exit 1
fi
target_commit=$(git -C "$repo_root" rev-parse "${target_ref}^{commit}")
target_short=$(git -C "$repo_root" rev-parse --short "$target_commit")
repo_head=$(git -C "$repo_root" rev-parse HEAD)

if [[ $repo_head != "$target_commit" ]]; then
  printf "error: target commit must be checked out locally before deploy\n" >&2
  printf "current HEAD: %s\n" "$repo_head" >&2
  printf "target:       %s\n" "$target_commit" >&2
  exit 1
fi

check_clean_deploy_inputs

if [[ -z $current_ref ]]; then
  printf "# Resolving current version from %s:%s\n" "$remote_target" "$remote_version_file"
  current_ref=$(resolve_remote_current_version || true)
  current_ref=${current_ref//$'\r'/}
  current_ref=${current_ref//$'\n'/}
  if [[ -z $current_ref ]]; then
    printf "error: current version was not provided and could not be read from remote version file\n" >&2
    exit 1
  fi
fi

if ! git -C "$repo_root" rev-parse --verify --quiet "${current_ref}^{commit}" >/dev/null; then
  printf "error: current version is not a valid commit: %s\n" "$current_ref" >&2
  exit 1
fi
current_commit=$(git -C "$repo_root" rev-parse "${current_ref}^{commit}")
current_short=$(git -C "$repo_root" rev-parse --short "$current_commit")

if [[ $current_commit == "$target_commit" ]]; then
  printf "error: current and target versions are the same: %s\n" "$target_commit" >&2
  exit 1
fi

sql_files=()
while IFS= read -r file; do
  [[ -z $file ]] && continue
  sql_files+=("$file")
done < <(
  git -C "$repo_root" diff --name-only --diff-filter=ACMR "$current_commit" "$target_commit" -- '*.sql' '*.SQL' |
    while IFS= read -r file; do
      [[ -z $file ]] && continue
      is_deployable_sql_file "$file" || continue
      printf "%s\t%s\n" "$(sql_deploy_sort_key "$file")" "$file"
    done |
    sort -t $'\t' -k1,1 -k2,2 |
    cut -f2-
)

if [[ ${#sql_files[@]} -gt 0 ]]; then
  check_sql_files_safety "${sql_files[@]}"
fi

edge_function_files=()
while IFS= read -r file; do
  [[ -z $file ]] && continue
  edge_function_files+=("$file")
done < <(git -C "$repo_root" diff --name-only --diff-filter=ACMRD "$current_commit" "$target_commit" -- "$edge_function_source_dir")

edge_function_copy_files=()
while IFS= read -r file; do
  [[ -z $file ]] && continue
  edge_function_copy_files+=("$file")
done < <(git -C "$repo_root" diff --name-only --diff-filter=ACMR "$current_commit" "$target_commit" -- "$edge_function_source_dir")

edge_function_delete_files=()
while IFS=$'\t' read -r status path_a _path_b; do
  [[ -z ${status:-} ]] && continue
  if [[ $status == "D" ]]; then
    edge_function_delete_files+=("$path_a")
  elif [[ $status == R* && $path_a == "$edge_function_source_prefix"* ]]; then
    edge_function_delete_files+=("$path_a")
  fi
done < <(git -C "$repo_root" diff --name-status --diff-filter=DR "$current_commit" "$target_commit" -- "$edge_function_source_dir")

edge_function_copy_dirs=()
set +u
for function_file in "${edge_function_copy_files[@]}"; do
  relative_function_file=${function_file#"$edge_function_source_prefix"}
  function_dir=${relative_function_file%%/*}
  [[ -z $function_dir || $function_dir == "$relative_function_file" ]] && continue
  function_dir_path="${edge_function_source_dir}/${function_dir}"
  already_added=0
  for existing_function_dir in "${edge_function_copy_dirs[@]}"; do
    if [[ $existing_function_dir == "$function_dir_path" ]]; then
      already_added=1
      break
    fi
  done
  [[ $already_added == 1 ]] && continue
  edge_function_copy_dirs+=("$function_dir_path")
done
set -u

timestamp=$(TZ=Asia/Tokyo date +"%Y%m%dT%H%M%S%z")
deployed_at=$(TZ=Asia/Tokyo date +"%Y-%m-%dT%H:%M:%S%z")
backup_dir="${remote_backup_dir%/}/${env_name}/${timestamp}_${current_short}_to_${target_short}"
db_backup_path="${backup_dir}/db_${current_short}.dump"
app_backup_path="${backup_dir}/vue_${current_short}.tgz"
functions_backup_path=""
if [[ ${#edge_function_files[@]} -gt 0 ]]; then
  functions_backup_path="${backup_dir}/functions_${current_short}.tgz"
fi

printf "# Deploy target\n"
printf "# - env: %s\n" "$env_name"
printf "# - host: %s\n" "$host"
printf "# - current: %s\n" "$current_commit"
printf "# - target: %s\n" "$target_commit"
printf "# - build: %s\n" "${build_command[*]}"
printf "# - remote app root: %s\n" "$remote_app_root"
printf "# - remote version file: %s\n" "$remote_version_file"
printf "# - remote backup dir: %s\n" "$backup_dir"
printf "# - remote operation lock: %s\n" "$remote_operation_lock_path"
printf "# - Edge Function source dir: %s\n" "$edge_function_source_dir"
printf "# - remote Supabase docker dir: %s\n" "$remote_supabase_docker_dir"
printf "# - remote functions dir: %s\n" "$remote_functions_dir"
printf "\n"

if [[ ${#sql_files[@]} -eq 0 ]]; then
  printf "# SQL files changed between current and target\n"
  printf "# - none\n"
else
  printf "# SQL files changed between current and target\n"
  print_prefixed_list "${sql_files[@]}"
  printf "\n"
  printf "# SQL command preview from export_sql_deploy_commands.sh\n"
  (
    export_sql_args=("$script_dir/export_sql_deploy_commands.sh")
    if [[ -n $pem_file ]]; then
      export_sql_args+=(--pem-file "$pem_file")
    else
      export_sql_args+=(--no-ssh-key)
    fi
    cd "$deploy_source_dir"
    SSH_USER="$ssh_user" \
    DB_CONTAINER="$db_container" \
    DB_USER="$db_user" \
    DB_NAME="$db_name" \
      "${export_sql_args[@]}" \
        "$current_commit" \
        "$host" \
        "$remote_sql_dir"
  )
fi

if [[ ${#edge_function_files[@]} -eq 0 ]]; then
  printf "# Edge Function files changed between current and target\n"
  printf "# - none\n"
else
  printf "# Edge Function files changed between current and target\n"
  print_prefixed_list "${edge_function_files[@]}"
  if [[ ${#edge_function_copy_dirs[@]} -gt 0 ]]; then
    printf "# Edge Function directories to copy\n"
    print_prefixed_list "${edge_function_copy_dirs[@]}"
  fi
  if [[ ${#edge_function_delete_files[@]} -gt 0 ]]; then
    printf "# Edge Function remote files to remove\n"
    print_prefixed_list "${edge_function_delete_files[@]}"
  fi
  printf "# - backup: %s\n" "$functions_backup_path"
  printf "\n"
fi

if [[ $dry_run != 1 && $yes != 1 ]]; then
  printf "\nDeploy %s -> %s to %s (%s)? [y/N] " "$current_short" "$target_short" "$env_name" "$host"
  read -r answer
  case $answer in
    y|Y|yes|YES)
      ;;
    *)
      printf "aborted\n"
      exit 1
      ;;
  esac
fi

printf "\n# Build Vue app\n"
if [[ $run_npm_ci == 1 ]]; then
  run_in_dir "$deploy_source_dir/beeradmin_tail" npm ci
fi
run_in_dir "$deploy_source_dir/beeradmin_tail" "${build_command[@]}"

printf "\n# Acquire remote operation lock\n"
acquire_remote_operation_lock

printf "\n# Remote backup\n"
run_ssh "mkdir -p $(quote "$backup_dir")"
run_ssh "docker exec -t $(quote "$db_container") pg_dump -U $(quote "$db_user") -Fc $(quote "$db_name") > $(quote "$db_backup_path")"
run_ssh "tar -czf $(quote "$app_backup_path") -C $(quote "$remote_app_root") ."
if [[ ${#edge_function_files[@]} -gt 0 ]]; then
  run_ssh "mkdir -p $(quote "$backup_dir") $(quote "$remote_functions_dir") && tar -czf $(quote "$functions_backup_path") -C $(quote "$remote_functions_dir") ."
fi

printf "\n# Apply SQL\n"
if [[ ${#sql_files[@]} -eq 0 ]]; then
  printf "# No SQL files to apply\n"
else
  set +u
  for sql_file in "${sql_files[@]}"; do
    local_sql_file="$deploy_source_dir/$sql_file"
    remote_sql_file="${remote_sql_dir%/}/$sql_file"
    remote_sql_parent=${remote_sql_file%/*}
    run_ssh "mkdir -p $(quote "$remote_sql_parent")"
    run_scp "$local_sql_file" "${remote_target}:$remote_sql_file"
    run_ssh "docker exec -i $(quote "$db_container") psql -v ON_ERROR_STOP=1 -U $(quote "$db_user") -d $(quote "$db_name") < $(quote "$remote_sql_file")"
  done
  set -u
fi

printf "\n# Deploy Edge Functions\n"
if [[ ${#edge_function_files[@]} -eq 0 ]]; then
  printf "# No Edge Function files to deploy\n"
else
  set +u
  for function_dir_path in "${edge_function_copy_dirs[@]}"; do
    relative_function_dir=${function_dir_path#"$edge_function_source_prefix"}
    local_function_dir="$deploy_source_dir/$function_dir_path"
    remote_function_parent="${remote_functions_dir%/}"
    remote_function_dir="${remote_functions_dir%/}/$relative_function_dir"
    if [[ ! -d $local_function_dir ]]; then
      printf "error: Edge Function source directory is missing: %s\n" "$local_function_dir" >&2
      exit 1
    fi
    run_ssh "mkdir -p $(quote "$remote_function_parent") $(quote "$remote_function_dir")"
    run_scp -r "$local_function_dir" "${remote_target}:$remote_function_parent/"
  done

  for function_file in "${edge_function_delete_files[@]}"; do
    relative_function_file=${function_file#"$edge_function_source_prefix"}
    remote_function_file="${remote_functions_dir%/}/$relative_function_file"
    run_ssh "rm -f $(quote "$remote_function_file")"
  done
  set -u

  run_ssh "cd $(quote "$remote_supabase_docker_dir") && docker compose up -d --force-recreate --no-deps functions"
fi

printf "\n# Deploy Vue app\n"
dist_dir="$deploy_source_dir/beeradmin_tail/dist"
if [[ $env_name == "prod" ]]; then
  printf "# Remove production source maps before transfer\n"
  if [[ $dry_run == 1 ]]; then
    printf "+ find %s -name '*.map' -type f -delete\n" "$(quote "$dist_dir")"
  else
    find "$dist_dir" -name '*.map' -type f -delete
  fi
fi
if [[ $dry_run == 1 ]]; then
  if [[ -n $pem_file ]]; then
    printf "+ scp -i %s -r %s/* %s\n" \
      "$(quote "$pem_file")" \
      "$(quote "$dist_dir")" \
      "$(quote "${remote_target}:${remote_app_root%/}/")"
  else
    printf "+ scp -r %s/* %s\n" \
      "$(quote "$dist_dir")" \
      "$(quote "${remote_target}:${remote_app_root%/}/")"
  fi
else
  shopt -s nullglob
  dist_items=("$dist_dir"/*)
  shopt -u nullglob
  if [[ ${#dist_items[@]} -eq 0 ]]; then
    printf "error: Vue build output is empty: %s\n" "$dist_dir" >&2
    exit 1
  fi
  run_scp -r "${dist_items[@]}" "${remote_target}:${remote_app_root%/}/"
fi
if [[ $env_name == "prod" ]]; then
  printf "# Remove production source maps from remote app root\n"
  run_ssh "find $(quote "$remote_app_root") -name '*.map' -type f -delete"
fi

version_row=$(json_deploy_row)
remote_version_parent=${remote_version_file%/*}

printf "\n# Update version files\n"
run_ssh "mkdir -p $(quote "$remote_version_parent") && printf '%s\n' $(quote "$version_row") >> $(quote "$remote_version_file")"
if [[ $dry_run == 1 ]]; then
  printf "+ append local version row to %s\n" "$(quote "$local_version_file")"
  printf "# %s\n" "$version_row"
else
  printf "%s\n" "$version_row" >> "$local_version_file"
fi

printf "\n# Release remote operation lock\n"
release_remote_operation_lock

printf "\n# Deploy completed\n"
printf "# - db backup: %s\n" "$db_backup_path"
printf "# - app backup: %s\n" "$app_backup_path"
if [[ -n $functions_backup_path ]]; then
  printf "# - functions backup: %s\n" "$functions_backup_path"
fi
printf "# - version row: %s\n" "$version_row"

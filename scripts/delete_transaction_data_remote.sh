#!/usr/bin/env bash
set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo_root=$(cd "$script_dir/.." && pwd)
settings_file=${DEPLOY_SETTINGS_FILE:-"$script_dir/deploy_remote_settings.sh"}
sql_file="$repo_root/scripts/delete_transaction_data_by_tenant.sql"

if [[ -f $settings_file ]]; then
  # shellcheck source=scripts/deploy_remote_settings.sh
  source "$settings_file"
fi

usage() {
  cat <<'USAGE'
Usage:
  scripts/delete_transaction_data_remote.sh --env test|prod --tenant-id <uuid> [options]

Required:
  --env test|prod        Remote environment.
  --tenant-id <uuid>     Tenant id whose transaction data will be deleted.

Options:
  -i, --pem-file, --ssh-key <path>
                         SSH PEM/key file override.
  --host <hostname>      Hostname override for the selected environment.
  --dry-run              Print actions without changing remote data.
  --yes                  Skip confirmation prompt.
  -h, --help             Show this help.

Settings:
  scripts/deploy_remote_settings.sh is sourced when present.
  Expected settings include SSH_USER, TEST_HOST, TEST_SSH_KEY, PROD_HOST,
  PROD_SSH_KEY, REMOTE_SQL_DIR, DB_CONTAINER, DB_USER, DB_NAME.

Examples:
  scripts/delete_transaction_data_remote.sh --env test --tenant-id <tenant-uuid>
  scripts/delete_transaction_data_remote.sh --env prod --tenant-id <tenant-uuid> --yes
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

run_ssh() {
  local remote_command=$1
  run_cmd ssh -i "$pem_file" "$remote_target" "$remote_command"
}

run_scp() {
  run_cmd scp -i "$pem_file" "$@"
}

validate_uuid() {
  local value=$1
  if [[ ! $value =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]]; then
    printf "error: --tenant-id must be a UUID, got %s\n" "$value" >&2
    exit 1
  fi
  if [[ $value == "00000000-0000-0000-0000-000000000000" ]]; then
    printf "error: refusing all-zero tenant id\n" >&2
    exit 1
  fi
}

env_name=""
tenant_id=""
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
        printf "error: --env requires test or prod\n" >&2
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
    --tenant-id)
      if [[ $# -lt 2 || -z ${2-} ]]; then
        printf "error: --tenant-id requires a UUID\n" >&2
        usage >&2
        exit 1
      fi
      tenant_id=$2
      shift 2
      ;;
    --tenant-id=*)
      tenant_id=${1#*=}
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
    *)
      printf "error: unknown argument: %s\n" "$1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

if [[ $env_name != "test" && $env_name != "prod" ]]; then
  printf "error: --env must be test or prod\n" >&2
  usage >&2
  exit 1
fi

if [[ -z $tenant_id ]]; then
  printf "error: --tenant-id is required\n" >&2
  usage >&2
  exit 1
fi
validate_uuid "$tenant_id"

case $env_name in
  test)
    host=${host_override:-${TEST_HOST:-}}
    pem_file=${pem_override:-${TEST_SSH_KEY:-${SSH_KEY:-}}}
    ;;
  prod)
    host=${host_override:-${PROD_HOST:-}}
    pem_file=${pem_override:-${PROD_SSH_KEY:-${SSH_KEY:-}}}
    ;;
esac

ssh_user=${SSH_USER:-ubuntu}
remote_sql_dir=${REMOTE_SQL_DIR:-}
db_container=${DB_CONTAINER:-supabase-db}
db_user=${DB_USER:-postgres}
db_name=${DB_NAME:-postgres}

if [[ -z $host ]]; then
  printf "error: host is not configured for env %s\n" "$env_name" >&2
  exit 1
fi

if [[ -z $pem_file ]]; then
  printf "error: SSH key is not configured for env %s\n" "$env_name" >&2
  exit 1
fi

if [[ -z $remote_sql_dir ]]; then
  printf "error: REMOTE_SQL_DIR is not configured\n" >&2
  exit 1
fi

if [[ ! -f $sql_file ]]; then
  printf "error: SQL file not found: %s\n" "$sql_file" >&2
  exit 1
fi

remote_target="${ssh_user}@${host}"
remote_sql_path="${remote_sql_dir%/}/delete_transaction_data_by_tenant.sql"

printf "Environment: %s\n" "$env_name"
printf "Remote:      %s\n" "$remote_target"
printf "Tenant id:   %s\n" "$tenant_id"
printf "SQL file:    %s\n" "$sql_file"
printf "Remote SQL:  %s\n" "$remote_sql_path"
printf "DB:          container=%s user=%s db=%s\n" "$db_container" "$db_user" "$db_name"

if [[ $yes != 1 && $dry_run != 1 ]]; then
  printf "\nThis will DELETE transaction data for tenant %s on %s.\n" "$tenant_id" "$env_name"
  printf "Audit logs and non-batch equipment reservations are preserved by the SQL script.\n"
  printf "Type the tenant id again to continue: "
  read -r confirmation
  if [[ $confirmation != "$tenant_id" ]]; then
    printf "aborted: confirmation did not match tenant id\n" >&2
    exit 1
  fi
fi

run_ssh "mkdir -p $(quote "$remote_sql_dir")"
run_scp "$sql_file" "${remote_target}:${remote_sql_path}"

remote_command="docker exec -i $(quote "$db_container") psql -U $(quote "$db_user") -d $(quote "$db_name") -v ON_ERROR_STOP=1 -v tenant_id=$(quote "$tenant_id") < $(quote "$remote_sql_path")"
run_ssh "$remote_command"

if [[ $dry_run == 1 ]]; then
  printf "Dry run complete. No remote commands were executed.\n"
else
  printf "Completed transaction-data delete for tenant %s on %s.\n" "$tenant_id" "$env_name"
fi

#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  scripts/export_sql_deploy_commands.sh [options] <git-hash> <ec2-public-ip> [remote-dir]

Arguments:
  git-hash       Base commit/hash used by git diff.
  ec2-public-ip  EC2 public IP or DNS name used for scp/ssh.
  remote-dir     Server directory for copied SQL files. Default: /home/ubuntu/sql_deploy

Options:
  -i, --pem-file, --ssh-key <pem-file>
                SSH PEM/key file path. Overrides SSH_KEY.
  --no-ssh-key  Print ssh/scp commands without a -i key option.
  -h, --help    Show this help.

Environment:
  SSH_KEY       SSH key path. Default: craftbeer.pem
  SSH_USER      SSH username. Default: ubuntu
  DB_CONTAINER  Docker database container. Default: supabase-db
  DB_USER       PostgreSQL user. Default: postgres
  DB_NAME       PostgreSQL database. Default: postgres

Notes:
  SQL files under scripts/ are operator/helper scripts and are never included.

Examples:
  scripts/export_sql_deploy_commands.sh 6967546d2925acaafcbbde34ee6b52778064b5b3 1.2.3.4
  scripts/export_sql_deploy_commands.sh --pem-file ~/.ssh/craftbeer.pem 6967546d2925acaafcbbde34ee6b52778064b5b3 1.2.3.4
  scripts/export_sql_deploy_commands.sh --no-ssh-key 6967546d2925acaafcbbde34ee6b52778064b5b3 192.168.11.101
  SSH_KEY=craftbeer.pem scripts/export_sql_deploy_commands.sh 6967546d2925acaafcbbde34ee6b52778064b5b3 ec2-1-2-3-4.ap-northeast-1.compute.amazonaws.com /home/ubuntu/sql_deploy
USAGE
}

quote() {
  local value=${1-}
  printf "'"
  printf "%s" "$value" | sed "s/'/'\\\\''/g"
  printf "'"
}

check_sql_file_safety() {
  local sql_file=$1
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
  done < "$sql_file"

  return "$blocked"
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

check_sql_files_safety() {
  local blocked=0
  local sql_file
  while IFS= read -r sql_file; do
    [[ -z $sql_file ]] && continue
    check_sql_file_safety "$sql_file" || blocked=1
  done <<< "$sql_files"
  if [[ $blocked == 1 ]]; then
    printf "error: SQL command export blocked. Replace destructive DDL with migrations or run manually after review.\n" >&2
    exit 1
  fi
}

ssh_key=${SSH_KEY:-"craftbeer.pem"}
use_ssh_key=1

while [[ $# -gt 0 ]]; do
  case $1 in
    -h|--help)
      usage
      exit 0
      ;;
    -i|--pem-file|--ssh-key)
      if [[ $# -lt 2 || -z ${2-} ]]; then
        printf "error: %s requires a pem file path\n" "$1" >&2
        usage >&2
        exit 1
      fi
      ssh_key=$2
      use_ssh_key=1
      shift 2
      ;;
    --pem-file=*|--ssh-key=*)
      ssh_key=${1#*=}
      if [[ -z $ssh_key ]]; then
        printf "error: %s requires a pem file path\n" "${1%%=*}" >&2
        usage >&2
        exit 1
      fi
      use_ssh_key=1
      shift
      ;;
    --no-ssh-key)
      ssh_key=""
      use_ssh_key=0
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
      break
      ;;
  esac
done

if [[ $# -lt 2 || $# -gt 3 ]]; then
  usage >&2
  exit 1
fi

base_hash=$1
ec2_public_ip=$2
remote_dir=${3:-"/home/ubuntu/sql_deploy"}
ssh_user=${SSH_USER:-"ubuntu"}
remote_target="${ssh_user}@${ec2_public_ip}"
db_container=${DB_CONTAINER:-"supabase-db"}
db_user=${DB_USER:-"postgres"}
db_name=${DB_NAME:-"postgres"}

if ! git rev-parse --verify --quiet "${base_hash}^{commit}" >/dev/null; then
  printf "error: git hash is not a valid commit: %s\n" "$base_hash" >&2
  exit 1
fi

sql_files=$(
  git diff --name-only --diff-filter=ACMR "$base_hash" -- '*.sql' '*.SQL' |
    while IFS= read -r sql_file; do
      [[ -z $sql_file ]] && continue
      is_deployable_sql_file "$sql_file" || continue
      printf "%s\t%s\n" "$(sql_deploy_sort_key "$sql_file")" "$sql_file"
    done |
    sort -t $'\t' -k1,1 -k2,2 |
    cut -f2-
)

if [[ -z $sql_files ]]; then
  printf "# No changed SQL files found since %s\n" "$base_hash"
  exit 0
fi

check_sql_files_safety

printf "# SQL files changed since %s\n" "$base_hash"
printf "%s\n" "$sql_files" | sed 's/^/# - /'
printf "\n"

printf "# Copy SQL files to server\n"
if [[ $use_ssh_key == 1 ]]; then
  printf "ssh -i %s %s %s\n" \
    "$(quote "$ssh_key")" \
    "$(quote "$remote_target")" \
    "$(quote "mkdir -p $remote_dir")"
else
  printf "ssh %s %s\n" \
    "$(quote "$remote_target")" \
    "$(quote "mkdir -p $remote_dir")"
fi

while IFS= read -r sql_file; do
  remote_file="${remote_dir%/}/$sql_file"
  remote_parent=${remote_file%/*}
  if [[ $use_ssh_key == 1 ]]; then
    printf "ssh -i %s %s %s\n" \
      "$(quote "$ssh_key")" \
      "$(quote "$remote_target")" \
      "$(quote "mkdir -p $remote_parent")"
    printf "scp -i %s %s %s\n" \
      "$(quote "$ssh_key")" \
      "$(quote "$sql_file")" \
      "$(quote "${remote_target}:$remote_file")"
  else
    printf "ssh %s %s\n" \
      "$(quote "$remote_target")" \
      "$(quote "mkdir -p $remote_parent")"
    printf "scp %s %s\n" \
      "$(quote "$sql_file")" \
      "$(quote "${remote_target}:$remote_file")"
  fi
done <<< "$sql_files"

printf "\n"
printf "# Execute SQL files on server\n"
while IFS= read -r sql_file; do
  remote_file="${remote_dir%/}/$sql_file"
  remote_command="docker exec -i $db_container psql -U $db_user -d $db_name < $remote_file"
  if [[ $use_ssh_key == 1 ]]; then
    printf "ssh -i %s %s %s\n" \
      "$(quote "$ssh_key")" \
      "$(quote "$remote_target")" \
      "$(quote "$remote_command")"
  else
    printf "ssh %s %s\n" \
      "$(quote "$remote_target")" \
      "$(quote "$remote_command")"
  fi
done <<< "$sql_files"

#!/usr/bin/env bash

backup_restore_log() {
  printf '[%s] %s\n' "$(date -u +'%Y-%m-%dT%H:%M:%SZ')" "$*"
}

backup_restore_die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

backup_restore_quote() {
  printf '%q' "$1"
}

backup_restore_validate_env() {
  case $1 in
    stage|localtest|prod) ;;
    *) backup_restore_die 'environment must be stage, localtest, or prod' ;;
  esac
}

backup_restore_validate_bool() {
  local name=$1
  local value=$2
  case $value in
    0|1) ;;
    *) backup_restore_die "$name must be 0 or 1" ;;
  esac
}

backup_restore_require_commands() {
  local command_name
  for command_name in "$@"; do
    command -v "$command_name" >/dev/null 2>&1 || backup_restore_die "required command not found: $command_name"
  done
}

backup_restore_validate_root() {
  local name=$1
  local path=$2

  [[ $path == /* ]] || backup_restore_die "$name must be an absolute path: $path"
  [[ $path != *'/../'* && $path != */.. && $path != *'/./'* && $path != *'//'* ]] || \
    backup_restore_die "$name contains non-canonical path components: $path"
  case ${path%/} in
    ''|/|/var|/var/www|/home|/home/ubuntu|/tmp|/usr|/etc)
      backup_restore_die "$name is too broad or unsafe: $path"
      ;;
  esac
}

backup_restore_validate_disjoint_roots() {
  local first_name=$1
  local first=${2%/}
  local second_name=$3
  local second=${4%/}

  if [[ $first == "$second" || $first == "$second/"* || $second == "$first/"* ]]; then
    backup_restore_die "$first_name and $second_name must not overlap: $first / $second"
  fi
}

backup_restore_assert_plain_tree() {
  local name=$1
  local root=$2
  local unsafe
  local path

  [[ -d $root ]] || backup_restore_die "$name directory does not exist: $root"
  unsafe=$(find "$root" \( -type l -o -type b -o -type c -o -type p -o -type s \) -print -quit)
  [[ -z $unsafe ]] || backup_restore_die "$name contains an unsupported special file or symlink: $unsafe"
  while IFS= read -r -d '' path; do
    case $path in
      *$'\n'*|*$'\r'*|*$'\t'*|*\\*)
        backup_restore_die "$name contains a filename unsupported by checksum metadata: $path"
        ;;
    esac
  done < <(find "$root" -print0)
}

backup_restore_acquire_lock() {
  local environment=$1
  BACKUP_RESTORE_LOCK_PATH="${OPERATION_LOCK_DIR%/}/${environment}.backup-restore.lock"
  BACKUP_RESTORE_LOCK_TOKEN="$$-$(date -u +%s)"

  mkdir -p "$OPERATION_LOCK_DIR"
  if ! mkdir "$BACKUP_RESTORE_LOCK_PATH" 2>/dev/null; then
    backup_restore_die "another backup or restore operation holds $BACKUP_RESTORE_LOCK_PATH"
  fi
  printf '%s\n' "$BACKUP_RESTORE_LOCK_TOKEN" > "$BACKUP_RESTORE_LOCK_PATH/token"
}

backup_restore_release_lock() {
  if [[ -n ${BACKUP_RESTORE_LOCK_PATH:-} && -d ${BACKUP_RESTORE_LOCK_PATH:-} ]]; then
    if [[ $(cat "$BACKUP_RESTORE_LOCK_PATH/token" 2>/dev/null || true) == ${BACKUP_RESTORE_LOCK_TOKEN:-} ]]; then
      rm -f "$BACKUP_RESTORE_LOCK_PATH/token"
      rmdir "$BACKUP_RESTORE_LOCK_PATH" 2>/dev/null || true
    fi
  fi
}

backup_restore_record_running_services() {
  local output_file=$1
  (
    cd "$SUPABASE_DOCKER_DIR"
    docker compose ps --services --status running
  ) > "$output_file"
}

backup_restore_stop_writers() {
  local services_file=$1
  local services=()
  local service

  while IFS= read -r service; do
    [[ -n $service && $service != "$DB_COMPOSE_SERVICE" ]] && services+=("$service")
  done < "$services_file"

  if [[ ${#services[@]} -gt 0 ]]; then
    backup_restore_log "stopping application services: ${services[*]}"
    (cd "$SUPABASE_DOCKER_DIR" && docker compose stop "${services[@]}")
  fi
}

backup_restore_start_recorded_services() {
  local services_file=$1
  local services=()
  local service

  [[ -f $services_file ]] || return 0
  while IFS= read -r service; do
    [[ -n $service && $service != "$DB_COMPOSE_SERVICE" ]] && services+=("$service")
  done < "$services_file"

  if [[ ${#services[@]} -gt 0 ]]; then
    backup_restore_log "starting previously running services: ${services[*]}"
    (cd "$SUPABASE_DOCKER_DIR" && docker compose up -d "${services[@]}")
  fi
}

backup_restore_check_recorded_services() {
  local services_file=$1
  local service container_id state health attempt all_ready last_error

  for ((attempt = 1; attempt <= RESTORE_HEALTHCHECK_ATTEMPTS; attempt++)); do
    all_ready=1
    last_error=''
    while IFS= read -r service; do
      [[ -n $service && $service != "$DB_COMPOSE_SERVICE" ]] || continue
      container_id=$(cd "$SUPABASE_DOCKER_DIR" && docker compose ps -q "$service" 2>/dev/null || true)
      if [[ -z $container_id ]]; then
        all_ready=0
        last_error="service did not restart: $service"
        continue
      fi
      state=$(docker inspect --format '{{.State.Status}}' "$container_id" 2>/dev/null || true)
      health=$(docker inspect --format '{{if .State.Health}}{{.State.Health.Status}}{{end}}' "$container_id" 2>/dev/null || true)
      if [[ $state != running || ($health != '' && $health != healthy) ]]; then
        all_ready=0
        last_error="service is not ready: $service (state=$state health=${health:-none})"
      fi
    done < "$services_file"
    [[ $all_ready == 1 ]] && return 0
    ((attempt < RESTORE_HEALTHCHECK_ATTEMPTS)) && sleep "$RESTORE_HEALTHCHECK_INTERVAL_SECONDS"
  done
  backup_restore_die "$last_error"
}

backup_restore_check_http_endpoint() {
  local name=$1
  local url=$2
  local authorization=${3:-}
  local curl_args=(-fsS --max-time "$RESTORE_HEALTHCHECK_TIMEOUT_SECONDS"
    --retry "$RESTORE_HEALTHCHECK_ATTEMPTS" --retry-delay "$RESTORE_HEALTHCHECK_INTERVAL_SECONDS"
    --retry-all-errors --output /dev/null)

  [[ -n $url ]] || return 0
  [[ -z $authorization ]] || curl_args+=(--header "Authorization: $authorization")
  curl "${curl_args[@]}" "$url" || backup_restore_die "$name HTTP health check failed: $url"
}

backup_restore_copy_tree() {
  local source=$1
  local destination=$2
  local excluded_name=${3:-}

  mkdir -p "$destination"
  if [[ -n $excluded_name ]]; then
    (cd "$source" && tar --exclude="./$excluded_name" -cf - .) | (cd "$destination" && tar -xf -)
  else
    (cd "$source" && tar -cf - .) | (cd "$destination" && tar -xf -)
  fi
}

backup_restore_write_checksums() {
  local bundle_root=$1
  (
    cd "$bundle_root"
    find . -type f ! -name SHA256SUMS -print0 | LC_ALL=C sort -z | xargs -0 sha256sum > SHA256SUMS
    sha256sum -c SHA256SUMS >/dev/null
  )
}

backup_restore_validate_archive_name() {
  local environment=$1
  local archive_name=$2
  [[ $archive_name =~ ^beer-${environment}-[0-9]{8}T[0-9]{6}Z-[a-f0-9]{12}\.tar\.zst$ ]] || \
    backup_restore_die "archive filename does not match environment and naming contract: $archive_name"
}

backup_restore_validate_archive_entries() {
  local archive=$1
  local entry
  local entries_file=$2
  local types_file="${entries_file}.types"

  zstd -q -dc "$archive" | tar -tf - > "$entries_file"
  [[ -s $entries_file ]] || backup_restore_die "archive is empty: $archive"

  while IFS= read -r entry; do
    [[ $entry == bundle || $entry == bundle/* ]] || backup_restore_die "archive entry is outside bundle/: $entry"
    [[ $entry != /* && $entry != *'/../'* && $entry != '../'* && $entry != *'/..' ]] || \
      backup_restore_die "archive contains an unsafe path: $entry"
  done < "$entries_file"

  if [[ $(LC_ALL=C sort "$entries_file" | uniq -d | head -n 1) ]]; then
    backup_restore_die 'archive contains duplicate paths'
  fi

  zstd -q -dc "$archive" | tar -tvf - | awk '{print substr($1, 1, 1)}' > "$types_file"
  if awk '$1 != "-" && $1 != "d" {found=1} END {exit !found}' "$types_file"; then
    backup_restore_die 'archive contains links or special file types'
  fi
}

backup_restore_validate_internal_checksums() {
  local bundle_root=$1
  local checksum_file="$bundle_root/SHA256SUMS"
  local checksum path line marker

  [[ -f $bundle_root/manifest.json && -f $checksum_file ]] || \
    backup_restore_die 'archive is missing manifest.json or SHA256SUMS'
  while IFS= read -r line; do
    checksum=${line:0:64}
    marker=${line:64:2}
    path=${line:66}
    [[ $checksum =~ ^[a-fA-F0-9]{64}$ ]] || backup_restore_die 'invalid internal checksum record'
    [[ $marker == '  ' ]] || backup_restore_die 'invalid internal checksum separator'
    [[ $path == ./* && $path != *'/../'* && $path != './SHA256SUMS' ]] || \
      backup_restore_die "unsafe internal checksum path: $path"
    [[ -f $bundle_root/${path#./} ]] || backup_restore_die "checksummed file is missing: $path"
  done < "$checksum_file"
  [[ $(cut -c67- "$checksum_file" | LC_ALL=C sort | uniq -d | head -n 1) == '' ]] || \
    backup_restore_die 'internal checksum list contains duplicate paths'
  cmp -s \
    <(cd "$bundle_root" && find . -type f ! -name SHA256SUMS -print | LC_ALL=C sort) \
    <(cut -c67- "$checksum_file" | LC_ALL=C sort) || \
    backup_restore_die 'internal checksum list does not cover every regular file exactly once'
  (cd "$bundle_root" && sha256sum -c SHA256SUMS >/dev/null)
}

backup_restore_extract_archive() {
  local archive=$1
  local destination=$2
  local entries_file=$3
  local unsafe

  backup_restore_validate_archive_entries "$archive" "$entries_file"
  mkdir -p "$destination"
  zstd -q -dc "$archive" | tar --no-same-owner -xf - -C "$destination"
  backup_restore_assert_plain_tree Archive "$destination/bundle"
  find "$destination/bundle" \( -perm -4000 -o -perm -2000 \) -exec chmod a-s {} +
  backup_restore_validate_internal_checksums "$destination/bundle"
}

backup_restore_verify_sidecar() {
  local archive=$1
  local sidecar=$2
  local expected actual recorded_name

  [[ -f $sidecar && ! -L $sidecar ]] || backup_restore_die "archive checksum sidecar is missing or unsafe: $sidecar"
  [[ $(wc -l < "$sidecar" | tr -d ' ') == 1 ]] || backup_restore_die "archive checksum sidecar must contain one record: $sidecar"
  expected=$(awk 'NR == 1 {print $1}' "$sidecar")
  recorded_name=$(awk 'NR == 1 {print $2}' "$sidecar")
  [[ $expected =~ ^[a-fA-F0-9]{64}$ ]] || backup_restore_die "invalid archive checksum sidecar: $sidecar"
  [[ $recorded_name == "$(basename "$archive")" ]] || backup_restore_die 'archive checksum sidecar names a different file'
  actual=$(sha256sum "$archive" | awk '{print $1}')
  [[ $actual == "$expected" ]] || backup_restore_die "archive checksum mismatch: $archive"
}

backup_restore_s3_key() {
  local archive_name=$1
  printf '%s/%s' "${BACKUP_S3_ENV_PREFIX#/}" "$archive_name"
}

backup_restore_validate_s3_uri() {
  local uri=$1
  local expected_prefix="s3://${BACKUP_S3_BUCKET}/${BACKUP_S3_ENV_PREFIX#/}/"
  local key
  [[ -n $BACKUP_S3_BUCKET ]] || backup_restore_die 'BACKUP_S3_BUCKET is not configured'
  [[ $uri == "$expected_prefix"* ]] || backup_restore_die "S3 URI must be beneath $expected_prefix"
  key=${uri#"$expected_prefix"}
  [[ -n $key && $key != */* && $key != *'..'* && $key != *'?'* && $key != *'#'* ]] || \
    backup_restore_die "unsafe S3 URI: $uri"
}

backup_restore_validate_s3_bucket() {
  local versioning_status public_access

  if [[ $BACKUP_S3_VERSIONING_REQUIRED == 1 ]]; then
    versioning_status=$(aws s3api get-bucket-versioning --bucket "$BACKUP_S3_BUCKET" \
      --region "$BACKUP_S3_REGION" | jq -r '.Status // ""')
    [[ $versioning_status == Enabled ]] || backup_restore_die 'S3 backup bucket versioning is not enabled'
  fi
  if [[ $BACKUP_S3_REQUIRE_BLOCK_PUBLIC_ACCESS == 1 ]]; then
    public_access=$(aws s3api get-public-access-block --bucket "$BACKUP_S3_BUCKET" \
      --region "$BACKUP_S3_REGION")
    jq -e '.PublicAccessBlockConfiguration |
      .BlockPublicAcls == true and .IgnorePublicAcls == true and
      .BlockPublicPolicy == true and .RestrictPublicBuckets == true' \
      <<< "$public_access" >/dev/null || backup_restore_die 'S3 Block Public Access is not fully enabled'
  fi
}

backup_restore_append_history() {
  local record=$1
  mkdir -p "$(dirname "$BACKUP_HISTORY_FILE")"
  printf '%s\n' "$record" >> "$BACKUP_HISTORY_FILE"
}

backup_restore_terminate_database_sessions() {
  docker exec -i "$DB_CONTAINER" psql -X -qAt -v ON_ERROR_STOP=1 \
    -U "$DB_USER" -d "$DB_NAME" <<'SQL' >/dev/null
select pg_terminate_backend(pid)
from pg_stat_activity
where datname = current_database()
  and pid <> pg_backend_pid();
SQL
}

backup_restore_catalog_sql() {
  cat <<'SQL'
select jsonb_build_object(
  'catalog_schema_version', 2,
  'database', (
    select jsonb_build_object(
      'name', d.datname, 'owner', pg_get_userbyid(d.datdba),
      'encoding', pg_encoding_to_char(d.encoding),
      'collate', d.datcollate, 'ctype', d.datctype,
      'locale_provider', case d.datlocprovider
        when 'b' then 'builtin' when 'c' then 'libc' when 'i' then 'icu'
        else d.datlocprovider::text end,
      'locale', coalesce(d.datlocale, ''),
      'icu_rules', coalesce(d.daticurules, ''),
      'tablespace', t.spcname, 'connection_limit', d.datconnlimit,
      'acl', coalesce(to_jsonb(d.datacl), '[]'::jsonb)
    ) from pg_database d
      join pg_tablespace t on t.oid = d.dattablespace
    where d.datname = current_database()
  ),
  'schemas', coalesce((
    select jsonb_agg(jsonb_build_object(
      'name', n.nspname, 'owner', pg_get_userbyid(n.nspowner),
      'acl', coalesce(to_jsonb(n.nspacl), '[]'::jsonb)
    ) order by n.nspname)
    from pg_namespace n
    where n.nspname not in ('pg_catalog', 'information_schema')
      and n.nspname !~ '^pg_(toast|temp|toast_temp)'
  ), '[]'::jsonb),
  'relations', coalesce((
    select jsonb_agg(jsonb_build_object(
      'schema', n.nspname, 'name', c.relname, 'kind', c.relkind,
      'owner', pg_get_userbyid(c.relowner), 'rls', c.relrowsecurity,
      'force_rls', c.relforcerowsecurity,
      'acl', coalesce(to_jsonb(c.relacl), '[]'::jsonb)
    ) order by n.nspname, c.relname, c.relkind)
    from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname not in ('pg_catalog', 'information_schema')
      and n.nspname !~ '^pg_(toast|temp|toast_temp)'
      and c.relkind in ('r','p','v','m','S','f')
  ), '[]'::jsonb),
  'constraints', coalesce((
    select jsonb_agg(jsonb_build_object(
      'schema', n.nspname, 'relation', c.relname, 'name', con.conname,
      'type', con.contype, 'definition', pg_get_constraintdef(con.oid, true),
      'validated', con.convalidated, 'deferrable', con.condeferrable,
      'deferred', con.condeferred
    ) order by n.nspname, c.relname, con.conname)
    from pg_constraint con
    left join pg_class c on c.oid = con.conrelid
    left join pg_type object_type on object_type.oid = con.contypid
    join pg_namespace n on n.oid = coalesce(c.relnamespace, object_type.typnamespace)
    where n.nspname not in ('pg_catalog', 'information_schema')
      and n.nspname !~ '^pg_(toast|temp|toast_temp)'
  ), '[]'::jsonb),
  'indexes', coalesce((
    select jsonb_agg(jsonb_build_object(
      'schema', n.nspname, 'name', i.relname, 'relation', t.relname,
      'unique', x.indisunique, 'valid', x.indisvalid, 'ready', x.indisready,
      'definition', pg_get_indexdef(i.oid)
    ) order by n.nspname, i.relname)
    from pg_index x
    join pg_class i on i.oid = x.indexrelid
    join pg_class t on t.oid = x.indrelid
    join pg_namespace n on n.oid = i.relnamespace
    where n.nspname not in ('pg_catalog', 'information_schema')
      and n.nspname !~ '^pg_(toast|temp|toast_temp)'
  ), '[]'::jsonb),
  'triggers', coalesce((
    select jsonb_agg(jsonb_build_object(
      'schema', n.nspname, 'relation', c.relname, 'name', t.tgname,
      'enabled', t.tgenabled, 'definition', pg_get_triggerdef(t.oid, true)
    ) order by n.nspname, c.relname, t.tgname)
    from pg_trigger t
    join pg_class c on c.oid = t.tgrelid
    join pg_namespace n on n.oid = c.relnamespace
    where not t.tgisinternal
      and n.nspname not in ('pg_catalog', 'information_schema')
      and n.nspname !~ '^pg_(toast|temp|toast_temp)'
  ), '[]'::jsonb),
  'policies', coalesce((
    select jsonb_agg(to_jsonb(p) order by p.schemaname, p.tablename, p.policyname)
    from pg_policies p
    where p.schemaname not in ('pg_catalog', 'information_schema')
  ), '[]'::jsonb),
  'routines', coalesce((
    select jsonb_agg(jsonb_build_object(
      'schema', n.nspname, 'name', p.proname,
      'identity_arguments', pg_get_function_identity_arguments(p.oid),
      'owner', pg_get_userbyid(p.proowner), 'security_definer', p.prosecdef,
      'language', l.lanname, 'volatility', p.provolatile, 'parallel', p.proparallel,
      'config', coalesce(to_jsonb(p.proconfig), '[]'::jsonb),
      'acl', coalesce(to_jsonb(p.proacl), '[]'::jsonb),
      'definition', pg_get_functiondef(p.oid)
    ) order by n.nspname, p.proname, pg_get_function_identity_arguments(p.oid))
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    join pg_language l on l.oid = p.prolang
    where n.nspname not in ('pg_catalog', 'information_schema')
      and n.nspname !~ '^pg_(toast|temp|toast_temp)'
      and p.prokind in ('f', 'p', 'w')
  ), '[]'::jsonb),
  'types', coalesce((
    select jsonb_agg(jsonb_build_object(
      'schema', n.nspname, 'name', t.typname, 'kind', t.typtype,
      'owner', pg_get_userbyid(t.typowner),
      'acl', coalesce(to_jsonb(t.typacl), '[]'::jsonb)
    ) order by n.nspname, t.typname)
    from pg_type t join pg_namespace n on n.oid = t.typnamespace
    where n.nspname not in ('pg_catalog', 'information_schema')
      and n.nspname !~ '^pg_(toast|temp|toast_temp)'
      and t.typtype in ('c', 'd', 'e', 'r', 'm')
  ), '[]'::jsonb),
  'extensions', coalesce((
    select jsonb_agg(jsonb_build_object(
      'name', e.extname, 'version', e.extversion, 'schema', n.nspname
    ) order by e.extname)
    from pg_extension e join pg_namespace n on n.oid = e.extnamespace
  ), '[]'::jsonb),
  'default_acl', coalesce((
    select jsonb_agg(jsonb_build_object(
      'role', pg_get_userbyid(d.defaclrole), 'schema', coalesce(n.nspname, ''),
      'type', d.defaclobjtype, 'acl', coalesce(to_jsonb(d.defaclacl), '[]'::jsonb)
    ) order by pg_get_userbyid(d.defaclrole), coalesce(n.nspname, ''), d.defaclobjtype)
    from pg_default_acl d left join pg_namespace n on n.oid = d.defaclnamespace
  ), '[]'::jsonb)
);
SQL
}

backup_restore_generate_catalog() {
  local output_file=$1
  local snapshot_id=${2:-}
  local sql_file=$3
  local database_name=${4:-$DB_NAME}

  {
    printf 'begin isolation level repeatable read read only;\n'
    if [[ -n $snapshot_id ]]; then
      printf "set transaction snapshot '%s';\n" "$snapshot_id"
    fi
    backup_restore_catalog_sql
    printf 'commit;\n'
  } > "$sql_file"

  docker exec -i "$DB_CONTAINER" psql -X -qAt -v ON_ERROR_STOP=1 \
    -U "$DB_USER" -d "$database_name" < "$sql_file" | jq -S . > "$output_file"
}

backup_restore_generate_required_roles() {
  local output_file=$1
  local snapshot_id=${2:-}
  local sql_file=$3
  {
    printf 'begin isolation level repeatable read read only;\n'
    if [[ -n $snapshot_id ]]; then
      printf "set transaction snapshot '%s';\n" "$snapshot_id"
    fi
    cat <<'SQL'
select coalesce(jsonb_agg(jsonb_build_object(
  'name', r.rolname, 'superuser', r.rolsuper, 'inherit', r.rolinherit,
  'create_role', r.rolcreaterole, 'create_db', r.rolcreatedb, 'login', r.rolcanlogin,
  'replication', r.rolreplication, 'bypass_rls', r.rolbypassrls,
  'connection_limit', r.rolconnlimit,
  'member_of', coalesce((
    select jsonb_agg(parent.rolname order by parent.rolname)
    from pg_auth_members membership
    join pg_roles parent on parent.oid = membership.roleid
    where membership.member = r.oid
  ), '[]'::jsonb)
) order by r.rolname), '[]'::jsonb)
from pg_roles r;
SQL
    printf 'commit;\n'
  } > "$sql_file"
  docker exec -i "$DB_CONTAINER" psql -X -qAt -v ON_ERROR_STOP=1 \
    -U "$DB_USER" -d "$DB_NAME" < "$sql_file" | jq -S . > "$output_file"
}

backup_restore_validate_required_roles() {
  local roles_file=$1
  local target_roles_file=$2
  local sql_file=$3
  backup_restore_generate_required_roles "$target_roles_file" '' "$sql_file"
  jq -e -s '
    .[0] as $required | .[1] as $target |
    all($required[]; . as $role | any($target[]; .name == $role.name and . == $role))
  ' "$roles_file" "$target_roles_file" >/dev/null || \
    backup_restore_die 'target PostgreSQL role attributes do not match the bundle inventory'
}

backup_restore_validate_dump_stream() {
  local dump_file=$1
  docker exec -i "$DB_CONTAINER" sh -euc '
    archive=$(mktemp /tmp/beer-backup-validate.XXXXXX.dump)
    trap '\''rm -f "$archive"'\'' EXIT INT TERM
    cat > "$archive"
    pg_restore --list "$archive" >/dev/null
    pg_restore --file=/dev/null "$archive"
  ' < "$dump_file"
}

backup_restore_apply_dump() {
  local dump_file=$1
  local database_name=${2:-$DB_NAME}
  docker exec -i "$DB_CONTAINER" sh -euc '
    archive=$(mktemp /tmp/beer-restore.XXXXXX.dump)
    trap '\''rm -f "$archive"'\'' EXIT INT TERM
    cat > "$archive"
    pg_restore "$@" "$archive"
  ' sh -U "$DB_USER" -d "$database_name" \
    --clean --if-exists --single-transaction --exit-on-error < "$dump_file"
}

backup_restore_database_exists() {
  local database_name=$1
  docker exec -i "$DB_CONTAINER" psql -X -qAt -v ON_ERROR_STOP=1 \
    -U "$DB_USER" -d "$DB_MAINTENANCE_NAME" -v database_name="$database_name" \
    -c "select exists(select 1 from pg_database where datname = :'database_name')" | grep -qx t
}

backup_restore_terminate_database_sessions_for() {
  local database_name=$1
  docker exec -i "$DB_CONTAINER" psql -X -qAt -v ON_ERROR_STOP=1 \
    -U "$DB_USER" -d "$DB_MAINTENANCE_NAME" -v database_name="$database_name" <<'SQL' >/dev/null
select pg_terminate_backend(pid)
from pg_stat_activity
where datname = :'database_name'
  and pid <> pg_backend_pid();
SQL
}

backup_restore_rename_database() {
  local source_name=$1
  local target_name=$2
  docker exec -i "$DB_CONTAINER" psql -X -qAt -v ON_ERROR_STOP=1 \
    -U "$DB_USER" -d "$DB_MAINTENANCE_NAME" \
    -v source_name="$source_name" -v target_name="$target_name" <<'SQL' >/dev/null
select format('alter database %I rename to %I', :'source_name', :'target_name') \gexec
SQL
}

backup_restore_drop_database() {
  local database_name=$1
  docker exec -i "$DB_CONTAINER" dropdb -U "$DB_USER" \
    --maintenance-db="$DB_MAINTENANCE_NAME" --if-exists --force "$database_name"
}

backup_restore_create_database_from_catalog() {
  local catalog_file=$1
  local database_name=${2:-$DB_NAME}
  local owner encoding provider collate ctype locale icu_rules tablespace connection_limit
  local create_args

  owner=$(jq -er '.database.owner | select(type == "string" and length > 0)' "$catalog_file")
  encoding=$(jq -er '.database.encoding | select(type == "string" and length > 0)' "$catalog_file")
  provider=$(jq -er '.database.locale_provider // "libc"' "$catalog_file")
  collate=$(jq -er '.database.collate | select(type == "string" and length > 0)' "$catalog_file")
  ctype=$(jq -er '.database.ctype | select(type == "string" and length > 0)' "$catalog_file")
  locale=$(jq -er '.database.locale // ""' "$catalog_file")
  icu_rules=$(jq -er '.database.icu_rules // ""' "$catalog_file")
  tablespace=$(jq -er '.database.tablespace // "pg_default"' "$catalog_file")
  connection_limit=$(jq -er '.database.connection_limit // -1 | select(type == "number")' "$catalog_file")

  create_args=(-U "$DB_USER" --maintenance-db="$DB_MAINTENANCE_NAME" --template=template0
    --owner="$owner" --encoding="$encoding" --locale-provider="$provider")
  [[ $tablespace == pg_default ]] || create_args+=(--tablespace="$tablespace")
  case $provider in
    libc)
      create_args+=(--lc-collate="$collate" --lc-ctype="$ctype")
      ;;
    icu)
      [[ -n $locale ]] || backup_restore_die 'database catalog is missing its ICU locale'
      create_args+=(--icu-locale="$locale")
      [[ -z $icu_rules ]] || create_args+=(--icu-rules="$icu_rules")
      ;;
    builtin)
      [[ -n $locale ]] || backup_restore_die 'database catalog is missing its builtin locale'
      create_args+=(--builtin-locale="$locale")
      ;;
    *)
      backup_restore_die "unsupported database locale provider: $provider"
      ;;
  esac
  docker exec -i "$DB_CONTAINER" createdb "${create_args[@]}" "$database_name"
  docker exec -i "$DB_CONTAINER" psql -X -qAt -v ON_ERROR_STOP=1 \
    -U "$DB_USER" -d "$DB_MAINTENANCE_NAME" \
    -v database_name="$database_name" -v connection_limit="$connection_limit" <<'SQL' >/dev/null
select format('alter database %I connection limit %s', :'database_name', :'connection_limit') \gexec
SQL
}

backup_restore_db_major() {
  docker exec -i "$DB_CONTAINER" psql -X -qAt -v ON_ERROR_STOP=1 \
    -U "$DB_USER" -d "$DB_NAME" -c 'show server_version_num' | awk '{print int($1 / 10000)}'
}

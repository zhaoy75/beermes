# Server Backup And Restore Grand Design

## Status

Accepted as the design baseline. The first server-side script implementation was added on 2026-07-10, but this document still does not authorize a production backup or restore by itself. Production enablement remains gated by environment inventory, the isolated full-component restore verifier/report, scheduling/retention, shared deploy locking, and a successful clean-image drill.

## Goal

Provide a disaster-recovery system with four independent recovery inputs:

- a reproducible server image for the operating environment;
- Git-managed application and infrastructure source;
- a server-generated backup bundle for mutable application state;
- off-host S3 storage for durable production copies.

The server backup script must capture the configured PostgreSQL database, deployed Vue application, Supabase Edge Functions, deployment history, and Supabase Storage content when enabled. The restore script must accept one exact backup bundle and restore the covered components as one reviewed operation.

## Design Inputs

- Current deploy behavior: `scripts/deploy_remote.sh`.
- Current environment settings: `scripts/deploy_remote_settings.sh`.
- Existing local PostgreSQL helper: `scripts/postgres_dump_local.sh`.
- Existing tenant-scoped tools: `scripts/tenant_backup_local.sh` and `scripts/tenant_restore_local.sh`.
- Existing Supabase migration notes: `docs/supabase_test_environment_migration_manual.md`.
- Operational timestamps follow `docs/domain/date-and-time.md` and are stored as full instants.

The local and tenant backup helpers are design references only. Disaster recovery must not reuse their default omission of ownership and privileges, because a full database restore must preserve object owners and grants to Supabase roles.

## Scope

- Server-side one-shot backup and restore commands.
- `stage`, `localtest`, and `prod` environment settings.
- PostgreSQL database and role prerequisite coverage.
- Vue and Edge Function filesystem coverage.
- Supabase Storage coverage for local and external storage backends.
- Deployment and backup operation history.
- Versioned manifests, internal checksums, archive checksums, and compatibility checks.
- Local bundle retention and S3 upload/download.
- Consistent backup profiles and service quiescence.
- In-place restore and clean-image disaster restore.
- Safety backup before destructive in-place restore.
- Health checks, failure behavior, monitoring, and restore drills.

## Non-Goals

- Do not replace the pre-deployment rollback snapshot created by the deploy tool.
- Do not restore only selected tables or one tenant.
- Do not create reverse SQL migrations.
- Do not capture plaintext environment secrets, private keys, database passwords, or AWS credentials in a bundle.
- Do not treat an EC2/EBS image alone as an application data backup.
- Do not support cross-environment restore in v1.
- Do not support PostgreSQL cross-major-version restore without a separately reviewed migration plan.
- Do not provide PostgreSQL WAL archiving or point-in-time recovery in v1.
- Do not use literal `.zip` in v1. ZIP does not reliably preserve the Unix metadata needed by deployed files.
- Do not delete the only verified local or S3 copy during retention cleanup.

## Recovery Architecture

| Recovery input | Responsibility | Must not contain |
| --- | --- | --- |
| Server image | OS, Docker Engine, Docker Compose, required CLI tools, filesystem skeleton, service units, immutable templates | Database data, uploaded files, plaintext secrets |
| Git repository | Application source, SQL migrations, Edge Function source, Vue source, reviewed scripts, non-secret configuration | Runtime data and private credentials |
| Backup bundle | PostgreSQL dump, Vue artifact, Edge Functions, history, Storage data/reference, manifest and checksums | Plaintext application/AWS secrets |
| Secret provider | Runtime secrets and environment-specific credentials | Application data |
| S3 backup bucket | Encrypted off-host bundle, checksum sidecar, immutable metadata | Publicly readable objects |

Recovery is complete only when the server image, compatible secrets/configuration, and a verified backup bundle are all available.

## Recovery Objectives

The first implementation uses scheduled full logical backups.

- Recovery point objective (RPO) is approximately the successful backup interval.
- Recovery time objective (RTO) is not guaranteed until a clean-image restore drill is timed.
- Production defaults should target one successful backup per day at minimum.
- If losing one backup interval is unacceptable, add WAL archiving/PITR as a later project.

The backup job must report measured start time, capture duration, compression duration, upload duration, bundle size, and result so real RPO/RTO can be evaluated.

## Server Image Contract

The server image has two identifiers:

- `server_image_id`: provider/build-specific immutable image ID, such as an AMI ID;
- `server_image_build_id`: project-generated immutable content/build identity shared by approved regional copies;
- `server_compatibility_id`: project-controlled compatibility generation, such as `beer-server-v1`.

The image must include or bootstrap:

- Docker Engine and Docker Compose;
- `bash`, GNU `tar`, `zstd`, `jq`, `sha256sum`, `curl`, and AWS CLI v2;
- enough free local work space for an uncompressed capture plus the compressed bundle;
- the expected Supabase compose layout and service definitions;
- backup/restore scripts and settings templates;
- systemd service/timer definitions for scheduled backup;
- directories with reviewed ownership and permissions;
- a mechanism to retrieve runtime secrets from the approved secret provider.

The image must not bake in plaintext `.env` values, SSH private keys, AWS access keys, or database dumps.

Disaster restore requires an image listed in the manifest whose `server_image_build_id` exactly matches the source build. Provider image IDs are region/account specific, so the manifest records every approved account/region/image-ID copy. In-place restore requires matching compatibility ID and PostgreSQL major version even when the exact image build differs.

### Server Image Availability

- Every production backup manifest records image build ID, source image ID/account/region, any optional disaster-recovery copies, creation time, and latest successful launch-test time.
- The source image build, plus any configured disaster-recovery copy, remains retained and protected from deletion for at least as long as any referencing bundle or monthly retention ancestor exists.
- Production images remain encrypted using the provider's normal image/volume encryption. Optional customer-managed KMS keys and disaster-recovery account/region copies may be configured when required.
- Image lifecycle cleanup queries retained bundle manifests/history and refuses deletion while any retained bundle references the build.
- A new image and each retained production image are periodically launched in isolation to verify boot, Docker/Compose, required tools, secret-bootstrap reachability, and validation-stack startup.
- Image availability/launch verification has a checksummed verification report. Disaster restore rejects an unavailable, unlisted, or launch-verification-expired image.

## Implementation Files

The first implementation adds:

- `scripts/backup_server.sh`: one-shot server backup command;
- `scripts/restore_server.sh`: one-shot verify/restore command;
- `scripts/backup_restore_common.sh`: manifest, validation, locking, archive, and logging helpers shared by backup and restore;
- `scripts/backup_restore_settings.sh`: non-secret defaults and environment mappings;
- `scripts/tests/backup_restore_scripts_test.sh`: command-plan, policy, archive validation, and fail-closed fixture tests.

Later phases are expected to add:

- broader localtest backup/restore and failure-injection tests;
- `ops/systemd/beer-backup.service`: one-shot service definition;
- `ops/systemd/beer-backup.timer`: production schedule template;
- operational runbooks under `docs/manual/`.

Existing deploy/rollback tooling must also adopt the same environment operation lock before production restore is enabled.

## Terminology

- **capture directory**: private temporary directory containing component snapshots before bundling;
- **backup bundle**: final compressed `.tar.zst` archive;
- **bundle checksum**: SHA-256 of the final compressed archive, stored beside it;
- **component checksum**: SHA-256 recorded inside the manifest for each file in the capture;
- **quiesced backup**: backup made while non-database application services are stopped and remaining application DB sessions are terminated;
- **online backup**: transaction-consistent DB dump while application writes may continue;
- **safety bundle**: backup of current target state made immediately before in-place restore;
- **disaster restore**: restore to a clean server created from a compatible image;
- **in-place restore**: destructive restore over a server that already contains application state.

## Bundle Format

### File Name

```text
beer-<env>-<YYYYMMDDTHHMMSSZ>-<backup-id>.tar.zst
beer-<env>-<YYYYMMDDTHHMMSSZ>-<backup-id>.tar.zst.sha256
beer-<env>-<YYYYMMDDTHHMMSSZ>-<backup-id>.tar.zst.restore-verification.json
beer-<env>-<YYYYMMDDTHHMMSSZ>-<backup-id>.tar.zst.restore-verification.json.sha256
```

Use UTC in filenames and RFC 3339 timestamps in metadata. Backup IDs are unique and contain a cryptographically random suffix. Existing bundle names are never reused or overwritten.

### Archive Layout

```text
bundle/
  manifest.json
  SHA256SUMS
  database/
    database.dump
    globals.sql
    required_roles.json
    catalog.json
    catalog.sha256
  vue/
    ... deployed Vue files ...
  edge-functions/
    ... complete functions tree ...
  deployment/
    version.jsonl
  storage/
    metadata.json
    object-manifest.json
    objects/
      ... local Storage objects when applicable ...
  config/
    fingerprints.json
```

Rules:

- `manifest.json` is required and has `bundle_schema_version`.
- `SHA256SUMS` covers every regular file except itself.
- `manifest.json` artifact entries cover component payloads and exclude `manifest.json` and `SHA256SUMS`, avoiding a circular self-checksum definition.
- The external `.sha256` sidecar covers the final compressed bundle.
- Isolated restore results are stored in an external `.restore-verification.json` report with its own SHA-256 sidecar. The report references the backup ID, bundle SHA-256, selected S3 object version, and component verification results; the bundle is never rewritten after creation.
- Production restore rejects a bundle when required checksum/report files are absent or inconsistent with the selected S3 object version, bundle SHA-256, or backup ID.
- Vue deployment history is stored separately from `vue/` so restore cannot accidentally replace live history during an in-place filesystem swap.
- Filesystem paths inside the archive are relative to `bundle/` and contain no `..` component.
- The archive preserves permissions, executable bits, modification times, directories, and safe relative symlinks.
- Device nodes, sockets, FIFOs, absolute symlinks, and symlinks escaping their component root are forbidden.

### Manifest Schema

Illustrative structure:

```json
{
  "bundle_schema_version": 1,
  "backup_id": "prod-20260710T030000Z-8f2c9a1d",
  "environment": "prod",
  "status": "complete",
  "started_at": "2026-07-10T03:00:00Z",
  "captured_at": "2026-07-10T03:00:10Z",
  "capture_completed_at": "2026-07-10T03:02:12Z",
  "hostname": "example-host",
  "server_image_id": "ami-example",
  "server_image_build_id": "beer-image-20260710-abcdef",
  "server_compatibility_id": "beer-server-v1",
  "server_image_locations": [
    {"account": "source-account", "region": "ap-northeast-1", "image_id": "ami-example"}
  ],
  "server_image_launch_verified_at": "2026-07-09T03:00:00Z",
  "backup_tool_version": "1.0.0",
  "consistency": "quiesced",
  "deployment_target": "full-git-sha",
  "postgres": {
    "major_version": 17,
    "server_version": "17.x",
    "pg_dump_version": "pg_dump (PostgreSQL) 17.x",
    "pg_restore_version": "pg_restore (PostgreSQL) 17.x",
    "database": "postgres",
    "dump_format": "custom",
    "acl_included": true,
    "owner_commands_included": true,
    "catalog_schema_version": 1,
    "catalog_generator_version": "1.0.0",
    "catalog_path": "database/catalog.json",
    "catalog_sha256": "example-sha256"
  },
  "components": {
    "database": {"included": true, "path": "database/database.dump"},
    "globals": {"included": true, "path": "database/globals.sql", "role_passwords_included": false},
    "vue": {"included": true, "path": "vue"},
    "edge_functions": {"included": true, "path": "edge-functions"},
    "deployment_history": {"included": true, "path": "deployment/version.jsonl"},
    "storage": {
      "included": true,
      "backend": "local",
      "path": "storage/objects",
      "object_manifest_path": "storage/object-manifest.json"
    }
  },
  "config_fingerprints": {},
  "verification": {
    "archive_stream_verified": true
  },
  "artifacts": [],
  "warnings": []
}
```

Each artifact entry records relative path, file type, byte size, mode, numeric owner/group, SHA-256 for regular files, and link target for symlinks. Restore validates owners against configured component owners instead of accepting arbitrary archive ownership. The manifest never stores a secret value.

## Component Coverage

### PostgreSQL

The database component includes:

- one custom-format dump of the entire configured application database;
- schema, data, comments, ACLs/default privileges, and exact object ownership;
- primary-key, foreign-key, unique, check, and exclusion constraints, including validation and deferral state;
- indexes, sequences, non-internal triggers, row-level-security enable/force state, and policies;
- functions/procedures with security mode and owner, plus extensions and versions;
- database server/major version metadata;
- database owner, encoding, locale/collation, database ACL, and approved database/role settings;
- exact `pg_dump` and `pg_restore` tool versions;
- a canonical catalog inventory/fingerprint and required owner/ACL-role inventory;
- a globals snapshot without role passwords for disaster diagnostics and controlled bootstrap.

The dump command must:

- use the database container's `pg_dump` so client/server versions match;
- not allocate a pseudo-TTY;
- include privileges/ACLs;
- preserve owner commands so Supabase-managed objects and `SECURITY DEFINER` functions retain their exact owners;
- include all pre-data, data, and post-data sections with no schema/table/section exclusion filters;
- fail on command or output errors;
- produce a non-empty regular file;
- pass version-matched table-of-contents and full archive-stream validation before the component is accepted.

`pg_restore` must restore the complete archive in its dependency order. It must not omit `post-data`, because foreign keys, many constraints, indexes, and triggers are commonly restored there. The restore script must not manually reorder archive entries.

`pg_dump` does not include cluster roles, tablespaces, other databases, PostgreSQL configuration, or physical WAL. These remain image/bootstrap or separately managed concerns.

The globals snapshot must not include role passwords. Supabase/system roles are normally created by the manifest-listed image/bootstrap with the exact recorded build identity. Restore validates that every role referenced by ownership, ACL, policy, or default-privilege entries exists before restoring the database. Missing approved roles may be created from an allowlisted bootstrap definition; arbitrary roles are not created automatically.

### Database Catalog Inventory

`database/catalog.json` is generated from the source database while it is quiesced. It is canonical JSON: object arrays use stable schema/name/signature ordering, definitions are normalized without volatile OIDs, and the exact bytes are hashed into `catalog.sha256` and the bundle manifest.

The inventory includes:

- database name, owner, encoding, locale/collation, ACL, and approved database-level settings;
- schemas and owners;
- tables, partitioned tables, views, materialized views, sequences, composite/domain types, and owners;
- constraints with schema, relation, name, constraint type, canonical `pg_get_constraintdef` output, `convalidated`, `condeferrable`, and `condeferred`;
- indexes with uniqueness, validity/readiness state, owner through their relation, and canonical `pg_get_indexdef` output;
- non-internal triggers with enabled state and canonical `pg_get_triggerdef` output;
- RLS enabled/forced flags and policies, including permissive/restrictive mode, roles, command, `USING`, and `WITH CHECK` expressions;
- functions/procedures with identity arguments, canonical definition, language, volatility, parallel safety, security-definer flag, configuration, and owner;
- extensions with name, version, and schema;
- object ACLs and default privileges;
- all roles referenced as owners, ACL grantees/grantors, policy roles, or default-privilege roles.

`required_roles.json` records non-secret role attributes and memberships needed for faithful ownership/security behavior, including login capability, inheritance, superuser/create-role/create-db/replication/bypass-RLS flags, connection limit, and role memberships. Password hashes are never included. The built-in `PUBLIC` ACL target is treated as a pseudo-role and does not require role creation.

Catalog scope excludes PostgreSQL internal schemas such as `pg_catalog`, `information_schema`, temporary schemas, and TOAST internals. It includes all application and Supabase-managed database schemas. Extension membership is represented by extension name/version/schema plus non-internal application-visible ownership and ACL state, avoiding volatile OID-based comparisons.

Constraint validation state is preserved exactly. Restore verification must not run `VALIDATE CONSTRAINT` indiscriminately, because a source `NOT VALID` constraint is intentional source state and must remain `NOT VALID` unless a separate migration changes it.

After an isolated verification restore and after a real restore, generate the same canonical catalog document and require its SHA-256 to match the source. A mismatch in ownership, constraint definition/state, index, trigger, RLS/policy, function security/owner, extension, ACL, or default privilege blocks `database_restore_verified` and blocks application service startup after a real restore.

### Database Snapshot Binding

The database dump, canonical catalog, and required-role inventory must represent one PostgreSQL snapshot, not merely three queries run while the application is quiet.

1. After quiescence, open a long-lived read-only repeatable-read transaction through the database container.
2. Export its snapshot with `pg_export_snapshot()` and keep the exporting transaction open.
3. Run `pg_dump --snapshot=<snapshot-id>` through the matching container tool.
4. Generate `database/catalog.json` and `required_roles.json` from transactions that import the same snapshot before their first query.
5. Record snapshot export/capture timestamps and the source transaction identity in redacted manifest metadata.
6. Close the exporter transaction only after the dump and inventories are complete and verified locally.

Failure to export/import the snapshot, loss of the exporter session, or any tool that cannot consume the snapshot fails the backup. Application quiescence remains required for local/external Storage byte consistency, while snapshot binding guarantees DB dump/catalog consistency even if an unexpected concurrent catalog change is attempted.

### Vue

The Vue component captures the complete configured web root, including hidden files and current permissions.

- The remote deployment history file is excluded from the Vue tree and copied to `deployment/version.jsonl`.
- Temporary files, backup work directories, and source maps intentionally removed by production deploy remain excluded.
- `index.html` must exist and be non-empty.
- Archive validation must detect unexpected absolute or escaping symlinks.

Vue can be rebuilt from Git, but the runtime copy is retained to reproduce the exact deployed artifact and enable recovery without a build toolchain.

### Edge Functions

The Edge Functions component always captures the complete configured functions root, not only Git-changed functions.

- Include shared modules and configuration files that live beneath the functions root.
- Preserve executable bits and relative symlinks.
- Exclude runtime caches, logs, and temporary files through an explicit allow/deny contract.
- Record the functions service image/version and compose configuration fingerprint.

Secrets injected into functions remain in the secret provider and are not copied from environment files into the bundle.

### Supabase Storage

Database rows under the Storage schema are included in the PostgreSQL dump, but stored object bytes are separate and must be covered too.

Supported backend contracts:

- `local`: stop Storage writers, inventory every managed file, copy bytes into `storage/objects`, and record path/size/checksum/metadata in `storage/object-manifest.json`;
- `s3`: stop Storage writers, require source-bucket versioning, resolve every currently visible managed key to an exact version ID, download and verify every version, store its bytes under a content-addressed safe filename in `storage/objects`, and record original key/version/checksum/size/metadata plus bundled path in `storage/object-manifest.json`;
- `disabled`: record `included:false` and the verified reason.

S3 keys are never used directly as extraction paths. The manifest preserves the original key as JSON data, while bundled object files use generated content-addressed names beneath `storage/objects` to prevent traversal and Unicode/path ambiguity.

For S3-backed Storage, capture must also record bucket/region, versioning state, managed prefix, current visible-key set, relevant latest delete markers, object metadata/content type, and source version IDs. Each download addresses its recorded version ID and verifies the provider checksum when available plus locally computed SHA-256 and size. Listing or download races, missing version IDs, suspended versioning, or an object changing during capture fail the backup.

Restore treats the bundled object manifest as the exact desired managed-prefix state. While Storage writers remain stopped, it uploads every bundled object, verifies bytes/metadata, and removes target managed-prefix keys absent from the manifest. In isolated verification it restores into a private validation bucket/prefix and compares the resulting key/checksum/metadata inventory exactly. In-place restore first captures the current external Storage state into the required safety bundle.

The first implementation must not claim a complete backup when Storage is enabled but all current object bytes and the exact object manifest are not present in the bundle. Reference-only external Storage snapshots are deferred until a separately specified adapter can prove equivalent byte-level restore behavior.

### Deployment History

Operation history is captured separately and restored according to mode:

- in-place restore preserves the target server's current append-only history and appends a restore record referencing the source backup;
- disaster restore installs the history captured in the bundle, then appends the disaster-restore record;
- local history mirrors are not authoritative.

Long term, operation history should live outside the Vue web root. Until then, backup and restore must treat it as a protected special file.

### Configuration And Secrets

The bundle records SHA-256 fingerprints for reviewed non-secret configuration inputs:

- compose files;
- server compatibility settings;
- nginx/application service configuration;
- backup/restore settings with sensitive values removed;
- systemd backup unit version.

Plaintext `.env`, PEM files, AWS keys, JWT secrets, SMTP passwords, and database passwords are excluded. The manifest records only the secret-profile identifier required from the secret provider during disaster restore.

## Shared Settings Contract

Illustrative non-secret settings:

```bash
BACKUP_ENV="prod"
BACKUP_LOCAL_DIR="/home/ubuntu/backups/disaster"
BACKUP_WORK_DIR="/home/ubuntu/backups/work"
BACKUP_HISTORY_FILE="/home/ubuntu/backups/history/prod.jsonl"
OPERATION_LOCK_DIR="/home/ubuntu/deploy/locks"

SERVER_IMAGE_ID="ami-example"
SERVER_IMAGE_BUILD_ID="beer-image-20260710-abcdef"
SERVER_COMPATIBILITY_ID="beer-server-v1"
SERVER_IMAGE_DR_ACCOUNT=""
SERVER_IMAGE_DR_REGION=""
SERVER_IMAGE_DR_ID=""

SUPABASE_DOCKER_DIR="/home/ubuntu/supabase/docker"
DB_CONTAINER="supabase-db"
DB_USER="postgres"
DB_NAME="postgres"
VUE_ROOT="/var/www/vue"
DEPLOYMENT_HISTORY_FILE="/var/www/vue/version"
EDGE_FUNCTIONS_ROOT="/home/ubuntu/supabase/docker/volumes/functions"

STORAGE_BACKEND="local"
STORAGE_LOCAL_ROOT="/home/ubuntu/supabase/docker/volumes/storage"
STORAGE_S3_BUCKET=""
STORAGE_S3_REGION=""
STORAGE_S3_PREFIX=""
STORAGE_S3_VERSIONING_REQUIRED="1"

BACKUP_S3_REQUIRED="1"
BACKUP_S3_BUCKET="example-private-backup-bucket"
BACKUP_S3_PREFIX="beer/prod"
BACKUP_S3_ENCRYPTION="AES256"
BACKUP_S3_KMS_KEY_ID=""
BACKUP_S3_DR_BUCKET=""
BACKUP_S3_DR_REGION=""
BACKUP_S3_OBJECT_LOCK_DAYS="0"

BACKUP_CONSISTENCY="quiesced"
BACKUP_LOCAL_RETAIN_COUNT="2"
BACKUP_REQUIRE_RESTORE_VERIFICATION="1"
BACKUP_RESTORE_VERIFY_PROFILE="beer-supabase-verify-v1"
```

Environment variables or root-owned settings supply deployment-specific values. Secrets are obtained through the instance role or secret provider, not stored in this file.

All configured roots are canonicalized and validated. Empty values and unsafe roots such as `/`, `/var`, `/var/www`, or the Docker root are rejected.

## Backup CLI Contract

```text
scripts/backup_server.sh --env stage|localtest|prod [options]
```

Options:

- `--consistency quiesced|online`: override configured consistency policy;
- `--destination local|s3|both`: override configured destination where policy permits;
- `--verify-only <archive>`: validate an existing local archive without creating one;
- `--restore-verify`: after archive verification, restore every included component into the approved isolated validation stack and produce a checksummed full-bundle verification report;
- `--dry-run`: perform local/configuration preflight and print the planned operations without stopping services or creating files;
- `--yes`: skip an interactive confirmation for manually invoked quiesced backup;
- `--help`.

Policy:

- scheduled jobs are non-interactive and use reviewed settings;
- production requires `quiesced` for a bundle containing local Storage unless an approved snapshot adapter provides equivalent consistency;
- production requires `s3` or `both` and must fail if off-host verification fails;
- production requires isolated restore verification when `BACKUP_REQUIRE_RESTORE_VERIFICATION=1`;
- stage/localtest may use local-only output;
- a successful local capture with failed required S3 upload is recorded as a failed backup operation, though the local bundle is retained.

## Restore CLI Contract

```text
scripts/restore_server.sh \
  --env stage|localtest|prod \
  --archive <absolute-local-path|approved-s3-uri> \
  --mode in-place|disaster \
  [options]
```

Options:

- `--verify-only`: download when required, validate, print compatibility and contents, then exit;
- `--dry-run`: perform all available read-only validation and print the restore plan;
- `--accept-data-loss`: mandatory for in-place restore and for a disaster target that is not provably empty;
- `--yes`: skip the ordinary confirmation; it never replaces `--accept-data-loss`;
- `--help`.

Archive input rules:

- local paths must be absolute, regular, non-symlink files beneath an approved restore-source directory;
- S3 URIs must use the configured bucket and environment prefix;
- basename must match the backup naming contract;
- environment in CLI, S3 prefix, filename, and manifest must all match;
- redirects, arbitrary HTTP URLs, and cross-environment S3 keys are rejected;
- restore always selects one immutable exact bundle, never a mutable `latest` alias.

There is no `--force` compatibility bypass in v1.

## Consistency Model

### Quiesced Backup

Quiesced backup is the production correctness baseline.

1. Acquire the backup-job lock.
2. Complete preflight and prepare the capture directory.
3. Acquire the shared environment operation lock.
4. Re-read environment, image, compose, deployment, and Storage state under the lock.
5. Record the set of currently running compose services.
6. Stop all non-database application services, not only a partial writer allowlist.
7. Terminate remaining non-backup sessions connected to the target database.
8. Confirm no unexpected application session can write; production DB must not allow uncontrolled public connections.
9. Capture DB, local Storage, Edge Functions, Vue, history, and fingerprints.
10. Validate captured components before restarting services.
11. Restart only the services that were running before capture.
12. Run DB, functions, Storage, and HTTP health checks.
13. Release the shared environment lock.
14. Compress/upload from the immutable capture under the backup-job lock.

The shared operation lock prevents deploy/rollback/restore from changing filesystem components during capture. Quiescence aligns PostgreSQL Storage metadata with local Storage object bytes.

### Online Backup

Online mode provides a transaction-consistent PostgreSQL dump but not one atomic instant across DB and filesystem components.

- Deploy/rollback/restore remain blocked by the shared operation lock.
- Normal application writes may continue.
- Local Storage bytes may race with Storage metadata and therefore cannot be marked fully consistent.
- The manifest records `consistency:"online"` and explicit warnings.
- Production restore policy may reject online bundles for complete disaster restoration.

Online mode is suitable for stage/localtest, DB-only diagnostic retention, or an external Storage backend with independent versioned recovery. It is not silently treated as equivalent to quiesced backup.

## Locking And Revalidation

Two locks are required:

- backup-job lock: prevents two compression/upload/retention jobs from running concurrently;
- shared environment operation lock: serializes deploy, deployment rollback, backup capture, and restore mutation.

Remote/local acquisition uses atomic directory creation with a random operation token. Lock metadata includes operation ID, action, start time, user, host, and process ID.

After acquiring the shared lock, backup and restore re-read all state used for planning. A preflight result obtained before confirmation is not trusted after waiting for the lock.

Only the matching token may release a lock. Stale locks are never deleted automatically; the operator checks process/host metadata and resolves them manually.

## Backup Workflow

### Preflight

- Validate environment and settings.
- Validate required commands and minimum supported versions.
- Validate Docker/compose and DB container health.
- Validate server image and compatibility IDs.
- Validate component roots and reject symlinked/unsafe roots.
- Validate Storage backend coverage.
- Estimate required temporary disk space with configurable safety margin.
- Validate S3 identity, bucket, prefix, encryption policy, and write permission when selected.
- Ensure no partial capture/final path collision exists.
- Generate backup ID and `.partial` paths.

### Capture

- Use `umask 077` and a new private capture directory.
- Follow the selected consistency model.
- Write component files only beneath the capture root.
- Capture database with ACLs and exact owner commands.
- Create canonical database catalog, globals, and owner/ACL-role inventory without role passwords.
- Record exact server, `pg_dump`, and `pg_restore` versions from the database container.
- Copy Vue while separating deployment history.
- Copy the complete Edge Functions root.
- Capture exact local or S3-backed Storage bytes plus the complete object manifest.
- Generate redacted configuration fingerprints.
- Record component versions and warnings.

### Validate And Bundle

- Run the database container's version-matched `pg_restore --list` against `database.dump`.
- Run the same `pg_restore --file=/dev/null` archive stream check so every archive payload is read/decompressed, not only its table of contents.
- Validate owner/ACL roles and the canonical catalog fingerprint.
- Require non-empty Vue `index.html`.
- Validate Edge Functions and Storage roots according to settings.
- Reject unsafe file types and symlinks.
- Generate `SHA256SUMS` and `manifest.json` only after capture is complete.
- Recompute checksums and validate the manifest before compression.
- Create a `.tar.zst.partial` archive without absolute member names.
- List/test the compressed archive.
- Compute external SHA-256 sidecar.
- Atomically rename archive and sidecar to final names on the same filesystem.

Host-installed PostgreSQL utilities are not accepted for dump validation. Command shape:

```bash
docker exec -i "$DB_CONTAINER" pg_restore --list < database/database.dump
docker exec -i "$DB_CONTAINER" pg_restore --file=/dev/null < database/database.dump
```

### Upload And Complete

- Upload archive and checksum sidecar under unique keys using a prefix-scoped instance IAM role.
- Require normal S3 server-side encryption. Default v1 is SSE-S3 (`AES256`); SSE-KMS is optional when a customer-managed key is already available.
- Request S3 full-object SHA-256 validation during upload and record the provider-returned checksum/version ID.
- Read object attributes back and verify bucket, key, version ID, size, configured encryption mode/key, provider checksum, and optional Object Lock retention against local expectations.
- Do not accept user-defined checksum metadata as independent byte verification.
- If the selected client/multipart path cannot provide a comparable full-object SHA-256, require an independent verifier principal/environment to download and hash the complete object before `offsite_verified`.
- Do not use ETag as a content checksum because multipart ETags are not a simple MD5.
- For required S3 environments, mark success only after off-host verification.
- When restore verification is required, run the isolated full-bundle restore workflow and write/upload its JSON report plus SHA-256 sidecar only after every included component passes.
- Preserve a failed isolated-restore bundle for diagnosis, mark it non-restorable/quarantined, and alert; do not count it toward the production RPO.
- Append a local backup history row and emit structured operational logs.
- Apply local retention only after at least one newer verified bundle exists at the required destination.

## Verification States

Backup readiness is tracked outside the bundle through operation history and checksummed sidecar/report objects:

- `archive_verified`: internal/external checksums, version-matched TOC listing, and full archive-stream check passed;
- `offsite_verified`: required S3 object version, server-side encryption, full-object checksum, and independent verification passed; optional DR replication/Object Lock are checked when configured;
- `database_restore_verified`: isolated DB restore, exact catalog comparison, ownership/ACL checks, and DB probes passed;
- `vue_restore_verified`: isolated Vue extraction/install, permission inventory, content checksums, and HTTP probe passed;
- `edge_functions_restore_verified`: isolated functions install, permission inventory, service startup, and configured probe passed;
- `storage_restore_verified`: isolated local/S3 Storage byte restore and exact object/path/checksum/metadata inventory comparison passed, or the component was explicitly disabled in the source manifest;
- `full_restore_verified`: every included component-specific restore state passed and the checksummed full-bundle verification report was written;
- `quarantined`: integrity, isolated restore, or catalog comparison failed.

Production RPO monitoring counts only the newest bundle satisfying every verification state required by policy. When `BACKUP_REQUIRE_RESTORE_VERIFICATION=1`, only `full_restore_verified` counts as a disaster-recovery success.

### Isolated Restore Verification

The verifier uses an approved disposable validation stack/profile derived from the exact recorded server image, with matching PostgreSQL tools/extensions, allowlisted Supabase/application roles, isolated filesystem roots, and a private local/S3 Storage target. It uses synthetic validation secrets and does not expose production endpoints.

1. Verify bundle and sidecar checksums.
2. Start a clean isolated stack from the recorded image/profile.
3. Confirm all owner/ACL roles and extension versions exist.
4. Restore the database with ownership, ACLs, `--single-transaction`, and `--exit-on-error`; compare the canonical catalog and run DB/ACL probes.
5. Restore Vue into the isolated web root; compare every bundled file/mode/checksum and pass the configured HTTP probe.
6. Restore Edge Functions into the isolated functions root; compare every bundled file/mode/checksum, start the functions service, and pass the configured probe.
7. Restore local Storage into an isolated root or S3 Storage into a private validation bucket/prefix; compare the complete object/path/checksum/size/metadata inventory.
8. Set each component-specific verification state and require all included components to pass.
9. Write `.restore-verification.json` with backup ID, bundle SHA-256, selected S3 object version, exact image/profile, PostgreSQL tool versions, source/target catalog SHA-256, component source/target fingerprints, probe results, start/completion timestamps, and final result.
10. Generate/upload its SHA-256 sidecar, verify the report/object checksum, then destroy the isolated stack and sensitive restored data.

Failed verification produces a failed report/history row, quarantines the bundle, and alerts. It never changes the source bundle bytes.

## S3 Design

Production bucket requirements:

- private bucket with Block Public Access enabled;
- bucket versioning enabled;
- default server-side encryption enabled, using SSE-S3 by default or optional SSE-KMS;
- one instance role scoped to the configured environment prefix with only the list/get/put/delete operations required by backup, restore, and retention;
- deny unencrypted writes and writes outside the prefix;
- lifecycle transitions/expiration aligned with retention classes;
- access logging or CloudTrail data events where operationally justified;
- optional Object Lock when immutable retention is desired;
- optional cross-region/account replication when regional disaster recovery is required.

Key layout:

```text
s3://<bucket>/beer/<env>/<YYYY>/<MM>/<DD>/<bundle>
s3://<bucket>/beer/<env>/<YYYY>/<MM>/<DD>/<bundle>.sha256
s3://<bucket>/beer/<env>/<YYYY>/<MM>/<DD>/<bundle>.restore-verification.json
s3://<bucket>/beer/<env>/<YYYY>/<MM>/<DD>/<bundle>.restore-verification.json.sha256
```

The script never stores AWS access keys. Stage and production use separate prefixes. Cross-environment restore is rejected even if the role can read both prefixes. Production `offsite_verified` requires exact object version, encryption, and full-object checksum verification. Optional DR replication and Object Lock are validated only when configured.

## Retention And Scheduling

Initial configurable policy:

- run one production full backup daily during the lowest-write period;
- retain the latest 2 verified bundles locally when capacity permits;
- retain 14 daily, 8 weekly, and 12 monthly production bundles in S3;
- use S3 lifecycle rules for durable retention classes;
- retain failed-operation metadata, but delete abandoned partial capture data after reviewed age/ownership checks;
- create a new server image whenever runtime dependencies or immutable infrastructure change materially;
- retain every referenced image build and any configured disaster-recovery copy for the maximum retention of all bundles that reference it;
- prevent image cleanup until retained-manifest reference checks and current launch-verification reports pass.

The one-shot script does not contain a scheduler. A systemd timer invokes it and systemd captures exit status/logs. The timer must use an explicit timezone and should include randomized delay only if it does not violate the RPO.

Retention cleanup must never run before current backup verification and must never delete the last verified off-host bundle.

## Restore Modes

### In-Place Restore

Use when the existing server is reachable but application state must be replaced.

- Target may contain data.
- `--accept-data-loss` is mandatory.
- Current services and data are quiesced before the safety bundle.
- A complete safety bundle is created with the same backup engine.
- Production requires the safety bundle to be uploaded and verified in S3 before destructive restore.
- Current operation history is preserved and extended.

### Disaster Restore

Use on a clean server created from a manifest-listed image with the exact recorded image build ID.

- Exact image/compatibility validation occurs before extraction.
- Runtime secrets are retrieved before services initialize.
- Supabase bootstrap creates required system roles and base infrastructure.
- Target emptiness is proven using a server-image marker plus DB/filesystem checks.
- If any non-bootstrap application state exists, stop and require in-place mode with data-loss acknowledgement.
- Captured deployment history is installed, then a disaster-restore row is appended.

## Restore Workflow

### Resolve And Verify Source

1. Validate CLI and environment.
2. Resolve the exact local path or approved S3 key.
3. Download archive and sidecar to a private `.partial` file when needed.
4. For S3, select and pin exact object version IDs and verify provider full-object checksum plus configured encryption metadata; verify Object Lock/DR state only when configured.
5. Verify the external bundle SHA-256 and required restore-verification report checksum before reading archive contents.
6. List archive members without extraction and reject unsafe names/types/links.
7. Read and validate `manifest.json` and `bundle_schema_version`.
8. Validate environment, exact image-build availability, PostgreSQL major version, Storage backend, component completeness, and verification-policy state.
9. Extract into a private staging directory.
10. Verify every internal component checksum and Storage object-manifest entry.
11. Use the target database container's version-matched `pg_restore` for both TOC listing and full archive-stream validation, then validate every referenced owner/ACL role.
12. Print source time, consistency, image, deployment version, component sizes, verification reports, warnings, and data-loss boundary.

`--verify-only` exits here after checksum, catalog, table-of-contents, and full archive-stream checks. It does not set any component or full restore-verification state. `--dry-run` performs all available read-only work and prints later commands without taking locks, stopping services, creating safety backups, or changing state.

### Lock And Revalidate

1. Ask for confirmation unless `--yes`.
2. Require `--accept-data-loss` according to mode/target state.
3. Acquire the shared environment operation lock.
4. Re-read target environment, image, compose services, DB version, filesystem roots, deployment history, and Storage backend.
5. Revalidate source compatibility against the locked target state.
6. Abort before mutation on any change or mismatch.

### Quiesce And Safety Capture

For in-place restore:

1. Record currently running compose services.
2. Stop all non-database application services.
3. Terminate remaining non-restore DB sessions and verify quiescence.
4. Create the safety capture while writers are stopped.
5. Validate, bundle, checksum, and for production upload/verify the safety bundle.
6. Do not begin source restore until safety-bundle policy is satisfied.

For disaster restore, verify target emptiness instead of creating a safety bundle.

### Stage Filesystems

- Extract Vue, Edge Functions, and local Storage into component-specific staging directories.
- Staging directories must be siblings of final roots on the same filesystem when atomic rename is required.
- Validate owners, permissions, symlinks, and expected files before commit.
- Preserve current in-place deployment history outside the Vue staging tree.

### Restore PostgreSQL

Prerequisites:

- all owner, ACL, policy, and default-privilege roles exist;
- required non-secret role attributes/memberships match the inventory;
- the restore role can assign every recorded owner;
- target database owner, encoding, locale/collation, ACL/bootstrap contract, and approved database settings match the source requirements;
- application writers are stopped;
- unexpected DB sessions are absent;
- target PostgreSQL major version is compatible;
- the target database container's `pg_restore` major version matches the manifest;
- source dump passed version-matched table-of-contents and full archive-stream checks after download/extraction.

Restore pattern:

```bash
docker exec -i "$DB_CONTAINER" \
  pg_restore \
    --clean \
    --if-exists \
    --single-transaction \
    --exit-on-error \
    -U "$DB_USER" \
    -d "$DB_NAME" \
  < database/database.dump
```

Do not pass `--no-owner` or `--no-privileges`. The dump must restore exact owners and grants to existing Supabase/application roles. This is required for Supabase-managed objects and `SECURITY DEFINER` functions. Do not blindly execute the entire globals snapshot on an initialized cluster; use it to verify/bootstrap approved missing roles according to the image contract.

`--single-transaction` is required so a restore error does not commit a partial logical database. The exact command must be rehearsed with the deployed Supabase extensions and schemas.

### Verify Database Fidelity

Before committing Storage, Edge Functions, or Vue and before starting any application service:

1. Confirm DB readiness through the stopped-service maintenance connection.
2. Generate a target canonical `database/catalog.json` using the same inventory schema/tool version as the source.
3. Compare its SHA-256 and, on mismatch, emit a redacted object-level difference.
4. Require exact matches for database properties/settings, role prerequisites, ownership, constraints and their validation/deferral state, indexes, triggers, RLS/policies, function security/owner/configuration, extensions, ACLs, and default privileges.
5. Stop in a blocked state on any mismatch; do not restart writers.

Do not automatically validate source `NOT VALID` constraints. The target must preserve their `convalidated=false` state exactly.

### Restore Storage, Functions, And Vue

- Local Storage: atomically replace or staged-sync the object root while Storage service remains stopped.
- External S3 Storage: restore bundled bytes according to `storage/object-manifest.json`, remove managed-prefix keys absent from the desired set, and verify exact key/checksum/size/metadata inventory before services start.
- Edge Functions: atomically replace the complete functions root and force-recreate the functions service later.
- Vue: swap a validated sibling staging directory into the web root so stale files are removed.
- In-place history: copy preserved live history into the restored web root when history still resides there.
- Disaster history: install bundled history into the expected history location.

Component commit order is DB, Storage, Edge Functions, then Vue while all application services remain stopped. A failure after DB commit is treated as an incomplete restore and does not restart writers until consistency is reviewed.

### Restart And Validate

1. Start only services expected by the server image/recorded pre-operation state.
2. Force-recreate Edge Functions when restored.
3. Reconfirm DB readiness and `select 1` after services start.
4. Reconfirm the catalog fingerprint and validate representative ACL access for `anon`, `authenticated`, and `service_role` without exposing credentials.
5. Validate Storage service and one configured health probe without modifying production objects.
6. Validate Functions service state and configured health endpoint.
7. Validate Vue `index.html` and configured HTTP health endpoint.
8. Validate deployment history and append one idempotent restore record.
9. Append backup/restore operational history outside restored component roots.
10. Release the lock only after success recording and cleanup decisions.

## Operation History

Backup/restore history lives outside Vue and is append-only JSONL. Each row includes:

- operation ID and idempotency token;
- action (`backup`, `verify`, `restore`);
- mode and environment;
- started/completed timestamps;
- source backup ID and S3 version ID when applicable;
- target image/compatibility ID;
- safety backup ID for in-place restore;
- component list and consistency profile;
- database source/target catalog SHA-256 and PostgreSQL tool versions;
- archive, off-site, component-specific, and full-restore verification states;
- result (`success`, `failed`, `blocked`);
- failed stage and redacted error summary;
- health-check results.

Remote success is authoritative. Local mirrors/log forwarding failures do not cause the backup/restore to run again. Repeated operation IDs are detected and never append duplicate success rows.

## Failure Handling

### Backup Failure

- Always attempt to restart the exact service set stopped for quiescence.
- Preserve existing verified bundles.
- Never rename a partial bundle to a final name.
- Retain failed capture data only when needed for diagnosis and permissions remain restrictive.
- Release locks only after restart/cleanup attempts.
- Record failed stage and alert.
- A required S3 upload failure leaves the verified local bundle but marks the operation failed.

### Restore Failure Before DB Mutation

- Restore any staged filesystem rename.
- Restart previously running services when target state is unchanged and health checks pass.
- Retain safety/source bundles and diagnostics.
- Append no success row.

### Restore Failure During DB Restore

- Rely on `--single-transaction` to avoid partial DB commit.
- Verify DB health before restarting services.
- If target state is uncertain, keep application services stopped.
- Do not automatically launch a second restore.

### Restore Failure After DB Commit

- Keep application writer services stopped when component consistency cannot be proven.
- Retain staged old/new component directories and safety bundle.
- Print and record the exact completed stage and recovery artifact paths.
- Do not automatically restore the safety bundle; a second destructive restore requires operator review.
- Release the shared lock only when the operator explicitly resolves the incident or the script has safely reached a documented blocked state.

## Security Requirements

- Run with the least privilege that can read component roots and operate Docker; use narrowly scoped `sudo` rules if needed.
- Use `umask 077` for capture, extraction, checksum, and download work.
- Reject archive traversal, absolute paths, unsafe links, special files, duplicate manifest entries, and unexpected top-level members.
- Never source shell content from a bundle.
- Parse manifest JSON with `jq`, not regular expressions or `eval`.
- Quote every local/remote argument and use `--` before path operands where supported.
- Do not log dump contents, secrets, AWS tokens, role passwords, environment files, or signed URLs.
- Use an instance IAM role scoped to the configured S3 environment prefix; do not store AWS access keys.
- Require encrypted server volumes and normal S3 server-side encryption; SSE-S3 is sufficient for v1 and SSE-KMS is optional.
- Do not restore an archive from an unapproved bucket/prefix or mismatched environment.
- Do not trust checksum files fetched without verifying the configured S3 source and encryption metadata.
SHA-256 plus S3 versioning detects accidental corruption and preserves overwritten versions, but it does not prove who created an archive when an attacker can replace both data and checksums. This reduced tamper-resistance is accepted for v1. Optional hardening includes SSE-KMS, Object Lock, separate backup accounts/roles, KMS signatures, and cross-region replication.

## Monitoring And Alerts

The scripts emit human-readable output plus one structured result record.

Alert conditions:

- scheduled backup did not run;
- backup or verification failed;
- required S3 upload/metadata verification failed;
- no verified production backup exists within the RPO window;
- no `full_restore_verified` production backup with a matching checksummed verification report exists within the required policy window;
- local/S3 storage capacity or retention cleanup failed;
- restore entered blocked/inconsistent state;
- health check failed after service restart;
- stale operation lock exists.

Do not consider a backup successful merely because compression completed. Required destination verification and service health must also pass.

## Validation Plan

### Static And Fixture Tests

- `bash -n` for all scripts/settings.
- `shellcheck` when available.
- Fixture-driven manifest generation and parsing.
- Canonical database catalog generation remains byte-stable across repeated runs with unchanged schema.
- Catalog comparison detects changed owners, constraint definition/state, indexes, triggers, RLS/policies, function security/owner/configuration, extensions, ACLs, and default privileges.
- Exported-snapshot tests prove dump, catalog, and role inventory share one snapshot and fail when exporter/importer lifetime is broken.
- Version-mismatched host `pg_restore` is never used for dump validation.
- Full archive-stream validation detects corruption outside the archive table of contents.
- Archive member path/link/type rejection.
- SHA-256 mismatch and truncated archive rejection.
- Environment, image, PostgreSQL major, and Storage backend mismatch rejection.
- Missing/expired image or launch-verification report rejection.
- Local and S3 input confinement.
- Required S3 policy behavior by environment.
- S3-backed Storage tests cover exact version selection, object-change/list races, content-addressed bundled paths, stale-target deletion, and full object-manifest comparison.
- Full-restore verification cannot pass when any included DB, Vue, Edge Functions, or Storage component fails.
- Image-retention tests prevent deletion while a retained bundle references the build and reject expired launch-verification reports.
- Private-bucket, Block Public Access, versioning, configured encryption, prefix confinement, and checksum/report mismatch rejection.
- Provider full-object checksum mismatch and independent-download checksum mismatch rejection.
- Lock contention, post-lock state revalidation, and token-safe release.
- Dry-run/verify-only produce no mutations.
- Failure injection at every capture, compression, upload, restore, restart, and history stage.
- Idempotent operation-row behavior.

### Localtest End-To-End Backup

1. Create known DB fixtures containing owner roles, `SECURITY DEFINER` functions, primary/foreign/unique/check/exclusion constraints, a `NOT VALID` constraint, deferred constraint state, indexes, triggers, RLS/policies, extensions, ACLs/default privileges, plus Vue, Edge Function, history, and Storage fixtures.
2. Run quiesced backup.
3. Verify services restart and application health returns.
4. Verify archive/sidecar/internal checksums.
5. Verify exact owner/ACL-role inventory and canonical catalog fingerprint exist.
6. Run isolated full-bundle restore verification and require database, Vue, Edge Functions, and Storage component states plus `full_restore_verified` to pass.
7. Verify the `NOT VALID` and deferred constraint state remains unchanged.
8. Verify no plaintext secrets appear in archive listing/content scan.
9. Upload to a test S3 prefix and verify object version, encryption metadata, downloaded checksum, and restore-verification report checksum.

### Localtest In-Place Restore

1. Create and verify a source bundle.
2. Mutate DB data, ownership, one constraint state, ACLs, Vue, Edge Functions, history, and Storage fixtures.
3. Run verify-only and dry-run.
4. Run in-place restore with data-loss acknowledgement.
5. Verify source data, exact ownership, constraint/catalog fingerprint, ACL access, permissions, service health, history preservation, and safety bundle.
6. Inject a post-DB failure and confirm services remain stopped with clear recovery paths.

### Clean-Image Disaster Drill

1. Launch the exact server image in an isolated environment.
2. Retrieve the expected secret profile and initialize Supabase roles/services.
3. Restore one production-like bundle from S3.
4. Verify DB data, ownership, constraints/catalog fingerprint, ACLs, Vue, Edge Functions, Storage files, and operation history.
5. Run representative application read/write workflows.
6. Measure RTO and document manual steps.
7. Destroy the drill environment and sensitive restored data according to policy.

The drill records and verifies the source/DR image build IDs and proves that the selected regional image copy has identical compatibility/build identity.

Production restore is not approved until both localtest restore paths pass and the clean-image drill is documented.

## Retention Verification And Restore Drills

- Run automatic checksum, version-matched TOC, and full archive-stream verification after every backup.
- When required by environment policy, run isolated full-bundle restore verification for every backup before it counts toward RPO.
- Download and re-verify at least one S3 bundle periodically, not only S3 metadata.
- Run an isolated restore drill at least quarterly for production.
- Run a drill after PostgreSQL major upgrades, Supabase compose changes, Storage backend changes, server-image compatibility changes, or backup format changes.
- Record drill date, bundle ID, image ID, duration, findings, and remediation.

## Implementation Phases

### Phase 0: Environment Inventory

- Confirm real server image provider/ID and image build process.
- Define image build identity, deletion protection, retention coupling, launch-test schedule, and optional DR account-region copies.
- Confirm production PostgreSQL major version and container name.
- Confirm complete compose service list and service restart dependencies.
- Confirm actual Storage backend and local path or external bucket policy.
- Confirm Vue/history and Edge Function roots and ownership.
- Define S3 bucket/prefix, normal encryption mode, scoped instance role, retention, and optional SSE-KMS/Object Lock/DR replication.
- Define production RPO, acceptable backup maintenance window, and target RTO.

### Phase 1: Local Backup And Verification

- Status: implemented for server-side scripts and focused fixtures; localtest full-stack execution remains required.
- Implement common validation/manifest/archive helpers.
- Implement quiesced local bundle creation.
- Implement canonical database catalog/role inventory, version-matched TOC and full archive-stream checks, and verify-only.
- Add fixture and localtest backup tests.

### Phase 2: S3 And Scheduling

- Status: archive upload/download, SSE-S3, versioning, Block Public Access, sidecars, provider checksum, and independent production download verification are implemented; scheduling, alerting, retention, and runbooks remain.
- Implement upload, metadata verification, download, and sidecars.
- Add IAM/bucket policy and optional KMS hardening runbook.
- Add systemd service/timer and alert integration.
- Implement safe retention.

### Phase 3: Isolated Restore Verification

- Status: not implemented. Production restore fails closed unless a checksummed successful full-component verification report exists beside the selected archive.
- Implement disposable validation-stack/bootstrap profile.
- Restore/verify database ownership/ACL/catalog, Vue, Edge Functions, and local/S3 Storage in isolated targets.
- Set component-specific states and write checksummed full-restore verification reports only when every included component passes.
- Quarantine failed bundles and exclude them from production RPO.

### Phase 4: In-Place Restore

- Status: script workflow is implemented, including a local safety bundle and a required verified S3 safety copy for production; localtest failure-injection execution remains.
- Implement source validation, post-lock revalidation, quiescence, safety bundle, staged component restore, DB restore, and health checks.
- Complete localtest failure-injection tests.

### Phase 5: Disaster Restore

- Status: the script enforces the exact configured image build ID and restore workflow; clean-image execution, secret bootstrap validation, and the operator runbook remain.
- Implement clean-image checks and secret/bootstrap contract.
- Complete isolated clean-image restore drill.
- Publish measured RTO and operator runbook.

### Phase 6: Production Enablement

- Make production off-host verification mandatory.
- Enable scheduled backups and alerts.
- Observe successful backups for the agreed burn-in period.
- Approve restore only after a successful production-like drill.

## Acceptance Criteria

- One command creates one complete, versioned, verified bundle.
- Production success requires verified S3 storage and every verification state required by policy.
- Production off-site success requires a verified private versioned S3 object; a DR bucket copy is additionally required only when configured.
- `full_restore_verified` requires successful isolated restoration of PostgreSQL, Vue, Edge Functions, and Storage for every included component.
- Bundle verification detects corruption and unsafe archives before mutation.
- Production restore requires exact S3 object versions, configured server-side encryption, matching SHA-256/report sidecars, and independently verified full-object checksums.
- DB dump includes exact ownership and ACLs and passes version-matched TOC plus full archive-stream validation.
- Required Supabase/application owner and ACL roles are validated before restore.
- Canonical source/target database catalog fingerprints exactly match after isolated and real restores.
- Database owner/encoding/locale/ACL/settings and required non-secret role attributes/memberships match the recorded contract.
- Primary/foreign/unique/check/exclusion constraints and validation/deferral state are preserved exactly.
- Indexes, triggers, RLS/policies, function security/owner/configuration, extensions, ACLs, and default privileges are preserved exactly.
- `SECURITY DEFINER` functions retain their recorded owners.
- Vue and Edge Functions restore with original permissions and no stale files.
- Enabled Supabase Storage has a tested byte-level recovery path.
- S3-backed Storage object bytes, exact source version IDs, checksums, sizes, metadata, and desired key set are bundled and verified through isolated restore.
- In-place restore has a verified off-host safety bundle before destructive changes.
- Restore revalidates target state after acquiring the shared operation lock.
- Failure after DB commit never restarts writers into an unproven mixed state.
- Operation history is append-only and idempotent.
- A clean server created from the exact recorded image can be restored from S3 using the documented process.
- Every retained production bundle has an available, deletion-protected, launch-verified image build; a disaster-recovery account/region copy is required only when configured.
- Localtest and clean-image drills pass before production restore is enabled.

## Required Decisions Before Production Enablement

The design intentionally leaves these deployment facts to Phase 0 inventory:

- server image provider, immutable build-ID source, optional DR account-region copies, and compatibility-ID lifecycle;
- production Supabase Storage backend and exact recovery mechanism;
- complete compose service list and which bootstrap services create required DB roles;
- production PostgreSQL major version;
- approved isolated restore-verification stack/profile and its capacity/schedule;
- production backup maintenance window and tolerated write downtime;
- required RPO and target RTO;
- S3 bucket/region/prefix, SSE-S3 or optional SSE-KMS mode, scoped IAM role, retention, optional Object Lock/DR replication, and alert destination;
- secret provider and disaster-bootstrap procedure;
- exact health endpoints and representative ACL probes.

These are configuration decisions, not reasons to weaken archive validation or restore safety.

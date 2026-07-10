#!/usr/bin/env bash

# Environment host and key path settings for scripts/deploy_remote.sh.
# Store PEM/key file paths here, not private key contents.

SSH_USER="ubuntu"

STAGE_HOST="ec2-54-65-177-93.ap-northeast-1.compute.amazonaws.com"
STAGE_SSH_KEY="./test.pem"

# Compatibility aliases for older scripts that still read TEST_* settings.
TEST_HOST="$STAGE_HOST"
TEST_SSH_KEY="$STAGE_SSH_KEY"

LOCALTEST_HOST="192.168.11.101"
LOCALTEST_SSH_KEY=""

PROD_HOST="craftbeer.aierp.jp"
PROD_SSH_KEY="./production.pem"

REMOTE_APP_ROOT="/var/www/vue"
REMOTE_VERSION_FILE="/var/www/vue/version"

REMOTE_DEPLOY_ROOT="/home/ubuntu/deploy/vue"
REMOTE_CURRENT_LINK="/home/ubuntu/deploy/vue/current"
REMOTE_RELEASE_DIR="/home/ubuntu/deploy/vue/releases"
REMOTE_SQL_DIR="/home/ubuntu/deploy/sql_deploy"
REMOTE_BACKUP_DIR="/home/ubuntu/deploy/backups"
REMOTE_OPERATION_LOCK_DIR="/home/ubuntu/deploy/locks"

# Local repository path for Supabase Edge Functions.
EDGE_FUNCTION_SOURCE_DIR="supabase/supabase/functions"

# Supabase self-hosted Docker directory and Edge Functions source volume.
# scripts/deploy_remote.sh restarts the functions service from this directory.
REMOTE_SUPABASE_DOCKER_DIR="/home/ubuntu/supabase/docker"
REMOTE_FUNCTIONS_DIR="/home/ubuntu/supabase/docker/volumes/functions"

DB_CONTAINER="supabase-db"
DB_USER="postgres"
DB_NAME="postgres"

# Run npm ci inside beeradmin_tail before building Vue.
# Set to 0 only when dependencies are already available in the checkout.
RUN_NPM_CI="0"

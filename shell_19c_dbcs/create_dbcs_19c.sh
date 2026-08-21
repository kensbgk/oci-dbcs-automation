#!/bin/bash
# create_dbcs.sh — Provisions dbadev01 DBCS instance via OCI CLI
# Version: 19c edition (v2)

set -euo pipefail

# --- Configuration (edit these once, use forever) ---
export COMPARTMENT_OCID="${COMPARTMENT_OCID:-}"
export SUBNET_OCID="${SUBNET_OCID:-}"
export SSH_KEY_FILE="${SSH_KEY_FILE:-$HOME/.ssh/oci_key.pub}"

export DISPLAY_NAME="${DISPLAY_NAME:-dbadev01}"
export DB_HOSTNAME="${DB_HOSTNAME:-dbadev01}"
export SHAPE="${SHAPE:-VM.Standard.E4.Flex}"
export CPU_CORES="${CPU_CORES:-1}"
export DB_NAME="${DB_NAME:-DEV01}"
export PDB_NAME="${PDB_NAME:-pdb01}"

# CHANGED FROM v1 (was 21.15.0.0):
export DB_VERSION="${DB_VERSION:-19.32.0.0}"   # Use the SAME 19c RU as your Session 1 build
export STORAGE_MGMT="${STORAGE_MGMT:-ASM}"      # CHANGED: ASM for production realism
export STORAGE_GB="${STORAGE_GB:-256}"

# Password from environment (NEVER hardcode):
if [[ -z "${DB_ADMIN_PW:-}" ]]; then
  echo "ERROR: DB_ADMIN_PW environment variable not set."
  echo "Run: export DB_ADMIN_PW='YourStrongPw#2026'"
  exit 1
fi

# Pick first Availability Domain automatically:
AD=$(oci iam availability-domain list \
  --compartment-id "$COMPARTMENT_OCID" \
  --query 'data[0].name' --raw-output)

echo "Provisioning $DISPLAY_NAME in AD: $AD"
echo "Compartment: $COMPARTMENT_OCID"
echo "Subnet:      $SUBNET_OCID"
echo "DB Version:  $DB_VERSION"
echo "Storage:     $STORAGE_MGMT / $STORAGE_GB GB"

oci db system launch \
  --compartment-id "$COMPARTMENT_OCID" \
  --availability-domain "$AD" \
  --subnet-id "$SUBNET_OCID" \
  --shape "$SHAPE" \
  --cpu-core-count "$CPU_CORES" \
  --database-edition "ENTERPRISE_EDITION" \
  --license-model "LICENSE_INCLUDED" \
  --hostname "$DB_HOSTNAME" \
  --ssh-authorized-keys-file "$SSH_KEY_FILE" \
  --admin-password "$DB_ADMIN_PW" \
  --db-name "$DB_NAME" \
  --pdb-name "$PDB_NAME" \
  --db-version "$DB_VERSION" \
  --display-name "$DISPLAY_NAME" \
  --storage-management "$STORAGE_MGMT" \
  --initial-data-storage-size-in-gb "$STORAGE_GB" \
  --node-count 1 \
  --wait-for-state "AVAILABLE" \
  --max-wait-seconds 3600 \
  --output json > provisioning_output.json

DB_SYSTEM_OCID=$(jq -r '.data.id' provisioning_output.json)

echo "SUCCESS."
echo "DB System OCID: $DB_SYSTEM_OCID"
echo "$DB_SYSTEM_OCID" > .db_system_ocid

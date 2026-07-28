#!/bin/bash
# destroy_dbcs.sh — Terminates the DBCS instance
set -euo pipefail

if [[ ! -f .db_system_ocid ]]; then
  echo "No .db_system_ocid file. Nothing to destroy?"
  exit 0
fi

DB_SYSTEM_OCID=$(cat .db_system_ocid)
echo "Terminating DB System: $DB_SYSTEM_OCID"
read -p "Are you sure? (yes/N): " confirm
[[ "$confirm" != "yes" ]] && { echo "Aborted."; exit 0; }

oci db system terminate \
  --db-system-id "$DB_SYSTEM_OCID" \
  --force \
  --wait-for-state "TERMINATED" \
  --max-wait-seconds 1800

echo "Terminated. Cleaning up local state."
rm -f .db_system_ocid provisioning_output.json

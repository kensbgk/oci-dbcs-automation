# Oracle Zero Downtime Migration 26.1 — 21c PDB → OCI Autonomous Database

**Method:** `OFFLINE_LOGICAL` (Data Pump), Object Storage transfer medium.
**Result:** `Current status: SUCCEEDED` — `Oracle ZDM OFFLINE LOGICAL migration completed`.

Eight jobs over two days. Five distinct failures diagnosed and cleared, plus an
unsupported-platform install. The failure sequence is the substance here —
see [`notes/troubleshooting.md`](notes/troubleshooting.md).

---

## Why logical, and why this pairs with the AutoUpgrade lab

The target is an Autonomous Database. You don't control ADB's Oracle homes, so the
physical methods are unavailable — AutoUpgrade's refreshable-clone approach (used in
[`../autoupgrade-19c-to-26ai/`](../autoupgrade-19c-to-26ai)) does not apply. **Logical
migration is mandatory for ADB.** Knowing which method a target admits is the first
decision in any migration, and these two labs are the two halves of that decision.

`OFFLINE_LOGICAL` means downtime: Data Pump export, transfer, import. The
`ONLINE_LOGICAL` variant adds GoldenGate to close the gap — same tool, same response
file, one property different.

---

## Environment

| | Source | Target |
|---|---|---|
| Platform | Oracle 21c in Docker on WSL2 | OCI Autonomous Database (Always Free) |
| Container/DB | PDB `ORCLPDB1` in CDB `ORCLCDB` | ADB serverless, 1 ECPU (= 0.5 OCPU) |
| Version | 21c | 23 |
| Access | `localhost:1522` | via downloaded credentials wallet |
| Schema migrated | `APPUSER` | `APPUSER` |

**ZDM host:** Ubuntu on WSL2 — *not* a supported ZDM platform. See
[`notes/wsl-install-blockers.md`](notes/wsl-install-blockers.md).

**ZDM version:** 26.1.0, build 11 Apr 2026.

---

## The architectural constraint that shaped this run

ZDM normally SSHes into the source database host to upload dump files. The source here
is a Docker container with no SSH access, so ZDM reported:

```
source node access not provided, manual upload of dumps required
after phase ZDM_DATAPUMP_EXPORT_SRC...
```

ZDM handles this by **pausing the job** after export and emitting an upload helper:

```
Job paused after phase ZDM_DATAPUMP_EXPORT_SRC for manual transfer of dumps
Upload dumps ZDM_8_DP_EXPORT_*_dmp_*.dmp from source database server node path ...
If OCI CLI is not available, then the upload helper .../zdm_upload_helper.sh can be used.
Resume the job after uploading the dumps to the object storage bucket <bucket>
```

Dumps were uploaded to Object Storage manually, then the job resumed. This is the
documented pattern for sources ZDM cannot reach directly — worth knowing, because it
also covers hardened production hosts where SSH from a migration tool is not permitted.

---

## Phase sequence (job 8)

```
ZDM_DISCOVER_SRC                      ✓
ZDM_VALIDATE_TGT                      ✓  ADB Available; wallet downloaded; 1 ECPU
ZDM_VALIDATE_SRC                      ✓  ORCLPDB1, version 21; objects: [APPUSER]
ZDM_SETUP_SRC                         ✓
ZDM_PRE_MIGRATION_ADVISOR             ⚠  CPAT failed — non-fatal, see notes
ZDM_VALIDATE_DATAPUMP_SETTINGS_SRC    ✓
ZDM_VALIDATE_DATAPUMP_SETTINGS_TGT    ✓
ZDM_PREPARE_DATAPUMP_SRC              ✓
ZDM_DATAPUMP_ESTIMATE_SRC             ✓  BLOCKS method: 64 KB
ZDM_PREPARE_DATAPUMP_TGT              ✓
ZDM_DATAPUMP_EXPORT_SRC               ✓  8 dump files, parallel 8
   ── PAUSED: manual upload to Object Storage ──
ZDM_DATAPUMP_IMPORT_TGT               ✗→✓  ORA-39151 first pass; clean on resume
ZDM_POST_DATAPUMP_SRC                 ✓
ZDM_POST_DATAPUMP_TGT                 ✓
ZDM_REFRESH_MVIEW_TGT                 ✓
ZDM_POST_ACTIONS                      ✓
ZDM_CLEANUP_SRC                       ✓
```

**On resume, completed phases are skipped** — the log shows `Skipping phase ... on resume`
for every phase up to the failure point. A failed import does not mean re-exporting.

## What ZDM does to Data Pump on your behalf

The log prints the generated `DBMS_DATAPUMP` calls, which is the most instructive part
of the whole run. Import into ADB automatically applied:

```sql
DBMS_DATAPUMP.METADATA_TRANSFORM(h1, 'LOB_STORAGE', 'SECUREFILE');
DBMS_DATAPUMP.METADATA_TRANSFORM(h1, 'OMIT_ENCRYPTION_CLAUSE', 1);
DBMS_DATAPUMP.METADATA_TRANSFORM(h1, 'XMLTYPE_STORAGE_CLAUSE', 'BINARY XML');
```

Those three exist because ADB rejects basic LOBs, per-object encryption clauses, and
non-binary XMLType storage. Export excluded `STATISTICS`, `CLUSTER`, `DB_LINK`, and
`INDEXTYPE`; dumps were compressed `MEDIUM` and encrypted `AES128`; and import read
directly from Object Storage via pre-authenticated `KU$_FILE_TYPE_URIDUMP_FILE` URLs
rather than staging locally.

Import parallelism was forced to **1** — ZDM queries the ADB's CPU count and sets it
accordingly. At 1 ECPU there is no parallelism to have.

---

## Effective configuration

[`config/labatp_migration.effective.rsp`](config/labatp_migration.effective.rsp) holds
the ~30 properties actually set, extracted from the 154 KB template. Sanitized: OCIDs,
namespace, bucket, and API key fingerprint replaced with placeholders.

> **Response-file parsing is first-occurrence-wins.** Appending a property that already
> appears earlier is silently ignored. Deduplication preserving the first occurrence is
> required — the working file had to be de-duplicated before job 8 would behave.

---

## Repository layout

```
config/     effective (non-default) response-file settings, sanitized
evidence/   job 8 phase log, the eight-job error progression
patches/    WSL install fixes
notes/      troubleshooting; WSL install blockers
```

Not published: `zdmhome` (2.1 GB Oracle software), dump files, wallets, the raw 154 KB
Oracle response template.

## References

- Oracle ZDM documentation — https://docs.oracle.com/en/database/oracle/zero-downtime-migration/
- Oracle, Migrating to Autonomous Database with ZDM — https://docs.oracle.com/en/cloud/paas/autonomous-database/
- Cloud Premigration Advisor Tool (CPAT), MOS Doc ID 2758371.1

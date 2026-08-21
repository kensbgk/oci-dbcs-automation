# Oracle 19c non-CDB → Oracle AI Database 26ai on OCI Base Database Service

**Method:** AutoUpgrade with refreshable-clone PDB, over a database link, across a NAT boundary.
**Result:** `Jobs failed [0]` — PDB1 open `READ WRITE`, all components `VALID` at `23.26.3.0.0`, zero invalid objects.

Two genuine blockers were hit and cleared during execution. Both are documented in
[`notes/troubleshooting.md`](notes/troubleshooting.md), because the failure modes are the
part worth reading.

---

## Why this method

Oracle AI Database 26ai is CDB-only. A 19c non-CDB cannot simply be upgraded in place — it must
also be converted to a PDB. AutoUpgrade's refreshable-clone method does both in one orchestrated
job, and is the supported path when the target is a Base Database Service DB system whose Oracle
homes you control.

Note the boundary: this method does **not** apply to Autonomous Database, where you do not control
Oracle homes. For an ADB target the path is logical migration (ZDM or Data Pump) — see the
[`../zdm/`](../zdm) lab.

---

## Environment

| | Source | Target |
|---|---|---|
| Platform | Docker on WSL2 (laptop, behind NAT) | OCI Base Database Service |
| Version | 19.9.1.0.0 EE, **non-CDB** | Oracle AI Database 26ai, `23.26.3.0.0` |
| SID / DB name | `ORCLCDB` | `DEV01` (`DEV01_<xxx>_iad`) |
| ORACLE_HOME | `/opt/oracle/product/19c/dbhome_1` | `/u01/app/oracle/product/23.0.0.0/dbhome_1` |
| Listener | container 1521 → host 1900 | 1521 |
| TDE | none | encrypted by default, Oracle-managed keys |
| Size | ~2 GB | — |

The target DB system was provisioned by the Terraform configuration in
[`../terraform_26ai/`](../terraform_26ai).

> **`target_home` is `23.0.0.0`, not `26`.** The marketing version is 26ai; the on-disk home path
> is `23.x`. Guessing `26.0.0.0` produces a config that fails at deploy.

**AutoUpgrade build:** `26.4.260701`, `supported_target_versions: 12.2,18,19,21,23,26`.
An older jar fails in confusing ways at deploy rather than rejecting the target cleanly up front.

---

## The network problem

The source sits behind NAT on a laptop; the target has a public IP. AutoUpgrade runs on the
**target** and pulls from the source over a database link, so the target must be able to reach
the source — the exact direction NAT blocks.

Solution: SSH reverse port forwarding, bound to loopback on the remote side.

```bash
ssh -N -R 15210:localhost:1900 opc@<target-public-ip> \
    -i ~/.ssh/oci_key \
    -o ServerAliveInterval=30 \
    -o ServerAliveCountMax=3 \
    -o ExitOnForwardFailure=yes
```

`ExitOnForwardFailure=yes` matters — without it, SSH connects successfully while silently failing
to establish the forward, and the failure surfaces much later as an opaque link error.

The link then uses a full inline connect descriptor rather than editing the Base DB's
Oracle-managed `tnsnames.ora`:

```sql
CREATE DATABASE LINK clonepdb
  CONNECT TO dblinkuser IDENTIFIED BY "<password>"
  USING '(DESCRIPTION=(ADDRESS=(PROTOCOL=TCP)(HOST=localhost)(PORT=15210))
          (CONNECT_DATA=(SERVICE_NAME=ORCLCDB)))';
```

`ORA-02085` on first use → set `GLOBAL_NAMES=FALSE`. The target's `db_domain` is a generated
`<subnet>.<vcn>.oraclevcn.com` value that the source cannot match.

---

## Sequence

| Stage | Duration | Notes |
|---|---|---|
| SETUP / PREUPGRADE / DRAIN | <1 min each | |
| CLONEPDB | 10 min | `CREATE PLUGGABLE DATABASE ... FROM ...@clonepdb` |
| REFRESHPDB | 34 min | refresh mode `MANUAL` |
| DBUPGRADE | 30 min | |
| NONCDBTOPDB | <1 min | `noncdb_to_pdb.sql` — **failed here first time** |
| POSTCHECKS / POSTFIXUPS / POSTUPGRADE / SYSUPDATES | | |
| **Total** | **94 min** | |

Config files: [`config/`](config). Both are sanitized — real OCIDs, hostnames, and passwords
replaced with placeholders.

The job is parked with a far-future `start_time` (`19/01/2038`) so cutover is operator-controlled
via `proceed`, rather than firing whenever the clone happens to finish.

---

## Verification

Full query set in [`sql/post_migration_verify.sql`](sql/post_migration_verify.sql). Actual output
in [`evidence/`](evidence). Summary:

- `v$pdbs` — `PDB1` open `READ WRITE`, `RESTRICTED = NO`
- `pdb_plug_in_violations` where `type='ERROR' and status<>'RESOLVED'` — **0 rows**
- `v$instance.version_full` — `23.26.3.0.0`
- `dba_registry` — 12 components, all `VALID` (`RAC` shows `OPTION OFF`, expected on single instance)
- `dba_objects where status='INVALID'` — **0**

Post-migration, the PDB keystore reports `OPEN_NO_MASTER_KEY` — expected, since the source was
unencrypted and the plugged-in PDB has no key of its own in the target's TDE-encrypted CDB:

```sql
ALTER SESSION SET CONTAINER=PDB1;
ADMINISTER KEY MANAGEMENT SET KEY FORCE KEYSTORE
  IDENTIFIED BY "<keystore-password>" WITH BACKUP;
```

Then a service for application connections:

```bash
srvctl add service -db <db_unique_name> -pdb PDB1 -service pdb1app -role PRIMARY
srvctl start service -db <db_unique_name> -s pdb1app
```

---

## What this demonstrates

- AutoUpgrade refreshable-clone PDB migration, end to end, with operator-controlled cutover
- non-CDB → PDB conversion into a CDB-only release
- Cross-NAT database link via SSH reverse tunnel
- TDE keystore registration on the target and post-plug-in master key creation
- Diagnosis and recovery of two failures that are *not* in the documentation path:
  a component mismatch that clears `analyze` and dies at `deploy`, and a mid-stage
  job failure recovered without restarting a 90-minute migration

## Repository layout

```
config/     sanitized AutoUpgrade config files (source + target)
sql/        OLAP removal, component-comparison gate, post-migration verification
evidence/   trimmed console and log output from the actual run
notes/      troubleshooting write-ups for both blockers
```

## References

- Oracle, AutoUpgrade documentation — https://docs.oracle.com/en/database/oracle/oracle-database/23/upgrd/
- MOS Doc ID 1940098.1 — OLAP component removal procedure
- MOS Doc ID 2485457.1 — AutoUpgrade download
- Daniel Overby Hansen, "Upgrade Oracle Database 19c Non-CDB to 26ai and Convert to PDB Using
  Refreshable Clone PDB" — https://dohdatabase.com/2026/01/08/upgrade-oracle-database-19c-non-cdb-to-26ai-and-convert-to-pdb-using-refreshable-clone-pdb/
- Mike Dietrich, Oracle upgrade blog — https://mikedietrichde.com/

# Troubleshooting — eight jobs, five distinct failures

Job history, 23–24 July 2026. Each failure is a different layer: CLI arguments,
connectivity, Data Pump directory semantics, then target state.

| Job | Failure | Layer |
|---|---|---|
| 1 | `PRGZ-1204` — sourcedb/sourcesid missing | CLI invocation |
| 2 | (no error file) | — |
| 3 | `PRGZ-1141` / `PRGD-1059` / `PRGD-1002` — cannot verify source | Connectivity |
| 4 | `PRGZ-1141` — same | Connectivity |
| 5 | `PRGZ-3799` — dump directory path mismatch | Data Pump config |
| 6 | `PRGZ-1141` — same | Connectivity |
| 7 | — reached CPAT/estimate | — |
| 8 | `ORA-39151` at import, then **SUCCEEDED** on resume | Target state |

---

## 1. `PRGZ-1204` — sourcedb or sourcesid option is missing

```
PRGZ-1204: sourcedb or sourcesid option is missing for running logical migration
```

Logical migration requires the source identified on the **command line**, not only in
the response file. The working invocation:

```bash
zdmcli migrate database -rsp /path/to/labatp_migration.rsp -sourcesid ORCLCDB
```

Note `-sourcesid ORCLCDB` — the **CDB** SID, while the response file names the **PDB**
service (`SOURCEDATABASE_CONNECTIONDETAILS_SERVICENAME=ORCLPDB1`). Those are different
values and both are required. Passing the PDB name to `-sourcesid` does not work.

---

## 2. `PRGZ-1141` — failed to verify configuration and status of source

Three chained errors, and the third names the actual problem:

```
PRGZ-1141: failed to verify configuration and status of Oracle database "localhost:1522/ORCLPDB1"
PRGD-1059: query to retrieve NLS database parameters failed
PRGD-1002: SELECT statement "SELECT * FROM GLOBAL_NAME" execution as user "SYSTEM" failed
           for database with JDBC URL "jdbc:oracle:thin:@(description=(address=
           (protocol=tcp)(port=1522)(host=localhost))(connect_data=(service_name=ORCLPDB1)))"
```

**Read the bottom error, not the top one.** `PRGZ-1141` is a wrapper; `PRGD-1002` gives
the exact JDBC URL and the user, which is what you test by hand:

```bash
sqlplus system@//localhost:1522/ORCLPDB1
```

Recurred at jobs 3, 4, and 6 — a JDBC reachability problem between the ZDM host on WSL
and the containerised source listener, not a ZDM configuration error.

---

## 3. `PRGZ-3799` — Data Pump directory path mismatch (the subtle one)

```
PRGZ-3799: The specified directory path "/opt/oracle/admin/ORCLCDB/dpdump" in the parameter
"DATAPUMPSETTINGS_EXPORTDIRECTORYOBJECT_PATH" does not match with the path
"/opt/oracle/admin/ORCLCDB/dpdump/<pdb-guid>" that the database
directory object "DATA_PUMP_DIR" points to.
```

**In a multitenant database, `DATA_PUMP_DIR` inside a PDB resolves to a GUID-named
subdirectory**, not the CDB-level `dpdump` path. That hex string is the PDB's GUID.

ZDM validates the declared path against what the directory object actually resolves to
and refuses to proceed on a mismatch — correctly, since a mismatch means dumps land
somewhere the tool won't look for them.

Find the real path rather than assuming:

```sql
ALTER SESSION SET CONTAINER = ORCLPDB1;
SELECT directory_name, directory_path FROM dba_directories
 WHERE directory_name = 'DATA_PUMP_DIR';
```

Then set `DATAPUMPSETTINGS_EXPORTDIRECTORYOBJECT_PATH` to that exact value, GUID included.

This is the same multitenant Data Pump trap that bites `expdp` from a PDB: the CDB-level
default directory is not what your PDB session resolves.

---

## 4. `CPAT-1004` — premigration advisor failed, migration continued

```
CPAT-1018: Informational: The amount of memory available to CPAT is 2992 MB.
Oracle recommends running CPAT using a 64-bit JVM on a system with at least 8 GB.
CPAT-1004: SQL error while initializing premigration application.
Unable to start the Universal Connection Pool: ... IO Error: Got minus one from a read call
```

`ZDM_PRE_MIGRATION_ADVISOR` reported the exception and then logged
`Execution of phase ZDM_PRE_MIGRATION_ADVISOR completed` — **ZDM treated advisor failure
as non-fatal and proceeded.**

Worth understanding rather than ignoring: CPAT is what would normally flag
target-incompatible constructs *before* you spend time on export. Losing it means
incompatibilities surface later, at import. "Got minus one from a read call" is a JDBC
connection-closed error — same connectivity layer as `PRGZ-1141` above.

`RUNCPATREMOTELY=TRUE` ran CPAT from the ZDM host, which is why its JDBC path matters.

---

## 5. `ORA-39151` — table exists in target

```
Oracle Data Pump job ZDM_8_DP_IMPORT_803842 completed with 1 non-ignorable errors
ORA-39151: Table "APPUSER"."CUSTOMERS" exists. All dependent metadata and data will be
skipped due to table_exists_action of skip
Oracle ZDM OFFLINE LOGICAL migration failed
Failed at phase: ZDM_DATAPUMP_IMPORT_TGT
```

Left over from an earlier attempt. Default `TABLE_EXISTS_ACTION` is `SKIP`, and ZDM
treats the resulting `ORA-39151` as **non-ignorable** — correctly, because silently
skipping a table produces a migration that reports success while quietly omitting data.

Two ways to clear it:

- **Clean the target** — drop the pre-existing objects (or the schema) and resume. This
  is what was done here.
- **Set the action explicitly** —
  `DATAPUMPSETTINGS_DATAPUMPPARAMETERS_TABLEEXISTSACTION=TRUNCATE` (or `REPLACE`).
  Modifiable on resume until `ZDM_DATAPUMP_IMPORT_TGT` completes.

Alternatively `DATAPUMPSETTINGS_IGNOREIMPORTERRORS` can add `ORA-39151` to the ignore
list — **don't**, unless you have decided the skip is acceptable. It converts a real
data-loss warning into silence.

After clearing the target and resuming:

```
Executing phase ZDM_DATAPUMP_IMPORT_TGT
Oracle Data Pump job "ZDM_8_DP_IMPORT_803842" ... completed.
Execution of phase ZDM_DATAPUMP_IMPORT_TGT completed
...
Oracle ZDM OFFLINE LOGICAL migration completed
Current status: SUCCEEDED
```

---

## Operational notes

**Resume skips completed phases.** The log explicitly prints `Skipping phase X on resume`
for each. A failed import costs you the import, not the export.

**Response-file parsing is first-occurrence-wins.** A property appended below an existing
occurrence is silently ignored — no warning. De-duplicate, preserving the first
occurrence, before every run. (The job history includes `.rsp.predupe` for this reason.)

**Read the bottom error in a chain.** `PRGZ-1141` and `UPG-4016`-style wrappers name the
orchestration step; the last error in the list names the cause.

**Import parallelism is set from the target, not the response file.** ZDM queried the
ADB's ECPU count and set `SET_PARALLEL(h1,1)` regardless of the export's parallel 8.

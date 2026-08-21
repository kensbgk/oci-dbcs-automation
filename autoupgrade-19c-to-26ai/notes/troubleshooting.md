# Troubleshooting — what actually went wrong

Two blockers stopped this migration. Neither appears in the happy-path documentation.

---

## Blocker 1 — `ORA-65346`: OLAP components missing in the target CDB

### The failure

`analyze` passed clean. `deploy` died during `CREATE PLUGGABLE DATABASE`:

```
ERROR [108] Database error: [ORA-65346: The PDB version is lower and
components (APS, XOQ) are missing in CDB.] - AbstractNonCDBToPDB.execScript#236
```

Surfacing as `UPG-4016 [Unexpected exception error] / There was an error during the
database clone operation` in `autoupgrade_err.log` — a generic wrapper. The real cause was
only in `clonepdb/copydb_orclcdb.log`.

### Why it happened

`APS` (OLAP Analytic Workspace) and `XOQ` (OLAP API) were present in the 19c source registry
but not in the 26ai CDB. A PDB cannot carry components its CDB lacks, and these cannot be added
to 26ai — so the **source** had to be cleaned before the clone would plug in.

**A correction worth stating precisely:** OLAP is not removed from the product in 23ai/26ai.
It is present as `OPTION OFF`. The problem is not absence of the option — it is the presence of
registry entries in the source that the target has no matching entry for.

### The distinction that matters

Two similar-looking messages, opposite severities:

| Message | Meaning |
|---|---|
| `PDB installed version 19.0.0.0.0, CDB installed version 23.0.0.0.0` | **Ignorable** — resolves during upgrade |
| `components (APS, XOQ) are missing in CDB` | **Hard stop** — must be fixed on the source |

### Why `analyze` didn't catch it

Documented blind spot. The components sit in the registry marked `OPTION OFF`, and AutoUpgrade
does not flag them as critical at analyze time. This is precisely the failure shape that eats a
production maintenance window: the precheck gives you confidence, then deploy fails an hour in.

### The fix

Run on the **source**, before deploy. See [`../sql/remove_olap.sql`](../sql/remove_olap.sql).
Ordering is not optional — `olapidrp.plb` must precede `catnoxoq.sql`, and `utlrp.sql` is
required or roughly twenty synonyms are left `INVALID`.

Expect noise: the removal scripts contain `drop` statements that fail. Ignore them. Scripts for
components that were never installed may not exist. Also fine.

> **`chopt disable olap` is not a substitute.** `chopt` removes options from the kernel binary
> only — never from `DBA_REGISTRY`. The ghost registry entries are exactly what triggers
> ORA-65346, so `chopt` leaves the problem in place.

Verify the components are **gone**, not merely `OPTION OFF`:

```sql
SELECT comp_id, version, status FROM dba_registry
 WHERE comp_id IN ('AMD','APS','XOQ');   -- expect NO ROWS
```

### The gate that would have prevented it

Comparing the full component list on both sides before deploying takes thirty seconds and catches
this entire class of failure. See [`../sql/component_gate.sql`](../sql/component_gate.sql).
Anything in the source but not the target is another ORA-65346 waiting to happen. **APEX is the
other classic offender.**

### Recovery

The partial PDB must be dropped before retrying:

```sql
ALTER PLUGGABLE DATABASE PDB1 CLOSE IMMEDIATE;
DROP PLUGGABLE DATABASE PDB1 INCLUDING DATAFILES;
```

Reference: MOS Doc ID 1940098.1.

---

## Blocker 2 — `UPG-3009` at `NONCDBTOPDB`

### The failure

```
| 100|ORCLCDB|NONCDBTOPDB|  STOPPED| ERROR|  02:08:22|       |UPG-3009|
```

`noncdb_to_pdb.sql` did not complete. The upgrade itself had already succeeded —
`SUCCESSFULLY UPGRADED [ORCLCDB-PDB1]` is in the user log immediately before, alongside
`ERROR Shutdown of database ORCLCDB failed`.

### The fix

```
upg> resume -job 100
```

The job picked up at `NONCDBTOPDB`, ran `noncdb_to_pdb - 0%` through to completion, proceeded
into `POSTFIXUPS`, and finished with `Jobs failed [0]`. On the second pass AutoUpgrade
correctly reported `noncdb_to_pdb.sql was already successfully executed` and
`PDB1 has been successfully upgraded skipping the resume` — it is idempotent about work
already done.

**The point:** a 90-minute migration that fails at minute 85 does not have to be restarted.
Knowing `resume` exists is the difference between a recovered maintenance window and a rollback.

---

## Operational notes worth keeping

**`resume` vs `proceed`** — different commands, different purposes:

- `resume -job <n>` — restart a **failed** job from its last checkpoint
- `proceed -job <n>` — release a job **parked** on a future `start_time`, i.e. trigger cutover

**`Jobs failed [0]` and `PRECHECKS FAILURE` can both be true.** They measure different things:
the job ran to completion without malfunctioning; a check inside it returned ERROR severity.

**`CDB_ONLY_SUPPORT` at analyze is expected noise.** `fixups26.cfg` has no `target_cdb`, so
AutoUpgrade sees a non-CDB heading for a CDB-only release and has no way to know a PDB conversion
is planned. It does not fire at deploy, where the conversion parameters are present.
`PREFIXUPS SUCCESS` is the real pass condition.

**Restricted session does not drain existing connections** — and it can lock out AutoUpgrade's
own link user. Not a cutover tool.

**Refresh interval is in seconds.** `1800` = 30 minutes, not 1800 minutes.

**A clean shutdown of the source does not necessarily break a refreshable clone.** Oracle's own
published testing confirms survival across a clean source restart.

**`FLASH_RECOVERY_AREA_SETUP`** appeared as a genuine ERROR after enabling ARCHIVELOG on a
container with a 2 GB FRA. Real, no auto-fixup, must be resolved before deploy.

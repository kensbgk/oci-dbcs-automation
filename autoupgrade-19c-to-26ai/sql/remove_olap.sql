-- remove_olap.sql — run on the SOURCE 19c database as SYSDBA, BEFORE deploy.
--
-- Clears ORA-65346: "components (APS, XOQ) are missing in CDB"
-- Reference: MOS Doc ID 1940098.1
--
-- *** IRREVERSIBLE. Back up first. ***
-- If anything genuinely uses OLAP (analytic workspaces, cube-organized MVs) it will break.
-- Check first:
--   SELECT owner, COUNT(*) FROM dba_objects WHERE owner='OLAPSYS' GROUP BY owner;
--
-- chopt disable olap is NOT a substitute: it removes options from the kernel binary
-- only, never from DBA_REGISTRY. The registry entries are what trigger ORA-65346.

SET LINES 200
SPOOL /home/oracle/remove_olap.log

-- Baseline: what is actually installed
SELECT comp_id, comp_name, version, status FROM dba_registry
 WHERE comp_id IN ('AMD','APS','XOQ');

-- 1. OLAP Catalog (AMD)
@?/olap/admin/catnoamd.sql

-- 2. OLAP API (XOQ) -- olapidrp.plb FIRST, then catnoxoq. Order matters.
@?/olap/admin/olapidrp.plb
@?/olap/admin/catnoxoq.sql

-- 3. APS (OLAP Analytic Workspace)
@?/olap/admin/catnoaps.sql
@?/olap/admin/cwm2drop.sql

-- 4. Recompile -- REQUIRED. ~20 synonyms remain INVALID without this.
@?/rdbms/admin/utlrp.sql

-- Verify GONE, not merely OPTION OFF. Ghost registry rows still trigger ORA-65346.
SELECT comp_id, version, status FROM dba_registry
 WHERE comp_id IN ('AMD','APS','XOQ');          -- expect NO ROWS
SELECT COUNT(*) AS invalids FROM dba_objects WHERE status='INVALID';

SPOOL OFF

-- Expected noise: some drop statements in these scripts fail. Ignore them.
-- Scripts for never-installed components may not exist. Also fine.

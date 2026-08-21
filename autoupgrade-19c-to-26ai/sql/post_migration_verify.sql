-- post_migration_verify.sql — run on the TARGET after Jobs failed [0]
-- Actual output from this lab: ../evidence/post_migration_verification.txt

SET LINES 200 PAGES 500

-- === CDB$ROOT ===
SELECT name, open_mode, restricted FROM v$pdbs;

-- Must return zero rows. Anything here is an unresolved plug-in violation.
SELECT name, cause, type, status FROM pdb_plug_in_violations
 WHERE type='ERROR' AND status <> 'RESOLVED';

-- === PDB ===
ALTER SESSION SET CONTAINER=PDB1;

SELECT version_full FROM v$instance;                      -- expect 23.26.x
SELECT comp_id, version, status FROM dba_registry ORDER BY 1;
SELECT COUNT(*) AS invalids FROM dba_objects WHERE status='INVALID';   -- expect 0
SELECT owner, COUNT(*) FROM dba_objects GROUP BY owner ORDER BY 2 DESC;

-- === TDE: expect OPEN_NO_MASTER_KEY on a PDB cloned from an unencrypted source ===
SELECT con_id, status, wallet_type FROM v$encryption_wallet;

-- ADMINISTER KEY MANAGEMENT SET KEY FORCE KEYSTORE
--   IDENTIFIED BY "<keystore-password>" WITH BACKUP;

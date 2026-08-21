-- component_gate.sql
--
-- Run BOTH halves before deploy and diff the output. Thirty seconds here prevents
-- the entire ORA-65346 class of failure, which analyze does not catch.
--
-- Any comp_id present in the SOURCE but absent from the TARGET is a hard stop:
-- a PDB cannot carry components its CDB lacks.
--
-- APEX is the other classic offender besides OLAP (AMD/APS/XOQ).

-- === On the SOURCE (19c non-CDB) ===
SET LINES 200 PAGES 500
SELECT comp_id, version, status FROM dba_registry ORDER BY 1;

-- === On the TARGET (26ai CDB$ROOT) ===
-- ALTER SESSION SET CONTAINER=CDB$ROOT;
-- SELECT comp_id, version, status FROM dba_registry ORDER BY 1;

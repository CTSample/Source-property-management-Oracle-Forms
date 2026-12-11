-- 00_reset.sql
-- Drops all project objects that exist, so install.sql can run on a fresh schema or re-run on an old one.
-- Run as the schema owner PM_OWNER only, never as a DBA account.
-- Only objects named PM_* (tables) and SEQ_* (sequences) owned by the current user are dropped.
-- A plain DROP TABLE would raise ORA-00942 on a fresh schema and stop install.sql, which runs under
-- WHENEVER SQLERROR EXIT; this block checks USER_TABLES / USER_SEQUENCES first.
-- Oracle 8i-compatible (EXECUTE IMMEDIATE is available from 8i). NOT run on Oracle (none available here).

DECLARE
  TYPE t_names IS TABLE OF VARCHAR2(30);
  -- Child tables first; CASCADE CONSTRAINTS also covers any order mistake.
  v_tables t_names := t_names(
    'PM_MORATORIUMS', 'PM_REFERRALS', 'PM_TASKS',
    'PM_LOSS_TYPES', 'PM_PRODUCTS', 'PM_STATES',
    'PM_AUDIT_LOG', 'PM_PAYMENTS', 'PM_INVOICES', 'PM_INSPECTIONS',
    'PM_CLAIM_PAYMENTS', 'PM_CLAIMS', 'PM_COVERAGES', 'PM_POLICIES',
    'PM_PROPERTIES', 'PM_CUSTOMERS', 'PM_USERS');
  v_count NUMBER;
BEGIN
  FOR i IN 1 .. v_tables.COUNT LOOP
    SELECT COUNT(*) INTO v_count FROM USER_TABLES WHERE table_name = v_tables(i);
    IF v_count = 1 THEN
      EXECUTE IMMEDIATE 'DROP TABLE ' || v_tables(i) || ' CASCADE CONSTRAINTS';
    END IF;
  END LOOP;

  FOR s IN (SELECT sequence_name FROM USER_SEQUENCES WHERE sequence_name LIKE 'SEQ\_%' ESCAPE '\') LOOP
    EXECUTE IMMEDIATE 'DROP SEQUENCE ' || s.sequence_name;
  END LOOP;
END;
/

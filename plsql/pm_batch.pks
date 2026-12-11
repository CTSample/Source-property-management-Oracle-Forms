-- pm_batch.pks
-- Nightly job orchestrator. run_nightly executes the steps in a fixed order, logs one
-- PM_AUDIT_LOG row per step (action BATCH_STEP) plus a start and end row (BATCH_START,
-- BATCH_END), and keeps going if a single step fails so one bad step cannot stall the rest.
-- It is meant to be submitted with DBMS_JOB by an ADMIN-mapped database user; every public
-- procedure requires the 'batch' permission.
-- Oracle 8i-compatible PL/SQL. NOT compiled or executed in this sandbox.

CREATE OR REPLACE PACKAGE pm_batch AS

  TYPE t_cursor IS REF CURSOR;

  c_renewal_window   CONSTANT PLS_INTEGER := 45;    -- notice goes out this many days before expiry
  c_min_retention    CONSTANT PLS_INTEGER := 90;    -- audit rows younger than this are never purged
  c_default_retention CONSTANT PLS_INTEGER := 730;
  c_purge_chunk      CONSTANT PLS_INTEGER := 5000;  -- rows deleted per commit

  -- Step names as they appear in the job log.
  c_step_overdue CONSTANT VARCHAR2(20) := 'OVERDUE';
  c_step_expire  CONSTANT VARCHAR2(20) := 'EXPIRE';
  c_step_notices CONSTANT VARCHAR2(20) := 'RENEWAL_NOTICE';
  c_step_purge   CONSTANT VARCHAR2(20) := 'AUDIT_PURGE';

  -- Individual steps, each callable on its own. p_count returns rows touched.
  PROCEDURE step_overdue(p_count OUT NUMBER);
  PROCEDURE step_expire(p_count OUT NUMBER);

  -- Writes one RENEWAL_NOTICE audit row for every ACTIVE policy expiring inside the window that
  -- has not already been noticed for its current expiry date.
  PROCEDURE step_renewal_notices(p_count OUT NUMBER);

  -- Deletes audit rows older than p_retention_days, but never batch/job rows of the last
  -- c_min_retention days and never fewer than c_min_retention days of history.
  PROCEDURE step_audit_purge(p_retention_days IN NUMBER DEFAULT NULL, p_count OUT NUMBER);

  -- Runs all steps. p_failed returns the number of steps that raised an error.
  PROCEDURE run_nightly(p_retention_days IN NUMBER DEFAULT NULL, p_failed OUT NUMBER);

  -- True if a nightly run started today and has not yet logged BATCH_END.
  FUNCTION is_running RETURN BOOLEAN;

  -- Most recent job log rows, newest first. Columns: logged_at, action, detail
  FUNCTION job_log(p_days IN NUMBER DEFAULT 7) RETURN t_cursor;

END pm_batch;
/

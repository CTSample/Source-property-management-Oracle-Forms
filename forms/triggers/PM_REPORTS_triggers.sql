-- PM_REPORTS_triggers.sql  -- trigger text for form PM_REPORTS (block CONTROL only, no base table (new form))
-- Server calls in this file, each checked against plsql/*.pks by reading (not by compiling):
--   pm_batch.run_nightly
--   pm_reports.claims_register_csv
-- Library PM_LIB (PM_MSG, PM_FMT, PM_ROLE, PM_ERR, PM_LOV, PM_NAV) is attached.
-- READABLE SOURCE ONLY: not compiled, not run in Forms 6i (no Forms 6i or Oracle available).

-- TRIGGER: WHEN-NEW-FORM-INSTANCE  (form level)
BEGIN
  PM_ROLE.need('export');
  PM_ROLE.enable_item('CONTROL.PB_NIGHTLY', 'batch');
  PM_LOV.refresh_group('RG_STATUS',
    'SELECT ''Approved'' LABEL, ''APPROVED'' VALUE FROM DUAL UNION ALL SELECT ''Closed'', ''CLOSED'' FROM DUAL UNION ALL SELECT ''Denied'', ''DENIED'' FROM DUAL UNION ALL SELECT ''Investigating'', ''INVESTIG'' FROM DUAL UNION ALL SELECT ''Open'', ''OPEN'' FROM DUAL ORDER BY 1');
  PM_LOV.fill_list('CONTROL.STATUS_FILTER', 'RG_STATUS');
  :CONTROL.DATE_FROM := ADD_MONTHS(TRUNC(SYSDATE), -1);
  :CONTROL.DATE_TO := TRUNC(SYSDATE);
  :CONTROL.ROWS_TEXT := NULL;
  PM_NAV.goto_block('CONTROL');
END;

-- TRIGGER: ON-ERROR  (form level)
BEGIN
  PM_ERR.handle_on_error;
END;

-- TRIGGER: KEY-EXIT  (form level)
BEGIN
  EXIT_FORM(NO_VALIDATE, NO_ROLLBACK);
END;

-- TRIGGER: KEY-COMMIT  (form level)
BEGIN
  PM_MSG.status('This form has nothing to save.');
END;

-- TRIGGER: PRE-FORM  (form level)
BEGIN
  IF PM_NAV.get_global('PM_ROLE') IS NULL THEN
    PM_ROLE.load_session;
  END IF;
END;

-- TRIGGER: POST-FORM  (form level)
BEGIN
  PM_MSG.clear_status;
END;

-- TRIGGER: WHEN-VALIDATE-ITEM  (item CONTROL.DATE_FROM)
BEGIN
  IF :CONTROL.DATE_FROM IS NULL THEN
    PM_MSG.raise_form_failure_msg('From date is required.');
  ELSIF :CONTROL.DATE_TO IS NOT NULL AND :CONTROL.DATE_FROM > :CONTROL.DATE_TO THEN
    PM_MSG.raise_form_failure_msg('From date must not be after the to date.');
  END IF;
END;

-- TRIGGER: WHEN-VALIDATE-ITEM  (item CONTROL.DATE_TO)
BEGIN
  IF :CONTROL.DATE_TO IS NULL THEN
    PM_MSG.raise_form_failure_msg('To date is required.');
  ELSIF :CONTROL.DATE_TO < :CONTROL.DATE_FROM THEN
    PM_MSG.raise_form_failure_msg('To date must not be before the from date.');
  ELSIF :CONTROL.DATE_TO - :CONTROL.DATE_FROM > 366 THEN
    PM_MSG.raise_form_failure_msg('The range cannot exceed one year.');
  END IF;
END;

-- TRIGGER: WHEN-LIST-CHANGED  (item CONTROL.REPORT_CHOICE)
BEGIN
  IF :CONTROL.REPORT_CHOICE = 'CLAIMS_REGISTER' THEN
    SET_ITEM_PROPERTY('CONTROL.STATUS_FILTER', ENABLED, PROPERTY_TRUE);
    SET_ITEM_PROPERTY('CONTROL.DATE_FROM', ENABLED, PROPERTY_TRUE);
    SET_ITEM_PROPERTY('CONTROL.DATE_TO', ENABLED, PROPERTY_TRUE);
  ELSE
    SET_ITEM_PROPERTY('CONTROL.STATUS_FILTER', ENABLED, PROPERTY_FALSE);
  END IF;
  :CONTROL.ROWS_TEXT := NULL;
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_RUN)
DECLARE
  v_rows  NUMBER;
  v_lines pm_reports.t_lines;
BEGIN
  PM_ROLE.need('export');
  VALIDATE(FORM_SCOPE);
  IF NOT FORM_SUCCESS THEN
    RAISE FORM_TRIGGER_FAILURE;
  END IF;
  IF :CONTROL.REPORT_CHOICE <> 'CLAIMS_REGISTER' THEN
    PM_MSG.warn('Only the claims register is available in this release.');
    RETURN;
  END IF;
  PM_MSG.status('Running claims register...');
  -- Builds the register lines server-side; the row count comes back from pm_reports.claims_register_csv.
  pm_reports.claims_register_csv(:CONTROL.DATE_FROM, :CONTROL.DATE_TO, v_lines, v_rows);
  :CONTROL.ROWS_TEXT := TO_CHAR(v_rows) || ' row(s) for ' || PM_FMT.date_text(:CONTROL.DATE_FROM)
                        || ' to ' || PM_FMT.date_text(:CONTROL.DATE_TO);
  PM_MSG.info(:CONTROL.ROWS_TEXT);
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_PRINT)
DECLARE
  v_pl PARAMLIST;
BEGIN
  PM_ROLE.need('export');
  v_pl := GET_PARAMETER_LIST('PL_REPORT');
  IF NOT ID_NULL(v_pl) THEN
    DESTROY_PARAMETER_LIST(v_pl);
  END IF;
  v_pl := CREATE_PARAMETER_LIST('PL_REPORT');
  ADD_PARAMETER(v_pl, 'DATE_FROM', TEXT_PARAMETER, PM_FMT.date_text(:CONTROL.DATE_FROM));
  ADD_PARAMETER(v_pl, 'DATE_TO', TEXT_PARAMETER, PM_FMT.date_text(:CONTROL.DATE_TO));
  ADD_PARAMETER(v_pl, 'PARAMFORM', TEXT_PARAMETER, 'NO');
  RUN_PRODUCT(REPORTS, 'claims_register', SYNCHRONOUS, RUNTIME, FILESYSTEM, v_pl, NULL);
  IF NOT FORM_SUCCESS THEN
    PM_MSG.error('The report could not be started.');
  END IF;
  DESTROY_PARAMETER_LIST(v_pl);
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_NIGHTLY)
DECLARE
  v_failed NUMBER;
BEGIN
  PM_ROLE.need('batch');
  IF NOT PM_MSG.confirm('Run the nightly batch now? This changes invoice and policy status.') THEN
    RETURN;
  END IF;
  pm_batch.run_nightly(NULL, v_failed);
  PM_NAV.commit_server_work;
  PM_MSG.info('Batch complete. Steps failed: ' || TO_CHAR(v_failed));
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_CLOSE)
BEGIN
  EXIT_FORM(NO_VALIDATE, NO_ROLLBACK);
END;

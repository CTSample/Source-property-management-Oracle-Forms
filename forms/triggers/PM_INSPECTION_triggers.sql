-- PM_INSPECTION_triggers.sql  -- trigger text for form PM_INSPECTION (block INSPECTIONS, table PM_INSPECTIONS (new form))
-- Server calls in this file, each checked against plsql/*.pks by reading (not by compiling):
--   pm_inspections_pkg.schedule
--   pm_security.audit
-- Library PM_LIB (PM_MSG, PM_FMT, PM_ROLE, PM_ERR, PM_LOV, PM_NAV) is attached.
-- READABLE SOURCE ONLY: not compiled, not run in Forms 6i (no Forms 6i or Oracle available).

-- TRIGGER: WHEN-NEW-FORM-INSTANCE  (form level)
BEGIN
  PM_ROLE.need('policies');
  PM_ROLE.protect_block('INSPECTIONS', 'policies.write');
  PM_ROLE.enable_item('CONTROL.PB_SCHEDULE', 'policies.write');
  -- The three values are the CHECK constraint on PM_INSPECTIONS.result; there is no lookup table.
  PM_LOV.refresh_group('RG_RESULT',
    'SELECT ''Pass'' LABEL, ''PASS'' VALUE FROM DUAL UNION ALL ' ||
    'SELECT ''Fail'', ''FAIL'' FROM DUAL UNION ALL ' ||
    'SELECT ''Follow-up'', ''FOLLOWUP'' FROM DUAL');
  PM_LOV.fill_list('INSPECTIONS.RESULT', 'RG_RESULT');
  PM_NAV.goto_block('INSPECTIONS');
  :INSPECTIONS.PROPERTY_ID := TO_NUMBER(PM_NAV.take_global('PM_PROPERTY_ID'));
  IF :INSPECTIONS.PROPERTY_ID IS NOT NULL THEN
    EXECUTE_QUERY;
  END IF;
END;

-- TRIGGER: ON-ERROR  (form level)
BEGIN
  IF ERROR_CODE = 40350 THEN
    PM_MSG.status('No inspections match the query.');
  ELSE
    PM_ERR.handle_on_error;
  END IF;
END;

-- TRIGGER: KEY-EXIT  (form level)
BEGIN
  PM_NAV.exit_with_check;
END;

-- TRIGGER: PRE-FORM  (form level)
BEGIN
  IF PM_NAV.get_global('PM_ROLE') IS NULL THEN
    PM_ROLE.load_session;
  END IF;
END;

-- TRIGGER: KEY-COMMIT  (form level)
BEGIN
  PM_ROLE.need('policies.write');
  COMMIT_FORM;
  IF FORM_SUCCESS THEN
    PM_MSG.status('Inspection changes saved.');
  END IF;
END;

-- TRIGGER: KEY-DELREC  (form level)
BEGIN
  PM_MSG.warn('Inspections are part of the audit trail and cannot be deleted.');
  RAISE FORM_TRIGGER_FAILURE;
END;

-- TRIGGER: KEY-ENTQRY  (form level)
BEGIN
  PM_NAV.query_block('INSPECTIONS');
END;

-- TRIGGER: POST-FORM  (form level)
BEGIN
  PM_MSG.clear_status;
END;

-- TRIGGER: PRE-QUERY  (block INSPECTIONS)
BEGIN
  :INSPECTIONS.RESULT := PM_FMT.trim_upper(:INSPECTIONS.RESULT);
END;

-- TRIGGER: POST-QUERY  (block INSPECTIONS)
BEGIN
  :CONTROL.DATE_TEXT := PM_FMT.date_text(:INSPECTIONS.INSP_DATE);
  IF :INSPECTIONS.INSP_DATE > TRUNC(SYSDATE) THEN
    :CONTROL.WHEN_TEXT := 'Scheduled';
  ELSE
    :CONTROL.WHEN_TEXT := 'Completed';
  END IF;
  IF :INSPECTIONS.RESULT = 'FAIL' THEN
    SET_ITEM_INSTANCE_PROPERTY('INSPECTIONS.RESULT', CURRENT_RECORD, VISUAL_ATTRIBUTE, 'VA_OVERDUE');
  END IF;
END;

-- TRIGGER: WHEN-NEW-RECORD-INSTANCE  (block INSPECTIONS)
BEGIN
  IF :INSPECTIONS.INSPECTION_ID IS NULL THEN
    PM_ROLE.enable_item('CONTROL.PB_SCHEDULE', 'policies.write');
  ELSE
    SET_ITEM_PROPERTY('CONTROL.PB_SCHEDULE', ENABLED, PROPERTY_FALSE);
  END IF;
END;

-- TRIGGER: WHEN-CREATE-RECORD  (block INSPECTIONS)
BEGIN
  :INSPECTIONS.INSP_DATE := TRUNC(SYSDATE) + 7;
  :INSPECTIONS.RESULT := 'FOLLOWUP';
  :INSPECTIONS.INSPECTOR_ID := TO_NUMBER(PM_NAV.get_global('PM_USER_ID'));
END;

-- TRIGGER: PRE-INSERT  (block INSPECTIONS)
-- Rows are created via pm_inspections_pkg.schedule (ON-INSERT below), not plain INSERT.
BEGIN
  PM_ROLE.need('policies.write');
  IF :INSPECTIONS.PROPERTY_ID IS NULL THEN
    PM_MSG.raise_form_failure_msg('Property is required.');
  END IF;
END;

-- TRIGGER: ON-INSERT  (block INSPECTIONS)
BEGIN
  pm_inspections_pkg.schedule(:INSPECTIONS.PROPERTY_ID, :INSPECTIONS.INSPECTOR_ID,
                          :INSPECTIONS.INSP_DATE, :INSPECTIONS.INSPECTION_ID);
END;

-- TRIGGER: ON-UPDATE  (block INSPECTIONS)
-- No plain UPDATE reaches the table: a changed result goes to record_result, otherwise a changed
-- date or inspector goes to reschedule. Both enforce their rules in the database.
DECLARE
  v_score NUMBER;
BEGIN
  IF :INSPECTIONS.RESULT IN ('PASS', 'FAIL') THEN
    pm_inspections_pkg.record_result(:INSPECTIONS.INSPECTION_ID, :INSPECTIONS.RESULT,
                                     :INSPECTIONS.NOTES, v_score);
  ELSE
    pm_inspections_pkg.reschedule(:INSPECTIONS.INSPECTION_ID, :INSPECTIONS.INSP_DATE,
                                  :INSPECTIONS.INSPECTOR_ID);
  END IF;
END;

-- TRIGGER: ON-DELETE  (block INSPECTIONS)
BEGIN
  PM_MSG.warn('Inspections are part of the audit trail and cannot be deleted.');
  RAISE FORM_TRIGGER_FAILURE;
END;

-- TRIGGER: WHEN-VALIDATE-ITEM  (item INSPECTIONS.INSP_DATE)
BEGIN
  IF :INSPECTIONS.INSP_DATE IS NULL THEN
    PM_MSG.raise_form_failure_msg('Inspection date is required.');
  ELSIF :INSPECTIONS.INSP_DATE > ADD_MONTHS(TRUNC(SYSDATE), 6) THEN
    PM_MSG.raise_form_failure_msg('Inspections cannot be scheduled more than six months ahead.');
  END IF;
END;

-- TRIGGER: WHEN-VALIDATE-ITEM  (item INSPECTIONS.NOTES)
BEGIN
  PM_FMT.normalise_item('INSPECTIONS.NOTES');
  IF :INSPECTIONS.RESULT = 'FAIL' AND PM_FMT.is_blank(:INSPECTIONS.NOTES) THEN
    PM_MSG.raise_form_failure_msg('Notes are required when the result is FAIL.');
  END IF;
END;

-- TRIGGER: WHEN-LIST-CHANGED  (item INSPECTIONS.RESULT)
BEGIN
  IF :INSPECTIONS.RESULT = 'FAIL' THEN
    PM_MSG.status('Enter notes describing the failed items.');
    GO_ITEM('INSPECTIONS.NOTES');
  END IF;
END;

-- TRIGGER: KEY-LISTVAL  (item INSPECTIONS.PROPERTY_ID)
BEGIN
  PM_LOV.attach('LOV_PROPERTY', 'RG_PROPERTY',
    'SELECT address || '', '' || city LABEL, property_id VALUE FROM pm_properties ORDER BY 1');
  IF PM_LOV.pick('LOV_PROPERTY') THEN
    NULL;
  END IF;
END;

-- TRIGGER: KEY-LISTVAL  (item INSPECTIONS.INSPECTOR_ID)
BEGIN
  PM_LOV.attach('LOV_INSPECTOR', 'RG_INSPECTOR',
    'SELECT full_name LABEL, user_id VALUE FROM pm_users_v WHERE active_flag = ''Y'' ORDER BY 1');
  IF PM_LOV.pick('LOV_INSPECTOR') THEN
    NULL;
  END IF;
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_SCHEDULE)
DECLARE
  v_id NUMBER;
BEGIN
  PM_ROLE.need('policies.write');
  VALIDATE(FORM_SCOPE);
  IF NOT FORM_SUCCESS THEN
    RAISE FORM_TRIGGER_FAILURE;
  END IF;
  pm_inspections_pkg.schedule(:INSPECTIONS.PROPERTY_ID, :INSPECTIONS.INSPECTOR_ID,
                          :INSPECTIONS.INSP_DATE, v_id);
  PM_NAV.commit_server_work;
  :INSPECTIONS.INSPECTION_ID := v_id;
  PM_MSG.info('Inspection ' || TO_CHAR(v_id) || ' scheduled for '
              || PM_FMT.date_text(:INSPECTIONS.INSP_DATE) || '.');
  PM_NAV.query_all('INSPECTIONS');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_QUERY)
BEGIN
  PM_NAV.query_all('INSPECTIONS');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_CLOSE)
BEGIN
  PM_NAV.exit_with_check;
END;

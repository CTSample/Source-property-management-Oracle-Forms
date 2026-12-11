-- PM_AUDIT_triggers.sql  -- trigger text for form PM_AUDIT (read-only audit viewer)
-- CHECKED AGAINST plsql/pm_audit.pks (by reading, not by compiling):
--   search(p_from, p_to, p_username, p_entity, p_action) RETURN t_cursor
--   match_count(same arguments) RETURN NUMBER
--   history(p_entity, p_entity_id) RETURN t_cursor
--   cursor columns: audit_id, logged_at, username, action, entity, entity_id, detail
-- Forms client PL/SQL cannot read stored-package constants, so pm_audit.c_max_rows (500) and
-- c_max_days (92) are repeated here as literals; the server enforces them regardless.
-- Library PM_LIB attached. READABLE SOURCE ONLY: not compiled, not run in Forms 6i.

-------------------------------------------------------------------------------
-- PROGRAM UNITS
-------------------------------------------------------------------------------
-- PROGRAM UNIT: FUNCTION fill_log
-- Copies a cursor into the LOG block and returns the row count. Closes the cursor in all cases.
FUNCTION fill_log(c IN OUT pm_audit.t_cursor) RETURN NUMBER IS
  v_id     NUMBER;
  v_at     DATE;
  v_user   VARCHAR2(30);
  v_action VARCHAR2(30);
  v_entity VARCHAR2(30);
  v_eid    NUMBER;
  v_detail VARCHAR2(200);
  v_rows   NUMBER := 0;
BEGIN
  GO_BLOCK('LOG');
  CLEAR_BLOCK(NO_VALIDATE);
  LOOP
    FETCH c INTO v_id, v_at, v_user, v_action, v_entity, v_eid, v_detail;
    EXIT WHEN c%NOTFOUND;
    IF v_rows > 0 THEN
      NEXT_RECORD;
    END IF;
    :LOG.AUDIT_ID := v_id;
    :LOG.LOGGED_AT := v_at;
    :LOG.USERNAME := v_user;
    :LOG.ACTION := v_action;
    :LOG.ENTITY := v_entity;
    :LOG.ENTITY_ID := v_eid;
    :LOG.DETAIL := v_detail;
    IF v_action LIKE '%FAIL%' OR v_action LIKE '%LOCK%' OR v_action LIKE '%DECLINED' THEN
      SET_ITEM_INSTANCE_PROPERTY('LOG.ACTION', CURRENT_RECORD, VISUAL_ATTRIBUTE, 'VA_ALERT');
    END IF;
    SET_RECORD_PROPERTY(GET_BLOCK_PROPERTY('LOG', CURRENT_RECORD), 'LOG', STATUS, QUERY_STATUS);
    v_rows := v_rows + 1;
  END LOOP;
  CLOSE c;
  FIRST_RECORD;
  RETURN v_rows;
EXCEPTION
  WHEN OTHERS THEN
    IF c%ISOPEN THEN
      CLOSE c;
    END IF;
    RAISE;
END;

-- PROGRAM UNIT: PROCEDURE run_search
PROCEDURE run_search IS
  c       pm_audit.t_cursor;
  v_rows  NUMBER;
  v_total NUMBER;
BEGIN
  IF :FILTER.DATE_FROM IS NULL OR :FILTER.DATE_TO IS NULL THEN
    PM_MSG.warn('Enter both dates.');
    RAISE FORM_TRIGGER_FAILURE;
  END IF;
  SET_APPLICATION_PROPERTY(CURSOR_STYLE, 'BUSY');
  c := pm_audit.search(:FILTER.DATE_FROM, :FILTER.DATE_TO, :FILTER.USERNAME,
                       :FILTER.ENTITY, :FILTER.ACTION);
  v_rows := fill_log(c);
  IF v_rows >= 500 THEN
    v_total := pm_audit.match_count(:FILTER.DATE_FROM, :FILTER.DATE_TO, :FILTER.USERNAME,
                                    :FILTER.ENTITY, :FILTER.ACTION);
    :CONTROL.ROW_COUNT := TO_CHAR(v_rows) || ' of ' || TO_CHAR(v_total)
                          || ' rows shown - narrow the filters.';
  ELSE
    :CONTROL.ROW_COUNT := TO_CHAR(v_rows) || ' row(s).';
  END IF;
  SET_ITEM_PROPERTY('CONTROL.PB_BACK', VISIBLE, PROPERTY_FALSE);
  SET_ITEM_PROPERTY('CONTROL.PB_HISTORY', ENABLED, PROPERTY_TRUE);
  SET_APPLICATION_PROPERTY(CURSOR_STYLE, 'DEFAULT');
EXCEPTION
  WHEN OTHERS THEN
    SET_APPLICATION_PROPERTY(CURSOR_STYLE, 'DEFAULT');
    RAISE;
END;

-------------------------------------------------------------------------------
-- FORM LEVEL
-------------------------------------------------------------------------------
-- TRIGGER: PRE-FORM  (form level)
BEGIN
  IF PM_NAV.get_global('PM_ROLE') IS NULL THEN
    PM_ROLE.load_session;
  END IF;
END;

-- TRIGGER: WHEN-NEW-FORM-INSTANCE  (form level)
BEGIN
  PM_ROLE.need('audit');
  SET_WINDOW_PROPERTY(FORMS_MDI_WINDOW, WINDOW_STATE, MAXIMIZE);
  SET_BLOCK_PROPERTY('LOG', INSERT_ALLOWED, PROPERTY_FALSE);
  SET_BLOCK_PROPERTY('LOG', UPDATE_ALLOWED, PROPERTY_FALSE);
  SET_BLOCK_PROPERTY('LOG', DELETE_ALLOWED, PROPERTY_FALSE);
  PM_LOV.attach('LOV_USER', 'RG_USER',
    'SELECT username, full_name FROM pm_users_v ORDER BY username');
  :FILTER.DATE_FROM := TRUNC(SYSDATE) - 7;
  :FILTER.DATE_TO := TRUNC(SYSDATE);
  SET_ITEM_PROPERTY('CONTROL.PB_BACK', VISIBLE, PROPERTY_FALSE);
  run_search;
END;

-- TRIGGER: ON-ERROR  (form level)
BEGIN
  IF ERROR_CODE IN (40100, 40352) THEN
    PM_MSG.status('No more rows.');
  ELSE
    PM_ERR.handle_on_error;
  END IF;
END;

-- TRIGGER: KEY-EXIT  (form level)
BEGIN
  EXIT_FORM(NO_VALIDATE);
END;

-- TRIGGER: KEY-EXEQRY  (form level)
BEGIN
  run_search;
END;

-- TRIGGER: KEY-COMMIT  (form level)
BEGIN
  PM_MSG.status('The audit trail is read only.');
END;

-- TRIGGER: KEY-CREREC  (form level)
BEGIN
  PM_MSG.status('The audit trail is read only.');
END;

-- TRIGGER: KEY-DELREC  (form level)
BEGIN
  PM_MSG.status('The audit trail is read only.');
END;

-------------------------------------------------------------------------------
-- BLOCK FILTER
-------------------------------------------------------------------------------
-- TRIGGER: WHEN-VALIDATE-ITEM  (item FILTER.DATE_TO)
BEGIN
  IF :FILTER.DATE_FROM IS NOT NULL AND :FILTER.DATE_TO < :FILTER.DATE_FROM THEN
    PM_MSG.raise_form_failure_msg('To date is before From date.');
  END IF;
  IF :FILTER.DATE_FROM IS NOT NULL AND :FILTER.DATE_TO - :FILTER.DATE_FROM > 92 THEN
    PM_MSG.raise_form_failure_msg('The date range is limited to 92 days.');
  END IF;
END;

-- TRIGGER: WHEN-VALIDATE-ITEM  (item FILTER.USERNAME)
BEGIN
  :FILTER.USERNAME := PM_FMT.trim_upper(:FILTER.USERNAME);
END;

-- TRIGGER: WHEN-VALIDATE-ITEM  (item FILTER.ACTION)
BEGIN
  :FILTER.ACTION := REPLACE(PM_FMT.trim_upper(:FILTER.ACTION), '%', NULL);
END;

-- TRIGGER: KEY-LISTVAL  (item FILTER.USERNAME)
BEGIN
  IF PM_LOV.pick('LOV_USER') THEN
    NULL;
  END IF;
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item FILTER.PB_SEARCH)
BEGIN
  run_search;
END;

-------------------------------------------------------------------------------
-- BUTTONS (block CONTROL)
-------------------------------------------------------------------------------
-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_HISTORY)
DECLARE
  c      pm_audit.t_cursor;
  v_ent  VARCHAR2(30) := :LOG.ENTITY;
  v_id   NUMBER       := :LOG.ENTITY_ID;
  v_rows NUMBER;
BEGIN
  IF v_ent IS NULL OR v_id IS NULL THEN
    PM_MSG.warn('Select a row that refers to a record.');
    RAISE FORM_TRIGGER_FAILURE;
  END IF;
  c := pm_audit.history(v_ent, v_id);
  v_rows := fill_log(c);
  :CONTROL.ROW_COUNT := 'History of ' || v_ent || ' ' || TO_CHAR(v_id) || ': '
                        || TO_CHAR(v_rows) || ' row(s), oldest first.';
  SET_ITEM_PROPERTY('CONTROL.PB_BACK', VISIBLE, PROPERTY_TRUE);
  SET_ITEM_PROPERTY('CONTROL.PB_BACK', ENABLED, PROPERTY_TRUE);
  SET_ITEM_PROPERTY('CONTROL.PB_HISTORY', ENABLED, PROPERTY_FALSE);
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_BACK)
BEGIN
  run_search;
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_CLOSE)
BEGIN
  EXIT_FORM(NO_VALIDATE);
END;

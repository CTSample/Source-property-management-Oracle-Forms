-- PM_LIB.pll.sql  -- PL/SQL library source for Oracle Forms 6i (attach to every PM_* form).
-- READABLE SOURCE ONLY. Not a binary .pll, not compiled, not verified against a Forms runtime.
-- Each PACKAGE below is one program unit of the library PM_LIB.
-- Requirements: alerts AL_INFO, AL_WARN, AL_ERROR (1 button) and AL_CONFIRM (2 buttons: Yes/No)
-- exist in the calling form (or in the attached object library); parameter/global names are PM-prefixed.
-- Server side: pm_security (plsql/pm_security.pks) is the single source of truth for permissions.
-- Server calls: pm_validation.valid_email/valid_postal_code/valid_phone are defined in plsql/pm_validation.pks.

--------------------------------------------------------------------------------
-- PM_MSG : message and alert helpers
--------------------------------------------------------------------------------
PACKAGE PM_MSG IS
  c_yes CONSTANT NUMBER := ALERT_BUTTON1;
  c_no  CONSTANT NUMBER := ALERT_BUTTON2;
  PROCEDURE status(p_text IN VARCHAR2);
  PROCEDURE info(p_text IN VARCHAR2);
  PROCEDURE warn(p_text IN VARCHAR2);
  PROCEDURE error(p_text IN VARCHAR2);
  FUNCTION  confirm(p_text IN VARCHAR2) RETURN BOOLEAN;
  PROCEDURE clear_status;
  PROCEDURE raise_form_failure_msg(p_text IN VARCHAR2);
END PM_MSG;

PACKAGE BODY PM_MSG IS

  PROCEDURE show_one(p_alert IN VARCHAR2, p_text IN VARCHAR2, p_result OUT NUMBER) IS
    v_id ALERT;
  BEGIN
    v_id := FIND_ALERT(p_alert);
    IF ID_NULL(v_id) THEN
      -- Alert missing from the form: fall back to the status line so the text is not lost.
      MESSAGE(SUBSTR(p_text, 1, 200));
      p_result := ALERT_BUTTON1;
      RETURN;
    END IF;
    SET_ALERT_PROPERTY(v_id, ALERT_MESSAGE_TEXT, SUBSTR(p_text, 1, 200));
    p_result := SHOW_ALERT(v_id);
  END show_one;

  PROCEDURE status(p_text IN VARCHAR2) IS
  BEGIN
    MESSAGE(SUBSTR(p_text, 1, 200), NO_ACKNOWLEDGE);
    SYNCHRONIZE;
  END status;

  PROCEDURE info(p_text IN VARCHAR2) IS
    v_btn NUMBER;
  BEGIN
    show_one('AL_INFO', p_text, v_btn);
  END info;

  PROCEDURE warn(p_text IN VARCHAR2) IS
    v_btn NUMBER;
  BEGIN
    show_one('AL_WARN', p_text, v_btn);
  END warn;

  PROCEDURE error(p_text IN VARCHAR2) IS
    v_btn NUMBER;
  BEGIN
    show_one('AL_ERROR', p_text, v_btn);
  END error;

  FUNCTION confirm(p_text IN VARCHAR2) RETURN BOOLEAN IS
    v_btn NUMBER;
  BEGIN
    show_one('AL_CONFIRM', p_text, v_btn);
    RETURN (v_btn = ALERT_BUTTON1);
  END confirm;

  PROCEDURE clear_status IS
  BEGIN
    MESSAGE(' ', NO_ACKNOWLEDGE);
    SYNCHRONIZE;
  END clear_status;

  -- Shows an error alert and aborts the current trigger (used from validation code).
  PROCEDURE raise_form_failure_msg(p_text IN VARCHAR2) IS
  BEGIN
    error(p_text);
    RAISE FORM_TRIGGER_FAILURE;
  END raise_form_failure_msg;

END PM_MSG;

--------------------------------------------------------------------------------
-- PM_FMT : date and money formatting, null-safe text helpers
--------------------------------------------------------------------------------
PACKAGE PM_FMT IS
  c_date_fmt  CONSTANT VARCHAR2(20) := 'DD-MON-YYYY';
  c_money_fmt CONSTANT VARCHAR2(30) := 'FM999G999G990D00';
  FUNCTION date_text(p_date IN DATE) RETURN VARCHAR2;
  FUNCTION money_text(p_amount IN NUMBER) RETURN VARCHAR2;
  FUNCTION to_date_safe(p_text IN VARCHAR2) RETURN DATE;
  FUNCTION to_number_safe(p_text IN VARCHAR2) RETURN NUMBER;
  FUNCTION trim_upper(p_text IN VARCHAR2) RETURN VARCHAR2;
  FUNCTION is_blank(p_text IN VARCHAR2) RETURN BOOLEAN;
  FUNCTION pad_left(p_text IN VARCHAR2, p_len IN NUMBER, p_ch IN VARCHAR2 DEFAULT ' ') RETURN VARCHAR2;
  PROCEDURE normalise_item(p_item IN VARCHAR2);
END PM_FMT;

PACKAGE BODY PM_FMT IS

  FUNCTION date_text(p_date IN DATE) RETURN VARCHAR2 IS
  BEGIN
    IF p_date IS NULL THEN
      RETURN NULL;
    END IF;
    RETURN TO_CHAR(p_date, c_date_fmt);
  END date_text;

  FUNCTION money_text(p_amount IN NUMBER) RETURN VARCHAR2 IS
  BEGIN
    IF p_amount IS NULL THEN
      RETURN NULL;
    END IF;
    RETURN TO_CHAR(p_amount, c_money_fmt);
  END money_text;

  FUNCTION to_date_safe(p_text IN VARCHAR2) RETURN DATE IS
  BEGIN
    RETURN TO_DATE(p_text, c_date_fmt);
  EXCEPTION
    WHEN OTHERS THEN
      RETURN NULL;
  END to_date_safe;

  FUNCTION to_number_safe(p_text IN VARCHAR2) RETURN NUMBER IS
  BEGIN
    RETURN TO_NUMBER(REPLACE(p_text, ',', ''));
  EXCEPTION
    WHEN OTHERS THEN
      RETURN NULL;
  END to_number_safe;

  FUNCTION trim_upper(p_text IN VARCHAR2) RETURN VARCHAR2 IS
  BEGIN
    RETURN UPPER(LTRIM(RTRIM(p_text)));
  END trim_upper;

  FUNCTION is_blank(p_text IN VARCHAR2) RETURN BOOLEAN IS
  BEGIN
    RETURN (p_text IS NULL OR LTRIM(RTRIM(p_text)) IS NULL);
  END is_blank;

  FUNCTION pad_left(p_text IN VARCHAR2, p_len IN NUMBER, p_ch IN VARCHAR2 DEFAULT ' ') RETURN VARCHAR2 IS
  BEGIN
    RETURN LPAD(NVL(p_text, ' '), p_len, p_ch);
  END pad_left;

  -- Trims an item value in place; p_item is "BLOCK.ITEM". Uses NAME_IN / COPY.
  PROCEDURE normalise_item(p_item IN VARCHAR2) IS
    v_val VARCHAR2(2000);
  BEGIN
    v_val := NAME_IN(p_item);
    IF v_val IS NOT NULL THEN
      COPY(LTRIM(RTRIM(v_val)), p_item);
    END IF;
  END normalise_item;

END PM_FMT;

--------------------------------------------------------------------------------
-- PM_ROLE : role checks. All decisions come from pm_security on the server.
--------------------------------------------------------------------------------
PACKAGE PM_ROLE IS
  FUNCTION can(p_perm IN VARCHAR2) RETURN BOOLEAN;
  FUNCTION role_code RETURN VARCHAR2;
  PROCEDURE load_session;
  PROCEDURE need(p_perm IN VARCHAR2);
  PROCEDURE enable_item(p_item IN VARCHAR2, p_perm IN VARCHAR2);
  PROCEDURE protect_block(p_block IN VARCHAR2, p_perm IN VARCHAR2);
END PM_ROLE;

PACKAGE BODY PM_ROLE IS

  -- Cached per session in GLOBAL variables to avoid a round trip for each menu item.
  FUNCTION cache_key(p_perm IN VARCHAR2) RETURN VARCHAR2 IS
  BEGIN
    RETURN 'GLOBAL.PM_PERM_' || UPPER(REPLACE(p_perm, '.', '_'));
  END cache_key;

  FUNCTION can(p_perm IN VARCHAR2) RETURN BOOLEAN IS
    v_key VARCHAR2(60);
    v_val VARCHAR2(1);
  BEGIN
    v_key := cache_key(p_perm);
    DEFAULT_VALUE(NULL, v_key);        -- an unset global would raise FRM-40815 in NAME_IN
    IF NAME_IN(v_key) IS NULL THEN
      IF pm_security.has_perm(p_perm) = 1 THEN
        COPY('Y', v_key);
      ELSE
        COPY('N', v_key);
      END IF;
    END IF;
    v_val := NAME_IN(v_key);
    RETURN (v_val = 'Y');
  EXCEPTION
    WHEN OTHERS THEN
      -- Fail closed: any server error means no permission.
      RETURN FALSE;
  END can;

  FUNCTION role_code RETURN VARCHAR2 IS
  BEGIN
    DEFAULT_VALUE(NULL, 'GLOBAL.PM_ROLE');
    IF NAME_IN('GLOBAL.PM_ROLE') IS NULL THEN
      COPY(pm_security.current_role, 'GLOBAL.PM_ROLE');
    END IF;
    RETURN NAME_IN('GLOBAL.PM_ROLE');
  END role_code;

  -- Called once from PM_MAIN after login; clears stale cache entries first.
  PROCEDURE load_session IS
  BEGIN
    ERASE('GLOBAL.PM_ROLE');
    COPY(pm_security.current_role, 'GLOBAL.PM_ROLE');
    COPY(TO_CHAR(pm_security.current_user_id), 'GLOBAL.PM_USER_ID');
  END load_session;

  PROCEDURE need(p_perm IN VARCHAR2) IS
  BEGIN
    IF NOT can(p_perm) THEN
      PM_MSG.error('Your role does not allow this action.');
      RAISE FORM_TRIGGER_FAILURE;
    END IF;
  END need;

  PROCEDURE enable_item(p_item IN VARCHAR2, p_perm IN VARCHAR2) IS
  BEGIN
    IF can(p_perm) THEN
      SET_ITEM_PROPERTY(p_item, ENABLED, PROPERTY_TRUE);
    ELSE
      SET_ITEM_PROPERTY(p_item, ENABLED, PROPERTY_FALSE);
    END IF;
  END enable_item;

  -- Makes a whole block query-only when the write permission is missing.
  PROCEDURE protect_block(p_block IN VARCHAR2, p_perm IN VARCHAR2) IS
  BEGIN
    IF can(p_perm) THEN
      SET_BLOCK_PROPERTY(p_block, INSERT_ALLOWED, PROPERTY_TRUE);
      SET_BLOCK_PROPERTY(p_block, UPDATE_ALLOWED, PROPERTY_TRUE);
      SET_BLOCK_PROPERTY(p_block, DELETE_ALLOWED, PROPERTY_TRUE);
    ELSE
      SET_BLOCK_PROPERTY(p_block, INSERT_ALLOWED, PROPERTY_FALSE);
      SET_BLOCK_PROPERTY(p_block, UPDATE_ALLOWED, PROPERTY_FALSE);
      SET_BLOCK_PROPERTY(p_block, DELETE_ALLOWED, PROPERTY_FALSE);
    END IF;
  END protect_block;

END PM_ROLE;

--------------------------------------------------------------------------------
-- PM_ERR : mapping of server errors ORA-20001..20004 to user messages
--------------------------------------------------------------------------------
PACKAGE PM_ERR IS
  c_validation CONSTANT NUMBER := 20001;
  c_forbidden  CONSTANT NUMBER := 20002;
  c_conflict   CONSTANT NUMBER := 20003;
  c_not_found  CONSTANT NUMBER := 20004;
  FUNCTION app_code(p_dbms_code IN NUMBER) RETURN NUMBER;
  FUNCTION server_text(p_dbms_text IN VARCHAR2) RETURN VARCHAR2;
  FUNCTION title_for(p_code IN NUMBER) RETURN VARCHAR2;
  FUNCTION map_error RETURN VARCHAR2;
  PROCEDURE handle_on_error;
END PM_ERR;

PACKAGE BODY PM_ERR IS

  -- DBMS_ERROR_CODE returns negative numbers (for example -20001).
  FUNCTION app_code(p_dbms_code IN NUMBER) RETURN NUMBER IS
  BEGIN
    IF p_dbms_code IN (-20001, -20002, -20003, -20004) THEN
      RETURN ABS(p_dbms_code);
    END IF;
    RETURN NULL;
  END app_code;

  -- Strips "ORA-20001: " and any following ORA-06512 stack lines from DBMS_ERROR_TEXT.
  FUNCTION server_text(p_dbms_text IN VARCHAR2) RETURN VARCHAR2 IS
    v_txt VARCHAR2(2000) := p_dbms_text;
    v_pos NUMBER;
  BEGIN
    IF v_txt IS NULL THEN
      RETURN NULL;
    END IF;
    v_pos := INSTR(v_txt, 'ORA-2000');
    IF v_pos > 0 THEN
      v_txt := SUBSTR(v_txt, v_pos + 11);
    END IF;
    v_pos := INSTR(v_txt, 'ORA-06512');
    IF v_pos > 0 THEN
      v_txt := SUBSTR(v_txt, 1, v_pos - 1);
    END IF;
    v_pos := INSTR(v_txt, CHR(10));
    IF v_pos > 0 THEN
      v_txt := SUBSTR(v_txt, 1, v_pos - 1);
    END IF;
    RETURN LTRIM(RTRIM(v_txt));
  END server_text;

  FUNCTION title_for(p_code IN NUMBER) RETURN VARCHAR2 IS
  BEGIN
    IF p_code = c_validation THEN
      RETURN 'Please correct the data';
    ELSIF p_code = c_forbidden THEN
      RETURN 'Not permitted';
    ELSIF p_code = c_conflict THEN
      RETURN 'Conflict with current data';
    ELSIF p_code = c_not_found THEN
      RETURN 'Record not found';
    END IF;
    RETURN 'Unexpected error';
  END title_for;

  -- Returns the final text to display for the error that is currently being handled.
  FUNCTION map_error RETURN VARCHAR2 IS
    v_app NUMBER;
    v_txt VARCHAR2(2000);
  BEGIN
    v_app := app_code(DBMS_ERROR_CODE);
    IF v_app IS NOT NULL THEN
      v_txt := server_text(DBMS_ERROR_TEXT);
      RETURN title_for(v_app) || ': ' || NVL(v_txt, 'No detail was returned.');
    END IF;
    IF ERROR_TYPE = 'FRM' THEN
      RETURN ERROR_TYPE || '-' || TO_CHAR(ERROR_CODE) || ': ' || ERROR_TEXT;
    END IF;
    IF DBMS_ERROR_CODE IS NOT NULL THEN
      RETURN 'Database error ' || TO_CHAR(DBMS_ERROR_CODE) || '. Contact support if it persists.';
    END IF;
    RETURN 'Unexpected error. Contact support if it persists.';
  END map_error;

  -- Entry point for form-level ON-ERROR triggers.
  PROCEDURE handle_on_error IS
    v_msg VARCHAR2(400);
  BEGIN
    v_msg := map_error;
    IF app_code(DBMS_ERROR_CODE) = c_forbidden THEN
      PM_MSG.warn(v_msg);
    ELSE
      PM_MSG.error(v_msg);
    END IF;
  END handle_on_error;

END PM_ERR;

--------------------------------------------------------------------------------
-- PM_LOV : record group and LOV helpers
--------------------------------------------------------------------------------
PACKAGE PM_LOV IS
  FUNCTION ensure_group(p_group IN VARCHAR2, p_query IN VARCHAR2) RETURN RecordGroup;
  PROCEDURE refresh_group(p_group IN VARCHAR2, p_query IN VARCHAR2);
  PROCEDURE attach(p_lov IN VARCHAR2, p_group IN VARCHAR2, p_query IN VARCHAR2);
  FUNCTION pick(p_lov IN VARCHAR2) RETURN BOOLEAN;
  FUNCTION group_rows(p_group IN VARCHAR2) RETURN NUMBER;
  PROCEDURE fill_list(p_item IN VARCHAR2, p_group IN VARCHAR2);
END PM_LOV;

PACKAGE BODY PM_LOV IS

  FUNCTION ensure_group(p_group IN VARCHAR2, p_query IN VARCHAR2) RETURN RecordGroup IS
    v_grp RecordGroup;
  BEGIN
    v_grp := FIND_GROUP(p_group);
    IF ID_NULL(v_grp) THEN
      v_grp := CREATE_GROUP_FROM_QUERY(p_group, p_query);
    END IF;
    RETURN v_grp;
  END ensure_group;

  PROCEDURE refresh_group(p_group IN VARCHAR2, p_query IN VARCHAR2) IS
    v_grp RecordGroup;
    v_err NUMBER;
  BEGIN
    v_grp := ensure_group(p_group, p_query);
    v_err := POPULATE_GROUP(v_grp);
    IF v_err <> 0 THEN
      PM_MSG.error('The list of values could not be loaded (code ' || TO_CHAR(v_err) || ').');
      RAISE FORM_TRIGGER_FAILURE;
    END IF;
  END refresh_group;

  PROCEDURE attach(p_lov IN VARCHAR2, p_group IN VARCHAR2, p_query IN VARCHAR2) IS
    v_lov LOV;
  BEGIN
    v_lov := FIND_LOV(p_lov);
    IF ID_NULL(v_lov) THEN
      PM_MSG.error('LOV ' || p_lov || ' is not defined in this form.');
      RAISE FORM_TRIGGER_FAILURE;
    END IF;
    refresh_group(p_group, p_query);
    SET_LOV_PROPERTY(v_lov, GROUP_NAME, p_group);
  END attach;

  -- Shows the LOV; returns TRUE when the user picked a row.
  FUNCTION pick(p_lov IN VARCHAR2) RETURN BOOLEAN IS
  BEGIN
    RETURN SHOW_LOV(p_lov);
  END pick;

  FUNCTION group_rows(p_group IN VARCHAR2) RETURN NUMBER IS
    v_grp RecordGroup;
  BEGIN
    v_grp := FIND_GROUP(p_group);
    IF ID_NULL(v_grp) THEN
      RETURN 0;
    END IF;
    RETURN GET_GROUP_ROW_COUNT(v_grp);
  END group_rows;

  -- Fills a list item (poplist / T-list) from a two-column record group: label, value.
  PROCEDURE fill_list(p_item IN VARCHAR2, p_group IN VARCHAR2) IS
    v_cnt NUMBER;
  BEGIN
    v_cnt := group_rows(p_group);
    CLEAR_LIST(p_item);
    FOR i IN 1 .. v_cnt LOOP
      ADD_LIST_ELEMENT(p_item, i,
                       GET_GROUP_CHAR_CELL(p_group || '.LABEL', i),
                       GET_GROUP_CHAR_CELL(p_group || '.VALUE', i));
    END LOOP;
  END fill_list;

END PM_LOV;

--------------------------------------------------------------------------------
-- PM_NAV : navigation wrappers around GO_BLOCK, EXECUTE_QUERY and friends
--------------------------------------------------------------------------------
PACKAGE PM_NAV IS
  PROCEDURE goto_block(p_block IN VARCHAR2);
  PROCEDURE query_block(p_block IN VARCHAR2);
  PROCEDURE query_all(p_block IN VARCHAR2);
  PROCEDURE new_record(p_block IN VARCHAR2);
  PROCEDURE save_changes;
  FUNCTION  has_changes RETURN BOOLEAN;
  PROCEDURE discard_and_clear(p_block IN VARCHAR2);
  PROCEDURE call_form_checked(p_form IN VARCHAR2, p_perm IN VARCHAR2);
  PROCEDURE open_form_checked(p_form IN VARCHAR2, p_perm IN VARCHAR2);
  PROCEDURE exit_with_check;
  PROCEDURE commit_server_work;
  -- Reads a hand-off global set by the caller, erases it, and returns the value (NULL if unset).
  FUNCTION  take_global(p_name IN VARCHAR2) RETURN VARCHAR2;
  -- Reads a global without erasing it; NULL when it was never set.
  FUNCTION  get_global(p_name IN VARCHAR2) RETURN VARCHAR2;
END PM_NAV;

PACKAGE BODY PM_NAV IS

  PROCEDURE goto_block(p_block IN VARCHAR2) IS
  BEGIN
    IF GET_BLOCK_PROPERTY(p_block, STATUS) IS NULL THEN
      PM_MSG.error('Block ' || p_block || ' is not available.');
      RAISE FORM_TRIGGER_FAILURE;
    END IF;
    GO_BLOCK(p_block);
    IF NOT FORM_SUCCESS THEN
      RAISE FORM_TRIGGER_FAILURE;
    END IF;
  END goto_block;

  PROCEDURE query_block(p_block IN VARCHAR2) IS
  BEGIN
    goto_block(p_block);
    IF has_changes THEN
      IF NOT PM_MSG.confirm('Discard unsaved changes and run the query?') THEN
        RETURN;
      END IF;
      CLEAR_BLOCK(NO_VALIDATE);
    END IF;
    ENTER_QUERY;
  END query_block;

  PROCEDURE query_all(p_block IN VARCHAR2) IS
  BEGIN
    goto_block(p_block);
    CLEAR_BLOCK(NO_VALIDATE);
    EXECUTE_QUERY;
    IF GET_BLOCK_PROPERTY(p_block, QUERY_HITS) = 0 THEN
      PM_MSG.status('No records found.');
    ELSE
      PM_MSG.status(TO_CHAR(GET_BLOCK_PROPERTY(p_block, QUERY_HITS)) || ' record(s) found.');
    END IF;
  END query_all;

  PROCEDURE new_record(p_block IN VARCHAR2) IS
  BEGIN
    goto_block(p_block);
    IF GET_BLOCK_PROPERTY(p_block, INSERT_ALLOWED) = 'FALSE' THEN
      PM_MSG.warn('This block is read only for your role.');
      RETURN;
    END IF;
    CREATE_RECORD;
  END new_record;

  PROCEDURE save_changes IS
  BEGIN
    IF NOT has_changes THEN
      PM_MSG.status('There are no changes to save.');
      RETURN;
    END IF;
    COMMIT_FORM;
    IF NOT FORM_SUCCESS THEN
      RAISE FORM_TRIGGER_FAILURE;
    END IF;
    PM_MSG.status('Changes saved.');
  END save_changes;

  FUNCTION has_changes RETURN BOOLEAN IS
  BEGIN
    RETURN (:SYSTEM.FORM_STATUS = 'CHANGED');
  END has_changes;

  PROCEDURE discard_and_clear(p_block IN VARCHAR2) IS
  BEGIN
    goto_block(p_block);
    CLEAR_BLOCK(NO_VALIDATE);
  END discard_and_clear;

  PROCEDURE call_form_checked(p_form IN VARCHAR2, p_perm IN VARCHAR2) IS
  BEGIN
    PM_ROLE.need(p_perm);
    CALL_FORM(p_form, HIDE, DO_REPLACE);
  END call_form_checked;

  PROCEDURE open_form_checked(p_form IN VARCHAR2, p_perm IN VARCHAR2) IS
  BEGIN
    PM_ROLE.need(p_perm);
    OPEN_FORM(p_form, ACTIVATE, NO_SESSION);
  END open_form_checked;

  PROCEDURE exit_with_check IS
  BEGIN
    IF has_changes THEN
      IF NOT PM_MSG.confirm('You have unsaved changes. Exit anyway?') THEN
        RETURN;
      END IF;
    END IF;
    EXIT_FORM(NO_VALIDATE, NO_ROLLBACK);
  END exit_with_check;

  -- Commits work done by a stored procedure called from a button. COMMIT_FORM only posts block
  -- changes, and with no block changes it stops at FRM-40401, so server-side work would otherwise stay
  -- uncommitted until the session ends. FORMS_DDL runs the statement in the form's own session.
  PROCEDURE commit_server_work IS
  BEGIN
    IF has_changes THEN
      COMMIT_FORM;               -- posts and commits block changes together with the server work
    ELSE
      FORMS_DDL('COMMIT');
    END IF;
    IF NOT FORM_SUCCESS THEN
      PM_MSG.error('The change could not be committed. It has not been saved.');
      RAISE FORM_TRIGGER_FAILURE;
    END IF;
  END commit_server_work;

  FUNCTION take_global(p_name IN VARCHAR2) RETURN VARCHAR2 IS
    v_value VARCHAR2(255);
  BEGIN
    DEFAULT_VALUE(NULL, 'GLOBAL.' || p_name);   -- creates the global if it does not exist
    v_value := NAME_IN('GLOBAL.' || p_name);
    ERASE('GLOBAL.' || p_name);
    RETURN v_value;
  END take_global;

  FUNCTION get_global(p_name IN VARCHAR2) RETURN VARCHAR2 IS
  BEGIN
    DEFAULT_VALUE(NULL, 'GLOBAL.' || p_name);
    RETURN NAME_IN('GLOBAL.' || p_name);
  END get_global;

END PM_NAV;

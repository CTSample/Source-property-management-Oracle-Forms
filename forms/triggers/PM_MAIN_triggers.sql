-- PM_MAIN_triggers.sql  -- trigger and program-unit text for form PM_MAIN (dashboard, menu host)
-- CHECKED AGAINST plsql/*.pks (by reading, not by compiling):
--   pm_dashboard.tiles(p_open_claims OUT, p_active_policies OUT, p_my_tasks OUT, p_overdue OUT)
--   pm_dashboard.pending_referrals RETURN NUMBER
--   pm_dashboard.my_tasks RETURN pm_dashboard.t_cursor
--     columns task_id, title, due_date, overdue_flag, policy_id, claim_id
--   pm_dashboard.complete_task(p_task_id IN)
--   pm_dashboard.add_task(p_title IN, p_due_date IN, p_task_id OUT)
--   pm_inspections_pkg.schedule(p_property_id, p_inspector_id, p_date, p_inspection_id OUT)
--   pm_batch.run_nightly(p_retention_days IN NUMBER DEFAULT NULL, p_failed OUT NUMBER)
-- Forms 6i note: client-side PL/SQL may fetch from a REF CURSOR whose type is declared in a server
-- package (pm_dashboard.t_cursor). This is the usual 6i pattern; it is not verified here.
-- Library PM_LIB is attached. READABLE SOURCE ONLY: not compiled, not run in Forms 6i.

-------------------------------------------------------------------------------
-- PROGRAM UNITS (form level)
-------------------------------------------------------------------------------
-- PROGRAM UNIT: PROCEDURE refresh_tiles
PROCEDURE refresh_tiles IS
  v_claims   NUMBER;
  v_policies NUMBER;
  v_tasks    NUMBER;
  v_overdue  NUMBER;
  v_ref      NUMBER;
BEGIN
  pm_dashboard.tiles(v_claims, v_policies, v_tasks, v_overdue);

  :DASH.OPEN_CLAIMS := v_claims;
  IF v_claims IS NULL THEN
    :DASH.OPEN_CLAIMS_NA := 'n/a';
  ELSE
    :DASH.OPEN_CLAIMS_NA := NULL;
  END IF;

  :DASH.ACTIVE_POLICIES := v_policies;
  IF v_policies IS NULL THEN
    :DASH.ACTIVE_POLICIES_NA := 'n/a';
  ELSE
    :DASH.ACTIVE_POLICIES_NA := NULL;
  END IF;

  :DASH.MY_TASKS := v_tasks;
  :DASH.OVERDUE := v_overdue;
  IF NVL(v_overdue, 0) > 0 THEN
    SET_ITEM_PROPERTY('DASH.OVERDUE', VISUAL_ATTRIBUTE, 'VA_ALERT');
  ELSE
    SET_ITEM_PROPERTY('DASH.OVERDUE', VISUAL_ATTRIBUTE, 'VA_TILE');
  END IF;

  v_ref := pm_dashboard.pending_referrals;
  IF v_ref IS NULL THEN
    :DASH.PENDING_REFERRALS := NULL;
  ELSIF v_ref = 0 THEN
    :DASH.PENDING_REFERRALS := 'No referrals waiting.';
  ELSE
    :DASH.PENDING_REFERRALS := TO_CHAR(v_ref) || ' referral(s) waiting for a decision.';
  END IF;

  :DASH.LAST_REFRESH := 'Last refreshed ' || TO_CHAR(SYSDATE, 'DD-MON-YYYY HH24:MI');
END refresh_tiles;

-- PROGRAM UNIT: PROCEDURE load_tasks
PROCEDURE load_tasks IS
  c         pm_dashboard.t_cursor;
  v_id      NUMBER;
  v_title   VARCHAR2(100);
  v_due     DATE;
  v_late    VARCHAR2(1);
  v_policy  NUMBER;
  v_claim   NUMBER;
  v_rows    NUMBER := 0;
BEGIN
  GO_BLOCK('TASKS');
  CLEAR_BLOCK(NO_VALIDATE);
  c := pm_dashboard.my_tasks;
  LOOP
    FETCH c INTO v_id, v_title, v_due, v_late, v_policy, v_claim;
    EXIT WHEN c%NOTFOUND;
    IF v_rows > 0 THEN
      NEXT_RECORD;           -- creates the next empty row in a non-base-table block
    END IF;
    :TASKS.TASK_ID := v_id;
    :TASKS.TITLE := v_title;
    :TASKS.DUE_DATE := v_due;
    :TASKS.OVERDUE_FLAG := v_late;
    IF v_late = 'Y' THEN
      SET_ITEM_INSTANCE_PROPERTY('TASKS.DUE_DATE', CURRENT_RECORD, VISUAL_ATTRIBUTE, 'VA_ALERT');
    END IF;
    v_rows := v_rows + 1;
  END LOOP;
  CLOSE c;
  FIRST_RECORD;
  -- The rows are display only; mark the block unchanged so leaving the form does not ask to save.
  SET_RECORD_PROPERTY(1, 'TASKS', STATUS, QUERY_STATUS);
  IF v_rows = 0 THEN
    PM_MSG.status('You have no open tasks.');
  ELSE
    PM_MSG.status(TO_CHAR(v_rows) || ' open task(s).');
  END IF;
EXCEPTION
  WHEN OTHERS THEN
    IF c%ISOPEN THEN
      CLOSE c;
    END IF;
    RAISE;
END load_tasks;

-------------------------------------------------------------------------------
-- FORM LEVEL
-------------------------------------------------------------------------------
-- TRIGGER: PRE-FORM  (form level)
BEGIN
  IF PM_NAV.get_global('PM_LOGGED_IN') IS NULL OR PM_NAV.get_global('PM_LOGGED_IN') <> 'Y' THEN
    PM_MSG.error('Please log in first (start the application with PM_LOGIN).');
    RAISE FORM_TRIGGER_FAILURE;
  END IF;
  DEFAULT_VALUE(NULL, 'GLOBAL.PM_POLICY_MODE');
  DEFAULT_VALUE(NULL, 'GLOBAL.PM_CLAIM_MODE');
  DEFAULT_VALUE(NULL, 'GLOBAL.PM_CUSTOMER_MODE');
END;

-- TRIGGER: WHEN-NEW-FORM-INSTANCE  (form level)
DECLARE
  v_timer TIMER;
BEGIN
  SET_WINDOW_PROPERTY(FORMS_MDI_WINDOW, WINDOW_STATE, MAXIMIZE);
  SET_WINDOW_PROPERTY(FORMS_MDI_WINDOW, TITLE,
    'Property Insurance Claims Management - ' || USER || ' - [Dashboard]');
  -- Status bar text, as in the reference: user, role and date.
  SET_APPLICATION_PROPERTY(HINT_TEXT,
    'User: ' || USER || '    Role: ' || PM_ROLE.role_code || '    ' || PM_FMT.date_text(SYSDATE));

  PM_ROLE.enable_item('DASH.PB_NEW_QUOTE', 'policies.write');
  PM_ROLE.enable_item('DASH.PB_NEW_FNOL', 'claims.write');
  PM_ROLE.enable_item('DASH.PB_CUST_SEARCH', 'customers');
  PM_ROLE.enable_item('DASH.PB_CLAIM_SEARCH', 'claims');
  PM_ROLE.enable_item('DASH.PB_REPORTS', 'export');
  PM_ROLE.enable_item('DASH.PB_REFERRALS', 'policies.write');
  PM_ROLE.enable_item('DASH.PB_SCHEDULE_INSP', 'policies.write');
  PM_ROLE.enable_item('DASH.PB_BATCH', 'batch');

  HIDE_VIEW('C_TASKS');
  refresh_tiles;

  v_timer := FIND_TIMER('T_REFRESH');
  IF ID_NULL(v_timer) THEN
    v_timer := CREATE_TIMER('T_REFRESH', 300000, REPEAT);
  END IF;
  GO_ITEM('DASH.PB_CUST_SEARCH');
END;

-- TRIGGER: WHEN-TIMER-EXPIRED  (form level)
BEGIN
  IF GET_APPLICATION_PROPERTY(TIMER_NAME) = 'T_REFRESH' THEN
    refresh_tiles;
    SYNCHRONIZE;
  END IF;
EXCEPTION
  WHEN OTHERS THEN
    -- A dropped connection must not raise an alert every five minutes; show it once on the status line.
    PM_MSG.status('Dashboard could not refresh: ' || SUBSTR(SQLERRM, 1, 120));
END;

-- TRIGGER: WHEN-WINDOW-ACTIVATED  (form level)
-- Coming back from another form (for example after saving a quote) re-reads the counts.
BEGIN
  IF :SYSTEM.EVENT_WINDOW = 'W_MAIN' THEN
    refresh_tiles;
  END IF;
END;

-- TRIGGER: ON-ERROR  (form level)
BEGIN
  PM_ERR.handle_on_error;
END;

-- TRIGGER: KEY-EXIT  (form level)
BEGIN
  PM_NAV.exit_with_check;
END;

-- TRIGGER: KEY-COMMIT  (form level)
-- Nothing on the dashboard is saved through COMMIT_FORM; each action commits through its procedure.
BEGIN
  PM_MSG.status('Nothing to save on the dashboard.');
END;

-- TRIGGER: POST-FORM  (form level)
DECLARE
  v_timer TIMER;
BEGIN
  v_timer := FIND_TIMER('T_REFRESH');
  IF NOT ID_NULL(v_timer) THEN
    DELETE_TIMER(v_timer);
  END IF;
  ERASE('GLOBAL.PM_ROLE');
  ERASE('GLOBAL.PM_USER_ID');
  ERASE('GLOBAL.PM_LOGGED_IN');
END;

-- TRIGGER: WHEN-WINDOW-CLOSED  (form level)
BEGIN
  PM_NAV.exit_with_check;
END;

-------------------------------------------------------------------------------
-- QUICK ACTIONS (block DASH)
-------------------------------------------------------------------------------
-- TRIGGER: WHEN-BUTTON-PRESSED  (item DASH.PB_NEW_QUOTE)
BEGIN
  COPY('NEW', 'GLOBAL.PM_POLICY_MODE');
  PM_NAV.open_form_checked('PM_POLICY', 'policies.write');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item DASH.PB_NEW_FNOL)
BEGIN
  COPY('NEW', 'GLOBAL.PM_CLAIM_MODE');
  PM_NAV.open_form_checked('PM_CLAIM', 'claims.write');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item DASH.PB_CUST_SEARCH)
BEGIN
  PM_NAV.open_form_checked('PM_CUST_SEARCH', 'customers');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item DASH.PB_CLAIM_SEARCH)
BEGIN
  COPY('QUERY', 'GLOBAL.PM_CLAIM_MODE');
  PM_NAV.open_form_checked('PM_CLAIM', 'claims');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item DASH.PB_MY_TASKS)
BEGIN
  SHOW_VIEW('C_TASKS');
  load_tasks;
  GO_ITEM('TASK_NEW.NEW_TITLE');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item DASH.PB_REPORTS)
BEGIN
  PM_NAV.open_form_checked('PM_REPORTS', 'export');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item DASH.PB_REFERRALS)
BEGIN
  PM_NAV.open_form_checked('PM_REFERRAL', 'policies.write');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item DASH.PB_REFRESH)
BEGIN
  refresh_tiles;
  PM_MSG.status('Dashboard refreshed.');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item DASH.PB_BATCH)
DECLARE
  v_failed NUMBER;
BEGIN
  PM_ROLE.need('batch');
  IF NOT PM_MSG.confirm('Run the nightly batch now?') THEN
    RETURN;
  END IF;
  pm_batch.run_nightly(NULL, v_failed);
  PM_NAV.commit_server_work;
  PM_MSG.info('Nightly batch finished. Steps failed: ' || TO_CHAR(v_failed) || '.');
  refresh_tiles;
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item DASH.PB_SCHEDULE_INSP)
DECLARE
  v_id NUMBER;
BEGIN
  PM_ROLE.need('policies.write');
  IF :DASH.QUICK_PROPERTY_ID IS NULL THEN
    PM_MSG.raise_form_failure_msg('Enter a property id for the quick schedule.');
  END IF;
  pm_inspections_pkg.schedule(:DASH.QUICK_PROPERTY_ID, TO_NUMBER(PM_NAV.get_global('PM_USER_ID')),
                          TRUNC(SYSDATE) + 7, v_id);
  PM_NAV.commit_server_work;
  PM_MSG.info('Inspection ' || TO_CHAR(v_id) || ' scheduled for next week.');
  :DASH.QUICK_PROPERTY_ID := NULL;
END;

-- TRIGGER: WHEN-VALIDATE-ITEM  (item DASH.QUICK_PROPERTY_ID)
BEGIN
  IF :DASH.QUICK_PROPERTY_ID IS NOT NULL AND :DASH.QUICK_PROPERTY_ID <= 0 THEN
    PM_MSG.raise_form_failure_msg('Property id must be positive.');
  END IF;
END;

-------------------------------------------------------------------------------
-- MY TASKS (blocks TASKS and TASK_NEW on stacked canvas C_TASKS)
-------------------------------------------------------------------------------
-- TRIGGER: WHEN-BUTTON-PRESSED  (item TASKS.PB_DONE)
BEGIN
  IF :TASKS.TASK_ID IS NULL THEN
    RETURN;
  END IF;
  pm_dashboard.complete_task(:TASKS.TASK_ID);
  PM_NAV.commit_server_work;
  load_tasks;
  refresh_tiles;
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item TASK_NEW.PB_ADD)
DECLARE
  v_id NUMBER;
BEGIN
  IF PM_FMT.is_blank(:TASK_NEW.NEW_TITLE) THEN
    PM_MSG.raise_form_failure_msg('Enter a task title.');
  END IF;
  IF :TASK_NEW.NEW_DUE IS NULL THEN
    PM_MSG.raise_form_failure_msg('Enter a due date.');
  END IF;
  pm_dashboard.add_task(:TASK_NEW.NEW_TITLE, :TASK_NEW.NEW_DUE, v_id);
  PM_NAV.commit_server_work;
  :TASK_NEW.NEW_TITLE := NULL;
  :TASK_NEW.NEW_DUE := TRUNC(SYSDATE) + 1;
  load_tasks;
  refresh_tiles;
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item TASK_NEW.PB_HIDE)
BEGIN
  HIDE_VIEW('C_TASKS');
  GO_ITEM('DASH.PB_MY_TASKS');
END;

-- TRIGGER: WHEN-NEW-BLOCK-INSTANCE  (block TASK_NEW)
-- Defaults the due date to tomorrow (an item Initial Value cannot express SYSDATE + 1).
BEGIN
  IF :TASK_NEW.NEW_DUE IS NULL THEN
    :TASK_NEW.NEW_DUE := TRUNC(SYSDATE) + 1;
  END IF;
END;

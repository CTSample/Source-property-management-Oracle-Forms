-- PM_REFERRAL_triggers.sql  -- trigger text for form PM_REFERRAL
-- CHECKED AGAINST plsql/pm_underwriting.pks (by reading, not by compiling):
--   queue(p_status) RETURN t_cursor; columns: referral_id, policy_no, customer_number,
--         customer_name, state, coverage_limit, reason, status, assigned_name, created_at
--   decide(p_referral_id, p_decision, p_note)
-- Library PM_LIB attached. READABLE SOURCE ONLY: not compiled, not run in Forms 6i.

-------------------------------------------------------------------------------
-- PROGRAM UNITS
-------------------------------------------------------------------------------
-- PROGRAM UNIT: PROCEDURE show_decision_panel
PROCEDURE show_decision_panel IS
  v_on BOOLEAN := (NVL(:FILTER.STATUS, 'PENDING') = 'PENDING')
                  AND PM_ROLE.can('policies.write')
                  AND :QUEUE.REFERRAL_ID IS NOT NULL;
  v_prop NUMBER;
BEGIN
  IF v_on THEN
    v_prop := PROPERTY_TRUE;
  ELSE
    v_prop := PROPERTY_FALSE;
  END IF;
  SET_ITEM_PROPERTY('DECISION.NOTE', ENABLED, v_prop);
  SET_ITEM_PROPERTY('DECISION.PB_APPROVE', ENABLED, v_prop);
  SET_ITEM_PROPERTY('DECISION.PB_CONDITIONAL', ENABLED, v_prop);
  SET_ITEM_PROPERTY('DECISION.PB_DECLINE', ENABLED, v_prop);
END;

-- PROGRAM UNIT: PROCEDURE load_queue
PROCEDURE load_queue IS
  c         pm_underwriting.t_cursor;
  v_id      NUMBER;
  v_pol     VARCHAR2(20);
  v_cnum    VARCHAR2(10);
  v_cname   VARCHAR2(90);
  v_state   VARCHAR2(2);
  v_limit   NUMBER;
  v_reason  VARCHAR2(200);
  v_status  VARCHAR2(12);
  v_assign  VARCHAR2(60);
  v_created DATE;
  v_rows    NUMBER := 0;
BEGIN
  GO_BLOCK('QUEUE');
  CLEAR_BLOCK(NO_VALIDATE);
  c := pm_underwriting.queue(NVL(:FILTER.STATUS, 'PENDING'));
  LOOP
    FETCH c INTO v_id, v_pol, v_cnum, v_cname, v_state, v_limit, v_reason, v_status, v_assign, v_created;
    EXIT WHEN c%NOTFOUND;
    IF v_rows > 0 THEN
      NEXT_RECORD;
    END IF;
    :QUEUE.REFERRAL_ID := v_id;
    :QUEUE.POLICY_NO := v_pol;
    :QUEUE.CUSTOMER_NUMBER := v_cnum;
    :QUEUE.CUSTOMER_NAME := v_cname;
    :QUEUE.STATE := v_state;
    :QUEUE.COVERAGE_LIMIT := v_limit;
    :QUEUE.REASON := v_reason;
    :QUEUE.ASSIGNED_NAME := v_assign;
    :QUEUE.CREATED_AT := v_created;
    :QUEUE.AGE_DAYS := TRUNC(SYSDATE) - TRUNC(v_created);
    IF :QUEUE.AGE_DAYS > 3 AND v_status = 'PENDING' THEN
      SET_ITEM_INSTANCE_PROPERTY('QUEUE.AGE_DAYS', CURRENT_RECORD, VISUAL_ATTRIBUTE, 'VA_ALERT');
    END IF;
    SET_RECORD_PROPERTY(GET_BLOCK_PROPERTY('QUEUE', CURRENT_RECORD), 'QUEUE', STATUS, QUERY_STATUS);
    v_rows := v_rows + 1;
  END LOOP;
  CLOSE c;
  FIRST_RECORD;
  :CONTROL.ROW_COUNT := TO_CHAR(v_rows) || ' referral(s), status ' || NVL(:FILTER.STATUS, 'PENDING') || '.';
  :DECISION.NOTE := NULL;
  show_decision_panel;
EXCEPTION
  WHEN OTHERS THEN
    IF c%ISOPEN THEN
      CLOSE c;
    END IF;
    RAISE;
END;

-- PROGRAM UNIT: PROCEDURE record_decision
PROCEDURE record_decision(p_decision IN VARCHAR2) IS
  v_policy VARCHAR2(20) := :QUEUE.POLICY_NO;
BEGIN
  PM_ROLE.need('policies.write');
  IF :QUEUE.REFERRAL_ID IS NULL THEN
    PM_MSG.warn('Select a referral first.');
    RAISE FORM_TRIGGER_FAILURE;
  END IF;
  IF p_decision IN ('DECLINED', 'CONDITIONAL') AND PM_FMT.is_blank(:DECISION.NOTE) THEN
    PM_MSG.warn('Enter a decision note for ' || LOWER(p_decision) || '.');
    GO_ITEM('DECISION.NOTE');
    RAISE FORM_TRIGGER_FAILURE;
  END IF;
  IF p_decision = 'DECLINED' THEN
    IF NOT PM_MSG.confirm('Decline the referral and cancel quote ' || v_policy || '?') THEN
      RAISE FORM_TRIGGER_FAILURE;
    END IF;
  END IF;
  pm_underwriting.decide(:QUEUE.REFERRAL_ID, p_decision, :DECISION.NOTE);
  PM_NAV.commit_server_work;
  load_queue;
  PM_MSG.status('Referral for ' || v_policy || ' recorded as ' || p_decision || '.');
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
  PM_ROLE.need('policies');
  SET_WINDOW_PROPERTY(FORMS_MDI_WINDOW, WINDOW_STATE, MAXIMIZE);
  SET_BLOCK_PROPERTY('QUEUE', INSERT_ALLOWED, PROPERTY_FALSE);
  SET_BLOCK_PROPERTY('QUEUE', UPDATE_ALLOWED, PROPERTY_FALSE);
  SET_BLOCK_PROPERTY('QUEUE', DELETE_ALLOWED, PROPERTY_FALSE);
  :FILTER.STATUS := 'PENDING';
  load_queue;
END;

-- TRIGGER: ON-ERROR  (form level)
BEGIN
  IF ERROR_CODE IN (40100, 40352) THEN
    PM_MSG.status('No more referrals.');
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
  load_queue;
END;

-- TRIGGER: KEY-COMMIT  (form level)   -- nothing to post; decisions commit through the buttons
BEGIN
  PM_MSG.status('Use Approve, Conditional or Decline to record a decision.');
END;

-------------------------------------------------------------------------------
-- BLOCKS
-------------------------------------------------------------------------------
-- TRIGGER: WHEN-LIST-CHANGED  (item FILTER.STATUS)
BEGIN
  load_queue;
END;

-- TRIGGER: WHEN-NEW-RECORD-INSTANCE  (block QUEUE)
BEGIN
  :DECISION.NOTE := NULL;
  show_decision_panel;
END;

-- TRIGGER: WHEN-MOUSE-DOUBLECLICK  (block QUEUE)
BEGIN
  IF :QUEUE.POLICY_NO IS NOT NULL THEN
    COPY(:QUEUE.POLICY_NO, 'GLOBAL.PM_POLICY_NO');
    COPY('QUERY', 'GLOBAL.PM_POLICY_MODE');
    PM_NAV.call_form_checked('PM_POLICY', 'policies');
  END IF;
END;

-------------------------------------------------------------------------------
-- BUTTONS
-------------------------------------------------------------------------------
-- TRIGGER: WHEN-BUTTON-PRESSED  (item FILTER.PB_REFRESH)
BEGIN
  load_queue;
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item DECISION.PB_APPROVE)
BEGIN
  record_decision('APPROVED');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item DECISION.PB_CONDITIONAL)
BEGIN
  record_decision('CONDITIONAL');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item DECISION.PB_DECLINE)
BEGIN
  record_decision('DECLINED');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_POLICY)
BEGIN
  IF :QUEUE.POLICY_NO IS NULL THEN
    PM_MSG.warn('Select a referral first.');
    RAISE FORM_TRIGGER_FAILURE;
  END IF;
  COPY(:QUEUE.POLICY_NO, 'GLOBAL.PM_POLICY_NO');
  COPY('QUERY', 'GLOBAL.PM_POLICY_MODE');
  PM_NAV.call_form_checked('PM_POLICY', 'policies');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_CLOSE)
BEGIN
  EXIT_FORM(NO_VALIDATE);
END;

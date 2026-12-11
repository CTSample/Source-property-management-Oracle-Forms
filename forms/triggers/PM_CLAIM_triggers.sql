-- PM_CLAIM_triggers.sql  -- trigger text for form PM_CLAIM (block CLAIMS, table PM_CLAIMS)
-- Server calls in this file, each checked against plsql/*.pks by reading (not by compiling):
--   pm_claims_pkg.change_status
--   pm_claims_pkg.create_claim
--   pm_claims_pkg.decide_payment
--   pm_claims_pkg.request_payment
--   pm_reports.claims_register_csv
-- Library PM_LIB (PM_MSG, PM_FMT, PM_ROLE, PM_ERR, PM_LOV, PM_NAV) is attached.
-- READABLE SOURCE ONLY: not compiled, not run in Forms 6i (no Forms 6i or Oracle available).

-- TRIGGER: WHEN-NEW-FORM-INSTANCE  (form level)
-- Open modes: GLOBAL.PM_CLAIM_MODE 'NEW' = New FNOL (empty record), 'QUERY' = Claim Search.
DECLARE
  v_mode   VARCHAR2(10) := PM_NAV.take_global('PM_CLAIM_MODE');
  v_policy NUMBER       := TO_NUMBER(PM_NAV.take_global('PM_POLICY_ID'));
BEGIN
  PM_ROLE.need('claims');
  PM_ROLE.protect_block('CLAIMS', 'claims.write');
  PM_ROLE.enable_item('CONTROL.PB_STATUS', 'claims.write');
  PM_ROLE.enable_item('CONTROL.PB_PAYMENT', 'payments.request');
  PM_ROLE.enable_item('CONTROL.PB_DECIDE', 'payments.approve');
  PM_LOV.refresh_group('RG_LOSS_TYPE',
    'SELECT INITCAP(loss_type) LABEL, loss_type VALUE FROM pm_loss_types ORDER BY 1');
  PM_LOV.fill_list('CLAIMS.LOSS_TYPE', 'RG_LOSS_TYPE');
  PM_NAV.goto_block('CLAIMS');
  IF v_mode = 'NEW' THEN
    PM_ROLE.need('claims.write');
    CREATE_RECORD;
    IF v_policy IS NOT NULL THEN
      :CLAIMS.POLICY_ID := v_policy;
    END IF;
    PM_MSG.status('First notice of loss: enter the policy, loss date, type and description.');
  ELSIF v_policy IS NOT NULL THEN
    :CLAIMS.POLICY_ID := v_policy;
    EXECUTE_QUERY;
  ELSE
    ENTER_QUERY;
  END IF;
END;

-- TRIGGER: ON-ERROR  (form level)
BEGIN
  IF ERROR_CODE = 40350 THEN
    PM_MSG.status('No claims match the query.');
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
  PM_ROLE.need('claims.write');
  COMMIT_FORM;
  IF FORM_SUCCESS THEN
    PM_MSG.status('Claim changes saved.');
  END IF;
END;

-- TRIGGER: KEY-DELREC  (form level)
BEGIN
  PM_MSG.warn('Claims are never deleted. Change the status to CLOSED.');
  RAISE FORM_TRIGGER_FAILURE;
END;

-- TRIGGER: KEY-ENTQRY  (form level)
BEGIN
  PM_NAV.query_block('CLAIMS');
END;

-- TRIGGER: POST-FORM  (form level)
BEGIN
  PM_MSG.clear_status;
END;

-- TRIGGER: PRE-QUERY  (block CLAIMS)
BEGIN
  :CLAIMS.CLAIM_NO := PM_FMT.trim_upper(:CLAIMS.CLAIM_NO);
END;

-- TRIGGER: POST-QUERY  (block CLAIMS)
BEGIN
  :CONTROL.RESERVE_LEFT := NVL(:CLAIMS.RESERVE_AMT, 0) - NVL(:CLAIMS.PAID_AMT, 0);
  :CONTROL.LOSS_TEXT := PM_FMT.date_text(:CLAIMS.LOSS_DATE);
  IF :CLAIMS.STATUS IN ('DENIED', 'CLOSED') THEN
    SET_ITEM_INSTANCE_PROPERTY('CLAIMS.STATUS', CURRENT_RECORD, VISUAL_ATTRIBUTE, 'VA_FINAL');
  END IF;
END;

-- TRIGGER: WHEN-NEW-RECORD-INSTANCE  (block CLAIMS)
BEGIN
  IF :CLAIMS.CLAIM_ID IS NULL THEN
    SET_ITEM_PROPERTY('CONTROL.PB_STATUS', ENABLED, PROPERTY_FALSE);
    SET_ITEM_PROPERTY('CONTROL.PB_PAYMENT', ENABLED, PROPERTY_FALSE);
    SET_ITEM_PROPERTY('CONTROL.PB_DECIDE', ENABLED, PROPERTY_FALSE);
  ELSE
    PM_ROLE.enable_item('CONTROL.PB_STATUS', 'claims.write');
    IF :CLAIMS.STATUS = 'APPROVED' THEN
      PM_ROLE.enable_item('CONTROL.PB_PAYMENT', 'payments.request');
    ELSE
      SET_ITEM_PROPERTY('CONTROL.PB_PAYMENT', ENABLED, PROPERTY_FALSE);
    END IF;
    PM_ROLE.enable_item('CONTROL.PB_DECIDE', 'payments.approve');
  END IF;
END;

-- TRIGGER: WHEN-CREATE-RECORD  (block CLAIMS)
BEGIN
  :CLAIMS.LOSS_DATE := TRUNC(SYSDATE);
  :CLAIMS.STATUS := 'OPEN';
  :CLAIMS.PAID_AMT := 0;
END;

-- TRIGGER: PRE-INSERT  (block CLAIMS)
BEGIN
  PM_ROLE.need('claims.write');
  IF :CLAIMS.POLICY_ID IS NULL THEN
    PM_MSG.raise_form_failure_msg('Policy is required.');
  END IF;
END;

-- TRIGGER: ON-INSERT  (block CLAIMS)
-- The package generates CLAIM_ID and CLAIM_NO and checks the loss date against the policy period.
BEGIN
  pm_claims_pkg.create_claim(:CLAIMS.POLICY_ID, :CLAIMS.LOSS_DATE, :CLAIMS.LOSS_TYPE,
                         :CLAIMS.DESCRIPTION, :CLAIMS.RESERVE_AMT, :CLAIMS.CLAIM_ID, :CLAIMS.CLAIM_NO);
END;

-- TRIGGER: ON-UPDATE  (block CLAIMS)
BEGIN
  PM_MSG.error('Claim details cannot be edited. Use Change status or Request payment.');
  RAISE FORM_TRIGGER_FAILURE;
END;

-- TRIGGER: ON-DELETE  (block CLAIMS)
BEGIN
  PM_MSG.warn('Claims cannot be deleted.');
  RAISE FORM_TRIGGER_FAILURE;
END;

-- TRIGGER: POST-INSERT  (block CLAIMS)
BEGIN
  PM_MSG.info('Claim ' || :CLAIMS.CLAIM_NO || ' registered.');
END;

-- TRIGGER: WHEN-VALIDATE-ITEM  (item CLAIMS.LOSS_DATE)
BEGIN
  IF :CLAIMS.LOSS_DATE IS NULL THEN
    PM_MSG.raise_form_failure_msg('Loss date is required.');
  ELSIF :CLAIMS.LOSS_DATE > TRUNC(SYSDATE) THEN
    PM_MSG.raise_form_failure_msg('Loss date cannot be in the future.');
  END IF;
END;

-- TRIGGER: WHEN-VALIDATE-ITEM  (item CLAIMS.RESERVE_AMT)
BEGIN
  IF :CLAIMS.RESERVE_AMT IS NULL OR :CLAIMS.RESERVE_AMT <= 0 THEN
    PM_MSG.raise_form_failure_msg('Reserve must be greater than zero.');
  END IF;
END;

-- TRIGGER: WHEN-VALIDATE-ITEM  (item CLAIMS.DESCRIPTION)
BEGIN
  PM_FMT.normalise_item('CLAIMS.DESCRIPTION');
END;

-- TRIGGER: WHEN-LIST-CHANGED  (item CLAIMS.LOSS_TYPE)
BEGIN
  IF :CLAIMS.LOSS_TYPE IS NULL THEN
    PM_MSG.raise_form_failure_msg('Loss type is required.');
  END IF;
END;

-- TRIGGER: KEY-LISTVAL  (item CLAIMS.POLICY_ID)
BEGIN
  PM_LOV.attach('LOV_POLICY', 'RG_POLICY',
    'SELECT policy_no LABEL, policy_id VALUE FROM pm_policies '
    || 'WHERE status IN (''ACTIVE'', ''LAPSED'', ''EXPIRED'') ORDER BY 1');
  IF PM_LOV.pick('LOV_POLICY') THEN
    NULL;
  END IF;
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_STATUS)
BEGIN
  PM_ROLE.need('claims.write');
  IF :CONTROL.TARGET_STATUS IS NULL THEN
    PM_MSG.raise_form_failure_msg('Choose the target status first.');
  END IF;
  IF :CONTROL.TARGET_STATUS = 'DENIED' THEN
    IF NOT PM_MSG.confirm('Deny claim ' || :CLAIMS.CLAIM_NO || '?') THEN
      RETURN;
    END IF;
  END IF;
  pm_claims_pkg.change_status(:CLAIMS.CLAIM_ID, :CONTROL.TARGET_STATUS);
  PM_NAV.commit_server_work;
  PM_MSG.info('Status changed to ' || :CONTROL.TARGET_STATUS || '.');
  PM_NAV.query_all('CLAIMS');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_PAYMENT)
BEGIN
  PM_ROLE.need('payments.request');
  IF :CONTROL.PAY_AMT IS NULL OR :CONTROL.PAY_AMT <= 0 THEN
    PM_MSG.raise_form_failure_msg('Enter a payment amount greater than zero.');
  END IF;
  pm_claims_pkg.request_payment(:CLAIMS.CLAIM_ID, :CONTROL.PAY_AMT, :CONTROL.PAY_ID);
  PM_NAV.commit_server_work;
  PM_MSG.info('Payment ' || TO_CHAR(:CONTROL.PAY_ID) || ' requested for approval.');
  PM_NAV.query_all('CLAIMS');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_DECIDE)
-- CONTROL.DECISION holds APPROVE or REJECT; the server refuses self-approval (ORA-20002).
BEGIN
  PM_ROLE.need('payments.approve');
  IF :CONTROL.PAY_ID IS NULL OR :CONTROL.DECISION IS NULL THEN
    PM_MSG.raise_form_failure_msg('Enter the payment id and a decision.');
  END IF;
  pm_claims_pkg.decide_payment(:CONTROL.PAY_ID, :CONTROL.DECISION);
  PM_NAV.commit_server_work;
  PM_MSG.info('Payment ' || :CONTROL.DECISION || ' recorded.');
  PM_NAV.query_all('CLAIMS');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_REGISTER)
DECLARE
  v_rows  NUMBER;
  v_lines pm_reports.t_lines;
BEGIN
  PM_ROLE.need('export');
  pm_reports.claims_register_csv(ADD_MONTHS(TRUNC(SYSDATE), -1), TRUNC(SYSDATE), v_lines, v_rows);
  PM_MSG.info(TO_CHAR(v_rows) || ' claim line(s) built for the register.');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_CLOSE)
BEGIN
  PM_NAV.exit_with_check;
END;

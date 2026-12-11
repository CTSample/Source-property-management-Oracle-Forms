-- PM_POLICY_triggers.sql  -- trigger text for form PM_POLICY (block POLICIES, table PM_POLICIES)
-- Server calls in this file, each checked against plsql/*.pks by reading (not by compiling):
--   pm_policies_pkg.activate
--   pm_policies_pkg.cancel
--   pm_policies_pkg.create_quote
--   pm_security.audit
-- Library PM_LIB (PM_MSG, PM_FMT, PM_ROLE, PM_ERR, PM_LOV, PM_NAV) is attached.
-- READABLE SOURCE ONLY: not compiled, not run in Forms 6i (no Forms 6i or Oracle available).

-- TRIGGER: WHEN-NEW-FORM-INSTANCE  (form level)
-- Open modes (set by PM_MENU, PM_MAIN and PM_CUSTOMER):
--   GLOBAL.PM_POLICY_MODE 'NEW'   = New Quote: an empty record, pre-filled with the customer if given
--   GLOBAL.PM_POLICY_MODE 'QUERY' = Policy Search: Enter Query mode, or the customer's policies if given
DECLARE
  v_mode     VARCHAR2(10) := PM_NAV.take_global('PM_POLICY_MODE');
  v_customer NUMBER       := TO_NUMBER(PM_NAV.take_global('PM_CUSTOMER_ID'));
  v_policy   VARCHAR2(20) := PM_NAV.take_global('PM_POLICY_NO');
BEGIN
  PM_ROLE.need('policies');
  PM_ROLE.protect_block('POLICIES', 'policies.write');
  PM_ROLE.enable_item('CONTROL.PB_QUOTE', 'policies.write');
  PM_ROLE.enable_item('CONTROL.PB_ACTIVATE', 'policies.write');
  PM_ROLE.enable_item('CONTROL.PB_CANCEL', 'policies.write');
  PM_LOV.refresh_group('RG_PRODUCT',
    'SELECT product_name LABEL, product_code VALUE FROM pm_products ORDER BY 1');
  PM_LOV.fill_list('POLICIES.PRODUCT_CODE', 'RG_PRODUCT');
  PM_NAV.goto_block('POLICIES');
  IF v_mode = 'NEW' THEN
    PM_ROLE.need('policies.write');
    CREATE_RECORD;
    IF v_customer IS NOT NULL THEN
      :POLICIES.CUSTOMER_ID := v_customer;
    END IF;
    PM_MSG.status('New quote. Quotes over the auto-approval limit go to the referral queue.');
  ELSIF v_policy IS NOT NULL THEN
    -- Opened from the Referral Queue: show that one policy.
    :POLICIES.POLICY_NO := v_policy;
    EXECUTE_QUERY;
  ELSIF v_customer IS NOT NULL THEN
    -- Opened from PM_CUSTOMER or Customer Search: restrict the query to that customer.
    :POLICIES.CUSTOMER_ID := v_customer;
    EXECUTE_QUERY;
  ELSE
    ENTER_QUERY;
  END IF;
END;

-- TRIGGER: ON-ERROR  (form level)
BEGIN
  IF ERROR_CODE = 40350 THEN
    PM_MSG.status('No records match the query.');
  ELSIF ERROR_CODE = 40100 THEN
    PM_MSG.status('There is no previous record.');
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
    PM_MSG.status('Policy changes saved.');
  END IF;
END;

-- TRIGGER: KEY-DELREC  (form level)
BEGIN
  PM_MSG.warn('Policies are never deleted. Use Cancel policy.');
  RAISE FORM_TRIGGER_FAILURE;
END;

-- TRIGGER: KEY-ENTQRY  (form level)
BEGIN
  PM_NAV.query_block('POLICIES');
END;

-- TRIGGER: KEY-CLRFRM  (form level)
BEGIN
  IF PM_NAV.has_changes AND NOT PM_MSG.confirm('Discard unsaved changes?') THEN
    RAISE FORM_TRIGGER_FAILURE;
  END IF;
  CLEAR_FORM(NO_VALIDATE);
END;

-- TRIGGER: POST-FORM  (form level)
BEGIN
  PM_MSG.clear_status;
END;

-- TRIGGER: PRE-QUERY  (block POLICIES)
BEGIN
  :POLICIES.POLICY_NO := PM_FMT.trim_upper(:POLICIES.POLICY_NO);
END;

-- TRIGGER: POST-QUERY  (block POLICIES)
DECLARE
  v_text VARCHAR2(80);
BEGIN
  :CONTROL.PREMIUM_TEXT := PM_FMT.money_text(:POLICIES.PREMIUM);
  :CONTROL.EFFECTIVE_TEXT := PM_FMT.date_text(:POLICIES.EFFECTIVE_DATE);
  IF :POLICIES.STATUS = 'QUOTE' THEN
    v_text := 'Quote - not yet in force';
  ELSIF :POLICIES.STATUS = 'ACTIVE' THEN
    v_text := 'In force';
  ELSIF :POLICIES.STATUS IN ('CANCELLED', 'EXPIRED', 'LAPSED') THEN
    v_text := 'Not in force';
  ELSE
    v_text := :POLICIES.STATUS;
  END IF;
  :CONTROL.STATUS_TEXT := v_text;
  -- Latest referral decision, as shown on the reference policy screen.
  :CONTROL.REFERRAL_TEXT := NULL;
  FOR r IN (SELECT status, decision_note FROM PM_REFERRALS
             WHERE policy_id = :POLICIES.POLICY_ID
             ORDER BY created_at DESC, referral_id DESC) LOOP
    :CONTROL.REFERRAL_TEXT := 'Referral: ' || r.status;
    IF r.decision_note IS NOT NULL THEN
      :CONTROL.REFERRAL_TEXT := SUBSTR(:CONTROL.REFERRAL_TEXT || ' - ' || r.decision_note, 1, 120);
    END IF;
    EXIT;
  END LOOP;
END;

-- TRIGGER: WHEN-NEW-RECORD-INSTANCE  (block POLICIES)
BEGIN
  IF :POLICIES.POLICY_ID IS NULL THEN
    SET_ITEM_PROPERTY('CONTROL.PB_ACTIVATE', ENABLED, PROPERTY_FALSE);
    SET_ITEM_PROPERTY('CONTROL.PB_CANCEL', ENABLED, PROPERTY_FALSE);
    SET_ITEM_PROPERTY('CONTROL.PB_QUOTE', ENABLED, PROPERTY_TRUE);
  ELSE
    SET_ITEM_PROPERTY('CONTROL.PB_QUOTE', ENABLED, PROPERTY_FALSE);
    IF :POLICIES.STATUS = 'QUOTE' THEN
      PM_ROLE.enable_item('CONTROL.PB_ACTIVATE', 'policies.write');
      SET_ITEM_PROPERTY('CONTROL.PB_CANCEL', ENABLED, PROPERTY_FALSE);
    ELSIF :POLICIES.STATUS = 'ACTIVE' THEN
      SET_ITEM_PROPERTY('CONTROL.PB_ACTIVATE', ENABLED, PROPERTY_FALSE);
      PM_ROLE.enable_item('CONTROL.PB_CANCEL', 'policies.write');
    ELSE
      SET_ITEM_PROPERTY('CONTROL.PB_ACTIVATE', ENABLED, PROPERTY_FALSE);
      SET_ITEM_PROPERTY('CONTROL.PB_CANCEL', ENABLED, PROPERTY_FALSE);
    END IF;
  END IF;
END;

-- TRIGGER: WHEN-CREATE-RECORD  (block POLICIES)
BEGIN
  :POLICIES.STATUS := 'QUOTE';
  :POLICIES.EFFECTIVE_DATE := TRUNC(SYSDATE);
  :POLICIES.DEDUCTIBLE := 1000;
END;

-- TRIGGER: PRE-INSERT  (block POLICIES)
-- Rows are created through pm_policies_pkg.create_quote, never by plain INSERT.
BEGIN
  PM_MSG.error('Use the Create quote button to add a policy.');
  RAISE FORM_TRIGGER_FAILURE;
END;

-- TRIGGER: ON-INSERT  (block POLICIES)
BEGIN
  NULL; -- suppressed: see PB_QUOTE
END;

-- TRIGGER: ON-UPDATE  (block POLICIES)
-- A policy row is never updated by default DML. Premium, tier and status are set only by
-- pm_policies_pkg (create_quote, activate, cancel), so a changed quote is re-quoted instead.
BEGIN
  PM_MSG.error('Policies cannot be edited in place. Use Create quote for a new quote, '
               || 'or Activate / Cancel for an existing one.');
  RAISE FORM_TRIGGER_FAILURE;
END;

-- TRIGGER: WHEN-VALIDATE-ITEM  (item POLICIES.CUSTOMER_ID)
BEGIN
  IF :POLICIES.CUSTOMER_ID IS NULL THEN
    PM_MSG.raise_form_failure_msg('Customer is required.');
  END IF;
END;

-- TRIGGER: WHEN-VALIDATE-ITEM  (item POLICIES.PROPERTY_ID)
BEGIN
  IF :POLICIES.PROPERTY_ID IS NULL THEN
    PM_MSG.raise_form_failure_msg('Property is required.');
  END IF;
END;

-- TRIGGER: WHEN-VALIDATE-ITEM  (item POLICIES.EFFECTIVE_DATE)
BEGIN
  IF :POLICIES.EFFECTIVE_DATE IS NULL THEN
    PM_MSG.raise_form_failure_msg('Effective date is required.');
  ELSIF :POLICIES.EFFECTIVE_DATE < TRUNC(SYSDATE) - 30 THEN
    PM_MSG.raise_form_failure_msg('Effective date cannot be more than 30 days in the past.');
  END IF;
END;

-- TRIGGER: WHEN-LIST-CHANGED  (item POLICIES.PRODUCT_CODE)
BEGIN
  :CONTROL.PREMIUM_TEXT := NULL;
  PM_MSG.status('Premium is recalculated by the server when you create the quote.');
END;

-- TRIGGER: WHEN-LIST-CHANGED  (item POLICIES.DEDUCTIBLE)
BEGIN
  IF :POLICIES.DEDUCTIBLE NOT IN (500, 1000, 2500) THEN
    PM_MSG.raise_form_failure_msg('Deductible must be 500, 1000 or 2500.');
  END IF;
END;

-- TRIGGER: KEY-LISTVAL  (item POLICIES.CUSTOMER_ID)
BEGIN
  PM_LOV.attach('LOV_CUSTOMER', 'RG_CUSTOMER',
    'SELECT last_name || '', '' || first_name LABEL, customer_id VALUE FROM pm_customers ORDER BY 1');
  IF PM_LOV.pick('LOV_CUSTOMER') THEN
    NULL;
  END IF;
END;

-- TRIGGER: KEY-LISTVAL  (item POLICIES.PROPERTY_ID)
BEGIN
  IF :POLICIES.CUSTOMER_ID IS NULL THEN
    PM_MSG.warn('Choose a customer first.');
    RAISE FORM_TRIGGER_FAILURE;
  END IF;
  PM_LOV.attach('LOV_PROPERTY', 'RG_PROPERTY',
    'SELECT address LABEL, property_id VALUE FROM pm_properties WHERE customer_id = '
    || TO_CHAR(:POLICIES.CUSTOMER_ID));
  IF PM_LOV.pick('LOV_PROPERTY') THEN
    NULL;
  END IF;
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_QUOTE)
DECLARE
  v_id    NUMBER;
  v_no    VARCHAR2(20);
  v_prem  NUMBER;
  v_ref   NUMBER;
BEGIN
  PM_ROLE.need('policies.write');
  VALIDATE(FORM_SCOPE);
  IF NOT FORM_SUCCESS THEN
    RAISE FORM_TRIGGER_FAILURE;
  END IF;
  -- create_quote also checks moratoriums and, above the auto-approval limit or for a SUBSTANDARD
  -- customer, files a PENDING referral in the same transaction.
  pm_policies_pkg.create_quote(:POLICIES.CUSTOMER_ID, :POLICIES.PROPERTY_ID, :POLICIES.PRODUCT_CODE,
                           :POLICIES.DEDUCTIBLE, :POLICIES.EFFECTIVE_DATE, v_id, v_no, v_prem);
  -- The row now exists on the server. Mark the form record as queried so the commit below does not
  -- try to INSERT it again through PRE-INSERT (which refuses plain inserts).
  SET_RECORD_PROPERTY(GET_BLOCK_PROPERTY('POLICIES', CURRENT_RECORD), 'POLICIES', STATUS, QUERY_STATUS);
  PM_NAV.commit_server_work;
  SELECT COUNT(*) INTO v_ref FROM PM_REFERRALS WHERE policy_id = v_id AND status = 'PENDING';
  IF v_ref > 0 THEN
    PM_MSG.info('Quote ' || v_no || ' created. Premium ' || PM_FMT.money_text(v_prem)
                || '. It has been referred to underwriting and cannot be activated until approved.');
  ELSE
    PM_MSG.info('Quote ' || v_no || ' created. Premium ' || PM_FMT.money_text(v_prem) || '.');
  END IF;
  SET_BLOCK_PROPERTY('POLICIES', DEFAULT_WHERE, 'policy_id = ' || TO_CHAR(v_id));
  EXECUTE_QUERY;
  SET_BLOCK_PROPERTY('POLICIES', DEFAULT_WHERE, '');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_ACTIVATE)
BEGIN
  PM_ROLE.need('policies.write');
  IF :CONTROL.REFERRAL_TEXT LIKE 'Referral: PENDING%' THEN
    PM_MSG.warn('This quote is waiting for an underwriting decision in the Referral Queue.');
    RAISE FORM_TRIGGER_FAILURE;
  END IF;
  IF NOT PM_MSG.confirm('Activate policy ' || :POLICIES.POLICY_NO || '?') THEN
    RETURN;
  END IF;
  pm_policies_pkg.activate(:POLICIES.POLICY_ID);
  PM_NAV.commit_server_work;
  PM_MSG.info('Policy activated.');
  PM_NAV.query_all('POLICIES');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_CANCEL)
DECLARE
  v_refund NUMBER;
BEGIN
  PM_ROLE.need('policies.write');
  IF NOT PM_MSG.confirm('Cancel policy ' || :POLICIES.POLICY_NO || '? This cannot be undone.') THEN
    RETURN;
  END IF;
  pm_policies_pkg.cancel(:POLICIES.POLICY_ID, v_refund);
  PM_NAV.commit_server_work;
  :CONTROL.REFUND := v_refund;
  PM_MSG.info('Policy cancelled. Refund due: ' || PM_FMT.money_text(v_refund) || '.');
  PM_NAV.query_all('POLICIES');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_CLAIM)
BEGIN
  IF :POLICIES.POLICY_ID IS NULL THEN
    PM_MSG.warn('Query a policy first.');
    RAISE FORM_TRIGGER_FAILURE;
  END IF;
  COPY(TO_CHAR(:POLICIES.POLICY_ID), 'GLOBAL.PM_POLICY_ID');
  PM_NAV.open_form_checked('PM_CLAIM', 'claims');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_BILLING)
BEGIN
  COPY(TO_CHAR(:POLICIES.POLICY_ID), 'GLOBAL.PM_POLICY_ID');
  PM_NAV.open_form_checked('PM_BILLING', 'billing');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_INSPECT)
BEGIN
  COPY(TO_CHAR(:POLICIES.PROPERTY_ID), 'GLOBAL.PM_PROPERTY_ID');
  PM_NAV.open_form_checked('PM_INSPECTION', 'policies');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_CLOSE)
BEGIN
  PM_NAV.exit_with_check;
END;

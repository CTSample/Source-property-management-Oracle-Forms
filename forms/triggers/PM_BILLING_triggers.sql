-- PM_BILLING_triggers.sql  -- trigger text for form PM_BILLING (block INVOICES, table PM_INVOICES)
-- Server calls in this file, each checked against plsql/*.pks by reading (not by compiling):
--   pm_batch.run_nightly
--   pm_billing.expire_policies
--   pm_billing.mark_overdue
--   pm_billing.record_payment
-- Library PM_LIB (PM_MSG, PM_FMT, PM_ROLE, PM_ERR, PM_LOV, PM_NAV) is attached.
-- READABLE SOURCE ONLY: not compiled, not run in Forms 6i (no Forms 6i or Oracle available).

-- TRIGGER: WHEN-NEW-FORM-INSTANCE  (form level)
BEGIN
  PM_ROLE.need('billing');
  SET_BLOCK_PROPERTY('INVOICES', INSERT_ALLOWED, PROPERTY_FALSE);
  SET_BLOCK_PROPERTY('INVOICES', UPDATE_ALLOWED, PROPERTY_FALSE);
  SET_BLOCK_PROPERTY('INVOICES', DELETE_ALLOWED, PROPERTY_FALSE);
  PM_ROLE.enable_item('CONTROL.PB_OVERDUE', 'batch');
  PM_ROLE.enable_item('CONTROL.PB_EXPIRE', 'batch');
  PM_LOV.refresh_group('RG_METHOD',
    'SELECT ''Ach'' LABEL, ''ACH'' VALUE FROM DUAL UNION ALL SELECT ''Card'', ''CARD'' FROM DUAL UNION ALL SELECT ''Cash'', ''CASH'' FROM DUAL UNION ALL SELECT ''Check'', ''CHECK'' FROM DUAL ORDER BY 1');
  PM_LOV.fill_list('CONTROL.PAY_METHOD', 'RG_METHOD');
  PM_NAV.goto_block('INVOICES');
  :INVOICES.POLICY_ID := TO_NUMBER(PM_NAV.take_global('PM_POLICY_ID'));
  IF :INVOICES.POLICY_ID IS NOT NULL THEN
    EXECUTE_QUERY;
  END IF;
END;

-- TRIGGER: ON-ERROR  (form level)
BEGIN
  IF ERROR_CODE = 40350 THEN
    PM_MSG.status('No invoices match the query.');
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
-- Nothing is saved from the INVOICES block; all changes go through package calls that commit themselves.
BEGIN
  PM_MSG.status('There is nothing to save here. Use Record payment.');
END;

-- TRIGGER: KEY-ENTQRY  (form level)
BEGIN
  PM_NAV.query_block('INVOICES');
END;

-- TRIGGER: POST-FORM  (form level)
BEGIN
  PM_MSG.clear_status;
END;

-- TRIGGER: PRE-QUERY  (block INVOICES)
BEGIN
  IF :INVOICES.STATUS IS NOT NULL THEN
    :INVOICES.STATUS := PM_FMT.trim_upper(:INVOICES.STATUS);
  END IF;
END;

-- TRIGGER: POST-QUERY  (block INVOICES)
BEGIN
  :CONTROL.AMOUNT_TEXT := PM_FMT.money_text(:INVOICES.AMOUNT);
  :CONTROL.DUE_TEXT := PM_FMT.date_text(:INVOICES.DUE_DATE);
  IF :INVOICES.STATUS = 'OVERDUE' THEN
    SET_ITEM_INSTANCE_PROPERTY('INVOICES.STATUS', CURRENT_RECORD, VISUAL_ATTRIBUTE, 'VA_OVERDUE');
    :CONTROL.DAYS_LATE := TRUNC(SYSDATE) - :INVOICES.DUE_DATE;
  ELSE
    :CONTROL.DAYS_LATE := 0;
  END IF;
END;

-- TRIGGER: WHEN-NEW-RECORD-INSTANCE  (block INVOICES)
BEGIN
  IF :INVOICES.STATUS IN ('OPEN', 'OVERDUE') THEN
    SET_ITEM_PROPERTY('CONTROL.PB_PAY', ENABLED, PROPERTY_TRUE);
  ELSE
    SET_ITEM_PROPERTY('CONTROL.PB_PAY', ENABLED, PROPERTY_FALSE);
  END IF;
  :CONTROL.PAY_AMT := NULL;
END;

-- TRIGGER: WHEN-VALIDATE-ITEM  (item CONTROL.PAY_AMT)
BEGIN
  IF :CONTROL.PAY_AMT IS NOT NULL THEN
    IF :CONTROL.PAY_AMT <= 0 THEN
      PM_MSG.raise_form_failure_msg('Amount must be greater than zero.');
    ELSIF :CONTROL.PAY_AMT > :INVOICES.AMOUNT THEN
      PM_MSG.raise_form_failure_msg('Amount is more than the invoice total.');
    END IF;
  END IF;
END;

-- TRIGGER: WHEN-LIST-CHANGED  (item CONTROL.PAY_METHOD)
BEGIN
  IF :CONTROL.PAY_METHOD = 'CASH' AND :CONTROL.PAY_AMT > 10000 THEN
    PM_MSG.warn('Large cash payment. Check the reporting rules before posting.');
  END IF;
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_PAY)
BEGIN
  PM_ROLE.need('billing');
  IF :CONTROL.PAY_AMT IS NULL OR :CONTROL.PAY_METHOD IS NULL THEN
    PM_MSG.raise_form_failure_msg('Enter an amount and a payment method.');
  END IF;
  IF NOT PM_MSG.confirm('Post ' || PM_FMT.money_text(:CONTROL.PAY_AMT) || ' to invoice '
                        || TO_CHAR(:INVOICES.INVOICE_ID) || '?') THEN
    RETURN;
  END IF;
  pm_billing.record_payment(:INVOICES.INVOICE_ID, :CONTROL.PAY_AMT, :CONTROL.PAY_METHOD, :CONTROL.PAY_ID);
  PM_NAV.commit_server_work;
  PM_MSG.info('Payment ' || TO_CHAR(:CONTROL.PAY_ID) || ' posted.');
  PM_NAV.query_all('INVOICES');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_OVERDUE)
BEGIN
  PM_ROLE.need('batch');
  -- 15 = pm_billing.c_grace_days (Forms cannot reference a stored-package constant directly).
  IF NOT PM_MSG.confirm('Mark invoices more than 15'
                        || ' days past due as OVERDUE?') THEN
    RETURN;
  END IF;
  pm_billing.mark_overdue(:CONTROL.COUNT);
  PM_NAV.commit_server_work;
  PM_MSG.info(TO_CHAR(:CONTROL.COUNT) || ' invoice(s) marked overdue.');
  PM_NAV.query_all('INVOICES');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_EXPIRE)
BEGIN
  PM_ROLE.need('batch');
  IF NOT PM_MSG.confirm('Expire all active policies past their expiry date?') THEN
    RETURN;
  END IF;
  pm_billing.expire_policies(:CONTROL.COUNT);
  PM_NAV.commit_server_work;
  PM_MSG.info(TO_CHAR(:CONTROL.COUNT) || ' policy(ies) expired.');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_NIGHTLY)
DECLARE
  v_failed NUMBER;
BEGIN
  PM_ROLE.need('batch');
  IF NOT PM_MSG.confirm('Run the full nightly batch now?') THEN
    RETURN;
  END IF;
  pm_batch.run_nightly(NULL, v_failed);
  PM_NAV.commit_server_work;
  PM_MSG.info('Nightly batch finished. Steps failed: ' || TO_CHAR(v_failed) || '.');
  PM_NAV.query_all('INVOICES');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_CLOSE)
BEGIN
  PM_NAV.exit_with_check;
END;

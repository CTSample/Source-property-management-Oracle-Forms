-- PM_CUSTOMER_triggers.sql  -- trigger text for form PM_CUSTOMER (block CUSTOMERS, table PM_CUSTOMERS)
-- CHECKED AGAINST plsql/*.pks (by reading, not by compiling):
--   pm_customers_pkg.save_customer (18 arguments), risk_tier_for, deactivate, reactivate, active_policy_count
--   pm_validation.valid_email / valid_phone / valid_postal_code (RETURN NUMBER, 1 = valid, 0 = not valid)
-- Library PM_LIB (PM_MSG, PM_FMT, PM_ROLE, PM_ERR, PM_LOV, PM_NAV) is attached.
-- READABLE SOURCE ONLY: not compiled, not run in Forms 6i.

-------------------------------------------------------------------------------
-- PROGRAM UNITS (form level)
-------------------------------------------------------------------------------
-- PROGRAM UNIT: PROCEDURE refresh_header
PROCEDURE refresh_header IS
BEGIN
  IF :CUSTOMERS.CUSTOMER_ID IS NULL THEN
    :CONTROL.FULL_NAME := NULL;
    :CONTROL.ACTIVE_POLICIES := NULL;
  ELSE
    :CONTROL.FULL_NAME := :CUSTOMERS.LAST_NAME || ', ' || :CUSTOMERS.FIRST_NAME
                          || '  (' || :CUSTOMERS.CUSTOMER_NUMBER || ')';
    :CONTROL.ACTIVE_POLICIES := 'Active policies: '
                          || TO_CHAR(pm_customers_pkg.active_policy_count(:CUSTOMERS.CUSTOMER_ID));
  END IF;
END;

-- PROGRAM UNIT: PROCEDURE set_button_state
-- Buttons follow the role and the state of the current row.
PROCEDURE set_button_state IS
  v_saved  BOOLEAN := (:CUSTOMERS.CUSTOMER_ID IS NOT NULL);
  v_active BOOLEAN := (NVL(:CUSTOMERS.STATUS, 'ACTIVE') = 'ACTIVE');
BEGIN
  IF v_saved AND PM_ROLE.can('policies') THEN
    SET_ITEM_PROPERTY('CONTROL.PB_POLICIES', ENABLED, PROPERTY_TRUE);
  ELSE
    SET_ITEM_PROPERTY('CONTROL.PB_POLICIES', ENABLED, PROPERTY_FALSE);
  END IF;
  IF v_saved AND v_active AND PM_ROLE.can('policies.write') THEN
    SET_ITEM_PROPERTY('CONTROL.PB_QUOTE', ENABLED, PROPERTY_TRUE);
  ELSE
    SET_ITEM_PROPERTY('CONTROL.PB_QUOTE', ENABLED, PROPERTY_FALSE);
  END IF;
  IF v_saved AND v_active AND PM_ROLE.can('customers.write') THEN
    SET_ITEM_PROPERTY('CONTROL.PB_DEACTIVATE', ENABLED, PROPERTY_TRUE);
  ELSE
    SET_ITEM_PROPERTY('CONTROL.PB_DEACTIVATE', ENABLED, PROPERTY_FALSE);
  END IF;
  IF v_saved AND NOT v_active AND PM_ROLE.can('customers.write') THEN
    SET_ITEM_PROPERTY('CONTROL.PB_REACTIVATE', ENABLED, PROPERTY_TRUE);
  ELSE
    SET_ITEM_PROPERTY('CONTROL.PB_REACTIVATE', ENABLED, PROPERTY_FALSE);
  END IF;
END;

-- PROGRAM UNIT: PROCEDURE preview_tier
-- Immediate feedback on the tier; the server computes the stored value again on save.
PROCEDURE preview_tier IS
BEGIN
  :CUSTOMERS.RISK_TIER := pm_customers_pkg.risk_tier_for(:CUSTOMERS.CREDIT_SCORE);
  IF :CUSTOMERS.RISK_TIER = 'PREFERRED' THEN
    SET_ITEM_PROPERTY('CUSTOMERS.RISK_TIER', VISUAL_ATTRIBUTE, 'VA_TIER_PREFERRED');
  ELSIF :CUSTOMERS.RISK_TIER = 'SUBSTANDARD' THEN
    SET_ITEM_PROPERTY('CUSTOMERS.RISK_TIER', VISUAL_ATTRIBUTE, 'VA_TIER_SUBSTANDARD');
  ELSE
    SET_ITEM_PROPERTY('CUSTOMERS.RISK_TIER', VISUAL_ATTRIBUTE, 'VA_TIER_STANDARD');
  END IF;
END;

-- PROGRAM UNIT: PROCEDURE company_enabled
PROCEDURE company_enabled IS
BEGIN
  IF :CUSTOMERS.CUSTOMER_TYPE = 'C' THEN
    SET_ITEM_PROPERTY('CUSTOMERS.COMPANY_NAME', ENABLED, PROPERTY_TRUE);
  ELSE
    SET_ITEM_PROPERTY('CUSTOMERS.COMPANY_NAME', ENABLED, PROPERTY_FALSE);
  END IF;
END;

-------------------------------------------------------------------------------
-- FORM LEVEL
-------------------------------------------------------------------------------
-- TRIGGER: WHEN-NEW-FORM-INSTANCE  (form level)
DECLARE
  v_mode VARCHAR2(10) := PM_NAV.take_global('PM_CUSTOMER_MODE');
  v_id   NUMBER       := TO_NUMBER(PM_NAV.take_global('PM_CUSTOMER_ID'));
BEGIN
  PM_ROLE.need('customers');
  SET_WINDOW_PROPERTY(FORMS_MDI_WINDOW, WINDOW_STATE, MAXIMIZE);
  PM_ROLE.protect_block('CUSTOMERS', 'customers.write');
  PM_ROLE.enable_item('CONTROL.PB_SAVE', 'customers.write');
  PM_ROLE.enable_item('CONTROL.PB_NEW', 'customers.write');
  PM_LOV.refresh_group('RG_STATE',
    'SELECT state_name LABEL, state_code VALUE FROM pm_states ORDER BY state_name');
  PM_LOV.fill_list('CUSTOMERS.STATE', 'RG_STATE');
  PM_NAV.goto_block('CUSTOMERS');

  IF v_mode = 'NEW' THEN
    PM_ROLE.need('customers.write');
    CREATE_RECORD;
    PM_MSG.status('Enter the new customer and press Save.');
  ELSIF v_id IS NOT NULL THEN
    SET_BLOCK_PROPERTY('CUSTOMERS', DEFAULT_WHERE, 'customer_id = ' || TO_CHAR(v_id));
    GO_BLOCK('CUSTOMERS');
    EXECUTE_QUERY;
    SET_BLOCK_PROPERTY('CUSTOMERS', DEFAULT_WHERE, '');
  ELSE
    PM_MSG.status('Customer maintenance ready. Press F7 to enter a query.');
  END IF;
  set_button_state;
END;

-- TRIGGER: ON-ERROR  (form level)
BEGIN
  IF ERROR_CODE = 40100 THEN
    PM_MSG.status('There is no previous record.');
  ELSIF ERROR_CODE = 40350 THEN
    PM_MSG.status('No records match the query.');
  ELSIF ERROR_CODE = 40401 THEN
    PM_MSG.status('There are no changes to save.');
  ELSE
    PM_ERR.handle_on_error;
  END IF;
END;

-- TRIGGER: ON-MESSAGE  (form level)
BEGIN
  IF MESSAGE_CODE = 40350 THEN
    PM_MSG.status('Query caused no records to be retrieved.');
  ELSIF MESSAGE_TYPE = 'FRM' AND MESSAGE_CODE IN (40400, 40406) THEN
    PM_MSG.status('Changes saved.');
  ELSE
    MESSAGE(MESSAGE_TEXT);
  END IF;
END;

-- TRIGGER: KEY-EXIT  (form level)
BEGIN
  PM_NAV.exit_with_check;
END;

-- TRIGGER: KEY-CLRFRM  (form level)
BEGIN
  IF PM_NAV.has_changes THEN
    IF NOT PM_MSG.confirm('Discard unsaved changes?') THEN
      RAISE FORM_TRIGGER_FAILURE;
    END IF;
  END IF;
  CLEAR_FORM(NO_VALIDATE);
END;

-- TRIGGER: KEY-ENTQRY  (form level)
BEGIN
  PM_NAV.query_block('CUSTOMERS');
END;

-- TRIGGER: KEY-EXEQRY  (form level)
BEGIN
  EXECUTE_QUERY;
  IF NOT FORM_SUCCESS THEN
    RAISE FORM_TRIGGER_FAILURE;
  END IF;
END;

-- TRIGGER: KEY-CREREC  (form level)
BEGIN
  PM_ROLE.need('customers.write');
  CREATE_RECORD;
END;

-- TRIGGER: KEY-DELREC  (form level)
BEGIN
  PM_MSG.warn('Customers cannot be deleted. Use Deactivate instead.');
  RAISE FORM_TRIGGER_FAILURE;
END;

-- TRIGGER: KEY-COMMIT  (form level)
-- Saving goes through the package, so the standard INSERT/UPDATE DML is replaced by ON-INSERT / ON-UPDATE.
BEGIN
  PM_ROLE.need('customers.write');
  IF :SYSTEM.CURSOR_BLOCK <> 'CUSTOMERS' THEN
    PM_NAV.goto_block('CUSTOMERS');
  END IF;
  VALIDATE(RECORD_SCOPE);
  IF NOT FORM_SUCCESS THEN
    RAISE FORM_TRIGGER_FAILURE;
  END IF;
  COMMIT_FORM;
  IF FORM_SUCCESS THEN
    refresh_header;
    set_button_state;
    PM_MSG.status('Customer ' || :CUSTOMERS.CUSTOMER_NUMBER || ' saved. Risk tier: ' || :CUSTOMERS.RISK_TIER);
  END IF;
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

-------------------------------------------------------------------------------
-- BLOCK LEVEL: CUSTOMERS
-------------------------------------------------------------------------------
-- TRIGGER: PRE-QUERY  (block CUSTOMERS)
BEGIN
  :CUSTOMERS.LAST_NAME := PM_FMT.trim_upper(:CUSTOMERS.LAST_NAME);
  IF :CUSTOMERS.LAST_NAME IS NOT NULL AND INSTR(:CUSTOMERS.LAST_NAME, '%') = 0 THEN
    :CUSTOMERS.LAST_NAME := :CUSTOMERS.LAST_NAME || '%';
  END IF;
END;

-- TRIGGER: POST-QUERY  (block CUSTOMERS)
BEGIN
  IF :CUSTOMERS.STATUS = 'INACTIVE' THEN
    SET_ITEM_INSTANCE_PROPERTY('CUSTOMERS.LAST_NAME', CURRENT_RECORD, VISUAL_ATTRIBUTE, 'VA_INACTIVE');
  END IF;
  refresh_header;
END;

-- TRIGGER: WHEN-CREATE-RECORD  (block CUSTOMERS)
BEGIN
  :CUSTOMERS.STATUS := 'ACTIVE';
  :CUSTOMERS.CUSTOMER_TYPE := 'I';
  :CUSTOMERS.RISK_TIER := 'STANDARD';
  :CUSTOMERS.OCCUPATION := NULL;
  company_enabled;
  SET_ITEM_PROPERTY('CUSTOMERS.FIRST_NAME', ENABLED, PROPERTY_TRUE);
END;

-- TRIGGER: WHEN-NEW-RECORD-INSTANCE  (block CUSTOMERS)
BEGIN
  company_enabled;
  set_button_state;
  refresh_header;
END;

-- TRIGGER: PRE-INSERT  (block CUSTOMERS)
-- The package assigns the primary key and the customer number; nothing is generated in the form.
BEGIN
  PM_ROLE.need('customers.write');
  IF :CUSTOMERS.CUSTOMER_TYPE = 'C' AND PM_FMT.is_blank(:CUSTOMERS.COMPANY_NAME) THEN
    PM_MSG.raise_form_failure_msg('A commercial customer needs a company name.');
  END IF;
  IF PM_FMT.is_blank(:CUSTOMERS.LAST_NAME) OR PM_FMT.is_blank(:CUSTOMERS.FIRST_NAME) THEN
    PM_MSG.raise_form_failure_msg('First name and last name are required.');
  END IF;
END;

-- TRIGGER: ON-INSERT  (block CUSTOMERS)
-- CUSTOMER_ID is NULL here, so the package creates the row and returns the new key, number and tier.
DECLARE
  v_number VARCHAR2(10);
  v_tier   VARCHAR2(12);
BEGIN
  pm_customers_pkg.save_customer(:CUSTOMERS.CUSTOMER_ID, v_number,
                             :CUSTOMERS.CUSTOMER_TYPE, :CUSTOMERS.FIRST_NAME, :CUSTOMERS.LAST_NAME,
                             :CUSTOMERS.COMPANY_NAME, :CUSTOMERS.EMAIL, :CUSTOMERS.PHONE,
                             :CUSTOMERS.MOBILE, :CUSTOMERS.ADDRESS, :CUSTOMERS.ADDRESS2,
                             :CUSTOMERS.CITY, :CUSTOMERS.STATE, :CUSTOMERS.ZIP,
                             :CUSTOMERS.CREDIT_SCORE, :CUSTOMERS.ANNUAL_INCOME,
                             :CUSTOMERS.OCCUPATION, v_tier);
  :CUSTOMERS.CUSTOMER_NUMBER := v_number;
  :CUSTOMERS.RISK_TIER := v_tier;
END;

-- TRIGGER: ON-UPDATE  (block CUSTOMERS)
DECLARE
  v_number VARCHAR2(10);
  v_tier   VARCHAR2(12);
BEGIN
  pm_customers_pkg.save_customer(:CUSTOMERS.CUSTOMER_ID, v_number,
                             :CUSTOMERS.CUSTOMER_TYPE, :CUSTOMERS.FIRST_NAME, :CUSTOMERS.LAST_NAME,
                             :CUSTOMERS.COMPANY_NAME, :CUSTOMERS.EMAIL, :CUSTOMERS.PHONE,
                             :CUSTOMERS.MOBILE, :CUSTOMERS.ADDRESS, :CUSTOMERS.ADDRESS2,
                             :CUSTOMERS.CITY, :CUSTOMERS.STATE, :CUSTOMERS.ZIP,
                             :CUSTOMERS.CREDIT_SCORE, :CUSTOMERS.ANNUAL_INCOME,
                             :CUSTOMERS.OCCUPATION, v_tier);
  :CUSTOMERS.CUSTOMER_NUMBER := v_number;
  :CUSTOMERS.RISK_TIER := v_tier;
END;

-- TRIGGER: ON-DELETE  (block CUSTOMERS)
BEGIN
  PM_MSG.warn('Customers cannot be deleted.');
  RAISE FORM_TRIGGER_FAILURE;
END;

-- TRIGGER: WHEN-REMOVE-RECORD  (block CUSTOMERS)
BEGIN
  :CONTROL.FULL_NAME := NULL;
  :CONTROL.ACTIVE_POLICIES := NULL;
END;

-------------------------------------------------------------------------------
-- ITEM LEVEL
-------------------------------------------------------------------------------
-- TRIGGER: WHEN-RADIO-CHANGED  (item CUSTOMERS.CUSTOMER_TYPE)
BEGIN
  company_enabled;
  IF :CUSTOMERS.CUSTOMER_TYPE <> 'C' THEN
    :CUSTOMERS.COMPANY_NAME := NULL;
  END IF;
END;

-- TRIGGER: WHEN-VALIDATE-ITEM  (item CUSTOMERS.FIRST_NAME)
BEGIN
  PM_FMT.normalise_item('CUSTOMERS.FIRST_NAME');
  IF PM_FMT.is_blank(:CUSTOMERS.FIRST_NAME) THEN
    PM_MSG.raise_form_failure_msg('First name is required.');
  END IF;
END;

-- TRIGGER: WHEN-VALIDATE-ITEM  (item CUSTOMERS.LAST_NAME)
BEGIN
  PM_FMT.normalise_item('CUSTOMERS.LAST_NAME');
  IF PM_FMT.is_blank(:CUSTOMERS.LAST_NAME) THEN
    PM_MSG.raise_form_failure_msg('Last name is required.');
  END IF;
END;

-- TRIGGER: WHEN-VALIDATE-ITEM  (item CUSTOMERS.EMAIL)
BEGIN
  PM_FMT.normalise_item('CUSTOMERS.EMAIL');
  IF :CUSTOMERS.EMAIL IS NOT NULL THEN
    IF pm_validation.valid_email(:CUSTOMERS.EMAIL) = 0 THEN
      PM_MSG.raise_form_failure_msg('Email address is not valid.');
    END IF;
  END IF;
END;

-- TRIGGER: WHEN-VALIDATE-ITEM  (item CUSTOMERS.PHONE)
BEGIN
  PM_FMT.normalise_item('CUSTOMERS.PHONE');
  IF :CUSTOMERS.PHONE IS NOT NULL THEN
    IF pm_validation.valid_phone(:CUSTOMERS.PHONE) = 0 THEN
      PM_MSG.raise_form_failure_msg('Phone number is not valid.');
    END IF;
  END IF;
END;

-- TRIGGER: WHEN-VALIDATE-ITEM  (item CUSTOMERS.MOBILE)
BEGIN
  PM_FMT.normalise_item('CUSTOMERS.MOBILE');
  IF :CUSTOMERS.MOBILE IS NOT NULL THEN
    IF pm_validation.valid_phone(:CUSTOMERS.MOBILE) = 0 THEN
      PM_MSG.raise_form_failure_msg('Mobile number is not valid.');
    END IF;
  END IF;
END;

-- TRIGGER: WHEN-VALIDATE-ITEM  (item CUSTOMERS.ZIP)
BEGIN
  PM_FMT.normalise_item('CUSTOMERS.ZIP');
  IF :CUSTOMERS.ZIP IS NOT NULL THEN
    IF pm_validation.valid_postal_code(:CUSTOMERS.ZIP) = 0 THEN
      PM_MSG.raise_form_failure_msg('Postal code is not valid.');
    END IF;
  END IF;
END;

-- TRIGGER: WHEN-VALIDATE-ITEM  (item CUSTOMERS.STATE)
BEGIN
  :CUSTOMERS.STATE := PM_FMT.trim_upper(:CUSTOMERS.STATE);
  IF :CUSTOMERS.STATE IS NOT NULL AND LENGTH(:CUSTOMERS.STATE) <> 2 THEN
    PM_MSG.raise_form_failure_msg('State must be a two letter code.');
  END IF;
END;

-- TRIGGER: WHEN-VALIDATE-ITEM  (item CUSTOMERS.CREDIT_SCORE)
BEGIN
  IF :CUSTOMERS.CREDIT_SCORE IS NOT NULL
     AND (:CUSTOMERS.CREDIT_SCORE < 300 OR :CUSTOMERS.CREDIT_SCORE > 850) THEN
    PM_MSG.raise_form_failure_msg('Credit score must be between 300 and 850.');
  END IF;
  preview_tier;
END;

-- TRIGGER: WHEN-VALIDATE-ITEM  (item CUSTOMERS.ANNUAL_INCOME)
BEGIN
  IF :CUSTOMERS.ANNUAL_INCOME IS NOT NULL AND :CUSTOMERS.ANNUAL_INCOME < 0 THEN
    PM_MSG.raise_form_failure_msg('Annual income cannot be negative.');
  END IF;
END;

-- TRIGGER: KEY-LISTVAL  (item CUSTOMERS.STATE)
BEGIN
  IF PM_LOV.pick('LOV_STATE') THEN
    NULL; -- LOV return items copy the value into CUSTOMERS.STATE
  END IF;
END;

-------------------------------------------------------------------------------
-- BUTTONS (block CONTROL)
-------------------------------------------------------------------------------
-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_SAVE)
BEGIN
  PM_NAV.save_changes;
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_CANCEL)
BEGIN
  PM_NAV.exit_with_check;
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_NEW)
BEGIN
  PM_NAV.new_record('CUSTOMERS');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_QUERY)
BEGIN
  PM_NAV.query_all('CUSTOMERS');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_DEACTIVATE)
BEGIN
  PM_ROLE.need('customers.write');
  IF :CUSTOMERS.CUSTOMER_ID IS NULL THEN
    PM_MSG.warn('Save or query a customer first.');
    RAISE FORM_TRIGGER_FAILURE;
  END IF;
  IF NOT PM_MSG.confirm('Deactivate customer ' || :CUSTOMERS.CUSTOMER_NUMBER || '?') THEN
    RAISE FORM_TRIGGER_FAILURE;
  END IF;
  pm_customers_pkg.deactivate(:CUSTOMERS.CUSTOMER_ID);
  PM_NAV.commit_server_work;
  :CUSTOMERS.STATUS := 'INACTIVE';
  SET_RECORD_PROPERTY(CURRENT_RECORD, 'CUSTOMERS', STATUS, QUERY_STATUS);
  set_button_state;
  PM_MSG.status('Customer deactivated.');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_REACTIVATE)
BEGIN
  PM_ROLE.need('customers.write');
  IF :CUSTOMERS.CUSTOMER_ID IS NULL THEN
    PM_MSG.warn('Save or query a customer first.');
    RAISE FORM_TRIGGER_FAILURE;
  END IF;
  pm_customers_pkg.reactivate(:CUSTOMERS.CUSTOMER_ID);
  PM_NAV.commit_server_work;
  :CUSTOMERS.STATUS := 'ACTIVE';
  SET_RECORD_PROPERTY(CURRENT_RECORD, 'CUSTOMERS', STATUS, QUERY_STATUS);
  set_button_state;
  PM_MSG.status('Customer reactivated.');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_POLICIES)
BEGIN
  IF :CUSTOMERS.CUSTOMER_ID IS NULL THEN
    PM_MSG.warn('Save or query a customer first.');
    RAISE FORM_TRIGGER_FAILURE;
  END IF;
  COPY(TO_CHAR(:CUSTOMERS.CUSTOMER_ID), 'GLOBAL.PM_CUSTOMER_ID');
  COPY('QUERY', 'GLOBAL.PM_POLICY_MODE');
  PM_NAV.open_form_checked('PM_POLICY', 'policies');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_QUOTE)
BEGIN
  IF :CUSTOMERS.CUSTOMER_ID IS NULL THEN
    PM_MSG.warn('Save or query a customer first.');
    RAISE FORM_TRIGGER_FAILURE;
  END IF;
  COPY(TO_CHAR(:CUSTOMERS.CUSTOMER_ID), 'GLOBAL.PM_CUSTOMER_ID');
  COPY('NEW', 'GLOBAL.PM_POLICY_MODE');
  PM_NAV.open_form_checked('PM_POLICY', 'policies.write');
END;

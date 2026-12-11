-- PM_MORATORIUM_triggers.sql  -- trigger text for form PM_MORATORIUM (tabs Moratoriums / Rate Tables)
-- CHECKED AGAINST plsql/*.pks (by reading, not by compiling):
--   pm_underwriting.save_moratorium(p_moratorium_id IN OUT, p_name, p_mor_type, p_state,
--                                   p_product_code, p_reason, p_start_date, p_end_date)
--   pm_underwriting.lift_moratorium(p_moratorium_id)
--   pm_underwriting.is_blocked(p_state, p_product, p_business, p_on_date DEFAULT NULL) RETURN NUMBER
--   pm_policies_pkg.calc_premium(p_value, p_product, p_year_built, p_deductible) RETURN NUMBER
-- Library PM_LIB attached. READABLE SOURCE ONLY: not compiled, not run in Forms 6i.

-------------------------------------------------------------------------------
-- PROGRAM UNITS
-------------------------------------------------------------------------------
-- PROGRAM UNIT: PROCEDURE requery_moratoriums
PROCEDURE requery_moratoriums IS
BEGIN
  IF NVL(:MOR_CONTROL.SHOW_INACTIVE, 0) = 1 THEN
    SET_BLOCK_PROPERTY('MORATORIUMS', DEFAULT_WHERE, '');
  ELSE
    SET_BLOCK_PROPERTY('MORATORIUMS', DEFAULT_WHERE, 'active_flag = ''Y''');
  END IF;
  GO_BLOCK('MORATORIUMS');
  EXECUTE_QUERY;
END;

-- PROGRAM UNIT: PROCEDURE lift_button_state
PROCEDURE lift_button_state IS
BEGIN
  IF :MORATORIUMS.MORATORIUM_ID IS NOT NULL AND :MORATORIUMS.ACTIVE_FLAG = 'Y'
     AND PM_ROLE.can('policies.write') THEN
    SET_ITEM_PROPERTY('MOR_CONTROL.PB_LIFT', ENABLED, PROPERTY_TRUE);
  ELSE
    SET_ITEM_PROPERTY('MOR_CONTROL.PB_LIFT', ENABLED, PROPERTY_FALSE);
  END IF;
END;

-- PROGRAM UNIT: PROCEDURE save_current
-- Shared by ON-INSERT and ON-UPDATE: the package validates and writes; the form sends values only.
PROCEDURE save_current IS
  v_id NUMBER := :MORATORIUMS.MORATORIUM_ID;
BEGIN
  pm_underwriting.save_moratorium(v_id, :MORATORIUMS.NAME, :MORATORIUMS.MOR_TYPE,
                                  :MORATORIUMS.STATE, :MORATORIUMS.PRODUCT_CODE,
                                  :MORATORIUMS.REASON, :MORATORIUMS.START_DATE,
                                  :MORATORIUMS.END_DATE);
  :MORATORIUMS.MORATORIUM_ID := v_id;
  :MORATORIUMS.ACTIVE_FLAG := NVL(:MORATORIUMS.ACTIVE_FLAG, 'Y');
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
DECLARE
  v_tab VARCHAR2(12) := NVL(PM_NAV.take_global('PM_UW_TAB'), 'MORATORIUM');
BEGIN
  PM_ROLE.need('policies');
  SET_WINDOW_PROPERTY(FORMS_MDI_WINDOW, WINDOW_STATE, MAXIMIZE);
  PM_ROLE.protect_block('MORATORIUMS', 'policies.write');
  SET_BLOCK_PROPERTY('MORATORIUMS', DELETE_ALLOWED, PROPERTY_FALSE);
  SET_BLOCK_PROPERTY('RATES', INSERT_ALLOWED, PROPERTY_FALSE);
  SET_BLOCK_PROPERTY('RATES', UPDATE_ALLOWED, PROPERTY_FALSE);
  SET_BLOCK_PROPERTY('RATES', DELETE_ALLOWED, PROPERTY_FALSE);
  PM_ROLE.enable_item('MOR_CONTROL.PB_NEW', 'policies.write');
  PM_ROLE.enable_item('MOR_CONTROL.PB_SAVE', 'policies.write');

  PM_LOV.refresh_group('RG_STATE',
    'SELECT state_name LABEL, state_code VALUE FROM pm_states ORDER BY state_name');
  PM_LOV.fill_list('MORATORIUMS.STATE', 'RG_STATE');
  PM_LOV.fill_list('MOR_CONTROL.TEST_STATE', 'RG_STATE');
  -- Product is a text item with LOV_PRODUCT; blank means every product in the state. (A poplist
  -- cannot hold a NULL element populated from a record group in Forms 6i.)
  PM_LOV.attach('LOV_PRODUCT', 'RG_PRODUCT_LOV',
    'SELECT product_code, product_name FROM pm_products ORDER BY product_code');
  PM_LOV.refresh_group('RG_PRODUCT',
    'SELECT product_name LABEL, product_code VALUE FROM pm_products ORDER BY 1');
  PM_LOV.fill_list('MOR_CONTROL.TEST_PRODUCT', 'RG_PRODUCT');

  :MOR_CONTROL.SHOW_INACTIVE := 0;
  requery_moratoriums;
  GO_BLOCK('RATES');
  EXECUTE_QUERY;

  IF v_tab = 'RATES' THEN
    SET_CANVAS_PROPERTY('C_UW_TAB', TOPMOST_TAB_PAGE, 'TP_RATES');
    GO_BLOCK('RATES');
  ELSE
    SET_CANVAS_PROPERTY('C_UW_TAB', TOPMOST_TAB_PAGE, 'TP_MORATORIUM');
    GO_BLOCK('MORATORIUMS');
  END IF;
END;

-- TRIGGER: WHEN-TAB-PAGE-CHANGED  (form level)
BEGIN
  IF GET_CANVAS_PROPERTY('C_UW_TAB', TOPMOST_TAB_PAGE) = 'TP_RATES' THEN
    GO_BLOCK('RATES');
  ELSE
    GO_BLOCK('MORATORIUMS');
  END IF;
END;

-- TRIGGER: ON-ERROR  (form level)
BEGIN
  IF ERROR_CODE = 40350 THEN
    PM_MSG.status('No moratoriums match.');
  ELSIF ERROR_CODE = 40401 THEN
    PM_MSG.status('There are no changes to save.');
  ELSE
    PM_ERR.handle_on_error;
  END IF;
END;

-- TRIGGER: KEY-EXIT  (form level)
BEGIN
  PM_NAV.exit_with_check;
END;

-- TRIGGER: KEY-COMMIT  (form level)
BEGIN
  PM_ROLE.need('policies.write');
  COMMIT_FORM;
  IF FORM_SUCCESS THEN
    PM_MSG.status('Moratoriums saved.');
    lift_button_state;
  END IF;
END;

-- TRIGGER: KEY-DELREC  (form level)
BEGIN
  PM_MSG.warn('Moratoriums are lifted, not deleted, so the history is kept.');
  RAISE FORM_TRIGGER_FAILURE;
END;

-------------------------------------------------------------------------------
-- BLOCK MORATORIUMS
-------------------------------------------------------------------------------
-- TRIGGER: WHEN-CREATE-RECORD  (block MORATORIUMS)
BEGIN
  :MORATORIUMS.MOR_TYPE := 'NEW_BUSINESS';
  :MORATORIUMS.START_DATE := TRUNC(SYSDATE);
  :MORATORIUMS.ACTIVE_FLAG := 'Y';
END;

-- TRIGGER: WHEN-NEW-RECORD-INSTANCE  (block MORATORIUMS)
BEGIN
  lift_button_state;
  IF :MORATORIUMS.ACTIVE_FLAG = 'N' THEN
    -- A lifted moratorium is history: show it, do not edit it.
    SET_ITEM_INSTANCE_PROPERTY('MORATORIUMS.NAME', CURRENT_RECORD, UPDATE_ALLOWED, PROPERTY_FALSE);
    SET_ITEM_INSTANCE_PROPERTY('MORATORIUMS.START_DATE', CURRENT_RECORD, UPDATE_ALLOWED, PROPERTY_FALSE);
    SET_ITEM_INSTANCE_PROPERTY('MORATORIUMS.END_DATE', CURRENT_RECORD, UPDATE_ALLOWED, PROPERTY_FALSE);
  END IF;
END;

-- TRIGGER: POST-QUERY  (block MORATORIUMS)
BEGIN
  IF :MORATORIUMS.ACTIVE_FLAG = 'N' THEN
    SET_ITEM_INSTANCE_PROPERTY('MORATORIUMS.NAME', CURRENT_RECORD, VISUAL_ATTRIBUTE, 'VA_INACTIVE');
  ELSIF :MORATORIUMS.START_DATE <= TRUNC(SYSDATE)
        AND (:MORATORIUMS.END_DATE IS NULL OR :MORATORIUMS.END_DATE >= TRUNC(SYSDATE)) THEN
    SET_ITEM_INSTANCE_PROPERTY('MORATORIUMS.NAME', CURRENT_RECORD, VISUAL_ATTRIBUTE, 'VA_ALERT');
  END IF;
END;

-- TRIGGER: WHEN-VALIDATE-RECORD  (block MORATORIUMS)
BEGIN
  IF PM_FMT.is_blank(:MORATORIUMS.NAME) THEN
    PM_MSG.raise_form_failure_msg('Name is required.');
  END IF;
  IF :MORATORIUMS.STATE IS NULL THEN
    PM_MSG.raise_form_failure_msg('State is required.');
  END IF;
  IF :MORATORIUMS.START_DATE IS NULL THEN
    PM_MSG.raise_form_failure_msg('From date is required.');
  END IF;
  IF :MORATORIUMS.END_DATE IS NOT NULL AND :MORATORIUMS.END_DATE < :MORATORIUMS.START_DATE THEN
    PM_MSG.raise_form_failure_msg('To date is before From date.');
  END IF;
END;

-- TRIGGER: KEY-LISTVAL  (item MORATORIUMS.PRODUCT_CODE)
BEGIN
  IF PM_LOV.pick('LOV_PRODUCT') THEN
    NULL; -- LOV return item copies the code into MORATORIUMS.PRODUCT_CODE
  END IF;
END;

-- TRIGGER: WHEN-VALIDATE-ITEM  (item MORATORIUMS.PRODUCT_CODE)
DECLARE
  v_count NUMBER;
BEGIN
  :MORATORIUMS.PRODUCT_CODE := PM_FMT.trim_upper(:MORATORIUMS.PRODUCT_CODE);
  IF :MORATORIUMS.PRODUCT_CODE IS NOT NULL THEN
    SELECT COUNT(*) INTO v_count FROM PM_PRODUCTS WHERE product_code = :MORATORIUMS.PRODUCT_CODE;
    IF v_count = 0 THEN
      PM_MSG.raise_form_failure_msg('Unknown product. Press F9 for the list, or leave blank for all.');
    END IF;
  END IF;
END;

-- TRIGGER: ON-INSERT  (block MORATORIUMS)
BEGIN
  save_current;
END;

-- TRIGGER: ON-UPDATE  (block MORATORIUMS)
BEGIN
  save_current;
END;

-- TRIGGER: ON-DELETE  (block MORATORIUMS)
BEGIN
  PM_MSG.warn('Moratoriums cannot be deleted.');
  RAISE FORM_TRIGGER_FAILURE;
END;

-------------------------------------------------------------------------------
-- BLOCK RATES
-------------------------------------------------------------------------------
-- TRIGGER: POST-QUERY  (block RATES)
BEGIN
  :RATES.SAMPLE_PREMIUM := pm_policies_pkg.calc_premium(300000, :RATES.PRODUCT_CODE, 1990, 1000);
END;

-------------------------------------------------------------------------------
-- BUTTONS
-------------------------------------------------------------------------------
-- TRIGGER: WHEN-BUTTON-PRESSED  (item MOR_CONTROL.PB_NEW)
BEGIN
  PM_ROLE.need('policies.write');
  GO_BLOCK('MORATORIUMS');
  LAST_RECORD;
  CREATE_RECORD;
  GO_ITEM('MORATORIUMS.NAME');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item MOR_CONTROL.PB_SAVE)
BEGIN
  DO_KEY('COMMIT_FORM');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item MOR_CONTROL.PB_LIFT)
BEGIN
  PM_ROLE.need('policies.write');
  IF PM_NAV.has_changes THEN
    PM_MSG.warn('Save or discard your changes before lifting a moratorium.');
    RAISE FORM_TRIGGER_FAILURE;
  END IF;
  IF :MORATORIUMS.MORATORIUM_ID IS NULL OR :MORATORIUMS.ACTIVE_FLAG <> 'Y' THEN
    PM_MSG.warn('Select an active moratorium.');
    RAISE FORM_TRIGGER_FAILURE;
  END IF;
  IF NOT PM_MSG.confirm('Lift "' || :MORATORIUMS.NAME || '" from today?') THEN
    RAISE FORM_TRIGGER_FAILURE;
  END IF;
  pm_underwriting.lift_moratorium(:MORATORIUMS.MORATORIUM_ID);
  PM_NAV.commit_server_work;
  requery_moratoriums;
  PM_MSG.status('Moratorium lifted.');
END;

-- TRIGGER: WHEN-CHECKBOX-CHANGED  (item MOR_CONTROL.SHOW_INACTIVE)
BEGIN
  IF PM_NAV.has_changes THEN
    PM_MSG.warn('Save or discard your changes first.');
    :MOR_CONTROL.SHOW_INACTIVE := 1 - NVL(:MOR_CONTROL.SHOW_INACTIVE, 0);
    RAISE FORM_TRIGGER_FAILURE;
  END IF;
  requery_moratoriums;
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item MOR_CONTROL.PB_TEST)
-- Quick check the reference screen offers: is this state/product open for business today?
DECLARE
  v_new NUMBER;
  v_ren NUMBER;
  v_txt VARCHAR2(200);
BEGIN
  IF :MOR_CONTROL.TEST_STATE IS NULL OR :MOR_CONTROL.TEST_PRODUCT IS NULL THEN
    PM_MSG.warn('Choose a state and a product to check.');
    RAISE FORM_TRIGGER_FAILURE;
  END IF;
  v_new := pm_underwriting.is_blocked(:MOR_CONTROL.TEST_STATE, :MOR_CONTROL.TEST_PRODUCT, 'NEW_BUSINESS');
  v_ren := pm_underwriting.is_blocked(:MOR_CONTROL.TEST_STATE, :MOR_CONTROL.TEST_PRODUCT, 'RENEWAL');
  v_txt := :MOR_CONTROL.TEST_STATE || ' / ' || :MOR_CONTROL.TEST_PRODUCT || ': new business ';
  IF v_new = 1 THEN
    v_txt := v_txt || 'BLOCKED';
  ELSE
    v_txt := v_txt || 'open';
  END IF;
  v_txt := v_txt || ', renewals ';
  IF v_ren = 1 THEN
    v_txt := v_txt || 'BLOCKED';
  ELSE
    v_txt := v_txt || 'open';
  END IF;
  PM_MSG.info(v_txt || '.');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_CLOSE)
BEGIN
  PM_NAV.exit_with_check;
END;

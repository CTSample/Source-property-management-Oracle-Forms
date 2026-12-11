-- PM_CUST_SEARCH_triggers.sql  -- trigger text for form PM_CUST_SEARCH
-- CHECKED AGAINST plsql/pm_customers_pkg.pks (by reading, not by compiling):
--   search(p_customer_number, p_last_name, p_phone, p_zip, p_include_inactive) RETURN t_cursor
--   cursor columns: customer_id, customer_number, display_name, city, state, phone, risk_tier,
--                   status, active_policies
--   format_number(p_customer_id) RETURN VARCHAR2
-- Library PM_LIB attached. READABLE SOURCE ONLY: not compiled, not run in Forms 6i.

-------------------------------------------------------------------------------
-- PROGRAM UNITS
-------------------------------------------------------------------------------
-- PROGRAM UNIT: FUNCTION normalise_number
-- Accepts "CUS0000123", "cus123" or "123" and returns the stored form "CUS0000123".
FUNCTION normalise_number(p_text IN VARCHAR2) RETURN VARCHAR2 IS
  v_text VARCHAR2(20) := UPPER(LTRIM(RTRIM(p_text)));
  v_num  NUMBER;
BEGIN
  IF v_text IS NULL THEN
    RETURN NULL;
  END IF;
  IF SUBSTR(v_text, 1, 3) = 'CUS' THEN
    v_text := SUBSTR(v_text, 4);
  END IF;
  v_num := PM_FMT.to_number_safe(v_text);
  IF v_num IS NULL OR v_num <> TRUNC(v_num) OR v_num < 1 THEN
    PM_MSG.raise_form_failure_msg('Customer # must be CUS followed by up to 7 digits.');
  END IF;
  RETURN pm_customers_pkg.format_number(v_num);
END;

-- PROGRAM UNIT: PROCEDURE run_search
PROCEDURE run_search IS
  c          pm_customers_pkg.t_cursor;
  v_id       NUMBER;
  v_number   VARCHAR2(10);
  v_name     VARCHAR2(130);
  v_city     VARCHAR2(40);
  v_state    VARCHAR2(2);
  v_phone    VARCHAR2(20);
  v_tier     VARCHAR2(12);
  v_status   VARCHAR2(10);
  v_policies NUMBER;
  v_rows     NUMBER := 0;
BEGIN
  IF :CRITERIA.CUSTOMER_NUMBER IS NULL AND :CRITERIA.LAST_NAME IS NULL
     AND :CRITERIA.PHONE IS NULL AND :CRITERIA.ZIP IS NULL THEN
    IF NOT PM_MSG.confirm('No criteria entered. List the first 200 customers?') THEN
      RETURN;
    END IF;
  END IF;

  SET_APPLICATION_PROPERTY(CURSOR_STYLE, 'BUSY');
  GO_BLOCK('RESULTS');
  CLEAR_BLOCK(NO_VALIDATE);
  c := pm_customers_pkg.search(normalise_number(:CRITERIA.CUSTOMER_NUMBER),
                           :CRITERIA.LAST_NAME, :CRITERIA.PHONE, :CRITERIA.ZIP,
                           NVL(:CRITERIA.INCLUDE_INACTIVE, 0));
  LOOP
    FETCH c INTO v_id, v_number, v_name, v_city, v_state, v_phone, v_tier, v_status, v_policies;
    EXIT WHEN c%NOTFOUND;
    IF v_rows > 0 THEN
      NEXT_RECORD;
    END IF;
    :RESULTS.CUSTOMER_ID := v_id;
    :RESULTS.CUSTOMER_NUMBER := v_number;
    :RESULTS.DISPLAY_NAME := v_name;
    :RESULTS.CITY := v_city;
    :RESULTS.STATE := v_state;
    :RESULTS.PHONE := v_phone;
    :RESULTS.RISK_TIER := v_tier;
    :RESULTS.STATUS := v_status;
    :RESULTS.ACTIVE_POLICIES := v_policies;
    IF v_status = 'INACTIVE' THEN
      SET_ITEM_INSTANCE_PROPERTY('RESULTS.DISPLAY_NAME', CURRENT_RECORD, VISUAL_ATTRIBUTE, 'VA_INACTIVE');
    END IF;
    IF v_tier = 'SUBSTANDARD' THEN
      SET_ITEM_INSTANCE_PROPERTY('RESULTS.RISK_TIER', CURRENT_RECORD, VISUAL_ATTRIBUTE, 'VA_TIER_SUBSTANDARD');
    END IF;
    -- Rows are display only: keep them in QUERY status so leaving the form does not ask to save.
    SET_RECORD_PROPERTY(GET_BLOCK_PROPERTY('RESULTS', CURRENT_RECORD), 'RESULTS', STATUS, QUERY_STATUS);
    v_rows := v_rows + 1;
  END LOOP;
  CLOSE c;
  SET_APPLICATION_PROPERTY(CURSOR_STYLE, 'DEFAULT');

  IF v_rows = 0 THEN
    :CONTROL.ROW_COUNT := 'No customers match.';
    GO_BLOCK('CRITERIA');
  ELSE
    FIRST_RECORD;
    IF v_rows >= 200 THEN
      :CONTROL.ROW_COUNT := '200 customers shown (limit). Narrow the criteria.';
    ELSE
      :CONTROL.ROW_COUNT := TO_CHAR(v_rows) || ' customer(s) found.';
    END IF;
  END IF;
EXCEPTION
  WHEN OTHERS THEN
    SET_APPLICATION_PROPERTY(CURSOR_STYLE, 'DEFAULT');
    IF c%ISOPEN THEN
      CLOSE c;
    END IF;
    RAISE;
END;

-- PROGRAM UNIT: PROCEDURE open_selected
PROCEDURE open_selected(p_target IN VARCHAR2) IS
BEGIN
  IF :RESULTS.CUSTOMER_ID IS NULL THEN
    PM_MSG.warn('Select a customer in the list first.');
    RAISE FORM_TRIGGER_FAILURE;
  END IF;
  COPY(TO_CHAR(:RESULTS.CUSTOMER_ID), 'GLOBAL.PM_CUSTOMER_ID');
  IF p_target = 'PM_POLICY' THEN
    COPY('QUERY', 'GLOBAL.PM_POLICY_MODE');
    PM_NAV.call_form_checked('PM_POLICY', 'policies');
  ELSE
    PM_NAV.call_form_checked('PM_CUSTOMER', 'customers');
  END IF;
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
  PM_ROLE.need('customers');
  SET_WINDOW_PROPERTY(FORMS_MDI_WINDOW, WINDOW_STATE, MAXIMIZE);
  SET_BLOCK_PROPERTY('RESULTS', INSERT_ALLOWED, PROPERTY_FALSE);
  SET_BLOCK_PROPERTY('RESULTS', UPDATE_ALLOWED, PROPERTY_FALSE);
  SET_BLOCK_PROPERTY('RESULTS', DELETE_ALLOWED, PROPERTY_FALSE);
  PM_ROLE.enable_item('CONTROL.PB_NEW', 'customers.write');
  PM_ROLE.enable_item('CONTROL.PB_POLICIES', 'policies');
  :CRITERIA.INCLUDE_INACTIVE := 0;
  GO_ITEM('CRITERIA.LAST_NAME');
  PM_MSG.status('Enter search criteria and press Search.');
END;

-- TRIGGER: WHEN-WINDOW-ACTIVATED  (form level)
-- Back from PM_CUSTOMER (CALL_FORM): refresh so edits and new customers show in the list.
BEGIN
  -- Only when the list came from real criteria, so the "no criteria" confirmation is not repeated.
  IF :RESULTS.CUSTOMER_ID IS NOT NULL
     AND (:CRITERIA.CUSTOMER_NUMBER IS NOT NULL OR :CRITERIA.LAST_NAME IS NOT NULL
          OR :CRITERIA.PHONE IS NOT NULL OR :CRITERIA.ZIP IS NOT NULL) THEN
    run_search;
  END IF;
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

-- TRIGGER: KEY-EXEQRY  (form level)   -- F8 runs the search, as users of the era expect
BEGIN
  run_search;
END;

-- TRIGGER: KEY-ENTQRY  (form level)   -- F7 returns to the criteria
BEGIN
  GO_ITEM('CRITERIA.LAST_NAME');
END;

-- TRIGGER: KEY-CREREC  (form level)
BEGIN
  PM_MSG.status('Use New Customer to add a customer.');
END;

-- TRIGGER: KEY-DELREC  (form level)
BEGIN
  PM_MSG.status('Customers are deactivated from the customer screen, not deleted.');
END;

-------------------------------------------------------------------------------
-- BLOCK CRITERIA
-------------------------------------------------------------------------------
-- TRIGGER: KEY-NEXT-ITEM  (item CRITERIA.ZIP)   -- Tab from the last field runs the search
BEGIN
  run_search;
END;

-- TRIGGER: WHEN-VALIDATE-ITEM  (item CRITERIA.CUSTOMER_NUMBER)
BEGIN
  :CRITERIA.CUSTOMER_NUMBER := normalise_number(:CRITERIA.CUSTOMER_NUMBER);
END;

-- TRIGGER: WHEN-VALIDATE-ITEM  (item CRITERIA.LAST_NAME)
BEGIN
  :CRITERIA.LAST_NAME := REPLACE(PM_FMT.trim_upper(:CRITERIA.LAST_NAME), '%', NULL);
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CRITERIA.PB_SEARCH)
BEGIN
  run_search;
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CRITERIA.PB_CLEAR)
BEGIN
  CLEAR_FORM(NO_VALIDATE);
  :CRITERIA.INCLUDE_INACTIVE := 0;
  :CONTROL.ROW_COUNT := NULL;
  GO_ITEM('CRITERIA.LAST_NAME');
END;

-------------------------------------------------------------------------------
-- BLOCK RESULTS
-------------------------------------------------------------------------------
-- TRIGGER: WHEN-MOUSE-DOUBLECLICK  (block RESULTS)
BEGIN
  open_selected('PM_CUSTOMER');
END;

-- TRIGGER: KEY-NEXT-ITEM  (block RESULTS)   -- Enter on a row opens it
BEGIN
  open_selected('PM_CUSTOMER');
END;

-------------------------------------------------------------------------------
-- BUTTONS (block CONTROL)
-------------------------------------------------------------------------------
-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_OPEN)
BEGIN
  GO_BLOCK('RESULTS');
  open_selected('PM_CUSTOMER');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_NEW)
BEGIN
  COPY('NEW', 'GLOBAL.PM_CUSTOMER_MODE');
  PM_NAV.call_form_checked('PM_CUSTOMER', 'customers.write');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_POLICIES)
BEGIN
  GO_BLOCK('RESULTS');
  open_selected('PM_POLICY');
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item CONTROL.PB_CLOSE)
BEGIN
  EXIT_FORM(NO_VALIDATE);
END;

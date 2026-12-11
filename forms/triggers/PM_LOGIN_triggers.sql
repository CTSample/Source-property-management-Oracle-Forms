-- PM_LOGIN_triggers.sql  -- trigger text for form PM_LOGIN (block LOGIN, control block only (new form))
-- Server calls in this file, each checked against plsql/*.pks by reading (not by compiling):
--   pm_security.audit
--   pm_security.current_role
--   pm_security.current_user_id
-- Library PM_LIB (PM_MSG, PM_FMT, PM_ROLE, PM_ERR, PM_LOV, PM_NAV) is attached.
-- READABLE SOURCE ONLY: not compiled, not run in Forms 6i (no Forms 6i or Oracle available).

-- TRIGGER: PRE-FORM  (form level)
BEGIN
  ERASE('GLOBAL.PM_ROLE');
  ERASE('GLOBAL.PM_USER_ID');
  COPY('0', 'GLOBAL.PM_LOGIN_TRIES');
  COPY('N', 'GLOBAL.PM_LOGGED_IN');
END;

-- TRIGGER: WHEN-NEW-FORM-INSTANCE  (form level)
BEGIN
  SET_WINDOW_PROPERTY(FORMS_MDI_WINDOW, WINDOW_STATE, MAXIMIZE);
  SET_ITEM_PROPERTY('LOGIN.PB_OK', ENABLED, PROPERTY_FALSE);
  :LOGIN.USERNAME := NULL;
  :LOGIN.PASSWORD := NULL;
  :LOGIN.MESSAGE_TEXT := 'Enter your database user name and password.';
  GO_ITEM('LOGIN.USERNAME');
END;

-- TRIGGER: ON-ERROR  (form level)
BEGIN
  IF ERROR_CODE IN (40100, 40101) THEN
    NULL;  -- ignore navigation noise on a one-record login screen
  ELSE
    :LOGIN.MESSAGE_TEXT := PM_ERR.map_error;
  END IF;
END;

-- TRIGGER: KEY-EXIT  (form level)
BEGIN
  EXIT_FORM(NO_VALIDATE, NO_ROLLBACK);
END;

-- TRIGGER: KEY-COMMIT  (form level)
BEGIN
  DO_KEY('ENTER');
END;

-- TRIGGER: KEY-NXTBLK  (form level)
BEGIN
  NULL;  -- single block
END;

-- TRIGGER: POST-FORM  (form level)
BEGIN
  :LOGIN.PASSWORD := NULL;
END;

-- TRIGGER: WHEN-VALIDATE-ITEM  (item LOGIN.USERNAME)
BEGIN
  :LOGIN.USERNAME := PM_FMT.trim_upper(:LOGIN.USERNAME);
  IF PM_FMT.is_blank(:LOGIN.USERNAME) THEN
    PM_MSG.raise_form_failure_msg('User name is required.');
  ELSIF LENGTH(:LOGIN.USERNAME) > 30 THEN
    PM_MSG.raise_form_failure_msg('User name is too long.');
  END IF;
END;

-- TRIGGER: WHEN-VALIDATE-ITEM  (item LOGIN.PASSWORD)
BEGIN
  IF :LOGIN.PASSWORD IS NULL THEN
    PM_MSG.raise_form_failure_msg('Password is required.');
  END IF;
  SET_ITEM_PROPERTY('LOGIN.PB_OK', ENABLED, PROPERTY_TRUE);
END;

-- TRIGGER: WHEN-NEW-ITEM-INSTANCE  (item LOGIN.PASSWORD)
BEGIN
  IF :LOGIN.USERNAME IS NULL THEN
    GO_ITEM('LOGIN.USERNAME');
  END IF;
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item LOGIN.PB_OK)
DECLARE
  v_tries NUMBER;
  v_role  VARCHAR2(12);
BEGIN
  VALIDATE(FORM_SCOPE);
  IF NOT FORM_SUCCESS THEN
    RAISE FORM_TRIGGER_FAILURE;
  END IF;
  v_tries := TO_NUMBER(PM_NAV.get_global('PM_LOGIN_TRIES'));
  IF v_tries >= 3 THEN
    PM_MSG.error('Too many failed attempts. Close the application and start again.');
    EXIT_FORM(NO_VALIDATE, NO_ROLLBACK);
  END IF;

  LOGON(:LOGIN.USERNAME, :LOGIN.PASSWORD, FALSE);
  :LOGIN.PASSWORD := NULL;  -- clear immediately, whatever the outcome
  IF NOT FORM_SUCCESS THEN
    COPY(TO_CHAR(v_tries + 1), 'GLOBAL.PM_LOGIN_TRIES');
    :LOGIN.MESSAGE_TEXT := 'Logon failed. Attempt ' || TO_CHAR(v_tries + 1) || ' of 3.';
    SET_ITEM_PROPERTY('LOGIN.PB_OK', ENABLED, PROPERTY_FALSE);
    GO_ITEM('LOGIN.PASSWORD');
    RAISE FORM_TRIGGER_FAILURE;
  END IF;

  -- The database user must also map to an active row in PM_USERS (see pm_security).
  v_role := pm_security.current_role;
  IF v_role IS NULL THEN
    LOGOUT;
    PM_MSG.error('Your account is not active in the application. Contact an administrator.');
    RAISE FORM_TRIGGER_FAILURE;
  END IF;
  PM_ROLE.load_session;
  COPY('Y', 'GLOBAL.PM_LOGGED_IN');
  pm_security.audit('LOGIN', 'USER', pm_security.current_user_id, 'role ' || v_role);
  NEW_FORM('PM_MAIN', NO_ROLLBACK);
END;

-- TRIGGER: WHEN-BUTTON-PRESSED  (item LOGIN.PB_CANCEL)
BEGIN
  EXIT_FORM(NO_VALIDATE, NO_ROLLBACK);
END;

-- TRIGGER: KEY-NEXT-ITEM  (item LOGIN.USERNAME)
BEGIN
  NEXT_ITEM;
END;

-- TRIGGER: KEY-NEXT-ITEM  (item LOGIN.PASSWORD)
BEGIN
  IF :LOGIN.PASSWORD IS NOT NULL THEN
    SET_ITEM_PROPERTY('LOGIN.PB_OK', ENABLED, PROPERTY_TRUE);
    GO_ITEM('LOGIN.PB_OK');
  ELSE
    PM_MSG.status('Enter the password.');
  END IF;
END;

-- TRIGGER: WHEN-TIMER-EXPIRED  (form level)
-- Timer T_LOGIN (120 000 ms) closes an idle login screen.
BEGIN
  IF GET_APPLICATION_PROPERTY(TIMER_NAME) = 'T_LOGIN' THEN
    PM_MSG.warn('Login screen timed out.');
    EXIT_FORM(NO_VALIDATE, NO_ROLLBACK);
  END IF;
END;

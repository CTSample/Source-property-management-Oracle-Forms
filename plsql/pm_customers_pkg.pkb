-- pm_customers_pkg.pkb
-- See pm_customers_pkg.pks for the rules. Oracle 8i-compatible: no CASE in PL/SQL, sequence values via DUAL.
-- NOT compiled or executed in this sandbox.

CREATE OR REPLACE PACKAGE BODY pm_customers_pkg AS

  FUNCTION risk_tier_for(p_credit_score IN NUMBER) RETURN VARCHAR2 IS
  BEGIN
    IF p_credit_score IS NULL THEN
      RETURN 'STANDARD';          -- reference default when no score is held
    ELSIF p_credit_score >= 750 THEN
      RETURN 'PREFERRED';
    ELSIF p_credit_score >= 650 THEN
      RETURN 'STANDARD';
    ELSE
      RETURN 'SUBSTANDARD';
    END IF;
  END risk_tier_for;

  FUNCTION format_number(p_customer_id IN NUMBER) RETURN VARCHAR2 IS
  BEGIN
    RETURN 'CUS' || LPAD(TO_CHAR(p_customer_id), 7, '0');
  END format_number;

  -- Raises c_validation with p_text.
  PROCEDURE fail(p_text IN VARCHAR2) IS
  BEGIN
    RAISE_APPLICATION_ERROR(pm_security.c_validation, p_text);
  END fail;

  PROCEDURE validate_input(p_customer_type IN VARCHAR2,
                           p_first_name    IN VARCHAR2,
                           p_last_name     IN VARCHAR2,
                           p_company_name  IN VARCHAR2,
                           p_email         IN VARCHAR2,
                           p_phone         IN VARCHAR2,
                           p_mobile        IN VARCHAR2,
                           p_address       IN VARCHAR2,
                           p_city          IN VARCHAR2,
                           p_state         IN VARCHAR2,
                           p_zip           IN VARCHAR2,
                           p_credit_score  IN NUMBER,
                           p_annual_income IN NUMBER) IS
    v_count NUMBER;
  BEGIN
    IF p_customer_type IS NULL OR p_customer_type NOT IN ('I', 'C', 'T') THEN
      fail('Customer type must be I (individual), C (commercial) or T (trust).');
    END IF;
    IF TRIM(p_first_name) IS NULL OR TRIM(p_last_name) IS NULL THEN
      fail('First and last name are required.');
    END IF;
    IF p_customer_type = 'C' AND TRIM(p_company_name) IS NULL THEN
      fail('Company name is required for a commercial customer.');
    END IF;
    IF TRIM(p_address) IS NULL OR TRIM(p_city) IS NULL OR TRIM(p_zip) IS NULL THEN
      fail('Address, city and zip are required.');
    END IF;

    SELECT COUNT(*) INTO v_count FROM PM_STATES WHERE state_code = UPPER(TRIM(p_state));
    IF v_count = 0 THEN
      fail('State ' || p_state || ' is not a state this company writes business in.');
    END IF;

    IF p_email IS NOT NULL AND NOT pm_validation.is_valid_email(TRIM(p_email)) THEN
      fail('Email is not valid.');
    END IF;
    IF p_phone IS NOT NULL AND NOT pm_validation.is_valid_phone(TRIM(p_phone)) THEN
      fail('Phone number is not valid.');
    END IF;
    IF p_mobile IS NOT NULL AND NOT pm_validation.is_valid_phone(TRIM(p_mobile)) THEN
      fail('Mobile number is not valid.');
    END IF;
    IF NOT pm_validation.is_valid_postal(TRIM(p_zip)) THEN
      fail('Zip code is not valid.');
    END IF;
    IF p_credit_score IS NOT NULL AND (p_credit_score < 300 OR p_credit_score > 850
                                       OR p_credit_score <> TRUNC(p_credit_score)) THEN
      fail('Credit score must be a whole number between 300 and 850.');
    END IF;
    IF p_annual_income IS NOT NULL AND p_annual_income < 0 THEN
      fail('Annual income cannot be negative.');
    END IF;
  END validate_input;

  PROCEDURE save_customer(p_customer_id     IN OUT NUMBER,
                          p_customer_number OUT    VARCHAR2,
                          p_customer_type   IN     VARCHAR2,
                          p_first_name      IN     VARCHAR2,
                          p_last_name       IN     VARCHAR2,
                          p_company_name    IN     VARCHAR2,
                          p_email           IN     VARCHAR2,
                          p_phone           IN     VARCHAR2,
                          p_mobile          IN     VARCHAR2,
                          p_address         IN     VARCHAR2,
                          p_address2        IN     VARCHAR2,
                          p_city            IN     VARCHAR2,
                          p_state           IN     VARCHAR2,
                          p_zip             IN     VARCHAR2,
                          p_credit_score    IN     NUMBER,
                          p_annual_income   IN     NUMBER,
                          p_occupation      IN     VARCHAR2,
                          p_risk_tier       OUT    VARCHAR2) IS
    v_type  VARCHAR2(1) := UPPER(TRIM(p_customer_type));
    v_state VARCHAR2(2) := UPPER(TRIM(p_state));
    v_email VARCHAR2(80) := LOWER(TRIM(p_email));
    v_dup   NUMBER;
  BEGIN
    pm_security.require_perm('customers.write');

    validate_input(v_type, p_first_name, p_last_name, p_company_name, v_email, p_phone, p_mobile,
                   p_address, p_city, v_state, p_zip, p_credit_score, p_annual_income);

    -- Duplicate check from the reference: same email on another active customer.
    IF v_email IS NOT NULL THEN
      SELECT COUNT(*) INTO v_dup
        FROM PM_CUSTOMERS
       WHERE LOWER(email) = v_email
         AND status = 'ACTIVE'
         AND (p_customer_id IS NULL OR customer_id <> p_customer_id);
      IF v_dup > 0 THEN
        RAISE_APPLICATION_ERROR(pm_security.c_conflict, 'Another active customer already uses this email.');
      END IF;
    END IF;

    p_risk_tier := risk_tier_for(p_credit_score);

    IF p_customer_id IS NULL THEN
      SELECT SEQ_CUSTOMERS.NEXTVAL INTO p_customer_id FROM DUAL;
      p_customer_number := format_number(p_customer_id);
      INSERT INTO PM_CUSTOMERS (customer_id, customer_number, customer_type, first_name, last_name,
                                company_name, email, phone, mobile, address, address2, city, state, zip,
                                credit_score, annual_income, occupation, risk_tier, status, created_at)
      VALUES (p_customer_id, p_customer_number, v_type, TRIM(p_first_name), TRIM(p_last_name),
              TRIM(p_company_name), v_email, TRIM(p_phone), TRIM(p_mobile), TRIM(p_address),
              TRIM(p_address2), TRIM(p_city), v_state, TRIM(p_zip), p_credit_score, p_annual_income,
              TRIM(p_occupation), p_risk_tier, 'ACTIVE', SYSDATE);
      pm_security.audit('CUSTOMER_CREATE', 'PM_CUSTOMERS', p_customer_id, p_customer_number);
    ELSE
      UPDATE PM_CUSTOMERS
         SET customer_type = v_type, first_name = TRIM(p_first_name), last_name = TRIM(p_last_name),
             company_name = TRIM(p_company_name), email = v_email, phone = TRIM(p_phone),
             mobile = TRIM(p_mobile), address = TRIM(p_address), address2 = TRIM(p_address2),
             city = TRIM(p_city), state = v_state, zip = TRIM(p_zip), credit_score = p_credit_score,
             annual_income = p_annual_income, occupation = TRIM(p_occupation), risk_tier = p_risk_tier
       WHERE customer_id = p_customer_id;
      IF SQL%ROWCOUNT = 0 THEN
        RAISE_APPLICATION_ERROR(pm_security.c_not_found, 'Customer not found.');
      END IF;
      SELECT customer_number INTO p_customer_number FROM PM_CUSTOMERS WHERE customer_id = p_customer_id;
      -- Field-level changes are written by trigger trg_customers_au.
    END IF;
  END save_customer;

  FUNCTION active_policy_count(p_customer_id IN NUMBER) RETURN NUMBER IS
    v_count NUMBER;
  BEGIN
    SELECT COUNT(*) INTO v_count
      FROM PM_POLICIES
     WHERE customer_id = p_customer_id AND status = 'ACTIVE';
    RETURN v_count;
  END active_policy_count;

  PROCEDURE set_status(p_customer_id IN NUMBER, p_status IN VARCHAR2) IS
  BEGIN
    UPDATE PM_CUSTOMERS SET status = p_status WHERE customer_id = p_customer_id;
    IF SQL%ROWCOUNT = 0 THEN
      RAISE_APPLICATION_ERROR(pm_security.c_not_found, 'Customer not found.');
    END IF;
  END set_status;

  PROCEDURE deactivate(p_customer_id IN NUMBER) IS
  BEGIN
    pm_security.require_perm('customers.write');
    IF active_policy_count(p_customer_id) > 0 THEN
      RAISE_APPLICATION_ERROR(pm_security.c_conflict,
        'The customer has active policies. Cancel them before deactivating the customer.');
    END IF;
    set_status(p_customer_id, 'INACTIVE');
    pm_security.audit('CUSTOMER_DEACTIVATE', 'PM_CUSTOMERS', p_customer_id);
  END deactivate;

  PROCEDURE reactivate(p_customer_id IN NUMBER) IS
  BEGIN
    pm_security.require_perm('customers.write');
    set_status(p_customer_id, 'ACTIVE');
    pm_security.audit('CUSTOMER_REACTIVATE', 'PM_CUSTOMERS', p_customer_id);
  END reactivate;

  FUNCTION search(p_customer_number IN VARCHAR2,
                  p_last_name       IN VARCHAR2,
                  p_phone           IN VARCHAR2,
                  p_zip             IN VARCHAR2,
                  p_include_inactive IN NUMBER DEFAULT 0) RETURN t_cursor IS
    c       t_cursor;
    v_num   VARCHAR2(10) := UPPER(TRIM(p_customer_number));
    v_last  VARCHAR2(41) := UPPER(TRIM(p_last_name));
    v_phone VARCHAR2(20) := pm_validation.digits_only(p_phone);
    v_zip   VARCHAR2(10) := TRIM(p_zip);
  BEGIN
    pm_security.require_perm('customers');
    -- Static SQL with bind variables only; NULL arguments disable their filter.
    -- 8i note: the PL/SQL parser in 8i does not accept a scalar subquery in a SELECT list, so the
    -- policy count is a package function call instead. ROWNUM caps the fetch before sorting.
    OPEN c FOR
      SELECT c.customer_id,
             c.customer_number,
             DECODE(c.customer_type, 'C', c.company_name || ' (' || c.last_name || ')',
                    c.last_name || ', ' || c.first_name) display_name,
             c.city, c.state, c.phone, c.risk_tier, c.status,
             pm_customers_pkg.active_policy_count(c.customer_id) active_policies
        FROM PM_CUSTOMERS c
       WHERE (v_num IS NULL OR c.customer_number = v_num)
         AND (v_last IS NULL OR UPPER(c.last_name) LIKE v_last || '%')
         AND (v_phone IS NULL OR TRANSLATE(c.phone, '0()- .', '0') LIKE '%' || v_phone || '%')
         AND (v_zip IS NULL OR c.zip = v_zip)
         AND (NVL(p_include_inactive, 0) = 1 OR c.status = 'ACTIVE')
         AND ROWNUM <= 200
       ORDER BY c.last_name, c.first_name;
    RETURN c;
  END search;

END pm_customers_pkg;
/

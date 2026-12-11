-- pm_policies_pkg.pkb
-- Rating, quotes, activation, cancellation. Quotes check moratoriums and may be referred to
-- underwriting (pm_underwriting). Oracle 8i-compatible. NOT compiled or executed in this sandbox.
CREATE OR REPLACE PACKAGE BODY pm_policies_pkg AS

  FUNCTION base_rate(p_product IN VARCHAR2) RETURN NUMBER IS
  BEGIN
    IF p_product = 'HO3' THEN
      RETURN 0.0045;
    ELSIF p_product = 'HO6' THEN
      RETURN 0.0035;
    ELSIF p_product = 'DWELLING' THEN
      RETURN 0.0050;
    ELSIF p_product = 'COMMERCIAL' THEN
      RETURN 0.0065;
    END IF;
    RAISE_APPLICATION_ERROR(pm_security.c_validation, 'Product is not valid.');
  END base_rate;

  FUNCTION deductible_factor(p_deductible IN NUMBER) RETURN NUMBER IS
  BEGIN
    IF p_deductible = 500 THEN
      RETURN 1.00;
    ELSIF p_deductible = 1000 THEN
      RETURN 0.95;
    ELSIF p_deductible = 2500 THEN
      RETURN 0.90;
    END IF;
    RAISE_APPLICATION_ERROR(pm_security.c_validation, 'Deductible must be 500, 1000 or 2500.');
  END deductible_factor;

  FUNCTION age_factor(p_year_built IN NUMBER) RETURN NUMBER IS
  BEGIN
    IF p_year_built IS NULL OR p_year_built = 0 THEN
      RETURN 1.00;
    ELSIF p_year_built < 1950 THEN
      RETURN 1.25;
    ELSIF p_year_built < 1980 THEN
      RETURN 1.10;
    END IF;
    RETURN 1.00;
  END age_factor;

  FUNCTION calc_premium(p_value      IN NUMBER,
                        p_product    IN VARCHAR2,
                        p_year_built IN NUMBER,
                        p_deductible IN NUMBER) RETURN NUMBER IS
  BEGIN
    IF p_value IS NULL OR p_value <= 0 THEN
      RAISE_APPLICATION_ERROR(pm_security.c_validation, 'Value must be greater than zero.');
    END IF;
    RETURN ROUND(p_value * base_rate(UPPER(p_product)) * age_factor(p_year_built)
                 * deductible_factor(p_deductible), 2);
  END calc_premium;

  PROCEDURE create_quote(p_customer_id    IN  NUMBER,
                         p_property_id    IN  NUMBER,
                         p_product        IN  VARCHAR2,
                         p_deductible     IN  NUMBER,
                         p_effective_date IN  DATE,
                         p_policy_id      OUT NUMBER,
                         p_policy_no      OUT VARCHAR2,
                         p_premium        OUT NUMBER) IS
    v_owner  NUMBER;
    v_value  NUMBER;
    v_year   NUMBER;
    v_state  VARCHAR2(2);
    v_ref_id NUMBER;
  BEGIN
    pm_security.require_perm('policies.write');

    IF p_effective_date IS NULL THEN
      RAISE_APPLICATION_ERROR(pm_security.c_validation, 'Effective date is required.');
    END IF;

    BEGIN
      SELECT customer_id, replacement_value, year_built, state
        INTO v_owner, v_value, v_year, v_state
        FROM PM_PROPERTIES
       WHERE property_id = p_property_id;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        RAISE_APPLICATION_ERROR(pm_security.c_validation, 'Property does not belong to this customer.');
    END;

    IF v_owner <> p_customer_id THEN
      RAISE_APPLICATION_ERROR(pm_security.c_validation, 'Property does not belong to this customer.');
    END IF;

    -- Reference rule: no new business in a state/product under an active moratorium.
    pm_underwriting.check_moratorium(v_state, p_product, 'NEW_BUSINESS');

    p_premium := calc_premium(v_value, p_product, v_year, p_deductible);

    SELECT SEQ_POLICIES.NEXTVAL INTO p_policy_id FROM DUAL;
    p_policy_no := 'PM-' || TO_CHAR(10000 + p_policy_id - 1);

    INSERT INTO PM_POLICIES (policy_id, policy_no, customer_id, property_id, product_code, status,
                             effective_date, expiry_date, premium, deductible, coverage_limit, created_by)
    VALUES (p_policy_id, p_policy_no, p_customer_id, p_property_id, UPPER(p_product), 'QUOTE',
            TRUNC(p_effective_date), TRUNC(p_effective_date) + 365, p_premium, p_deductible, v_value,
            pm_security.current_user_id);

    pm_security.audit('POLICY_CREATE', 'PM_POLICIES', p_policy_id, p_policy_no);

    -- Reference rule: large limits and SUBSTANDARD customers go to the underwriting referral queue.
    IF pm_underwriting.needs_referral(p_policy_id) = 1 THEN
      pm_underwriting.refer(p_policy_id, 'Automatic: limit >= ' || pm_underwriting.c_auto_limit ||
                            ' or SUBSTANDARD customer', v_ref_id);
    END IF;
  END create_quote;

  PROCEDURE activate(p_policy_id IN NUMBER) IS
    v_status  VARCHAR2(10);
    v_pending NUMBER;
  BEGIN
    pm_security.require_perm('policies.write');

    BEGIN
      SELECT status INTO v_status FROM PM_POLICIES WHERE policy_id = p_policy_id FOR UPDATE;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        RAISE_APPLICATION_ERROR(pm_security.c_not_found, 'Policy not found.');
    END;

    IF v_status <> 'QUOTE' THEN
      RAISE_APPLICATION_ERROR(pm_security.c_conflict, 'Only a quote can be activated.');
    END IF;

    -- A quote with a pending referral waits for the underwriter's decision.
    SELECT COUNT(*) INTO v_pending
      FROM PM_REFERRALS WHERE policy_id = p_policy_id AND status = 'PENDING';
    IF v_pending > 0 THEN
      RAISE_APPLICATION_ERROR(pm_security.c_conflict, 'The quote is waiting for an underwriting decision.');
    END IF;

    UPDATE PM_POLICIES SET status = 'ACTIVE' WHERE policy_id = p_policy_id;
    pm_security.audit('POLICY_ACTIVATE', 'PM_POLICIES', p_policy_id);
  END activate;

  PROCEDURE cancel(p_policy_id IN NUMBER, p_refund OUT NUMBER) IS
    v_status  VARCHAR2(10);
    v_premium NUMBER;
    v_expiry  DATE;
    v_left    NUMBER;
  BEGIN
    pm_security.require_perm('policies.write');

    BEGIN
      SELECT status, premium, expiry_date
        INTO v_status, v_premium, v_expiry
        FROM PM_POLICIES
       WHERE policy_id = p_policy_id
         FOR UPDATE;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        RAISE_APPLICATION_ERROR(pm_security.c_not_found, 'Policy not found.');
    END;

    IF v_status <> 'ACTIVE' THEN
      RAISE_APPLICATION_ERROR(pm_security.c_conflict, 'Only an active policy can be cancelled.');
    END IF;

    v_left := TRUNC(v_expiry) - TRUNC(SYSDATE);
    IF v_left < 0 THEN
      v_left := 0;
    ELSIF v_left > 365 THEN
      v_left := 365;
    END IF;
    p_refund := ROUND(v_premium * v_left / 365, 2);

    UPDATE PM_POLICIES SET status = 'CANCELLED' WHERE policy_id = p_policy_id;
    pm_security.audit('POLICY_CANCEL', 'PM_POLICIES', p_policy_id, 'refund=' || TO_CHAR(p_refund));
  END cancel;

END pm_policies_pkg;
/

-- pm_underwriting.pkb
-- See pm_underwriting.pks. Oracle 8i-compatible. NOT compiled or executed in this sandbox.

CREATE OR REPLACE PACKAGE BODY pm_underwriting AS

  FUNCTION is_blocked(p_state IN VARCHAR2, p_product IN VARCHAR2, p_business IN VARCHAR2,
                      p_on_date IN DATE DEFAULT NULL) RETURN NUMBER IS
    v_day   DATE := TRUNC(NVL(p_on_date, SYSDATE));
    v_count NUMBER;
  BEGIN
    SELECT COUNT(*) INTO v_count
      FROM PM_MORATORIUMS
     WHERE active_flag = 'Y'
       AND state = UPPER(p_state)
       AND (product_code IS NULL OR product_code = UPPER(p_product))
       AND (mor_type = 'ALL' OR mor_type = UPPER(p_business))
       AND start_date <= v_day
       AND (end_date IS NULL OR end_date >= v_day);
    IF v_count > 0 THEN
      RETURN 1;
    END IF;
    RETURN 0;
  END is_blocked;

  PROCEDURE check_moratorium(p_state IN VARCHAR2, p_product IN VARCHAR2, p_business IN VARCHAR2) IS
    v_name VARCHAR2(80);
  BEGIN
    IF is_blocked(p_state, p_product, p_business) = 1 THEN
      SELECT MIN(name) INTO v_name
        FROM PM_MORATORIUMS
       WHERE active_flag = 'Y' AND state = UPPER(p_state)
         AND (product_code IS NULL OR product_code = UPPER(p_product))
         AND (mor_type = 'ALL' OR mor_type = UPPER(p_business))
         AND start_date <= TRUNC(SYSDATE)
         AND (end_date IS NULL OR end_date >= TRUNC(SYSDATE));
      RAISE_APPLICATION_ERROR(pm_security.c_conflict,
        'Business is blocked by moratorium "' || v_name || '" in ' || UPPER(p_state) || '.');
    END IF;
  END check_moratorium;

  FUNCTION needs_referral(p_policy_id IN NUMBER) RETURN NUMBER IS
    v_limit NUMBER;
    v_tier  VARCHAR2(12);
  BEGIN
    SELECT p.coverage_limit, c.risk_tier
      INTO v_limit, v_tier
      FROM PM_POLICIES p, PM_CUSTOMERS c
     WHERE p.policy_id = p_policy_id AND c.customer_id = p.customer_id;
    IF v_limit >= c_auto_limit OR v_tier = 'SUBSTANDARD' THEN
      RETURN 1;
    END IF;
    RETURN 0;
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      RAISE_APPLICATION_ERROR(pm_security.c_not_found, 'Policy not found.');
  END needs_referral;

  -- Underwriter with the fewest pending referrals; ties go to the lowest user id.
  FUNCTION least_busy_underwriter RETURN NUMBER IS
    v_user NUMBER := NULL;
  BEGIN
    -- Outer join + GROUP BY instead of a scalar subquery: the 8i PL/SQL parser rejects scalar
    -- subqueries in static SQL select lists.
    FOR r IN (SELECT u.user_id, COUNT(f.referral_id) pending
                FROM PM_USERS u, PM_REFERRALS f
               WHERE u.role_code = 'UNDERWRITER' AND u.active_flag = 'Y'
                 AND f.assigned_to (+) = u.user_id
                 AND f.status (+) = 'PENDING'
               GROUP BY u.user_id
               ORDER BY 2, 1) LOOP
      v_user := r.user_id;
      EXIT;
    END LOOP;
    RETURN v_user;
  END least_busy_underwriter;

  PROCEDURE refer(p_policy_id IN NUMBER, p_reason IN VARCHAR2, p_referral_id OUT NUMBER) IS
    v_status  VARCHAR2(10);
    v_pending NUMBER;
  BEGIN
    pm_security.require_perm('policies.write');
    IF TRIM(p_reason) IS NULL THEN
      RAISE_APPLICATION_ERROR(pm_security.c_validation, 'A referral reason is required.');
    END IF;
    BEGIN
      SELECT status INTO v_status FROM PM_POLICIES WHERE policy_id = p_policy_id;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        RAISE_APPLICATION_ERROR(pm_security.c_not_found, 'Policy not found.');
    END;
    IF v_status <> 'QUOTE' THEN
      RAISE_APPLICATION_ERROR(pm_security.c_conflict, 'Only a quote can be referred.');
    END IF;
    SELECT COUNT(*) INTO v_pending FROM PM_REFERRALS WHERE policy_id = p_policy_id AND status = 'PENDING';
    IF v_pending > 0 THEN
      RAISE_APPLICATION_ERROR(pm_security.c_conflict, 'This quote already has a pending referral.');
    END IF;

    SELECT SEQ_REFERRALS.NEXTVAL INTO p_referral_id FROM DUAL;
    INSERT INTO PM_REFERRALS (referral_id, policy_id, reason, status, assigned_to, created_at)
    VALUES (p_referral_id, p_policy_id, SUBSTR(TRIM(p_reason), 1, 200), 'PENDING',
            least_busy_underwriter, SYSDATE);
    pm_security.audit('REFERRAL_CREATE', 'PM_REFERRALS', p_referral_id, 'policy ' || p_policy_id);
  END refer;

  PROCEDURE decide(p_referral_id IN NUMBER, p_decision IN VARCHAR2, p_note IN VARCHAR2) IS
    v_status   VARCHAR2(12);
    v_policy   NUMBER;
    v_decision VARCHAR2(12) := UPPER(TRIM(p_decision));
    v_me       NUMBER := pm_security.current_user_id;
    v_creator  NUMBER;
  BEGIN
    pm_security.require_perm('policies.write');
    IF v_decision NOT IN ('APPROVED', 'DECLINED', 'CONDITIONAL') THEN
      RAISE_APPLICATION_ERROR(pm_security.c_validation, 'Decision must be APPROVED, DECLINED or CONDITIONAL.');
    END IF;
    IF v_decision IN ('CONDITIONAL', 'DECLINED') AND TRIM(p_note) IS NULL THEN
      RAISE_APPLICATION_ERROR(pm_security.c_validation, 'A note is required for this decision.');
    END IF;

    BEGIN
      SELECT status, policy_id INTO v_status, v_policy
        FROM PM_REFERRALS WHERE referral_id = p_referral_id FOR UPDATE;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        RAISE_APPLICATION_ERROR(pm_security.c_not_found, 'Referral not found.');
    END;
    IF v_status <> 'PENDING' THEN
      RAISE_APPLICATION_ERROR(pm_security.c_conflict, 'This referral has already been decided.');
    END IF;

    -- Separation of duties: whoever created the referral may not decide it.
    SELECT MIN(user_id) INTO v_creator
      FROM PM_AUDIT_LOG
     WHERE action = 'REFERRAL_CREATE' AND entity = 'PM_REFERRALS' AND entity_id = p_referral_id;
    IF v_creator = v_me THEN
      RAISE_APPLICATION_ERROR(pm_security.c_forbidden, 'You cannot decide a referral you created.');
    END IF;

    UPDATE PM_REFERRALS
       SET status = v_decision, decided_by = v_me, decided_at = SYSDATE,
           decision_note = SUBSTR(TRIM(p_note), 1, 200)
     WHERE referral_id = p_referral_id;

    IF v_decision = 'DECLINED' THEN
      UPDATE PM_POLICIES SET status = 'CANCELLED' WHERE policy_id = v_policy AND status = 'QUOTE';
    END IF;
    pm_security.audit('REFERRAL_' || v_decision, 'PM_REFERRALS', p_referral_id, SUBSTR(p_note, 1, 150));
  END decide;

  FUNCTION queue(p_status IN VARCHAR2 DEFAULT NULL) RETURN t_cursor IS
    c        t_cursor;
    v_status VARCHAR2(12) := NVL(UPPER(TRIM(p_status)), 'PENDING');
  BEGIN
    pm_security.require_perm('policies');
    OPEN c FOR
      SELECT r.referral_id, p.policy_no, c.customer_number,
             c.last_name || ', ' || c.first_name customer_name,
             c.state, p.coverage_limit, r.reason, r.status,
             u.full_name assigned_name, r.created_at
        FROM PM_REFERRALS r, PM_POLICIES p, PM_CUSTOMERS c, PM_USERS u
       WHERE r.status = v_status
         AND p.policy_id = r.policy_id
         AND c.customer_id = p.customer_id
         AND u.user_id (+) = r.assigned_to
       ORDER BY r.created_at, r.referral_id;
    RETURN c;
  END queue;

  PROCEDURE save_moratorium(p_moratorium_id IN OUT NUMBER,
                            p_name          IN VARCHAR2,
                            p_mor_type      IN VARCHAR2,
                            p_state         IN VARCHAR2,
                            p_product_code  IN VARCHAR2,
                            p_reason        IN VARCHAR2,
                            p_start_date    IN DATE,
                            p_end_date      IN DATE) IS
    v_type  VARCHAR2(12) := UPPER(TRIM(p_mor_type));
    v_state VARCHAR2(2)  := UPPER(TRIM(p_state));
    v_prod  VARCHAR2(10) := UPPER(TRIM(p_product_code));
    v_count NUMBER;
  BEGIN
    pm_security.require_perm('policies.write');
    IF TRIM(p_name) IS NULL THEN
      RAISE_APPLICATION_ERROR(pm_security.c_validation, 'Moratorium name is required.');
    END IF;
    IF v_type NOT IN ('NEW_BUSINESS', 'RENEWAL', 'ALL') THEN
      RAISE_APPLICATION_ERROR(pm_security.c_validation, 'Type must be NEW_BUSINESS, RENEWAL or ALL.');
    END IF;
    SELECT COUNT(*) INTO v_count FROM PM_STATES WHERE state_code = v_state;
    IF v_count = 0 THEN
      RAISE_APPLICATION_ERROR(pm_security.c_validation, 'Unknown state.');
    END IF;
    IF v_prod IS NOT NULL THEN
      SELECT COUNT(*) INTO v_count FROM PM_PRODUCTS WHERE product_code = v_prod;
      IF v_count = 0 THEN
        RAISE_APPLICATION_ERROR(pm_security.c_validation, 'Unknown product.');
      END IF;
    END IF;
    IF p_start_date IS NULL THEN
      RAISE_APPLICATION_ERROR(pm_security.c_validation, 'Start date is required.');
    END IF;
    IF p_end_date IS NOT NULL AND p_end_date < p_start_date THEN
      RAISE_APPLICATION_ERROR(pm_security.c_validation, 'End date is before the start date.');
    END IF;

    IF p_moratorium_id IS NULL THEN
      SELECT SEQ_MORATORIUMS.NEXTVAL INTO p_moratorium_id FROM DUAL;
      INSERT INTO PM_MORATORIUMS (moratorium_id, name, mor_type, state, product_code, reason,
                                  start_date, end_date, active_flag, declared_by)
      VALUES (p_moratorium_id, TRIM(p_name), v_type, v_state, v_prod, SUBSTR(TRIM(p_reason), 1, 200),
              TRUNC(p_start_date), TRUNC(p_end_date), 'Y', pm_security.current_user_id);
      pm_security.audit('MORATORIUM_CREATE', 'PM_MORATORIUMS', p_moratorium_id, v_state || ' ' || v_type);
    ELSE
      UPDATE PM_MORATORIUMS
         SET name = TRIM(p_name), mor_type = v_type, state = v_state, product_code = v_prod,
             reason = SUBSTR(TRIM(p_reason), 1, 200), start_date = TRUNC(p_start_date),
             end_date = TRUNC(p_end_date)
       WHERE moratorium_id = p_moratorium_id;
      IF SQL%ROWCOUNT = 0 THEN
        RAISE_APPLICATION_ERROR(pm_security.c_not_found, 'Moratorium not found.');
      END IF;
      pm_security.audit('MORATORIUM_UPDATE', 'PM_MORATORIUMS', p_moratorium_id);
    END IF;
  END save_moratorium;

  PROCEDURE lift_moratorium(p_moratorium_id IN NUMBER) IS
  BEGIN
    pm_security.require_perm('policies.write');
    UPDATE PM_MORATORIUMS
       SET active_flag = 'N', end_date = LEAST(NVL(end_date, TRUNC(SYSDATE)), TRUNC(SYSDATE))
     WHERE moratorium_id = p_moratorium_id AND active_flag = 'Y';
    IF SQL%ROWCOUNT = 0 THEN
      RAISE_APPLICATION_ERROR(pm_security.c_not_found, 'Active moratorium not found.');
    END IF;
    pm_security.audit('MORATORIUM_LIFT', 'PM_MORATORIUMS', p_moratorium_id);
  END lift_moratorium;

END pm_underwriting;
/

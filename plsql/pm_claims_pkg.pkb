-- pm_claims_pkg.pkb
-- Claim registration (FNOL), status changes, payment request and approval.

CREATE OR REPLACE PACKAGE BODY pm_claims_pkg AS

  -- Allowed transitions: OPEN->INVESTIG, INVESTIG->APPROVED|DENIED, APPROVED|DENIED->CLOSED.
  FUNCTION transition_ok(p_from IN VARCHAR2, p_to IN VARCHAR2) RETURN BOOLEAN IS
  BEGIN
    IF p_from = 'OPEN' AND p_to = 'INVESTIG' THEN
      RETURN TRUE;
    END IF;
    IF p_from = 'INVESTIG' AND p_to IN ('APPROVED', 'DENIED') THEN
      RETURN TRUE;
    END IF;
    IF p_from IN ('APPROVED', 'DENIED') AND p_to = 'CLOSED' THEN
      RETURN TRUE;
    END IF;
    RETURN FALSE;
  END transition_ok;

  PROCEDURE create_claim(p_policy_id   IN  NUMBER,
                         p_loss_date   IN  DATE,
                         p_loss_type   IN  VARCHAR2,
                         p_description IN  VARCHAR2,
                         p_reserve     IN  NUMBER,
                         p_claim_id    OUT NUMBER,
                         p_claim_no    OUT VARCHAR2) IS
    v_type    VARCHAR2(12) := UPPER(p_loss_type);
    v_status  VARCHAR2(10);
    v_eff     DATE;
    v_exp     DATE;
  BEGIN
    pm_security.require_perm('claims.write');

    IF p_loss_date IS NULL OR TRUNC(p_loss_date) > TRUNC(SYSDATE) THEN
      RAISE_APPLICATION_ERROR(pm_security.c_validation, 'Loss date cannot be in the future.');
    END IF;

    IF v_type IS NULL OR INSTR(',' || c_loss_types || ',', ',' || v_type || ',') = 0 THEN
      RAISE_APPLICATION_ERROR(pm_security.c_validation, 'Loss type is not valid.');
    END IF;

    IF p_reserve IS NULL OR p_reserve <= 0 THEN
      RAISE_APPLICATION_ERROR(pm_security.c_validation, 'Reserve must be greater than zero.');
    END IF;

    BEGIN
      SELECT status, effective_date, expiry_date
        INTO v_status, v_eff, v_exp
        FROM PM_POLICIES
       WHERE policy_id = p_policy_id;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        RAISE_APPLICATION_ERROR(pm_security.c_validation, 'Policy not found.');
    END;

    IF v_status NOT IN ('ACTIVE', 'LAPSED', 'EXPIRED') THEN
      RAISE_APPLICATION_ERROR(pm_security.c_validation,
        'Claims can only be opened on active, lapsed or expired policies.');
    END IF;

    IF TRUNC(p_loss_date) < TRUNC(v_eff) OR TRUNC(p_loss_date) > TRUNC(v_exp) THEN
      RAISE_APPLICATION_ERROR(pm_security.c_validation, 'Loss date is outside the policy period.');
    END IF;

    SELECT SEQ_CLAIMS.NEXTVAL INTO p_claim_id FROM DUAL;
    p_claim_no := 'CL-' || TO_CHAR(20000 + p_claim_id);

    INSERT INTO PM_CLAIMS (claim_id, claim_no, policy_id, loss_date, reported_date, loss_type,
                           description, status, reserve_amt, paid_amt, adjuster_id)
    VALUES (p_claim_id, p_claim_no, p_policy_id, TRUNC(p_loss_date), TRUNC(SYSDATE), v_type,
            SUBSTR(p_description, 1, 200), 'OPEN', ROUND(p_reserve, 2), 0, pm_security.current_user_id);

    pm_security.audit('CLAIM_CREATE', 'PM_CLAIMS', p_claim_id, p_claim_no);
  END create_claim;

  PROCEDURE change_status(p_claim_id IN NUMBER, p_target IN VARCHAR2) IS
    v_status  VARCHAR2(10);
    v_target  VARCHAR2(10) := UPPER(p_target);
  BEGIN
    pm_security.require_perm('claims.write');

    BEGIN
      SELECT status
        INTO v_status
        FROM PM_CLAIMS
       WHERE claim_id = p_claim_id
         FOR UPDATE;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        RAISE_APPLICATION_ERROR(pm_security.c_not_found, 'Claim not found.');
    END;

    IF NOT transition_ok(v_status, v_target) THEN
      RAISE_APPLICATION_ERROR(pm_security.c_conflict,
        'Cannot move claim from ' || v_status || ' to ' || v_target || '.');
    END IF;

    IF v_target = 'DENIED' AND pm_security.current_role <> 'ADMIN' THEN
      RAISE_APPLICATION_ERROR(pm_security.c_forbidden, 'Only an administrator can deny a claim.');
    END IF;

    UPDATE PM_CLAIMS
       SET status = v_target,
           adjuster_id = NVL(adjuster_id, pm_security.current_user_id)
     WHERE claim_id = p_claim_id;

    pm_security.audit('CLAIM_STATUS', 'PM_CLAIMS', p_claim_id, v_status || '->' || v_target);
  END change_status;

  PROCEDURE request_payment(p_claim_id   IN  NUMBER,
                            p_amount     IN  NUMBER,
                            p_payment_id OUT NUMBER) IS
    v_status   VARCHAR2(10);
    v_reserve  NUMBER;
    v_paid     NUMBER;
    v_pending  NUMBER;
    v_amount   NUMBER := ROUND(p_amount, 2);
  BEGIN
    pm_security.require_perm('payments.request');

    IF v_amount IS NULL OR v_amount <= 0 THEN
      RAISE_APPLICATION_ERROR(pm_security.c_validation, 'Amount must be greater than zero.');
    END IF;

    BEGIN
      SELECT status, reserve_amt, paid_amt
        INTO v_status, v_reserve, v_paid
        FROM PM_CLAIMS
       WHERE claim_id = p_claim_id
         FOR UPDATE;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        RAISE_APPLICATION_ERROR(pm_security.c_not_found, 'Claim not found.');
    END;

    IF v_status <> 'APPROVED' THEN
      RAISE_APPLICATION_ERROR(pm_security.c_conflict, 'Payments require an approved claim.');
    END IF;

    SELECT NVL(SUM(amount), 0)
      INTO v_pending
      FROM PM_CLAIM_PAYMENTS
     WHERE claim_id = p_claim_id
       AND status = 'PENDING';

    IF ROUND(v_paid + v_pending + v_amount, 2) > v_reserve THEN
      RAISE_APPLICATION_ERROR(pm_security.c_conflict, 'Payment would exceed the claim reserve.');
    END IF;

    SELECT SEQ_CLAIM_PAYMENTS.NEXTVAL INTO p_payment_id FROM DUAL;

    INSERT INTO PM_CLAIM_PAYMENTS (payment_id, claim_id, amount, pay_date, status, requested_by)
    VALUES (p_payment_id, p_claim_id, v_amount, TRUNC(SYSDATE), 'PENDING', pm_security.current_user_id);

    pm_security.audit('PAYMENT_REQUEST', 'PM_CLAIM_PAYMENTS', p_payment_id, TO_CHAR(v_amount));
  END request_payment;

  PROCEDURE decide_payment(p_payment_id IN NUMBER, p_decision IN VARCHAR2) IS
    v_decision    VARCHAR2(10) := UPPER(p_decision);
    v_claim_id    NUMBER;
    v_amount      NUMBER;
    v_pstatus     VARCHAR2(10);
    v_requested   NUMBER;
    v_reserve     NUMBER;
    v_paid        NUMBER;
  BEGIN
    pm_security.require_perm('payments.approve');

    IF v_decision NOT IN ('APPROVE', 'REJECT') THEN
      RAISE_APPLICATION_ERROR(pm_security.c_validation, 'Decision must be APPROVE or REJECT.');
    END IF;

    BEGIN
      SELECT claim_id, amount, status, requested_by
        INTO v_claim_id, v_amount, v_pstatus, v_requested
        FROM PM_CLAIM_PAYMENTS
       WHERE payment_id = p_payment_id
         FOR UPDATE;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        RAISE_APPLICATION_ERROR(pm_security.c_not_found, 'Payment not found.');
    END;

    IF v_pstatus <> 'PENDING' THEN
      RAISE_APPLICATION_ERROR(pm_security.c_conflict, 'Payment is already ' || v_pstatus || '.');
    END IF;

    IF v_requested = pm_security.current_user_id THEN
      RAISE_APPLICATION_ERROR(pm_security.c_forbidden, 'You cannot approve a payment you requested.');
    END IF;

    IF v_decision = 'APPROVE' THEN
      SELECT reserve_amt, paid_amt
        INTO v_reserve, v_paid
        FROM PM_CLAIMS
       WHERE claim_id = v_claim_id
         FOR UPDATE;

      IF ROUND(v_paid + v_amount, 2) > v_reserve THEN
        RAISE_APPLICATION_ERROR(pm_security.c_conflict, 'Approval would exceed the claim reserve.');
      END IF;

      UPDATE PM_CLAIM_PAYMENTS
         SET status = 'APPROVED', approved_by = pm_security.current_user_id
       WHERE payment_id = p_payment_id;

      UPDATE PM_CLAIMS
         SET paid_amt = ROUND(paid_amt + v_amount, 2)
       WHERE claim_id = v_claim_id;

      pm_security.audit('PAYMENT_APPROVE', 'PM_CLAIM_PAYMENTS', p_payment_id, TO_CHAR(v_amount));
    ELSE
      UPDATE PM_CLAIM_PAYMENTS
         SET status = 'REJECTED', approved_by = pm_security.current_user_id
       WHERE payment_id = p_payment_id;

      pm_security.audit('PAYMENT_REJECT', 'PM_CLAIM_PAYMENTS', p_payment_id, TO_CHAR(v_amount));
    END IF;
  END decide_payment;

END pm_claims_pkg;
/

-- pm_billing.pkb

CREATE OR REPLACE PACKAGE BODY pm_billing AS

  PROCEDURE record_payment(p_invoice_id IN  NUMBER,
                           p_amount     IN  NUMBER,
                           p_method     IN  VARCHAR2,
                           p_payment_id OUT NUMBER) IS
    v_method   VARCHAR2(10) := UPPER(p_method);
    v_amount   NUMBER := ROUND(p_amount, 2);
    v_inv_amt  NUMBER;
    v_status   VARCHAR2(10);
    v_paid     NUMBER;
  BEGIN
    pm_security.require_perm('billing');

    IF v_amount IS NULL OR v_amount <= 0 THEN
      RAISE_APPLICATION_ERROR(pm_security.c_validation, 'Amount must be greater than zero.');
    END IF;

    IF v_method IS NULL OR v_method NOT IN ('CHECK', 'CARD', 'ACH', 'CASH') THEN
      RAISE_APPLICATION_ERROR(pm_security.c_validation, 'Payment method is not valid.');
    END IF;

    BEGIN
      SELECT amount, status
        INTO v_inv_amt, v_status
        FROM PM_INVOICES
       WHERE invoice_id = p_invoice_id
         FOR UPDATE;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        RAISE_APPLICATION_ERROR(pm_security.c_not_found, 'Invoice not found.');
    END;

    IF v_status NOT IN ('OPEN', 'OVERDUE') THEN
      RAISE_APPLICATION_ERROR(pm_security.c_conflict, 'Invoice is ' || v_status || ' and cannot take payments.');
    END IF;

    SELECT NVL(SUM(amount), 0)
      INTO v_paid
      FROM PM_PAYMENTS
     WHERE invoice_id = p_invoice_id;

    IF ROUND(v_paid + v_amount, 2) > v_inv_amt THEN
      RAISE_APPLICATION_ERROR(pm_security.c_conflict, 'Payment exceeds the invoice balance.');
    END IF;

    SELECT SEQ_PAYMENTS.NEXTVAL INTO p_payment_id FROM DUAL;

    INSERT INTO PM_PAYMENTS (payment_id, invoice_id, amount, pay_date, method)
    VALUES (p_payment_id, p_invoice_id, v_amount, TRUNC(SYSDATE), v_method);

    IF ROUND(v_paid + v_amount, 2) = v_inv_amt THEN
      UPDATE PM_INVOICES
         SET status = 'PAID'
       WHERE invoice_id = p_invoice_id;
    END IF;

    pm_security.audit('INVOICE_PAYMENT', 'PM_PAYMENTS', p_payment_id, TO_CHAR(v_amount));
  END record_payment;

  PROCEDURE mark_overdue(p_count OUT NUMBER) IS
  BEGIN
    pm_security.require_perm('batch');

    UPDATE PM_INVOICES
       SET status = 'OVERDUE'
     WHERE status = 'OPEN'
       AND due_date < TRUNC(SYSDATE) - c_grace_days;

    p_count := SQL%ROWCOUNT;
    pm_security.audit('BATCH_OVERDUE', 'PM_INVOICES', NULL, 'marked=' || p_count);
  END mark_overdue;

  PROCEDURE expire_policies(p_count OUT NUMBER) IS
  BEGIN
    pm_security.require_perm('batch');

    UPDATE PM_POLICIES
       SET status = 'EXPIRED'
     WHERE status = 'ACTIVE'
       AND expiry_date < TRUNC(SYSDATE);

    p_count := SQL%ROWCOUNT;
    pm_security.audit('BATCH_EXPIRE', 'PM_POLICIES', NULL, 'expired=' || p_count);
  END expire_policies;

END pm_billing;
/

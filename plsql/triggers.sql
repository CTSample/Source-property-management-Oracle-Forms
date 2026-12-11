-- triggers.sql
-- Database triggers for the property management schema (sql/oracle/01_schema.sql).
-- Oracle 8i-compatible: sequence values are fetched with SELECT ... FROM DUAL (assigning
-- seq.NEXTVAL directly in PL/SQL is not allowed before 11g), no CASE, no autonomous logging.
-- NOT compiled or executed in this sandbox.
--
-- Contents
--   1. BEFORE INSERT key assignment for every table, from SEQ_<table> (names as in 01_schema.sql)
--   2. AFTER UPDATE audit triggers for PM_CUSTOMERS, PM_POLICIES and PM_CLAIMS
--   3. BEFORE DELETE guards: a policy with claims cannot be deleted; a customer with policies or
--      properties cannot be deleted
--
-- Audit design note: the triggers insert into PM_AUDIT_LOG directly instead of calling
-- pm_security.audit. That procedure raises when the session user has no active PM_USERS row, which
-- would make a DBA's data fix or a SQL*Loader run fail inside the trigger. Here an unknown user is
-- logged with a NULL user_id instead. The audit rows share the caller's transaction.

------------------------------------------------------------------------------------------------
-- 1. Key assignment. A caller may still supply an explicit key (data loads, tests); only a NULL
--    key is filled in.
------------------------------------------------------------------------------------------------

CREATE OR REPLACE TRIGGER trg_users_bi
BEFORE INSERT ON PM_USERS
FOR EACH ROW
BEGIN
  IF :NEW.user_id IS NULL THEN
    SELECT SEQ_USERS.NEXTVAL INTO :NEW.user_id FROM DUAL;
  END IF;
  IF :NEW.created_at IS NULL THEN
    :NEW.created_at := SYSDATE;
  END IF;
END trg_users_bi;
/

CREATE OR REPLACE TRIGGER trg_customers_bi
BEFORE INSERT ON PM_CUSTOMERS
FOR EACH ROW
BEGIN
  IF :NEW.customer_id IS NULL THEN
    SELECT SEQ_CUSTOMERS.NEXTVAL INTO :NEW.customer_id FROM DUAL;
  END IF;
  IF :NEW.created_at IS NULL THEN
    :NEW.created_at := SYSDATE;
  END IF;
END trg_customers_bi;
/

CREATE OR REPLACE TRIGGER trg_properties_bi
BEFORE INSERT ON PM_PROPERTIES
FOR EACH ROW
BEGIN
  IF :NEW.property_id IS NULL THEN
    SELECT SEQ_PROPERTIES.NEXTVAL INTO :NEW.property_id FROM DUAL;
  END IF;
END trg_properties_bi;
/

CREATE OR REPLACE TRIGGER trg_policies_bi
BEFORE INSERT ON PM_POLICIES
FOR EACH ROW
BEGIN
  IF :NEW.policy_id IS NULL THEN
    SELECT SEQ_POLICIES.NEXTVAL INTO :NEW.policy_id FROM DUAL;
  END IF;
  -- pm_policies builds PM-nnnnn as 10000 + policy_id - 1; do the same for direct inserts.
  IF :NEW.policy_no IS NULL THEN
    :NEW.policy_no := 'PM-' || TO_CHAR(10000 + :NEW.policy_id - 1);
  END IF;
  IF :NEW.expiry_date <= :NEW.effective_date THEN
    RAISE_APPLICATION_ERROR(pm_security.c_validation, 'Expiry date must be after the effective date.');
  END IF;
END trg_policies_bi;
/

CREATE OR REPLACE TRIGGER trg_coverages_bi
BEFORE INSERT ON PM_COVERAGES
FOR EACH ROW
BEGIN
  IF :NEW.coverage_id IS NULL THEN
    SELECT SEQ_COVERAGES.NEXTVAL INTO :NEW.coverage_id FROM DUAL;
  END IF;
END trg_coverages_bi;
/

CREATE OR REPLACE TRIGGER trg_claims_bi
BEFORE INSERT ON PM_CLAIMS
FOR EACH ROW
BEGIN
  IF :NEW.claim_id IS NULL THEN
    SELECT SEQ_CLAIMS.NEXTVAL INTO :NEW.claim_id FROM DUAL;
  END IF;
  -- pm_claims builds CL-nnnnn as 20000 + claim_id.
  IF :NEW.claim_no IS NULL THEN
    :NEW.claim_no := 'CL-' || TO_CHAR(20000 + :NEW.claim_id);
  END IF;
  IF :NEW.reported_date IS NULL THEN
    :NEW.reported_date := TRUNC(SYSDATE);
  END IF;
  IF :NEW.reported_date < :NEW.loss_date THEN
    RAISE_APPLICATION_ERROR(pm_security.c_validation, 'A claim cannot be reported before the loss date.');
  END IF;
END trg_claims_bi;
/

CREATE OR REPLACE TRIGGER trg_claim_payments_bi
BEFORE INSERT ON PM_CLAIM_PAYMENTS
FOR EACH ROW
BEGIN
  IF :NEW.payment_id IS NULL THEN
    SELECT SEQ_CLAIM_PAYMENTS.NEXTVAL INTO :NEW.payment_id FROM DUAL;
  END IF;
END trg_claim_payments_bi;
/

CREATE OR REPLACE TRIGGER trg_inspections_bi
BEFORE INSERT ON PM_INSPECTIONS
FOR EACH ROW
BEGIN
  IF :NEW.inspection_id IS NULL THEN
    SELECT SEQ_INSPECTIONS.NEXTVAL INTO :NEW.inspection_id FROM DUAL;
  END IF;
END trg_inspections_bi;
/

CREATE OR REPLACE TRIGGER trg_invoices_bi
BEFORE INSERT ON PM_INVOICES
FOR EACH ROW
BEGIN
  IF :NEW.invoice_id IS NULL THEN
    SELECT SEQ_INVOICES.NEXTVAL INTO :NEW.invoice_id FROM DUAL;
  END IF;
END trg_invoices_bi;
/

CREATE OR REPLACE TRIGGER trg_payments_bi
BEFORE INSERT ON PM_PAYMENTS
FOR EACH ROW
BEGIN
  IF :NEW.payment_id IS NULL THEN
    SELECT SEQ_PAYMENTS.NEXTVAL INTO :NEW.payment_id FROM DUAL;
  END IF;
  IF :NEW.pay_date IS NULL THEN
    :NEW.pay_date := TRUNC(SYSDATE);
  END IF;
END trg_payments_bi;
/

CREATE OR REPLACE TRIGGER trg_audit_log_bi
BEFORE INSERT ON PM_AUDIT_LOG
FOR EACH ROW
BEGIN
  IF :NEW.audit_id IS NULL THEN
    SELECT SEQ_AUDIT_LOG.NEXTVAL INTO :NEW.audit_id FROM DUAL;
  END IF;
  IF :NEW.logged_at IS NULL THEN
    :NEW.logged_at := SYSDATE;
  END IF;
END trg_audit_log_bi;
/

------------------------------------------------------------------------------------------------
-- 2. Audit on update. Only changed columns are written, as name:old>new, truncated to the
--    200-character detail column. Nothing is logged when an UPDATE changes no audited column.
------------------------------------------------------------------------------------------------

CREATE OR REPLACE TRIGGER trg_customers_au
AFTER UPDATE ON PM_CUSTOMERS
FOR EACH ROW
DECLARE
  v_detail VARCHAR2(400) := NULL;
  v_user   NUMBER;

  -- NULL-safe "changed" test appended to v_detail.
  PROCEDURE chg(p_name IN VARCHAR2, p_old IN VARCHAR2, p_new IN VARCHAR2) IS
  BEGIN
    IF (p_old IS NULL AND p_new IS NOT NULL) OR (p_old IS NOT NULL AND p_new IS NULL)
       OR p_old <> p_new THEN
      v_detail := v_detail || p_name || ':' || p_old || '>' || p_new || ';';
    END IF;
  END chg;
BEGIN
  chg('first_name', :OLD.first_name, :NEW.first_name);
  chg('last_name', :OLD.last_name, :NEW.last_name);
  chg('email', :OLD.email, :NEW.email);
  chg('phone', :OLD.phone, :NEW.phone);
  chg('address', :OLD.address, :NEW.address);
  chg('city', :OLD.city, :NEW.city);
  chg('state', :OLD.state, :NEW.state);
  chg('zip', :OLD.zip, :NEW.zip);
  chg('dob', TO_CHAR(:OLD.dob, 'YYYY-MM-DD'), TO_CHAR(:NEW.dob, 'YYYY-MM-DD'));
  chg('status', :OLD.status, :NEW.status);
  -- Reference-aligned columns (added by sql/oracle/01b_reference_ddl.sql)
  chg('customer_type', :OLD.customer_type, :NEW.customer_type);
  chg('company_name', :OLD.company_name, :NEW.company_name);
  chg('mobile', :OLD.mobile, :NEW.mobile);
  chg('address2', :OLD.address2, :NEW.address2);
  chg('credit_score', TO_CHAR(:OLD.credit_score), TO_CHAR(:NEW.credit_score));
  chg('annual_income', TO_CHAR(:OLD.annual_income), TO_CHAR(:NEW.annual_income));
  chg('occupation', :OLD.occupation, :NEW.occupation);
  chg('risk_tier', :OLD.risk_tier, :NEW.risk_tier);

  IF v_detail IS NOT NULL THEN
    BEGIN
      SELECT user_id INTO v_user FROM PM_USERS WHERE UPPER(username) = UPPER(USER);
    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        v_user := NULL;
    END;
    INSERT INTO PM_AUDIT_LOG (audit_id, user_id, action, entity, entity_id, detail, logged_at)
    VALUES (SEQ_AUDIT_LOG.NEXTVAL, v_user, 'CUSTOMER_UPDATE', 'PM_CUSTOMERS', :OLD.customer_id,
            SUBSTR(v_detail, 1, 200), SYSDATE);
  END IF;
END trg_customers_au;
/

CREATE OR REPLACE TRIGGER trg_policies_au
AFTER UPDATE ON PM_POLICIES
FOR EACH ROW
DECLARE
  v_detail VARCHAR2(400) := NULL;
  v_user   NUMBER;

  PROCEDURE chg(p_name IN VARCHAR2, p_old IN VARCHAR2, p_new IN VARCHAR2) IS
  BEGIN
    IF (p_old IS NULL AND p_new IS NOT NULL) OR (p_old IS NOT NULL AND p_new IS NULL)
       OR p_old <> p_new THEN
      v_detail := v_detail || p_name || ':' || p_old || '>' || p_new || ';';
    END IF;
  END chg;
BEGIN
  chg('status', :OLD.status, :NEW.status);
  chg('product', :OLD.product_code, :NEW.product_code);
  chg('effective', TO_CHAR(:OLD.effective_date, 'YYYY-MM-DD'), TO_CHAR(:NEW.effective_date, 'YYYY-MM-DD'));
  chg('expiry', TO_CHAR(:OLD.expiry_date, 'YYYY-MM-DD'), TO_CHAR(:NEW.expiry_date, 'YYYY-MM-DD'));
  chg('premium', TO_CHAR(:OLD.premium), TO_CHAR(:NEW.premium));
  chg('deductible', TO_CHAR(:OLD.deductible), TO_CHAR(:NEW.deductible));
  chg('limit', TO_CHAR(:OLD.coverage_limit), TO_CHAR(:NEW.coverage_limit));
  chg('property', TO_CHAR(:OLD.property_id), TO_CHAR(:NEW.property_id));

  IF v_detail IS NOT NULL THEN
    BEGIN
      SELECT user_id INTO v_user FROM PM_USERS WHERE UPPER(username) = UPPER(USER);
    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        v_user := NULL;
    END;
    INSERT INTO PM_AUDIT_LOG (audit_id, user_id, action, entity, entity_id, detail, logged_at)
    VALUES (SEQ_AUDIT_LOG.NEXTVAL, v_user, 'POLICY_UPDATE', 'PM_POLICIES', :OLD.policy_id,
            SUBSTR(:OLD.policy_no || ' ' || v_detail, 1, 200), SYSDATE);
  END IF;
END trg_policies_au;
/

CREATE OR REPLACE TRIGGER trg_claims_au
AFTER UPDATE ON PM_CLAIMS
FOR EACH ROW
DECLARE
  v_detail VARCHAR2(400) := NULL;
  v_user   NUMBER;

  PROCEDURE chg(p_name IN VARCHAR2, p_old IN VARCHAR2, p_new IN VARCHAR2) IS
  BEGIN
    IF (p_old IS NULL AND p_new IS NOT NULL) OR (p_old IS NOT NULL AND p_new IS NULL)
       OR p_old <> p_new THEN
      v_detail := v_detail || p_name || ':' || p_old || '>' || p_new || ';';
    END IF;
  END chg;
BEGIN
  -- Paid amounts may only grow; a decrease would hide an approved payment.
  IF :NEW.paid_amt < :OLD.paid_amt THEN
    RAISE_APPLICATION_ERROR(pm_security.c_conflict, 'Paid amount on a claim cannot be reduced.');
  END IF;

  chg('status', :OLD.status, :NEW.status);
  chg('reserve', TO_CHAR(:OLD.reserve_amt), TO_CHAR(:NEW.reserve_amt));
  chg('paid', TO_CHAR(:OLD.paid_amt), TO_CHAR(:NEW.paid_amt));
  chg('adjuster', TO_CHAR(:OLD.adjuster_id), TO_CHAR(:NEW.adjuster_id));
  chg('loss_type', :OLD.loss_type, :NEW.loss_type);

  IF v_detail IS NOT NULL THEN
    BEGIN
      SELECT user_id INTO v_user FROM PM_USERS WHERE UPPER(username) = UPPER(USER);
    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        v_user := NULL;
    END;
    INSERT INTO PM_AUDIT_LOG (audit_id, user_id, action, entity, entity_id, detail, logged_at)
    VALUES (SEQ_AUDIT_LOG.NEXTVAL, v_user, 'CLAIM_UPDATE', 'PM_CLAIMS', :OLD.claim_id,
            SUBSTR(:OLD.claim_no || ' ' || v_detail, 1, 200), SYSDATE);
  END IF;
END trg_claims_au;
/

------------------------------------------------------------------------------------------------
-- 3. Delete guards. Foreign keys already stop the delete of a parent with children, but only
--    with a bare ORA-02292; these triggers give the user a readable message, and also cover
--    the payment trail, which must never disappear with its policy.
------------------------------------------------------------------------------------------------

CREATE OR REPLACE TRIGGER trg_policies_bd
BEFORE DELETE ON PM_POLICIES
FOR EACH ROW
DECLARE
  v_claims   NUMBER;
  v_invoices NUMBER;
  v_user     NUMBER;
BEGIN
  SELECT COUNT(*)
    INTO v_claims
    FROM PM_CLAIMS
   WHERE policy_id = :OLD.policy_id;

  IF v_claims > 0 THEN
    RAISE_APPLICATION_ERROR(pm_security.c_conflict,
      'Policy ' || :OLD.policy_no || ' has ' || TO_CHAR(v_claims)
      || ' claim(s) and cannot be deleted. Cancel it instead.');
  END IF;

  SELECT COUNT(*)
    INTO v_invoices
    FROM PM_INVOICES
   WHERE policy_id = :OLD.policy_id
     AND status <> 'VOID';

  IF v_invoices > 0 THEN
    RAISE_APPLICATION_ERROR(pm_security.c_conflict,
      'Policy ' || :OLD.policy_no || ' has billing history and cannot be deleted. Cancel it instead.');
  END IF;

  -- Only a quote with no history may be removed, and the removal is logged.
  IF :OLD.status <> 'QUOTE' THEN
    RAISE_APPLICATION_ERROR(pm_security.c_conflict,
      'Only a quote can be deleted; cancel policy ' || :OLD.policy_no || ' instead.');
  END IF;

  BEGIN
    SELECT user_id INTO v_user FROM PM_USERS WHERE UPPER(username) = UPPER(USER);
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      v_user := NULL;
  END;
  INSERT INTO PM_AUDIT_LOG (audit_id, user_id, action, entity, entity_id, detail, logged_at)
  VALUES (SEQ_AUDIT_LOG.NEXTVAL, v_user, 'POLICY_DELETE', 'PM_POLICIES', :OLD.policy_id,
          SUBSTR(:OLD.policy_no, 1, 200), SYSDATE);
END trg_policies_bd;
/

CREATE OR REPLACE TRIGGER trg_customers_bd
BEFORE DELETE ON PM_CUSTOMERS
FOR EACH ROW
DECLARE
  v_policies   NUMBER;
  v_properties NUMBER;
BEGIN
  SELECT COUNT(*) INTO v_policies FROM PM_POLICIES WHERE customer_id = :OLD.customer_id;
  SELECT COUNT(*) INTO v_properties FROM PM_PROPERTIES WHERE customer_id = :OLD.customer_id;

  IF v_policies > 0 OR v_properties > 0 THEN
    RAISE_APPLICATION_ERROR(pm_security.c_conflict,
      'Customer has policies or properties on file; mark the customer INACTIVE instead.');
  END IF;
END trg_customers_bd;
/

CREATE OR REPLACE TRIGGER trg_claims_bd
BEFORE DELETE ON PM_CLAIMS
FOR EACH ROW
BEGIN
  -- Claims are never deleted: close or deny them. Payments and the audit trail depend on the row.
  RAISE_APPLICATION_ERROR(pm_security.c_conflict,
    'Claim ' || :OLD.claim_no || ' cannot be deleted; close or deny it instead.');
END trg_claims_bd;
/

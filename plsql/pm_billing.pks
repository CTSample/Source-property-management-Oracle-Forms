-- pm_billing.pks
-- Invoice payments and batch jobs (overdue marking, policy expiry).
-- Oracle 8i-compatible PL/SQL. NOT compiled or executed in this sandbox.

CREATE OR REPLACE PACKAGE pm_billing AS

  c_grace_days CONSTANT PLS_INTEGER := 15;

  -- Posts a payment against an open or overdue invoice. Cannot exceed the invoice amount.
  PROCEDURE record_payment(p_invoice_id IN  NUMBER,
                           p_amount     IN  NUMBER,
                           p_method     IN  VARCHAR2,
                           p_payment_id OUT NUMBER);

  -- Batch: marks open invoices more than c_grace_days past due as OVERDUE.
  PROCEDURE mark_overdue(p_count OUT NUMBER);

  -- Batch: moves ACTIVE policies whose expiry date has passed to EXPIRED.
  PROCEDURE expire_policies(p_count OUT NUMBER);

END pm_billing;
/

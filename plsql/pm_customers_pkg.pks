-- pm_customers_pkg.pks
-- Customer maintenance, ported from the reference application's customer stored procedures
-- (dotnetthickclient_code: frmCustomerEntry / frmCustomerSearch and the Policy.Customers table).
-- Rules carried over from the reference:
--   customer number = 'CUS' + 7 digits, assigned from SEQ_CUSTOMERS
--   customer type I (individual), C (commercial), T (trust)
--   risk tier from credit score: >= 750 PREFERRED, >= 650 STANDARD, otherwise SUBSTANDARD
--   a commercial customer needs a company name
-- Oracle 8i-compatible PL/SQL. NOT compiled or executed in this sandbox.

CREATE OR REPLACE PACKAGE pm_customers_pkg AS

  TYPE t_cursor IS REF CURSOR;

  -- Pure rules (no table access), usable from Forms for an immediate preview.
  FUNCTION risk_tier_for(p_credit_score IN NUMBER) RETURN VARCHAR2;
  FUNCTION format_number(p_customer_id IN NUMBER) RETURN VARCHAR2;

  -- Creates (p_customer_id NULL) or updates a customer. Returns the key and the customer number.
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
                          p_risk_tier       OUT    VARCHAR2);

  -- Soft delete, as in the reference (IsActive = 0). Refused while the customer has an active policy.
  PROCEDURE deactivate(p_customer_id IN NUMBER);
  PROCEDURE reactivate(p_customer_id IN NUMBER);

  -- Search used by the Customer Search screen. Any argument may be NULL; names match by prefix.
  -- Columns: customer_id, customer_number, display_name, city, state, phone, risk_tier, status,
  --          active_policies
  FUNCTION search(p_customer_number IN VARCHAR2,
                  p_last_name       IN VARCHAR2,
                  p_phone           IN VARCHAR2,
                  p_zip             IN VARCHAR2,
                  p_include_inactive IN NUMBER DEFAULT 0) RETURN t_cursor;

  -- Number of ACTIVE policies for the customer.
  FUNCTION active_policy_count(p_customer_id IN NUMBER) RETURN NUMBER;

END pm_customers_pkg;
/

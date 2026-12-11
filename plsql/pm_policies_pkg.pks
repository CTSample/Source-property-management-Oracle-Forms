-- pm_policies_pkg.pks
-- Premium rating, quote creation, activation and cancellation.
-- Oracle 8i-compatible PL/SQL. NOT compiled or executed in this sandbox.

CREATE OR REPLACE PACKAGE pm_policies_pkg AS

  -- Premium = value * base rate(product) * age factor * deductible factor, rounded to 2 places.
  -- Base rates: HO3 .0045, HO6 .0035, DWELLING .0050, COMMERCIAL .0065.
  -- Age factor: built before 1950 = 1.25, before 1980 = 1.10, else 1.00.
  -- Deductible factor: 500 = 1.00, 1000 = 0.95, 2500 = 0.90.
  FUNCTION calc_premium(p_value      IN NUMBER,
                        p_product    IN VARCHAR2,
                        p_year_built IN NUMBER,
                        p_deductible IN NUMBER) RETURN NUMBER;

  PROCEDURE create_quote(p_customer_id    IN  NUMBER,
                         p_property_id    IN  NUMBER,
                         p_product        IN  VARCHAR2,
                         p_deductible     IN  NUMBER,
                         p_effective_date IN  DATE,
                         p_policy_id      OUT NUMBER,
                         p_policy_no      OUT VARCHAR2,
                         p_premium        OUT NUMBER);

  PROCEDURE activate(p_policy_id IN NUMBER);

  -- Cancels an active policy. Refund is pro-rata on unexpired days (capped at 365).
  PROCEDURE cancel(p_policy_id IN NUMBER, p_refund OUT NUMBER);

END pm_policies_pkg;
/

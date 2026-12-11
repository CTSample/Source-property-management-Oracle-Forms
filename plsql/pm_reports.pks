-- pm_reports.pks
-- Read-only management reports. Each report function returns an open REF CURSOR that a
-- Forms data block (FROM clause procedure) or a Reports 6i query can fetch from; the caller
-- must close it. CSV variants fill a package-level PL/SQL table, one string per line.
-- Oracle 8i-compatible PL/SQL (no CASE, no ANSI joins). NOT compiled or executed in this sandbox.

CREATE OR REPLACE PACKAGE pm_reports AS

  TYPE t_cursor IS REF CURSOR;
  TYPE t_lines  IS TABLE OF VARCHAR2(2000) INDEX BY BINARY_INTEGER;

  -- Longest reporting window the register reports accept, in days.
  c_max_span_days CONSTANT PLS_INTEGER := 731;
  -- Aging bucket upper bounds (days past due).
  c_bucket_1 CONSTANT PLS_INTEGER := 30;
  c_bucket_2 CONSTANT PLS_INTEGER := 60;
  c_bucket_3 CONSTANT PLS_INTEGER := 90;

  -- Claims reported between p_from and p_to. p_status NULL means all statuses.
  -- Columns: claim_no, policy_no, customer_name, loss_date, reported_date, loss_type, status,
  --          reserve_amt, paid_amt, outstanding_amt, adjuster_name
  FUNCTION claims_register(p_from   IN DATE,
                           p_to     IN DATE,
                           p_status IN VARCHAR2 DEFAULT NULL) RETURN t_cursor;

  -- Invoice-level aging as of p_asof (default today); only OPEN and OVERDUE invoices with a balance.
  -- Columns: invoice_id, policy_no, customer_name, due_date, amount, balance, days_past_due, bucket
  FUNCTION invoice_aging(p_asof IN DATE DEFAULT NULL) RETURN t_cursor;

  -- Aging totals grouped by bucket (CURRENT, 1-30, 31-60, 61-90, 90+).
  -- Columns: bucket, invoice_count, balance
  FUNCTION invoice_aging_summary(p_asof IN DATE DEFAULT NULL) RETURN t_cursor;

  -- ACTIVE policies expiring within the next p_days days.
  -- Columns: policy_no, customer_name, product_code, expiry_date, days_left, premium, open_claims
  FUNCTION renewals_due(p_days IN NUMBER DEFAULT 60) RETURN t_cursor;

  -- Premium, paid claims and loss ratio percentage per property type.
  -- Columns: property_type, policy_count, premium, claim_count, paid_amt, loss_ratio_pct
  FUNCTION loss_ratio_by_property_type RETURN t_cursor;

  -- Chronological invoices (positive) and payments (negative) for one customer, p_from..p_to.
  -- Columns: line_date, line_type, policy_no, reference, amount
  FUNCTION customer_statement(p_customer_id IN NUMBER,
                              p_from        IN DATE,
                              p_to          IN DATE) RETURN t_cursor;

  -- Net amount due for the customer: all non-void invoices minus all payments posted against them.
  FUNCTION customer_balance(p_customer_id IN NUMBER) RETURN NUMBER;

  -- CSV support. csv_line joins up to eight values with commas, escaping each with pm_csv.cell.
  FUNCTION csv_line(p1 IN VARCHAR2,
                    p2 IN VARCHAR2 DEFAULT NULL,
                    p3 IN VARCHAR2 DEFAULT NULL,
                    p4 IN VARCHAR2 DEFAULT NULL,
                    p5 IN VARCHAR2 DEFAULT NULL,
                    p6 IN VARCHAR2 DEFAULT NULL,
                    p7 IN VARCHAR2 DEFAULT NULL,
                    p8 IN VARCHAR2 DEFAULT NULL,
                    p_count IN NUMBER DEFAULT 8) RETURN VARCHAR2;

  -- Fills p_lines (index 1 = header) and returns the number of lines. Needs the 'export' permission.
  PROCEDURE claims_register_csv(p_from IN DATE, p_to IN DATE, p_lines OUT t_lines, p_count OUT NUMBER);
  PROCEDURE renewals_due_csv(p_days IN NUMBER, p_lines OUT t_lines, p_count OUT NUMBER);
  PROCEDURE statement_csv(p_customer_id IN NUMBER, p_from IN DATE, p_to IN DATE,
                          p_lines OUT t_lines, p_count OUT NUMBER);

END pm_reports;
/

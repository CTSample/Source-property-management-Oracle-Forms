-- pm_reports.pkb
-- All queries are static SQL with PL/SQL variables as binds. No scalar subqueries (the 8i PL/SQL
-- parser rejects them); per-row totals come from grouped inline views joined with (+). Oracle 8i has no CASE expression, so
-- conditional values use DECODE/SIGN; outer joins use the (+) operator.

CREATE OR REPLACE PACKAGE BODY pm_reports AS

  ------------------------------------------------------------------ helpers

  FUNCTION asof_date(p_asof IN DATE) RETURN DATE IS
  BEGIN
    RETURN TRUNC(NVL(p_asof, SYSDATE));
  END asof_date;

  PROCEDURE check_customer(p_customer_id IN NUMBER) IS
    v_dummy NUMBER;
  BEGIN
    SELECT customer_id
      INTO v_dummy
      FROM PM_CUSTOMERS
     WHERE customer_id = p_customer_id;
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      RAISE_APPLICATION_ERROR(pm_security.c_not_found, 'Customer not found.');
  END check_customer;

  ------------------------------------------------------------------ claims register

  FUNCTION claims_register(p_from   IN DATE,
                           p_to     IN DATE,
                           p_status IN VARCHAR2 DEFAULT NULL) RETURN t_cursor IS
    v_cur    t_cursor;
    v_status VARCHAR2(10) := UPPER(p_status);
  BEGIN
    pm_security.require_perm('claims');
    pm_validation.check_max_span(p_from, p_to, c_max_span_days);
    IF v_status IS NOT NULL THEN
      pm_validation.check_in_list(v_status, 'OPEN,INVESTIG,APPROVED,DENIED,CLOSED', 'Claim status');
    END IF;

    OPEN v_cur FOR
      SELECT cl.claim_no,
             po.policy_no,
             cu.last_name || ', ' || cu.first_name AS customer_name,
             cl.loss_date,
             cl.reported_date,
             cl.loss_type,
             cl.status,
             cl.reserve_amt,
             cl.paid_amt,
             GREATEST(cl.reserve_amt - cl.paid_amt, 0) AS outstanding_amt,
             us.full_name AS adjuster_name
        FROM PM_CLAIMS cl, PM_POLICIES po, PM_CUSTOMERS cu, PM_USERS us
       WHERE cl.policy_id = po.policy_id
         AND po.customer_id = cu.customer_id
         AND cl.adjuster_id = us.user_id(+)
         AND cl.reported_date >= TRUNC(p_from)
         AND cl.reported_date < TRUNC(p_to) + 1
         AND (v_status IS NULL OR cl.status = v_status)
       ORDER BY cl.reported_date, cl.claim_no;

    pm_security.audit('REPORT_CLAIMS', 'PM_CLAIMS', NULL,
                      TO_CHAR(p_from, 'YYYY-MM-DD') || '..' || TO_CHAR(p_to, 'YYYY-MM-DD'));
    RETURN v_cur;
  END claims_register;

  ------------------------------------------------------------------ invoice aging

  FUNCTION invoice_aging(p_asof IN DATE DEFAULT NULL) RETURN t_cursor IS
    v_cur  t_cursor;
    v_asof DATE := asof_date(p_asof);
  BEGIN
    pm_security.require_perm('billing');

    -- days_past_due <= 0 means not yet due. The nested DECODE(SIGN()) ladder replaces CASE.
    OPEN v_cur FOR
      SELECT iv.invoice_id,
             po.policy_no,
             cu.last_name || ', ' || cu.first_name AS customer_name,
             iv.due_date,
             iv.amount,
             iv.amount - NVL(pa.paid, 0) AS balance,
             GREATEST(v_asof - iv.due_date, 0) AS days_past_due,
             DECODE(SIGN(v_asof - iv.due_date - 0), 1,
               DECODE(SIGN(v_asof - iv.due_date - c_bucket_1), 1,
                 DECODE(SIGN(v_asof - iv.due_date - c_bucket_2), 1,
                   DECODE(SIGN(v_asof - iv.due_date - c_bucket_3), 1, '90+', '61-90'),
                   '31-60'),
                 '1-30'),
               'CURRENT') AS bucket
        FROM PM_INVOICES iv, PM_POLICIES po, PM_CUSTOMERS cu,
             (SELECT invoice_id, SUM(amount) AS paid FROM PM_PAYMENTS GROUP BY invoice_id) pa
       WHERE iv.policy_id = po.policy_id
         AND po.customer_id = cu.customer_id
         AND iv.invoice_id = pa.invoice_id(+)
         AND iv.status IN ('OPEN', 'OVERDUE')
         AND iv.amount > NVL(pa.paid, 0)
       ORDER BY iv.due_date, iv.invoice_id;

    RETURN v_cur;
  END invoice_aging;

  FUNCTION invoice_aging_summary(p_asof IN DATE DEFAULT NULL) RETURN t_cursor IS
    v_cur  t_cursor;
    v_asof DATE := asof_date(p_asof);
  BEGIN
    pm_security.require_perm('billing');

    -- Inline view computes the bucket once; the outer query groups on it.
    OPEN v_cur FOR
      SELECT x.bucket,
             COUNT(*) AS invoice_count,
             SUM(x.balance) AS balance
        FROM (SELECT DECODE(SIGN(v_asof - iv.due_date - 0), 1,
                       DECODE(SIGN(v_asof - iv.due_date - c_bucket_1), 1,
                         DECODE(SIGN(v_asof - iv.due_date - c_bucket_2), 1,
                           DECODE(SIGN(v_asof - iv.due_date - c_bucket_3), 1, '90+', '61-90'),
                           '31-60'),
                         '1-30'),
                       'CURRENT') AS bucket,
                     iv.amount - NVL(pa.paid, 0) AS balance
                FROM PM_INVOICES iv,
                     (SELECT invoice_id, SUM(amount) AS paid FROM PM_PAYMENTS GROUP BY invoice_id) pa
               WHERE iv.invoice_id = pa.invoice_id(+)
                 AND iv.status IN ('OPEN', 'OVERDUE')) x
       WHERE x.balance > 0
       GROUP BY x.bucket
       ORDER BY DECODE(x.bucket, 'CURRENT', 0, '1-30', 1, '31-60', 2, '61-90', 3, 4);

    RETURN v_cur;
  END invoice_aging_summary;

  ------------------------------------------------------------------ renewals

  FUNCTION renewals_due(p_days IN NUMBER DEFAULT 60) RETURN t_cursor IS
    v_cur  t_cursor;
    v_days NUMBER := NVL(p_days, 60);
  BEGIN
    pm_security.require_perm('policies');
    IF v_days < 1 OR v_days > 365 THEN
      RAISE_APPLICATION_ERROR(pm_security.c_validation, 'Look-ahead must be between 1 and 365 days.');
    END IF;

    OPEN v_cur FOR
      SELECT po.policy_no,
             cu.last_name || ', ' || cu.first_name AS customer_name,
             po.product_code,
             po.expiry_date,
             po.expiry_date - TRUNC(SYSDATE) AS days_left,
             po.premium,
             NVL(oc.open_claims, 0) AS open_claims
        FROM PM_POLICIES po, PM_CUSTOMERS cu,
             (SELECT policy_id, COUNT(*) AS open_claims FROM PM_CLAIMS
               WHERE status IN ('OPEN', 'INVESTIG') GROUP BY policy_id) oc
       WHERE po.customer_id = cu.customer_id
         AND po.policy_id = oc.policy_id(+)
         AND po.status = 'ACTIVE'
         AND po.expiry_date >= TRUNC(SYSDATE)
         AND po.expiry_date <= TRUNC(SYSDATE) + v_days
       ORDER BY po.expiry_date, po.policy_no;

    RETURN v_cur;
  END renewals_due;

  ------------------------------------------------------------------ loss ratio

  FUNCTION loss_ratio_by_property_type RETURN t_cursor IS
    v_cur t_cursor;
  BEGIN
    pm_security.require_perm('policies');

    -- Premium and claims are aggregated in separate inline views, then joined, so that policies
    -- with several claims are not counted more than once in the premium total.
    OPEN v_cur FOR
      SELECT a.property_type,
             a.policy_count,
             a.premium,
             NVL(b.claim_count, 0) AS claim_count,
             NVL(b.paid_amt, 0) AS paid_amt,
             DECODE(a.premium, 0, 0, ROUND(NVL(b.paid_amt, 0) / a.premium * 100, 1)) AS loss_ratio_pct
        FROM (SELECT pr.property_type,
                     COUNT(*) AS policy_count,
                     SUM(po.premium) AS premium
                FROM PM_POLICIES po, PM_PROPERTIES pr
               WHERE po.property_id = pr.property_id
                 AND po.status IN ('ACTIVE', 'LAPSED', 'EXPIRED')
               GROUP BY pr.property_type) a,
             (SELECT pr.property_type,
                     COUNT(*) AS claim_count,
                     SUM(cl.paid_amt) AS paid_amt
                FROM PM_CLAIMS cl, PM_POLICIES po, PM_PROPERTIES pr
               WHERE cl.policy_id = po.policy_id
                 AND po.property_id = pr.property_id
               GROUP BY pr.property_type) b
       WHERE a.property_type = b.property_type(+)
       ORDER BY a.property_type;

    RETURN v_cur;
  END loss_ratio_by_property_type;

  ------------------------------------------------------------------ customer statement

  FUNCTION customer_statement(p_customer_id IN NUMBER,
                              p_from        IN DATE,
                              p_to          IN DATE) RETURN t_cursor IS
    v_cur t_cursor;
  BEGIN
    pm_security.require_perm('customers');
    pm_validation.check_max_span(p_from, p_to, c_max_span_days);
    check_customer(p_customer_id);

    OPEN v_cur FOR
      SELECT iv.due_date AS line_date,
             'INVOICE' AS line_type,
             po.policy_no,
             'INV-' || TO_CHAR(iv.invoice_id) AS reference,
             iv.amount AS amount
        FROM PM_INVOICES iv, PM_POLICIES po
       WHERE iv.policy_id = po.policy_id
         AND po.customer_id = p_customer_id
         AND iv.status <> 'VOID'
         AND iv.due_date >= TRUNC(p_from)
         AND iv.due_date < TRUNC(p_to) + 1
      UNION ALL
      SELECT pa.pay_date,
             'PAYMENT',
             po.policy_no,
             'PAY-' || TO_CHAR(pa.payment_id),
             -pa.amount
        FROM PM_PAYMENTS pa, PM_INVOICES iv, PM_POLICIES po
       WHERE pa.invoice_id = iv.invoice_id
         AND iv.policy_id = po.policy_id
         AND po.customer_id = p_customer_id
         AND pa.pay_date >= TRUNC(p_from)
         AND pa.pay_date < TRUNC(p_to) + 1
       ORDER BY 1, 2 DESC, 4;

    pm_security.audit('REPORT_STATEMENT', 'PM_CUSTOMERS', p_customer_id,
                      TO_CHAR(p_from, 'YYYY-MM-DD') || '..' || TO_CHAR(p_to, 'YYYY-MM-DD'));
    RETURN v_cur;
  END customer_statement;

  FUNCTION customer_balance(p_customer_id IN NUMBER) RETURN NUMBER IS
    v_billed NUMBER;
    v_paid   NUMBER;
  BEGIN
    pm_security.require_perm('customers');
    check_customer(p_customer_id);

    SELECT NVL(SUM(iv.amount), 0)
      INTO v_billed
      FROM PM_INVOICES iv, PM_POLICIES po
     WHERE iv.policy_id = po.policy_id
       AND po.customer_id = p_customer_id
       AND iv.status <> 'VOID';

    SELECT NVL(SUM(pa.amount), 0)
      INTO v_paid
      FROM PM_PAYMENTS pa, PM_INVOICES iv, PM_POLICIES po
     WHERE pa.invoice_id = iv.invoice_id
       AND iv.policy_id = po.policy_id
       AND po.customer_id = p_customer_id
       AND iv.status <> 'VOID';

    RETURN ROUND(v_billed - v_paid, 2);
  END customer_balance;

  ------------------------------------------------------------------ CSV

  FUNCTION csv_line(p1 IN VARCHAR2,
                    p2 IN VARCHAR2 DEFAULT NULL,
                    p3 IN VARCHAR2 DEFAULT NULL,
                    p4 IN VARCHAR2 DEFAULT NULL,
                    p5 IN VARCHAR2 DEFAULT NULL,
                    p6 IN VARCHAR2 DEFAULT NULL,
                    p7 IN VARCHAR2 DEFAULT NULL,
                    p8 IN VARCHAR2 DEFAULT NULL,
                    p_count IN NUMBER DEFAULT 8) RETURN VARCHAR2 IS
    v_line VARCHAR2(2000);
  BEGIN
    IF p_count < 1 OR p_count > 8 THEN
      RAISE_APPLICATION_ERROR(pm_security.c_validation, 'CSV line supports 1 to 8 columns.');
    END IF;
    v_line := pm_csv.cell(p1);
    IF p_count >= 2 THEN v_line := v_line || ',' || pm_csv.cell(p2); END IF;
    IF p_count >= 3 THEN v_line := v_line || ',' || pm_csv.cell(p3); END IF;
    IF p_count >= 4 THEN v_line := v_line || ',' || pm_csv.cell(p4); END IF;
    IF p_count >= 5 THEN v_line := v_line || ',' || pm_csv.cell(p5); END IF;
    IF p_count >= 6 THEN v_line := v_line || ',' || pm_csv.cell(p6); END IF;
    IF p_count >= 7 THEN v_line := v_line || ',' || pm_csv.cell(p7); END IF;
    IF p_count >= 8 THEN v_line := v_line || ',' || pm_csv.cell(p8); END IF;
    RETURN v_line;
  END csv_line;

  PROCEDURE claims_register_csv(p_from IN DATE, p_to IN DATE, p_lines OUT t_lines, p_count OUT NUMBER) IS
    v_cur     t_cursor;
    v_claim   VARCHAR2(20);
    v_policy  VARCHAR2(20);
    v_cust    VARCHAR2(90);
    v_loss    DATE;
    v_rep     DATE;
    v_type    VARCHAR2(12);
    v_status  VARCHAR2(10);
    v_reserve NUMBER;
    v_paid    NUMBER;
    v_out     NUMBER;
    v_adj     VARCHAR2(60);
  BEGIN
    pm_security.require_perm('export');
    v_cur := claims_register(p_from, p_to, NULL);
    p_count := 1;
    p_lines(1) := csv_line('Claim', 'Policy', 'Customer', 'Reported', 'Type', 'Status', 'Reserve', 'Paid');
    LOOP
      FETCH v_cur INTO v_claim, v_policy, v_cust, v_loss, v_rep, v_type, v_status,
                       v_reserve, v_paid, v_out, v_adj;
      EXIT WHEN v_cur%NOTFOUND;
      p_count := p_count + 1;
      p_lines(p_count) := csv_line(v_claim, v_policy, v_cust, TO_CHAR(v_rep, 'YYYY-MM-DD'), v_type,
                                   v_status, TO_CHAR(v_reserve), TO_CHAR(v_paid));
    END LOOP;
    CLOSE v_cur;
    pm_security.audit('EXPORT_CLAIMS', 'PM_CLAIMS', NULL, 'lines=' || TO_CHAR(p_count));
  END claims_register_csv;

  PROCEDURE renewals_due_csv(p_days IN NUMBER, p_lines OUT t_lines, p_count OUT NUMBER) IS
    v_cur     t_cursor;
    v_policy  VARCHAR2(20);
    v_cust    VARCHAR2(90);
    v_product VARCHAR2(10);
    v_expiry  DATE;
    v_left    NUMBER;
    v_premium NUMBER;
    v_open    NUMBER;
  BEGIN
    pm_security.require_perm('export');
    v_cur := renewals_due(p_days);
    p_count := 1;
    p_lines(1) := csv_line('Policy', 'Customer', 'Product', 'Expiry', 'Days left', 'Premium', NULL, NULL, 6);
    LOOP
      FETCH v_cur INTO v_policy, v_cust, v_product, v_expiry, v_left, v_premium, v_open;
      EXIT WHEN v_cur%NOTFOUND;
      p_count := p_count + 1;
      p_lines(p_count) := csv_line(v_policy, v_cust, v_product, TO_CHAR(v_expiry, 'YYYY-MM-DD'),
                                   TO_CHAR(v_left), TO_CHAR(v_premium), NULL, NULL, 6);
    END LOOP;
    CLOSE v_cur;
    pm_security.audit('EXPORT_RENEWALS', 'PM_POLICIES', NULL, 'lines=' || TO_CHAR(p_count));
  END renewals_due_csv;

  PROCEDURE statement_csv(p_customer_id IN NUMBER, p_from IN DATE, p_to IN DATE,
                          p_lines OUT t_lines, p_count OUT NUMBER) IS
    v_cur    t_cursor;
    v_date   DATE;
    v_type   VARCHAR2(10);
    v_policy VARCHAR2(20);
    v_ref    VARCHAR2(20);
    v_amount NUMBER;
  BEGIN
    pm_security.require_perm('export');
    v_cur := customer_statement(p_customer_id, p_from, p_to);
    p_count := 1;
    p_lines(1) := csv_line('Date', 'Type', 'Policy', 'Reference', 'Amount', NULL, NULL, NULL, 5);
    LOOP
      FETCH v_cur INTO v_date, v_type, v_policy, v_ref, v_amount;
      EXIT WHEN v_cur%NOTFOUND;
      p_count := p_count + 1;
      p_lines(p_count) := csv_line(TO_CHAR(v_date, 'YYYY-MM-DD'), v_type, v_policy, v_ref,
                                   TO_CHAR(v_amount), NULL, NULL, NULL, 5);
    END LOOP;
    CLOSE v_cur;
    pm_security.audit('EXPORT_STATEMENT', 'PM_CUSTOMERS', p_customer_id, 'lines=' || TO_CHAR(p_count));
  END statement_csv;

END pm_reports;
/

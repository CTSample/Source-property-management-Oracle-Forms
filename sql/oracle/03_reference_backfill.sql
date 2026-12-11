-- 03_reference_backfill.sql
-- Runs AFTER 02_seed.sql. Backfills the reference customer fields on seed rows, adds the constraints,
-- and inserts synthetic rows for PM_TASKS, PM_REFERRALS and PM_MORATORIUMS.
-- Reference rules: customer number = 'CUS' + 7 digits; risk tier from credit score:
--   >= 750 PREFERRED, >= 650 STANDARD, otherwise SUBSTANDARD.
-- Oracle 8i-compatible. NOT run on Oracle (none available here).

-- 1. Backfill. Seed data is synthetic, so scores and incomes are derived from the key (range 520-849).
-- The audit trigger trg_customers_au is disabled so the bulk backfill does not write 120 audit rows.
ALTER TRIGGER trg_customers_au DISABLE;

UPDATE PM_CUSTOMERS
   SET customer_number = 'CUS' || LPAD(TO_CHAR(customer_id), 7, '0'),
       customer_type   = 'I',
       credit_score    = 520 + MOD(customer_id * 37, 330),
       annual_income   = 30000 + MOD(customer_id * 7919, 90000),
       occupation      = 'Not recorded';

UPDATE PM_CUSTOMERS SET risk_tier = 'PREFERRED'   WHERE credit_score >= 750;
UPDATE PM_CUSTOMERS SET risk_tier = 'STANDARD'    WHERE credit_score >= 650 AND credit_score < 750;
UPDATE PM_CUSTOMERS SET risk_tier = 'SUBSTANDARD' WHERE credit_score < 650;

ALTER TRIGGER trg_customers_au ENABLE;

ALTER TABLE PM_CUSTOMERS MODIFY (customer_number NOT NULL, customer_type NOT NULL, risk_tier NOT NULL);
ALTER TABLE PM_CUSTOMERS ADD CONSTRAINT UQ_CUST_NUMBER UNIQUE (customer_number);
ALTER TABLE PM_CUSTOMERS ADD CONSTRAINT CK_CUST_TYPE CHECK (customer_type IN ('I','C','T'));
ALTER TABLE PM_CUSTOMERS ADD CONSTRAINT CK_CUST_TIER CHECK (risk_tier IN ('PREFERRED','STANDARD','SUBSTANDARD'));
ALTER TABLE PM_CUSTOMERS ADD CONSTRAINT CK_CUST_SCORE CHECK (credit_score IS NULL OR credit_score BETWEEN 300 AND 850);


-- 2. Seed rows for the new tables (synthetic)
INSERT INTO PM_TASKS (task_id, user_id, title, due_date, status, created_at)
SELECT SEQ_TASKS.NEXTVAL, user_id, 'Review open claims', TRUNC(SYSDATE) + 3, 'OPEN', SYSDATE
  FROM PM_USERS WHERE role_code IN ('ADMIN','ADJUSTER');
INSERT INTO PM_TASKS (task_id, user_id, title, due_date, status, created_at)
SELECT SEQ_TASKS.NEXTVAL, user_id, 'Follow up on quotes older than 30 days', TRUNC(SYSDATE) + 7, 'OPEN', SYSDATE
  FROM PM_USERS WHERE role_code IN ('ADMIN','UNDERWRITER');
INSERT INTO PM_TASKS (task_id, user_id, title, due_date, status, created_at)
SELECT SEQ_TASKS.NEXTVAL, user_id, 'Verify customer contact details', TRUNC(SYSDATE) - 2, 'OPEN', SYSDATE
  FROM PM_USERS WHERE role_code = 'CLERK';
INSERT INTO PM_TASKS (task_id, user_id, title, due_date, status, created_at, done_at)
SELECT SEQ_TASKS.NEXTVAL, user_id, 'Complete security training', TRUNC(SYSDATE) - 10, 'DONE', SYSDATE - 12, SYSDATE - 10
  FROM PM_USERS;

INSERT INTO PM_REFERRALS (referral_id, policy_id, reason, status, assigned_to, created_at)
SELECT SEQ_REFERRALS.NEXTVAL, p.policy_id, 'Quote above automatic approval limit', 'PENDING',
       uw.uid, SYSDATE
  FROM PM_POLICIES p, (SELECT MIN(user_id) uid FROM PM_USERS WHERE role_code = 'UNDERWRITER') uw
 WHERE p.status = 'QUOTE' AND p.coverage_limit >= 250000;

INSERT INTO PM_MORATORIUMS (moratorium_id, name, mor_type, state, product_code, reason, start_date, end_date,
                            active_flag, declared_by)
SELECT SEQ_MORATORIUMS.NEXTVAL, 'Coastal wind review', 'NEW_BUSINESS', 'TX', 'HO3',
        'Synthetic example: pause new homeowner business pending wind study', TRUNC(SYSDATE) - 30, TRUNC(SYSDATE) + 60, 'Y',
        a.uid FROM (SELECT MIN(user_id) uid FROM PM_USERS WHERE role_code = 'ADMIN') a;
INSERT INTO PM_MORATORIUMS (moratorium_id, name, mor_type, state, product_code, reason, start_date, end_date,
                            active_flag, declared_by)
SELECT SEQ_MORATORIUMS.NEXTVAL, 'Hail season renewals', 'RENEWAL', 'CO', NULL,
        'Synthetic example: expired moratorium kept for history', TRUNC(SYSDATE) - 120, TRUNC(SYSDATE) - 60, 'N',
        a.uid FROM (SELECT MIN(user_id) uid FROM PM_USERS WHERE role_code = 'ADMIN') a;

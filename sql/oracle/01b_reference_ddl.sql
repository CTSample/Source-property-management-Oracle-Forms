-- 01b_reference_ddl.sql
-- Schema additions that align this project with the reference application (dotnetthickclient_code):
-- customer profile fields and risk tier, tasks, underwriting referrals and moratoriums.
-- Runs after 01a_lookups.sql and BEFORE the PL/SQL packages, so the packages compile against these
-- columns. New customer columns start nullable; 03_reference_backfill.sql fills the seed rows and then
-- adds the NOT NULL and CHECK constraints. Oracle 8i-compatible. NOT run on Oracle (none available).

-- 1. Customer profile columns (nullable first so existing rows can be backfilled)
ALTER TABLE PM_CUSTOMERS ADD (
  customer_number VARCHAR2(10),
  customer_type   CHAR(1),
  company_name    VARCHAR2(80),
  mobile          VARCHAR2(20),
  address2        VARCHAR2(80),
  credit_score    NUMBER(3),
  annual_income   NUMBER(12,2),
  occupation      VARCHAR2(40),
  risk_tier       VARCHAR2(12)
);

-- 2. Tasks (dashboard tile "My Tasks")
CREATE TABLE PM_TASKS (
  task_id    NUMBER(10) PRIMARY KEY,
  user_id    NUMBER(10) NOT NULL REFERENCES PM_USERS(user_id),
  title      VARCHAR2(100) NOT NULL,
  due_date   DATE NOT NULL,
  status     VARCHAR2(8) DEFAULT 'OPEN' NOT NULL CHECK (status IN ('OPEN','DONE')),
  policy_id  NUMBER(10) REFERENCES PM_POLICIES(policy_id),
  claim_id   NUMBER(10) REFERENCES PM_CLAIMS(claim_id),
  created_at DATE NOT NULL,
  done_at    DATE
);
CREATE SEQUENCE SEQ_TASKS START WITH 1000 INCREMENT BY 1 NOCACHE;
CREATE INDEX IX_TASK_USER ON PM_TASKS(user_id, status);

-- 3. Underwriting referrals (reference: Underwriting.Referrals)
CREATE TABLE PM_REFERRALS (
  referral_id   NUMBER(10) PRIMARY KEY,
  policy_id     NUMBER(10) NOT NULL REFERENCES PM_POLICIES(policy_id),
  reason        VARCHAR2(200) NOT NULL,
  status        VARCHAR2(12) DEFAULT 'PENDING' NOT NULL
                CHECK (status IN ('PENDING','APPROVED','DECLINED','CONDITIONAL')),
  assigned_to   NUMBER(10) REFERENCES PM_USERS(user_id),
  decided_by    NUMBER(10) REFERENCES PM_USERS(user_id),
  decided_at    DATE,
  decision_note VARCHAR2(200),
  created_at    DATE NOT NULL
);
CREATE SEQUENCE SEQ_REFERRALS START WITH 1000 INCREMENT BY 1 NOCACHE;
CREATE INDEX IX_REF_STATUS ON PM_REFERRALS(status);

-- 4. Moratoriums (reference: Underwriting.Moratoriums): block new business or renewals in a state
CREATE TABLE PM_MORATORIUMS (
  moratorium_id NUMBER(10) PRIMARY KEY,
  name          VARCHAR2(80) NOT NULL,
  mor_type      VARCHAR2(12) NOT NULL CHECK (mor_type IN ('NEW_BUSINESS','RENEWAL','ALL')),
  state         VARCHAR2(2) NOT NULL,
  product_code  VARCHAR2(10),
  reason        VARCHAR2(200),
  start_date    DATE NOT NULL,
  end_date      DATE,
  active_flag   CHAR(1) DEFAULT 'Y' NOT NULL CHECK (active_flag IN ('Y','N')),
  declared_by   NUMBER(10) REFERENCES PM_USERS(user_id)
);
CREATE SEQUENCE SEQ_MORATORIUMS START WITH 1000 INCREMENT BY 1 NOCACHE;


-- 01a_lookups.sql
-- Lookup tables used by record-group queries in the Forms modules.
-- Oracle 8i-compatible DDL. NOT compiled or executed in this sandbox.

CREATE TABLE PM_STATES (
  state_code VARCHAR2(2) PRIMARY KEY,
  state_name VARCHAR2(30) NOT NULL
);

CREATE TABLE PM_PRODUCTS (
  product_code VARCHAR2(10) PRIMARY KEY,
  product_name VARCHAR2(40) NOT NULL,
  base_rate NUMBER(8,6) NOT NULL
);

CREATE TABLE PM_LOSS_TYPES (
  loss_type VARCHAR2(12) PRIMARY KEY,
  description VARCHAR2(40) NOT NULL
);

INSERT INTO PM_STATES VALUES ('CO', 'Colorado');
INSERT INTO PM_STATES VALUES ('IL', 'Illinois');
INSERT INTO PM_STATES VALUES ('OH', 'Ohio');
INSERT INTO PM_STATES VALUES ('OR', 'Oregon');
INSERT INTO PM_STATES VALUES ('TX', 'Texas');
INSERT INTO PM_STATES VALUES ('WI', 'Wisconsin');

INSERT INTO PM_PRODUCTS VALUES ('HO3', 'Homeowners HO-3', 0.004500);
INSERT INTO PM_PRODUCTS VALUES ('HO6', 'Condominium HO-6', 0.003500);
INSERT INTO PM_PRODUCTS VALUES ('DWELLING', 'Dwelling Fire DP-3', 0.005000);
INSERT INTO PM_PRODUCTS VALUES ('COMMERCIAL', 'Commercial Property', 0.006500);

INSERT INTO PM_LOSS_TYPES VALUES ('FIRE', 'Fire and smoke');
INSERT INTO PM_LOSS_TYPES VALUES ('WATER', 'Water damage');
INSERT INTO PM_LOSS_TYPES VALUES ('THEFT', 'Theft');
INSERT INTO PM_LOSS_TYPES VALUES ('WIND', 'Windstorm');
INSERT INTO PM_LOSS_TYPES VALUES ('HAIL', 'Hail');
INSERT INTO PM_LOSS_TYPES VALUES ('LIABILITY', 'Personal liability');

-- User list for LOVs and the audit filter. Excludes salt, pwd_hash, iterations and lock data, so
-- the client role can be granted this view and never SELECT on PM_USERS itself.
CREATE OR REPLACE VIEW PM_USERS_V AS
SELECT user_id, username, full_name, role_code, active_flag FROM PM_USERS;

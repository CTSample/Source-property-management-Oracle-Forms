-- pm_csv.pks
-- CSV cell escaping. Neutralises spreadsheet formula injection and quotes special characters.
-- Oracle 8i-compatible PL/SQL. NOT compiled or executed in this sandbox.

CREATE OR REPLACE PACKAGE pm_csv AS

  -- Returns one CSV-safe cell value (without the surrounding comma).
  FUNCTION cell(p_value IN VARCHAR2) RETURN VARCHAR2;

END pm_csv;
/

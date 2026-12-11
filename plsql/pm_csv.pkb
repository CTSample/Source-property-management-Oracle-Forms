CREATE OR REPLACE PACKAGE BODY pm_csv AS

  FUNCTION cell(p_value IN VARCHAR2) RETURN VARCHAR2 IS
    v VARCHAR2(4000) := p_value;
  BEGIN
    IF v IS NULL THEN
      RETURN NULL;
    END IF;

    -- Formula-like prefixes: prepend an apostrophe so spreadsheets treat the cell as text.
    IF SUBSTR(v, 1, 1) IN ('=', '+', '-', '@', CHR(9), CHR(13)) THEN
      v := '''' || v;
    END IF;

    IF INSTR(v, ',') > 0 OR INSTR(v, '"') > 0 OR INSTR(v, CHR(10)) > 0 OR INSTR(v, CHR(13)) > 0 THEN
      v := '"' || REPLACE(v, '"', '""') || '"';
    END IF;

    RETURN v;
  END cell;

END pm_csv;
/

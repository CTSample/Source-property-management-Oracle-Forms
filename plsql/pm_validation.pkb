-- pm_validation.pkb
-- Validators are deliberately plain character loops: the 8i-era database has no REGEXP_LIKE.
-- Messages are user-facing text (they surface in Forms alerts), so keep them short and specific.

CREATE OR REPLACE PACKAGE BODY pm_validation AS

  c_states CONSTANT VARCHAR2(200) :=
    ',AL,AK,AZ,AR,CA,CO,CT,DE,DC,FL,GA,HI,ID,IL,IN,IA,KS,KY,LA,ME,MD,MA,MI,MN,MS,MO,MT,NE,NV,NH,NJ,NM,NY,NC,ND,OH,OK,OR,PA,RI,SC,SD,TN,TX,UT,VT,VA,WA,WV,WI,WY,';

  PROCEDURE fail(p_msg IN VARCHAR2) IS
  BEGIN
    RAISE_APPLICATION_ERROR(pm_security.c_validation, p_msg);
  END fail;

  ------------------------------------------------------------------ character helpers

  FUNCTION is_digit(p_char IN VARCHAR2) RETURN BOOLEAN IS
  BEGIN
    RETURN p_char IS NOT NULL AND LENGTH(p_char) = 1 AND p_char BETWEEN '0' AND '9';
  END is_digit;

  FUNCTION is_alpha(p_char IN VARCHAR2) RETURN BOOLEAN IS
  BEGIN
    RETURN p_char IS NOT NULL AND LENGTH(p_char) = 1
           AND (p_char BETWEEN 'A' AND 'Z' OR p_char BETWEEN 'a' AND 'z');
  END is_alpha;

  FUNCTION digits_only(p_value IN VARCHAR2) RETURN VARCHAR2 IS
    v_out VARCHAR2(4000) := NULL;
    v_ch  VARCHAR2(1);
  BEGIN
    IF p_value IS NULL THEN
      RETURN NULL;
    END IF;
    FOR i IN 1 .. LENGTH(p_value) LOOP
      v_ch := SUBSTR(p_value, i, 1);
      IF is_digit(v_ch) THEN
        v_out := v_out || v_ch;
      END IF;
    END LOOP;
    RETURN v_out;
  END digits_only;

  FUNCTION matches_mask(p_value IN VARCHAR2, p_mask IN VARCHAR2) RETURN BOOLEAN IS
    v_m  VARCHAR2(1);
    v_c  VARCHAR2(1);
  BEGIN
    IF p_value IS NULL OR p_mask IS NULL OR LENGTH(p_value) <> LENGTH(p_mask) THEN
      RETURN FALSE;
    END IF;
    FOR i IN 1 .. LENGTH(p_mask) LOOP
      v_m := SUBSTR(p_mask, i, 1);
      v_c := SUBSTR(p_value, i, 1);
      IF v_m = '9' THEN
        IF NOT is_digit(v_c) THEN
          RETURN FALSE;
        END IF;
      ELSIF v_m = 'A' THEN
        IF NOT is_alpha(v_c) THEN
          RETURN FALSE;
        END IF;
      ELSIF v_m = 'X' THEN
        IF NOT (is_alpha(v_c) OR is_digit(v_c)) THEN
          RETURN FALSE;
        END IF;
      ELSIF UPPER(v_m) <> UPPER(v_c) THEN
        RETURN FALSE;
      END IF;
    END LOOP;
    RETURN TRUE;
  END matches_mask;

  -- TRUE when every character of p_value is a digit and the length is within the bounds.
  FUNCTION all_digits(p_value IN VARCHAR2, p_min IN NUMBER, p_max IN NUMBER) RETURN BOOLEAN IS
  BEGIN
    IF p_value IS NULL OR LENGTH(p_value) < p_min OR LENGTH(p_value) > p_max THEN
      RETURN FALSE;
    END IF;
    RETURN digits_only(p_value) = p_value;
  END all_digits;

  ------------------------------------------------------------------ boolean validators

  FUNCTION is_valid_postal(p_zip IN VARCHAR2) RETURN BOOLEAN IS
  BEGIN
    -- 12345 or 12345-6789
    RETURN matches_mask(p_zip, '99999') OR matches_mask(p_zip, '99999-9999');
  END is_valid_postal;

  FUNCTION is_valid_email(p_email IN VARCHAR2) RETURN BOOLEAN IS
    v_at     PLS_INTEGER;
    v_local  VARCHAR2(80);
    v_domain VARCHAR2(80);
    v_ch     VARCHAR2(1);
  BEGIN
    IF p_email IS NULL OR LENGTH(p_email) > 80 OR INSTR(p_email, ' ') > 0 THEN
      RETURN FALSE;
    END IF;

    v_at := INSTR(p_email, '@');
    -- exactly one '@', not first
    IF v_at < 2 OR INSTR(p_email, '@', v_at + 1) > 0 THEN
      RETURN FALSE;
    END IF;

    v_local  := SUBSTR(p_email, 1, v_at - 1);
    v_domain := SUBSTR(p_email, v_at + 1);

    -- domain needs a dot that is neither first nor last, and no doubled dots
    IF INSTR(v_domain, '.') < 2 OR SUBSTR(v_domain, -1) = '.' OR INSTR(v_domain, '..') > 0 THEN
      RETURN FALSE;
    END IF;
    IF SUBSTR(v_local, 1, 1) = '.' OR SUBSTR(v_local, -1) = '.' OR INSTR(v_local, '..') > 0 THEN
      RETURN FALSE;
    END IF;

    -- character whitelist
    FOR i IN 1 .. LENGTH(v_local) LOOP
      v_ch := SUBSTR(v_local, i, 1);
      IF NOT (is_alpha(v_ch) OR is_digit(v_ch) OR v_ch IN ('.', '_', '-', '+')) THEN
        RETURN FALSE;
      END IF;
    END LOOP;
    FOR i IN 1 .. LENGTH(v_domain) LOOP
      v_ch := SUBSTR(v_domain, i, 1);
      IF NOT (is_alpha(v_ch) OR is_digit(v_ch) OR v_ch IN ('.', '-')) THEN
        RETURN FALSE;
      END IF;
    END LOOP;
    RETURN TRUE;
  END is_valid_email;

  FUNCTION is_valid_phone(p_phone IN VARCHAR2) RETURN BOOLEAN IS
    v_digits VARCHAR2(40);
    v_ch     VARCHAR2(1);
  BEGIN
    IF p_phone IS NULL OR LENGTH(p_phone) > 20 THEN
      RETURN FALSE;
    END IF;
    -- only digits and the usual separators are allowed
    FOR i IN 1 .. LENGTH(p_phone) LOOP
      v_ch := SUBSTR(p_phone, i, 1);
      IF NOT (is_digit(v_ch) OR v_ch IN (' ', '-', '.', '(', ')', '+')) THEN
        RETURN FALSE;
      END IF;
    END LOOP;
    v_digits := digits_only(p_phone);
    -- 10 digits, or 11 with a leading 1; area code and exchange cannot start with 0 or 1
    IF LENGTH(v_digits) = 11 AND SUBSTR(v_digits, 1, 1) = '1' THEN
      v_digits := SUBSTR(v_digits, 2);
    END IF;
    IF LENGTH(v_digits) <> 10 THEN
      RETURN FALSE;
    END IF;
    RETURN SUBSTR(v_digits, 1, 1) NOT IN ('0', '1') AND SUBSTR(v_digits, 4, 1) NOT IN ('0', '1');
  END is_valid_phone;

  FUNCTION is_valid_policy_no(p_policy_no IN VARCHAR2) RETURN BOOLEAN IS
  BEGIN
    IF p_policy_no IS NULL OR LENGTH(p_policy_no) > 20 THEN
      RETURN FALSE;
    END IF;
    RETURN SUBSTR(p_policy_no, 1, 3) = 'PM-' AND all_digits(SUBSTR(p_policy_no, 4), 5, 10);
  END is_valid_policy_no;

  FUNCTION is_valid_synth_id(p_id IN VARCHAR2) RETURN BOOLEAN IS
  BEGIN
    -- 9xx-xx-xxxx only: the 9xx area range is never issued as a real SSN.
    RETURN matches_mask(p_id, '999-99-9999') AND SUBSTR(p_id, 1, 1) = '9';
  END is_valid_synth_id;

  ------------------------------------------------------------------ generic checks

  PROCEDURE check_required(p_value IN VARCHAR2, p_label IN VARCHAR2) IS
  BEGIN
    IF TRIM(p_value) IS NULL THEN
      fail(p_label || ' is required.');
    END IF;
  END check_required;

  PROCEDURE check_length(p_value IN VARCHAR2, p_max IN NUMBER, p_label IN VARCHAR2) IS
  BEGIN
    IF p_value IS NOT NULL AND LENGTH(p_value) > p_max THEN
      fail(p_label || ' cannot be longer than ' || TO_CHAR(p_max) || ' characters.');
    END IF;
  END check_length;

  PROCEDURE check_in_list(p_value IN VARCHAR2, p_list IN VARCHAR2, p_label IN VARCHAR2) IS
  BEGIN
    -- p_list is a comma separated list such as 'HOUSE,CONDO'; this is a string search, not SQL.
    IF p_value IS NULL OR INSTR(',' || p_list || ',', ',' || UPPER(p_value) || ',') = 0 THEN
      fail(p_label || ' is not valid.');
    END IF;
  END check_in_list;

  PROCEDURE check_state(p_state IN VARCHAR2) IS
  BEGIN
    IF p_state IS NULL OR LENGTH(p_state) <> 2 OR INSTR(c_states, ',' || UPPER(p_state) || ',') = 0 THEN
      fail('State must be a valid two-letter code.');
    END IF;
  END check_state;

  ------------------------------------------------------------------ contact data

  PROCEDURE check_postal(p_zip IN VARCHAR2, p_required IN BOOLEAN DEFAULT TRUE) IS
  BEGIN
    IF TRIM(p_zip) IS NULL THEN
      IF p_required THEN
        fail('Postal code is required.');
      END IF;
      RETURN;
    END IF;
    IF NOT is_valid_postal(TRIM(p_zip)) THEN
      fail('Postal code must look like 12345 or 12345-6789.');
    END IF;
  END check_postal;

  PROCEDURE check_email(p_email IN VARCHAR2, p_required IN BOOLEAN DEFAULT FALSE) IS
  BEGIN
    IF TRIM(p_email) IS NULL THEN
      IF p_required THEN
        fail('Email is required.');
      END IF;
      RETURN;
    END IF;
    IF NOT is_valid_email(TRIM(p_email)) THEN
      fail('Email address is not valid.');
    END IF;
  END check_email;

  PROCEDURE check_phone(p_phone IN VARCHAR2, p_required IN BOOLEAN DEFAULT FALSE) IS
  BEGIN
    IF TRIM(p_phone) IS NULL THEN
      IF p_required THEN
        fail('Phone number is required.');
      END IF;
      RETURN;
    END IF;
    IF NOT is_valid_phone(TRIM(p_phone)) THEN
      fail('Phone number must have 10 digits.');
    END IF;
  END check_phone;

  ------------------------------------------------------------------ dates

  PROCEDURE check_date_range(p_from IN DATE, p_to IN DATE, p_label IN VARCHAR2 DEFAULT 'Date range') IS
  BEGIN
    IF p_from IS NULL OR p_to IS NULL THEN
      fail(p_label || ' needs both a start and an end date.');
    END IF;
    IF TRUNC(p_to) < TRUNC(p_from) THEN
      fail(p_label || ' ends before it starts.');
    END IF;
  END check_date_range;

  PROCEDURE check_max_span(p_from IN DATE, p_to IN DATE, p_max_days IN NUMBER) IS
  BEGIN
    check_date_range(p_from, p_to, 'Period');
    IF TRUNC(p_to) - TRUNC(p_from) > p_max_days THEN
      fail('Period cannot be longer than ' || TO_CHAR(p_max_days) || ' days.');
    END IF;
  END check_max_span;

  PROCEDURE check_not_future(p_date IN DATE, p_label IN VARCHAR2) IS
  BEGIN
    IF p_date IS NULL THEN
      fail(p_label || ' is required.');
    END IF;
    IF TRUNC(p_date) > TRUNC(SYSDATE) THEN
      fail(p_label || ' cannot be in the future.');
    END IF;
  END check_not_future;

  PROCEDURE check_within(p_date IN DATE, p_from IN DATE, p_to IN DATE, p_label IN VARCHAR2) IS
  BEGIN
    IF p_date IS NULL THEN
      fail(p_label || ' is required.');
    END IF;
    IF TRUNC(p_date) < TRUNC(p_from) OR TRUNC(p_date) > TRUNC(p_to) THEN
      fail(p_label || ' must be between ' || TO_CHAR(p_from, 'DD-MON-YYYY') || ' and '
           || TO_CHAR(p_to, 'DD-MON-YYYY') || '.');
    END IF;
  END check_within;

  PROCEDURE check_dob(p_dob IN DATE, p_required IN BOOLEAN DEFAULT FALSE) IS
    v_months NUMBER;
  BEGIN
    IF p_dob IS NULL THEN
      IF p_required THEN
        fail('Date of birth is required.');
      END IF;
      RETURN;
    END IF;
    check_not_future(p_dob, 'Date of birth');
    v_months := MONTHS_BETWEEN(TRUNC(SYSDATE), TRUNC(p_dob));
    IF v_months < c_min_age * 12 THEN
      fail('Customer must be at least ' || TO_CHAR(c_min_age) || ' years old.');
    END IF;
    IF v_months > c_max_age * 12 THEN
      fail('Date of birth is not plausible.');
    END IF;
  END check_dob;

  ------------------------------------------------------------------ money and numbers

  PROCEDURE check_money(p_amount IN NUMBER, p_min IN NUMBER, p_max IN NUMBER, p_label IN VARCHAR2) IS
  BEGIN
    IF p_amount IS NULL THEN
      fail(p_label || ' is required.');
    END IF;
    -- more than two decimals would be silently rounded by the column, so refuse them
    IF p_amount <> ROUND(p_amount, 2) THEN
      fail(p_label || ' cannot have more than two decimal places.');
    END IF;
    IF p_amount < p_min OR p_amount > LEAST(p_max, c_max_money) THEN
      fail(p_label || ' must be between ' || TO_CHAR(p_min) || ' and ' || TO_CHAR(LEAST(p_max, c_max_money)) || '.');
    END IF;
  END check_money;

  PROCEDURE check_positive_money(p_amount IN NUMBER, p_label IN VARCHAR2) IS
  BEGIN
    check_money(p_amount, 0.01, c_max_money, p_label);
  END check_positive_money;

  PROCEDURE check_year_built(p_year IN NUMBER) IS
  BEGIN
    IF p_year IS NULL THEN
      RETURN;
    END IF;
    IF p_year <> TRUNC(p_year) OR p_year < 1700 OR p_year > TO_NUMBER(TO_CHAR(SYSDATE, 'YYYY')) + 1 THEN
      fail('Year built is not plausible.');
    END IF;
  END check_year_built;

  ------------------------------------------------------------------ business identifiers

  PROCEDURE check_policy_no(p_policy_no IN VARCHAR2) IS
  BEGIN
    IF NOT is_valid_policy_no(p_policy_no) THEN
      fail('Policy number must look like PM-10001.');
    END IF;
  END check_policy_no;

  PROCEDURE check_claim_no(p_claim_no IN VARCHAR2) IS
  BEGIN
    IF p_claim_no IS NULL OR SUBSTR(p_claim_no, 1, 3) <> 'CL-'
       OR NOT all_digits(SUBSTR(p_claim_no, 4), 5, 10) THEN
      fail('Claim number must look like CL-20001.');
    END IF;
  END check_claim_no;

  PROCEDURE check_synth_id(p_id IN VARCHAR2) IS
  BEGIN
    IF NOT is_valid_synth_id(p_id) THEN
      fail('Identifier must look like 9nn-nn-nnnn (synthetic test range).');
    END IF;
  END check_synth_id;

  FUNCTION normalize_synth_id(p_id IN VARCHAR2) RETURN VARCHAR2 IS
    v_d VARCHAR2(40) := digits_only(p_id);
  BEGIN
    IF v_d IS NULL OR LENGTH(v_d) <> 9 THEN
      fail('Identifier must have nine digits.');
    END IF;
    RETURN SUBSTR(v_d, 1, 3) || '-' || SUBSTR(v_d, 4, 2) || '-' || SUBSTR(v_d, 6, 4);
  END normalize_synth_id;

  ------------------------------------------------------------------ masking

  FUNCTION mask_value(p_value IN VARCHAR2, p_keep IN NUMBER DEFAULT 4) RETURN VARCHAR2 IS
    v_keep PLS_INTEGER := GREATEST(NVL(p_keep, 0), 0);
  BEGIN
    IF p_value IS NULL THEN
      RETURN NULL;
    END IF;
    IF LENGTH(p_value) <= v_keep THEN
      RETURN p_value;
    END IF;
    RETURN RPAD(c_mask_char, LENGTH(p_value) - v_keep, c_mask_char) || SUBSTR(p_value, -v_keep);
  END mask_value;

  FUNCTION mask_synth_id(p_id IN VARCHAR2) RETURN VARCHAR2 IS
    v_d VARCHAR2(40) := digits_only(p_id);
  BEGIN
    IF v_d IS NULL OR LENGTH(v_d) <> 9 THEN
      RETURN 'XXX-XX-XXXX';
    END IF;
    RETURN 'XXX-XX-' || SUBSTR(v_d, 6, 4);
  END mask_synth_id;

  FUNCTION mask_email(p_email IN VARCHAR2) RETURN VARCHAR2 IS
    v_at PLS_INTEGER := INSTR(p_email, '@');
  BEGIN
    IF p_email IS NULL THEN
      RETURN NULL;
    END IF;
    IF v_at < 2 THEN
      RETURN mask_value(p_email, 0);
    END IF;
    RETURN SUBSTR(p_email, 1, 1) || '***' || SUBSTR(p_email, v_at);
  END mask_email;

  FUNCTION mask_phone(p_phone IN VARCHAR2) RETURN VARCHAR2 IS
    v_d VARCHAR2(40) := digits_only(p_phone);
  BEGIN
    IF v_d IS NULL THEN
      RETURN NULL;
    END IF;
    IF LENGTH(v_d) = 11 THEN
      v_d := SUBSTR(v_d, 2);
    END IF;
    IF LENGTH(v_d) <> 10 THEN
      RETURN mask_value(p_phone, 4);
    END IF;
    RETURN '(XXX) XXX-' || SUBSTR(v_d, 7, 4);
  END mask_phone;

  FUNCTION is_masked(p_value IN VARCHAR2) RETURN BOOLEAN IS
  BEGIN
    RETURN p_value IS NOT NULL AND (INSTR(p_value, c_mask_char || c_mask_char) > 0 OR INSTR(p_value, '***') > 0);
  END is_masked;

  -- Unmasking cannot recover hidden characters; it only strips display separators so that a
  -- value the user typed back in can be compared with a stored one. Masked input is refused.
  FUNCTION unmask_digits(p_value IN VARCHAR2) RETURN VARCHAR2 IS
  BEGIN
    IF is_masked(p_value) THEN
      fail('A masked value cannot be used as input.');
    END IF;
    RETURN digits_only(p_value);
  END unmask_digits;

  FUNCTION format_phone(p_phone IN VARCHAR2) RETURN VARCHAR2 IS
    v_d VARCHAR2(40) := digits_only(p_phone);
  BEGIN
    IF v_d IS NULL THEN
      RETURN NULL;
    END IF;
    IF LENGTH(v_d) = 11 AND SUBSTR(v_d, 1, 1) = '1' THEN
      v_d := SUBSTR(v_d, 2);
    END IF;
    IF LENGTH(v_d) <> 10 THEN
      RETURN p_phone;
    END IF;
    RETURN '(' || SUBSTR(v_d, 1, 3) || ') ' || SUBSTR(v_d, 4, 3) || '-' || SUBSTR(v_d, 7, 4);
  END format_phone;

  FUNCTION valid_email(p_email IN VARCHAR2) RETURN NUMBER IS
  BEGIN
    IF is_valid_email(TRIM(p_email)) THEN RETURN 1; END IF;
    RETURN 0;
  END valid_email;

  FUNCTION valid_phone(p_phone IN VARCHAR2) RETURN NUMBER IS
  BEGIN
    IF is_valid_phone(TRIM(p_phone)) THEN RETURN 1; END IF;
    RETURN 0;
  END valid_phone;

  FUNCTION valid_postal_code(p_zip IN VARCHAR2) RETURN NUMBER IS
  BEGIN
    IF is_valid_postal(TRIM(p_zip)) THEN RETURN 1; END IF;
    RETURN 0;
  END valid_postal_code;

END pm_validation;
/

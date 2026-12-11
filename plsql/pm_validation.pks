-- pm_validation.pks
-- Reusable input validators, formatting and masking helpers.
-- Every check_* procedure raises pm_security.c_validation (ORA-20001) on bad input.
-- Oracle 8i-compatible PL/SQL (no REGEXP_*, no CASE). NOT compiled or executed in this sandbox.
--
-- Pattern masks used by matches_mask:  9 = digit, A = letter, X = letter or digit,
-- any other character must match literally (case-insensitive for letters).

CREATE OR REPLACE PACKAGE pm_validation AS

  c_max_money   CONSTANT NUMBER := 9999999999.99;   -- NUMBER(12,2) ceiling
  c_min_age     CONSTANT PLS_INTEGER := 18;         -- youngest policyholder, in years
  c_max_age     CONSTANT PLS_INTEGER := 120;
  c_mask_char   CONSTANT VARCHAR2(1) := 'X';

  -- Low-level helpers (return values, never raise).
  FUNCTION is_digit(p_char IN VARCHAR2) RETURN BOOLEAN;
  FUNCTION is_alpha(p_char IN VARCHAR2) RETURN BOOLEAN;
  FUNCTION digits_only(p_value IN VARCHAR2) RETURN VARCHAR2;
  FUNCTION matches_mask(p_value IN VARCHAR2, p_mask IN VARCHAR2) RETURN BOOLEAN;

  -- Boolean variants for use in IF conditions inside other packages.
  FUNCTION is_valid_email(p_email IN VARCHAR2) RETURN BOOLEAN;
  FUNCTION is_valid_phone(p_phone IN VARCHAR2) RETURN BOOLEAN;
  FUNCTION is_valid_postal(p_zip IN VARCHAR2) RETURN BOOLEAN;
  FUNCTION is_valid_policy_no(p_policy_no IN VARCHAR2) RETURN BOOLEAN;
  FUNCTION is_valid_synth_id(p_id IN VARCHAR2) RETURN BOOLEAN;

  -- Generic checks.
  PROCEDURE check_required(p_value IN VARCHAR2, p_label IN VARCHAR2);
  PROCEDURE check_length(p_value IN VARCHAR2, p_max IN NUMBER, p_label IN VARCHAR2);
  PROCEDURE check_in_list(p_value IN VARCHAR2, p_list IN VARCHAR2, p_label IN VARCHAR2);
  PROCEDURE check_state(p_state IN VARCHAR2);

  -- Contact data. NULL passes unless p_required is TRUE.
  PROCEDURE check_postal(p_zip IN VARCHAR2, p_required IN BOOLEAN DEFAULT TRUE);
  PROCEDURE check_email(p_email IN VARCHAR2, p_required IN BOOLEAN DEFAULT FALSE);
  PROCEDURE check_phone(p_phone IN VARCHAR2, p_required IN BOOLEAN DEFAULT FALSE);

  -- Dates.
  PROCEDURE check_date_range(p_from IN DATE, p_to IN DATE, p_label IN VARCHAR2 DEFAULT 'Date range');
  PROCEDURE check_max_span(p_from IN DATE, p_to IN DATE, p_max_days IN NUMBER);
  PROCEDURE check_not_future(p_date IN DATE, p_label IN VARCHAR2);
  PROCEDURE check_within(p_date IN DATE, p_from IN DATE, p_to IN DATE, p_label IN VARCHAR2);
  PROCEDURE check_dob(p_dob IN DATE, p_required IN BOOLEAN DEFAULT FALSE);

  -- Money and numbers.
  PROCEDURE check_money(p_amount IN NUMBER, p_min IN NUMBER, p_max IN NUMBER, p_label IN VARCHAR2);
  PROCEDURE check_positive_money(p_amount IN NUMBER, p_label IN VARCHAR2);
  PROCEDURE check_year_built(p_year IN NUMBER);

  -- Business identifiers.
  PROCEDURE check_policy_no(p_policy_no IN VARCHAR2);   -- PM-nnnnn (5 to 10 digits)
  PROCEDURE check_claim_no(p_claim_no IN VARCHAR2);     -- CL-nnnnn (5 to 10 digits)

  -- Synthetic SSN-like id: 999-99-9999 where the first digit must be 9 (a range real
  -- SSNs are never issued from), so sample data can never collide with a real person.
  PROCEDURE check_synth_id(p_id IN VARCHAR2);
  FUNCTION normalize_synth_id(p_id IN VARCHAR2) RETURN VARCHAR2;   -- 9 digits -> 999-99-9999

  -- Masking. mask_value keeps the last p_keep characters and replaces the rest.
  FUNCTION mask_value(p_value IN VARCHAR2, p_keep IN NUMBER DEFAULT 4) RETURN VARCHAR2;
  FUNCTION mask_synth_id(p_id IN VARCHAR2) RETURN VARCHAR2;        -- XXX-XX-1234
  FUNCTION mask_email(p_email IN VARCHAR2) RETURN VARCHAR2;        -- j***@example.org
  FUNCTION mask_phone(p_phone IN VARCHAR2) RETURN VARCHAR2;        -- (XXX) XXX-1234
  FUNCTION is_masked(p_value IN VARCHAR2) RETURN BOOLEAN;
  FUNCTION unmask_digits(p_value IN VARCHAR2) RETURN VARCHAR2;     -- strips separators only
  FUNCTION format_phone(p_phone IN VARCHAR2) RETURN VARCHAR2;      -- (555) 010-0199

  -- NUMBER-returning wrappers called from the Forms triggers (1 = valid, 0 = not valid)
  FUNCTION valid_email(p_email IN VARCHAR2) RETURN NUMBER;
  FUNCTION valid_phone(p_phone IN VARCHAR2) RETURN NUMBER;
  FUNCTION valid_postal_code(p_zip IN VARCHAR2) RETURN NUMBER;

END pm_validation;
/

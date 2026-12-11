-- pm_underwriting.pks
-- Underwriting referral queue and moratoriums, ported from the reference application
-- (frmReferralQueue, frmUnderwritingReferral, frmMoratorium; tables Underwriting.Referrals and
-- Underwriting.Moratoriums). Oracle 8i-compatible PL/SQL. NOT compiled or executed in this sandbox.
--
-- Referral rules (reference): a quote is referred when its coverage limit is at or above the automatic
-- approval limit, or the customer is SUBSTANDARD. Decisions: APPROVED, DECLINED, CONDITIONAL.
-- A DECLINED referral cancels the quote. The person who requested a referral cannot decide it.

CREATE OR REPLACE PACKAGE pm_underwriting AS

  TYPE t_cursor IS REF CURSOR;

  c_auto_limit CONSTANT NUMBER := 250000;

  -- Returns 1 when an active moratorium blocks this business, else 0.
  -- p_business is 'NEW_BUSINESS' or 'RENEWAL'.
  FUNCTION is_blocked(p_state IN VARCHAR2, p_product IN VARCHAR2, p_business IN VARCHAR2,
                      p_on_date IN DATE DEFAULT NULL) RETURN NUMBER;

  -- Raises c_conflict with the moratorium name when is_blocked = 1.
  PROCEDURE check_moratorium(p_state IN VARCHAR2, p_product IN VARCHAR2, p_business IN VARCHAR2);

  -- Returns 1 when the quote must be referred (see rules above).
  FUNCTION needs_referral(p_policy_id IN NUMBER) RETURN NUMBER;

  -- Creates a PENDING referral for a quote, assigned to the underwriter with the fewest pending items.
  PROCEDURE refer(p_policy_id IN NUMBER, p_reason IN VARCHAR2, p_referral_id OUT NUMBER);

  -- Records the decision. CONDITIONAL needs a note. DECLINED cancels the quote.
  PROCEDURE decide(p_referral_id IN NUMBER, p_decision IN VARCHAR2, p_note IN VARCHAR2);

  -- Queue for the Referral Queue screen. p_status NULL means PENDING.
  -- Columns: referral_id, policy_no, customer_number, customer_name, state, coverage_limit,
  --          reason, status, assigned_name, created_at
  FUNCTION queue(p_status IN VARCHAR2 DEFAULT NULL) RETURN t_cursor;

  -- Moratorium maintenance (ADMIN or UNDERWRITER with policies.write).
  PROCEDURE save_moratorium(p_moratorium_id IN OUT NUMBER,
                            p_name          IN VARCHAR2,
                            p_mor_type      IN VARCHAR2,
                            p_state         IN VARCHAR2,
                            p_product_code  IN VARCHAR2,
                            p_reason        IN VARCHAR2,
                            p_start_date    IN DATE,
                            p_end_date      IN DATE);
  PROCEDURE lift_moratorium(p_moratorium_id IN NUMBER);

END pm_underwriting;
/

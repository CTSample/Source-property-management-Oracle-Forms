-- pm_inspections_pkg.pks
-- Property inspections: scheduling, recording results, overdue tracking, risk scoring and the
-- link to underwriting holds on policies.
-- PM_INSPECTIONS has no status column, so the table encodes state as follows:
--   scheduled  = result 'FOLLOWUP' and notes beginning with 'SCHEDULED'
--   completed  = result 'PASS', 'FAIL' or 'FOLLOWUP' with other notes
-- An underwriting hold is a QUOTE policy being kept from activation; it is recorded by the
-- audit trail (action UW_HOLD / UW_RELEASE) because PM_POLICIES has no hold column.
-- Oracle 8i-compatible PL/SQL. NOT compiled or executed in this sandbox.

CREATE OR REPLACE PACKAGE pm_inspections_pkg AS

  TYPE t_cursor IS REF CURSOR;

  c_sched_tag        CONSTANT VARCHAR2(10) := 'SCHEDULED';
  c_interval_days    CONSTANT PLS_INTEGER := 730;   -- an inspection is due every two years
  c_lead_days        CONSTANT PLS_INTEGER := 365;   -- cannot schedule more than a year ahead
  c_hold_score       CONSTANT PLS_INTEGER := 70;    -- risk score at or above this triggers a hold

  -- Books a future inspection for a property. Returns the new inspection id.
  PROCEDURE schedule(p_property_id  IN  NUMBER,
                     p_inspector_id IN  NUMBER,
                     p_date         IN  DATE,
                     p_inspection_id OUT NUMBER);

  -- Moves a scheduled inspection to another date (and optionally another inspector).
  PROCEDURE reschedule(p_inspection_id IN NUMBER, p_date IN DATE, p_inspector_id IN NUMBER DEFAULT NULL);

  -- Records the outcome of a scheduled inspection (PASS, FAIL or FOLLOWUP) with notes.
  -- A FAIL or a risk score at or above c_hold_score places the property's QUOTE policies on hold;
  -- a PASS with a low score releases them.
  PROCEDURE record_result(p_inspection_id IN NUMBER,
                          p_result        IN VARCHAR2,
                          p_notes         IN VARCHAR2,
                          p_risk_score    OUT NUMBER);

  -- Records an unscheduled inspection that has already happened.
  PROCEDURE record_walkin(p_property_id  IN  NUMBER,
                          p_date         IN  DATE,
                          p_result       IN  VARCHAR2,
                          p_notes        IN  VARCHAR2,
                          p_inspection_id OUT NUMBER,
                          p_risk_score   OUT NUMBER);

  FUNCTION is_scheduled(p_notes IN VARCHAR2) RETURN BOOLEAN;

  -- Date the property was last inspected (completed), or NULL.
  FUNCTION last_inspected(p_property_id IN NUMBER) RETURN DATE;

  -- Properties that are overdue: never inspected and covered by an ACTIVE policy for more than
  -- c_interval_days, or last completed inspection older than c_interval_days, or a scheduled
  -- date in the past.
  -- Columns: property_id, address, city, customer_name, last_inspected, days_overdue, reason
  FUNCTION overdue RETURN t_cursor;

  -- Number of overdue properties (same rules as overdue).
  FUNCTION overdue_count RETURN NUMBER;

  -- Risk score 0 to 100 for a property: age of building, size of the insured value, claim
  -- history on its policies and the latest inspection outcome. Higher means riskier.
  FUNCTION risk_score(p_property_id IN NUMBER) RETURN NUMBER;

  -- Hold management for the QUOTE policies of a property.
  PROCEDURE place_hold(p_policy_id IN NUMBER, p_reason IN VARCHAR2);
  PROCEDURE release_hold(p_policy_id IN NUMBER, p_reason IN VARCHAR2);
  FUNCTION is_on_hold(p_policy_id IN NUMBER) RETURN BOOLEAN;

  -- Raises c_conflict when the policy is on hold. Call from activation logic.
  PROCEDURE assert_not_on_hold(p_policy_id IN NUMBER);

END pm_inspections_pkg;
/

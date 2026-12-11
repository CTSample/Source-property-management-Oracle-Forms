-- pm_inspections_pkg.pkb
-- Scheduling and results follow the same conventions as pm_claims: lock the row, validate,
-- change it, then audit. Role names come from pm_security; no extra permission names are invented
-- ('policies' to read, 'policies.write' to schedule/record, since inspectors are underwriting staff).

CREATE OR REPLACE PACKAGE BODY pm_inspections_pkg AS

  ------------------------------------------------------------------ helpers

  PROCEDURE fail(p_code IN NUMBER, p_msg IN VARCHAR2) IS
  BEGIN
    RAISE_APPLICATION_ERROR(p_code, p_msg);
  END fail;

  PROCEDURE check_property(p_property_id IN NUMBER) IS
    v_dummy NUMBER;
  BEGIN
    SELECT property_id
      INTO v_dummy
      FROM PM_PROPERTIES
     WHERE property_id = p_property_id;
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      fail(pm_security.c_not_found, 'Property not found.');
  END check_property;

  PROCEDURE check_inspector(p_inspector_id IN NUMBER) IS
    v_active CHAR(1);
  BEGIN
    IF p_inspector_id IS NULL THEN
      RETURN;
    END IF;
    SELECT active_flag
      INTO v_active
      FROM PM_USERS
     WHERE user_id = p_inspector_id;
    IF v_active <> 'Y' THEN
      fail(pm_security.c_validation, 'Inspector is not an active user.');
    END IF;
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      fail(pm_security.c_validation, 'Inspector not found.');
  END check_inspector;

  FUNCTION is_scheduled(p_notes IN VARCHAR2) RETURN BOOLEAN IS
  BEGIN
    RETURN p_notes IS NOT NULL AND SUBSTR(p_notes, 1, LENGTH(c_sched_tag)) = c_sched_tag;
  END is_scheduled;

  FUNCTION norm_result(p_result IN VARCHAR2) RETURN VARCHAR2 IS
    v VARCHAR2(10) := UPPER(TRIM(p_result));
  BEGIN
    IF v IS NULL OR v NOT IN ('PASS', 'FAIL', 'FOLLOWUP') THEN
      fail(pm_security.c_validation, 'Result must be PASS, FAIL or FOLLOWUP.');
    END IF;
    RETURN v;
  END norm_result;

  ------------------------------------------------------------------ scheduling

  PROCEDURE schedule(p_property_id  IN  NUMBER,
                     p_inspector_id IN  NUMBER,
                     p_date         IN  DATE,
                     p_inspection_id OUT NUMBER) IS
    v_dup NUMBER;
  BEGIN
    pm_security.require_perm('policies.write');
    pm_validation.check_within(p_date, TRUNC(SYSDATE), TRUNC(SYSDATE) + c_lead_days, 'Inspection date');
    check_property(p_property_id);
    check_inspector(p_inspector_id);

    -- one open booking per property keeps the overdue list unambiguous
    SELECT COUNT(*)
      INTO v_dup
      FROM PM_INSPECTIONS
     WHERE property_id = p_property_id
       AND result = 'FOLLOWUP'
       AND notes LIKE c_sched_tag || '%'
       AND insp_date >= TRUNC(SYSDATE);
    IF v_dup > 0 THEN
      fail(pm_security.c_conflict, 'An inspection is already scheduled for this property.');
    END IF;

    SELECT SEQ_INSPECTIONS.NEXTVAL INTO p_inspection_id FROM DUAL;

    INSERT INTO PM_INSPECTIONS (inspection_id, property_id, inspector_id, insp_date, result, notes)
    VALUES (p_inspection_id, p_property_id, p_inspector_id, TRUNC(p_date), 'FOLLOWUP', c_sched_tag);

    pm_security.audit('INSPECT_SCHEDULE', 'PM_INSPECTIONS', p_inspection_id,
                      TO_CHAR(p_date, 'YYYY-MM-DD'));
  END schedule;

  PROCEDURE reschedule(p_inspection_id IN NUMBER, p_date IN DATE, p_inspector_id IN NUMBER DEFAULT NULL) IS
    v_result VARCHAR2(10);
    v_notes  VARCHAR2(200);
  BEGIN
    pm_security.require_perm('policies.write');
    pm_validation.check_within(p_date, TRUNC(SYSDATE), TRUNC(SYSDATE) + c_lead_days, 'Inspection date');
    check_inspector(p_inspector_id);

    BEGIN
      SELECT result, notes
        INTO v_result, v_notes
        FROM PM_INSPECTIONS
       WHERE inspection_id = p_inspection_id
         FOR UPDATE;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        fail(pm_security.c_not_found, 'Inspection not found.');
    END;

    IF v_result <> 'FOLLOWUP' OR NOT is_scheduled(v_notes) THEN
      fail(pm_security.c_conflict, 'Only a scheduled inspection can be moved.');
    END IF;

    UPDATE PM_INSPECTIONS
       SET insp_date = TRUNC(p_date),
           inspector_id = NVL(p_inspector_id, inspector_id)
     WHERE inspection_id = p_inspection_id;

    pm_security.audit('INSPECT_RESCHEDULE', 'PM_INSPECTIONS', p_inspection_id,
                      TO_CHAR(p_date, 'YYYY-MM-DD'));
  END reschedule;

  ------------------------------------------------------------------ results

  PROCEDURE apply_underwriting(p_property_id IN NUMBER, p_result IN VARCHAR2, p_score IN NUMBER) IS
    CURSOR c_quotes IS
      SELECT policy_id
        FROM PM_POLICIES
       WHERE property_id = p_property_id
         AND status = 'QUOTE';
  BEGIN
    FOR r IN c_quotes LOOP
      IF p_result = 'FAIL' OR p_score >= c_hold_score THEN
        IF NOT is_on_hold(r.policy_id) THEN
          place_hold(r.policy_id, 'Inspection ' || p_result || ', score ' || TO_CHAR(p_score));
        END IF;
      ELSIF p_result = 'PASS' AND p_score < c_hold_score THEN
        IF is_on_hold(r.policy_id) THEN
          release_hold(r.policy_id, 'Inspection passed, score ' || TO_CHAR(p_score));
        END IF;
      END IF;
    END LOOP;
  END apply_underwriting;

  PROCEDURE record_result(p_inspection_id IN NUMBER,
                          p_result        IN VARCHAR2,
                          p_notes         IN VARCHAR2,
                          p_risk_score    OUT NUMBER) IS
    v_result   VARCHAR2(10) := norm_result(p_result);
    v_property NUMBER;
    v_cur_res  VARCHAR2(10);
    v_cur_note VARCHAR2(200);
    v_date     DATE;
  BEGIN
    pm_security.require_perm('policies.write');

    -- A completed inspection must have notes that do not look like a booking marker.
    IF TRIM(p_notes) IS NULL OR is_scheduled(TRIM(p_notes)) THEN
      fail(pm_security.c_validation, 'Findings are required and cannot start with ' || c_sched_tag || '.');
    END IF;

    BEGIN
      SELECT property_id, result, notes, insp_date
        INTO v_property, v_cur_res, v_cur_note, v_date
        FROM PM_INSPECTIONS
       WHERE inspection_id = p_inspection_id
         FOR UPDATE;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        fail(pm_security.c_not_found, 'Inspection not found.');
    END;

    IF v_cur_res <> 'FOLLOWUP' OR NOT is_scheduled(v_cur_note) THEN
      fail(pm_security.c_conflict, 'Inspection has already been recorded.');
    END IF;

    IF TRUNC(v_date) > TRUNC(SYSDATE) THEN
      fail(pm_security.c_conflict, 'Inspection is scheduled for a future date.');
    END IF;

    UPDATE PM_INSPECTIONS
       SET result = v_result,
           notes = SUBSTR(TRIM(p_notes), 1, 200),
           inspector_id = NVL(inspector_id, pm_security.current_user_id)
     WHERE inspection_id = p_inspection_id;

    -- the score reads the row just updated, so it reflects this result
    p_risk_score := risk_score(v_property);
    apply_underwriting(v_property, v_result, p_risk_score);

    pm_security.audit('INSPECT_RESULT', 'PM_INSPECTIONS', p_inspection_id,
                      v_result || ' score=' || TO_CHAR(p_risk_score));
  END record_result;

  PROCEDURE record_walkin(p_property_id  IN  NUMBER,
                          p_date         IN  DATE,
                          p_result       IN  VARCHAR2,
                          p_notes        IN  VARCHAR2,
                          p_inspection_id OUT NUMBER,
                          p_risk_score   OUT NUMBER) IS
    v_result VARCHAR2(10) := norm_result(p_result);
  BEGIN
    pm_security.require_perm('policies.write');
    pm_validation.check_not_future(p_date, 'Inspection date');
    check_property(p_property_id);
    IF TRIM(p_notes) IS NULL OR is_scheduled(TRIM(p_notes)) THEN
      fail(pm_security.c_validation, 'Findings are required and cannot start with ' || c_sched_tag || '.');
    END IF;

    SELECT SEQ_INSPECTIONS.NEXTVAL INTO p_inspection_id FROM DUAL;

    INSERT INTO PM_INSPECTIONS (inspection_id, property_id, inspector_id, insp_date, result, notes)
    VALUES (p_inspection_id, p_property_id, pm_security.current_user_id, TRUNC(p_date), v_result,
            SUBSTR(TRIM(p_notes), 1, 200));

    p_risk_score := risk_score(p_property_id);
    apply_underwriting(p_property_id, v_result, p_risk_score);

    pm_security.audit('INSPECT_WALKIN', 'PM_INSPECTIONS', p_inspection_id,
                      v_result || ' score=' || TO_CHAR(p_risk_score));
  END record_walkin;

  FUNCTION last_inspected(p_property_id IN NUMBER) RETURN DATE IS
    v_date DATE;
  BEGIN
    SELECT MAX(insp_date)
      INTO v_date
      FROM PM_INSPECTIONS
     WHERE property_id = p_property_id
       AND NOT (result = 'FOLLOWUP' AND notes LIKE c_sched_tag || '%');
    RETURN v_date;
  END last_inspected;

  ------------------------------------------------------------------ overdue

  -- Shared WHERE logic lives in one place by selecting the same three branches in both callers
  -- through a view-like inline query; kept as a cursor so overdue and overdue_count agree.
  FUNCTION overdue RETURN t_cursor IS
    v_cur t_cursor;
  BEGIN
    pm_security.require_perm('policies');

    OPEN v_cur FOR
      SELECT x.property_id,
             x.address,
             x.city,
             x.customer_name,
             x.last_insp AS last_inspected,
             TRUNC(SYSDATE) - NVL(x.sched_date, x.last_insp + c_interval_days) AS days_overdue,
             DECODE(x.sched_date, NULL, 'INSPECTION DUE', 'SCHEDULED DATE MISSED') AS reason
        FROM (SELECT pr.property_id,
                     pr.address,
                     pr.city,
                     cu.last_name || ', ' || cu.first_name AS customer_name,
                     li.last_insp,
                     sd.sched_date,
                     cv.covered_since
                FROM PM_PROPERTIES pr, PM_CUSTOMERS cu,
                     -- grouped inline views instead of scalar subqueries (not accepted by 8i PL/SQL)
                     (SELECT property_id, MAX(insp_date) AS last_insp FROM PM_INSPECTIONS
                       WHERE NOT (result = 'FOLLOWUP' AND notes LIKE c_sched_tag || '%')
                       GROUP BY property_id) li,
                     (SELECT property_id, MIN(insp_date) AS sched_date FROM PM_INSPECTIONS
                       WHERE result = 'FOLLOWUP'
                         AND notes LIKE c_sched_tag || '%'
                         AND insp_date < TRUNC(SYSDATE)
                       GROUP BY property_id) sd,
                     (SELECT property_id, MIN(effective_date) AS covered_since FROM PM_POLICIES
                       WHERE status = 'ACTIVE'
                       GROUP BY property_id) cv
               WHERE pr.customer_id = cu.customer_id
                 AND pr.property_id = li.property_id(+)
                 AND pr.property_id = sd.property_id(+)
                 AND pr.property_id = cv.property_id(+)) x
       WHERE x.covered_since IS NOT NULL
         AND (x.sched_date IS NOT NULL
              OR (x.last_insp IS NULL AND x.covered_since < TRUNC(SYSDATE) - c_interval_days)
              OR x.last_insp < TRUNC(SYSDATE) - c_interval_days)
       ORDER BY days_overdue DESC, x.property_id;

    RETURN v_cur;
  END overdue;

  FUNCTION overdue_count RETURN NUMBER IS
    v_n NUMBER;
  BEGIN
    pm_security.require_perm('policies');

    SELECT COUNT(*)
      INTO v_n
      FROM PM_PROPERTIES pr
     WHERE EXISTS (SELECT 1 FROM PM_POLICIES po
                    WHERE po.property_id = pr.property_id
                      AND po.status = 'ACTIVE')
       AND (EXISTS (SELECT 1 FROM PM_INSPECTIONS i
                     WHERE i.property_id = pr.property_id
                       AND i.result = 'FOLLOWUP'
                       AND i.notes LIKE c_sched_tag || '%'
                       AND i.insp_date < TRUNC(SYSDATE))
            OR (SELECT MAX(i.insp_date) FROM PM_INSPECTIONS i
                 WHERE i.property_id = pr.property_id
                   AND NOT (i.result = 'FOLLOWUP' AND i.notes LIKE c_sched_tag || '%'))
               < TRUNC(SYSDATE) - c_interval_days
            OR (NOT EXISTS (SELECT 1 FROM PM_INSPECTIONS i
                             WHERE i.property_id = pr.property_id
                               AND NOT (i.result = 'FOLLOWUP' AND i.notes LIKE c_sched_tag || '%'))
                AND (SELECT MIN(po.effective_date) FROM PM_POLICIES po
                      WHERE po.property_id = pr.property_id
                        AND po.status = 'ACTIVE') < TRUNC(SYSDATE) - c_interval_days));
    RETURN v_n;
  END overdue_count;

  ------------------------------------------------------------------ risk score

  FUNCTION risk_score(p_property_id IN NUMBER) RETURN NUMBER IS
    v_year    NUMBER;
    v_value   NUMBER;
    v_type    VARCHAR2(12);
    v_claims  NUMBER;
    v_paid    NUMBER;
    v_last    VARCHAR2(10);
    v_score   NUMBER := 0;
  BEGIN
    BEGIN
      SELECT year_built, replacement_value, property_type
        INTO v_year, v_value, v_type
        FROM PM_PROPERTIES
       WHERE property_id = p_property_id;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        fail(pm_security.c_not_found, 'Property not found.');
    END;

    -- Building age: up to 25 points.
    IF v_year IS NULL THEN
      v_score := v_score + 15;                       -- unknown is treated as middling
    ELSIF v_year < 1950 THEN
      v_score := v_score + 25;
    ELSIF v_year < 1980 THEN
      v_score := v_score + 15;
    ELSIF v_year < 2000 THEN
      v_score := v_score + 8;
    END IF;

    -- Insured value: up to 15 points; large values mean large losses.
    IF v_value >= 1000000 THEN
      v_score := v_score + 15;
    ELSIF v_value >= 500000 THEN
      v_score := v_score + 10;
    ELSIF v_value >= 250000 THEN
      v_score := v_score + 5;
    END IF;

    -- Use type: commercial exposure carries more points than residential.
    IF v_type = 'COMMERCIAL' THEN
      v_score := v_score + 10;
    ELSIF v_type = 'APARTMENT' THEN
      v_score := v_score + 5;
    END IF;

    -- Claim history over the last five years: up to 30 points.
    SELECT COUNT(*), NVL(SUM(cl.paid_amt), 0)
      INTO v_claims, v_paid
      FROM PM_CLAIMS cl, PM_POLICIES po
     WHERE cl.policy_id = po.policy_id
       AND po.property_id = p_property_id
       AND cl.loss_date >= ADD_MONTHS(TRUNC(SYSDATE), -60);
    v_score := v_score + LEAST(v_claims * 10, 20);
    IF v_paid >= 50000 THEN
      v_score := v_score + 10;
    ELSIF v_paid >= 10000 THEN
      v_score := v_score + 5;
    END IF;

    -- Latest completed inspection: up to 20 points, or a credit for a clean pass.
    BEGIN
      SELECT result
        INTO v_last
        FROM PM_INSPECTIONS
       WHERE property_id = p_property_id
         AND NOT (result = 'FOLLOWUP' AND notes LIKE c_sched_tag || '%')
         AND insp_date = (SELECT MAX(i.insp_date) FROM PM_INSPECTIONS i
                           WHERE i.property_id = p_property_id
                             AND NOT (i.result = 'FOLLOWUP' AND i.notes LIKE c_sched_tag || '%'))
         AND inspection_id = (SELECT MAX(i2.inspection_id) FROM PM_INSPECTIONS i2
                               WHERE i2.property_id = p_property_id
                                 AND i2.insp_date = (SELECT MAX(i3.insp_date) FROM PM_INSPECTIONS i3
                                                      WHERE i3.property_id = p_property_id
                                                        AND NOT (i3.result = 'FOLLOWUP' AND i3.notes LIKE c_sched_tag || '%'))
                                 AND NOT (i2.result = 'FOLLOWUP' AND i2.notes LIKE c_sched_tag || '%'));
    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        v_last := NULL;
    END;

    IF v_last IS NULL THEN
      v_score := v_score + 10;                       -- never inspected
    ELSIF v_last = 'FAIL' THEN
      v_score := v_score + 20;
    ELSIF v_last = 'FOLLOWUP' THEN
      v_score := v_score + 10;
    ELSE
      v_score := v_score - 5;                        -- clean pass
    END IF;

    RETURN LEAST(GREATEST(v_score, 0), 100);
  END risk_score;

  ------------------------------------------------------------------ underwriting hold

  -- The latest UW_HOLD / UW_RELEASE audit row for the policy decides the state.
  FUNCTION is_on_hold(p_policy_id IN NUMBER) RETURN BOOLEAN IS
    v_action VARCHAR2(30);
  BEGIN
    SELECT action
      INTO v_action
      FROM PM_AUDIT_LOG
     WHERE entity = 'PM_POLICIES'
       AND entity_id = p_policy_id
       AND action IN ('UW_HOLD', 'UW_RELEASE')
       AND audit_id = (SELECT MAX(audit_id) FROM PM_AUDIT_LOG
                        WHERE entity = 'PM_POLICIES'
                          AND entity_id = p_policy_id
                          AND action IN ('UW_HOLD', 'UW_RELEASE'));
    RETURN v_action = 'UW_HOLD';
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      RETURN FALSE;
  END is_on_hold;

  PROCEDURE place_hold(p_policy_id IN NUMBER, p_reason IN VARCHAR2) IS
    v_status VARCHAR2(10);
  BEGIN
    pm_security.require_perm('policies.write');
    BEGIN
      SELECT status INTO v_status FROM PM_POLICIES WHERE policy_id = p_policy_id FOR UPDATE;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        fail(pm_security.c_not_found, 'Policy not found.');
    END;
    IF v_status <> 'QUOTE' THEN
      fail(pm_security.c_conflict, 'Only a quote can be placed on underwriting hold.');
    END IF;
    IF is_on_hold(p_policy_id) THEN
      RETURN;
    END IF;
    pm_security.audit('UW_HOLD', 'PM_POLICIES', p_policy_id, p_reason);
  END place_hold;

  PROCEDURE release_hold(p_policy_id IN NUMBER, p_reason IN VARCHAR2) IS
  BEGIN
    pm_security.require_perm('policies.write');
    IF NOT is_on_hold(p_policy_id) THEN
      fail(pm_security.c_conflict, 'Policy is not on hold.');
    END IF;
    pm_security.audit('UW_RELEASE', 'PM_POLICIES', p_policy_id, p_reason);
  END release_hold;

  PROCEDURE assert_not_on_hold(p_policy_id IN NUMBER) IS
  BEGIN
    IF is_on_hold(p_policy_id) THEN
      fail(pm_security.c_conflict, 'Policy is on underwriting hold pending inspection review.');
    END IF;
  END assert_not_on_hold;

END pm_inspections_pkg;
/

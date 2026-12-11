-- pm_dashboard.pks
-- Figures for the main dashboard form PM_MAIN, ported from the reference application's dashboard
-- (frmDashboardMain: tiles Open Claims, Active Policies, My Tasks, Overdue, plus a recent-activity list).
-- Oracle 8i-compatible PL/SQL. NOT compiled or executed in this sandbox.

CREATE OR REPLACE PACKAGE pm_dashboard AS

  TYPE t_cursor IS REF CURSOR;

  -- All four tiles in one round trip (client-server: one call per refresh, not four).
  -- Open claims    : claims in OPEN or INVESTIG. Adjusters see their own; other roles see all.
  -- Active policies: policies in ACTIVE status.
  -- My tasks       : OPEN tasks for the signed-in user.
  -- Overdue        : the user's OPEN tasks past due plus OVERDUE invoices (billing roles only).
  PROCEDURE tiles(p_open_claims     OUT NUMBER,
                  p_active_policies OUT NUMBER,
                  p_my_tasks        OUT NUMBER,
                  p_overdue         OUT NUMBER);

  -- Pending underwriting referrals (shown on the dashboard for roles holding policies.write).
  FUNCTION pending_referrals RETURN NUMBER;

  -- The signed-in user's open tasks, earliest due first.
  -- Columns: task_id, title, due_date, overdue_flag ('Y'/'N'), policy_id, claim_id
  FUNCTION my_tasks RETURN t_cursor;

  -- Marks one of the signed-in user's tasks as done.
  PROCEDURE complete_task(p_task_id IN NUMBER);

  -- Adds a task for the signed-in user (Quick Action "My Tasks").
  PROCEDURE add_task(p_title IN VARCHAR2, p_due_date IN DATE, p_task_id OUT NUMBER);

  -- Last 20 audit rows for the signed-in user. Columns: logged_at, action, entity, entity_id, detail
  FUNCTION recent_activity RETURN t_cursor;

END pm_dashboard;
/

-- pm_claims_pkg.pks
-- Claim registration, status workflow, payment request and approval.
-- Oracle 8i-compatible PL/SQL. NOT compiled or executed in this sandbox.

CREATE OR REPLACE PACKAGE pm_claims_pkg AS

  c_loss_types CONSTANT VARCHAR2(100) := 'FIRE,WATER,THEFT,WIND,HAIL,LIABILITY';

  -- Registers a claim on an active, lapsed or expired policy. Loss date must be within the policy period.
  PROCEDURE create_claim(p_policy_id   IN  NUMBER,
                         p_loss_date   IN  DATE,
                         p_loss_type   IN  VARCHAR2,
                         p_description IN  VARCHAR2,
                         p_reserve     IN  NUMBER,
                         p_claim_id    OUT NUMBER,
                         p_claim_no    OUT VARCHAR2);

  -- Moves a claim along OPEN -> INVESTIG -> APPROVED|DENIED -> CLOSED. Only administrators may deny.
  PROCEDURE change_status(p_claim_id IN NUMBER, p_target IN VARCHAR2);

  -- Requests a payment against an approved claim. Total (paid + pending + new) may not exceed reserve.
  PROCEDURE request_payment(p_claim_id   IN  NUMBER,
                            p_amount     IN  NUMBER,
                            p_payment_id OUT NUMBER);

  -- Approves or rejects a pending payment. p_decision is 'APPROVE' or 'REJECT'.
  -- The requester may not decide their own payment.
  PROCEDURE decide_payment(p_payment_id IN NUMBER, p_decision IN VARCHAR2);

END pm_claims_pkg;
/

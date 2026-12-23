namespace Transactra.Web.Infrastructure;

public static class ResultMessages
{
    public static string For(string code) => code switch
    {
        "OK" => "The change was saved.",
        "UNDER_18" => "Applicants must be 18 or older.",
        "APPLICATION_IN_PROGRESS" => "You already have an application in progress.",
        "OPEN_MATCH" => "Resolve all open watchlist matches before deciding.",
        "SCREENING_REQUIRED" => "Screen the current application revision first.",
        "IDENTITY_IN_USE" => "That identity reference belongs to another profile.",
        "NOT_RETURNED" => "Only a returned application can be corrected.",
        "REAPPLICATION_WAIT" => "Wait 30 days after a rejection before applying again.",
        "INVALID_DOCUMENTS" => "Supply a valid national ID or passport and check all document dates.",
        "REVIEW_UNAVAILABLE" => "This application is no longer available for your review.",
        "MATCH_UNAVAILABLE" => "This match is no longer open for your review.",
        "CONFIRMED_MATCH" => "Reject the application when a match is confirmed.",
        "EXPIRED_DOCUMENTS" => "Approval requires an unexpired national ID or passport.",
        "ACCOUNT_LIMIT_REACHED" => "The customer has reached the limit for this account type.",
        "BALANCE_NOT_ZERO" => "Bring the balance to zero before closing this account.",
        "ACCOUNT_UNDER_REVIEW" => "Resolve the account's open alerts and cases before closing it.",
        "CUSTOMER_NOT_ACTIVE" => "Select a customer with an approved application.",
        "OVERDRAFT_NOT_ALLOWED" => "An overdraft requires Tier 2 or Tier 3.",
        "INVALID_TRANSITION" => "That status change is unavailable for this account.",
        "INVALID_LIMITS" => "Enter positive limits in tier order, with the single limit at or below the daily limit.",
        "TIER_NOT_ALLOWED" => "High-risk customers can only use Tier 1. Select an eligible customer and tier.",
        "ACCOUNT_NOT_ACTIVE" => "Select an active customer account.",
        "WALLET_MAX_EXCEEDED" => "The deposit exceeds the wallet balance limit.",
        "IDEMPOTENCY_MISMATCH" => "This request key was already used for different details.",
        "NOT_FOUND" => "The requested record was not found.",
        "FORBIDDEN" => "Your role is not permitted to make this change.",
        "INVALID_ACTION" => "That action is not supported.",
        "INVALID_ROLES" => "Select one or more valid staff roles. Customer cannot be mixed with staff roles.",
        "INVALID_INPUT" => "Check all required fields and try again.",
        "EMAIL_EXISTS" => "That email address is already registered.",
        "SELF_DEMOTION" => "You cannot remove your own Administrator role.",
        "SELF_DEACTIVATION" => "You cannot deactivate your own account.",
        "LAST_ADMIN" => "Keep at least one active administrator.",
        "LOCK_TIMEOUT" => "Another change is currently in progress. Try again shortly.",
        "ALREADY_CLOSED" => "This alert is already closed.",
        "ALERT_UNAVAILABLE" => "Choose an unassigned open alert.",
        "CASE_CLOSED" => "This case already has a final decision.",
        "INVALID_ASSIGNEE" => "Choose an active compliance analyst or administrator.",
        "ACCOUNT_NOT_LINKED" => "Select an account linked to this case.",
        "ALREADY_RUNNING" => "A reconciliation run is already in progress.",
        _ => "The change could not be saved. Check the details and try again."
    };
}

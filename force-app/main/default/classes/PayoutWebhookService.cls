@RestResource(urlMapping='/agrishield/v1/payout-webhook/*')
global with sharing class PayoutWebhookService {

    // Incoming JSON structure from the Bank / UPI Payment Gateway
    global class WebhookRequest {
        public String claimNumber;
        public String status;           // Expected: 'Disbursed' or 'Failed'
        public String transactionRefId;
    }

    // Standard JSON response returned by our API
    global class WebhookResponse {
        public Boolean success;
        public String message;
        public String claimNumber;
        public String currentStatus;
        public Decimal payoutAmount;
        public String transactionRefId;
    }

    // 1. GET Endpoint: Check the status of a claim -> /services/apexrest/agrishield/v1/payout-webhook/CLM-0001
    @HttpGet
    global static WebhookResponse getClaimStatus() {
        RestRequest req = RestContext.request;
        RestResponse res = RestContext.response;
        WebhookResponse response = new WebhookResponse();

        String claimNum = req.requestURI.substring(req.requestURI.lastIndexOf('/') + 1);

        if (String.isBlank(claimNum) || claimNum == 'payout-webhook') {
            res.statusCode = 400;
            response.success = false;
            response.message = 'Please provide a Claim Number in the URL (e.g., /payout-webhook/CLM-0001).';
            return response;
        }

        List<Payout_Claim__c> claims = [
            SELECT Name, Status__c, Payout_Amount__c, Transaction_Ref_ID__c
            FROM Payout_Claim__c
            WHERE Name = :claimNum
            LIMIT 1
        ];

        if (claims.isEmpty()) {
            res.statusCode = 404;
            response.success = false;
            response.message = 'Payout Claim not found: ' + claimNum;
            return response;
        }

        Payout_Claim__c claim = claims[0];
        res.statusCode = 200;
        response.success = true;
        response.message = 'Claim retrieved successfully.';
        response.claimNumber = claim.Name;
        response.currentStatus = claim.Status__c;
        response.payoutAmount = claim.Payout_Amount__c;
        response.transactionRefId = claim.Transaction_Ref_ID__c;
        return response;
    }

    // 2. POST Endpoint: Receive payment confirmation webhook from Bank / UPI Gateway
    @HttpPost
    global static WebhookResponse processPaymentWebhook() {
        RestRequest req = RestContext.request;
        RestResponse res = RestContext.response;
        WebhookResponse response = new WebhookResponse();

        String rawBody = (req.requestBody != null) ? req.requestBody.toString() : '';

        try {
            if (String.isBlank(rawBody)) {
                return buildError(res, 400, 'Request body cannot be empty.', rawBody);
            }

            WebhookRequest payload = (WebhookRequest) JSON.deserialize(rawBody, WebhookRequest.class);

            // Validate required inputs
            if (String.isBlank(payload.claimNumber) || String.isBlank(payload.status)) {
                return buildError(res, 400, 'Both claimNumber and status are required.', rawBody);
            }

            if (payload.status != 'Disbursed' && payload.status != 'Failed') {
                return buildError(res, 400, 'Invalid status. Allowed values: Disbursed or Failed.', rawBody);
            }

            if (payload.status == 'Disbursed' && String.isBlank(payload.transactionRefId)) {
                return buildError(res, 400, 'transactionRefId is required when status is Disbursed.', rawBody);
            }

            // Look up the matching Payout Claim
            List<Payout_Claim__c> claims = [
                SELECT Id, Name, Status__c, Payout_Amount__c, Transaction_Ref_ID__c, Insurance_Policy__c
                FROM Payout_Claim__c
                WHERE Name = :payload.claimNumber
                LIMIT 1
            ];

            if (claims.isEmpty()) {
                return buildError(res, 404, 'Payout Claim not found: ' + payload.claimNumber, rawBody);
            }

            Payout_Claim__c claim = claims[0];

            // Idempotency check: prevent duplicate webhook updates if already disbursed
            if (claim.Status__c == 'Disbursed') {
                res.statusCode = 200;
                response.success = true;
                response.message = 'Claim was already disbursed. No duplicate update performed.';
                response.claimNumber = claim.Name;
                response.currentStatus = claim.Status__c;
                response.payoutAmount = claim.Payout_Amount__c;
                response.transactionRefId = claim.Transaction_Ref_ID__c;
                return response;
            }

            // Update ONLY the editable fields in System Mode
            Payout_Claim__c claimToUpdate = new Payout_Claim__c(
                Id        = claim.Id,
                Status__c = payload.status
            );
            if (String.isNotBlank(payload.transactionRefId)) {
                claimToUpdate.Transaction_Ref_ID__c = payload.transactionRefId;
            }
            Database.update(claimToUpdate, AccessLevel.SYSTEM_MODE);

            // If disbursed, mark the parent Insurance Policy as 'Claimed'
            if (payload.status == 'Disbursed' && claim.Insurance_Policy__c != null) {
                Database.update(new Insurance_Policy__c(
                    Id        = claim.Insurance_Policy__c,
                    Status__c = 'Claimed'
                ), AccessLevel.SYSTEM_MODE);
            }

            // Log the successful inbound webhook
            logInboundCall(200, 'Success', 'Webhook processed for ' + claim.Name + ' -> ' + payload.status + ' | Payload: ' + rawBody);

            res.statusCode = 200;
            response.success = true;
            response.message = 'Payout Claim updated to ' + payload.status + '.';
            response.claimNumber = claim.Name;
            response.currentStatus = payload.status;
            response.payoutAmount = claim.Payout_Amount__c;
            response.transactionRefId = payload.transactionRefId;
            return response;

        } catch (Exception ex) {
            return buildError(res, 500, 'Unexpected error: ' + ex.getMessage(), rawBody);
        }
    }

    private static WebhookResponse buildError(RestResponse res, Integer code, String msg, String payload) {
        res.statusCode = code;
        logInboundCall(code, 'Failed', msg + ' | Payload: ' + payload);

        WebhookResponse err = new WebhookResponse();
        err.success = false;
        err.message = msg;
        return err;
    }

    private static void logInboundCall(Integer statusCode, String status, String body) {
        Database.insert(new Integration_Log__c(
            Endpoint__c      = '/services/apexrest/agrishield/v1/payout-webhook',
            Status_Code__c   = statusCode,
            Status__c        = status,
            Retry_Count__c   = 0,
            Response_Body__c = (body != null) ? body.left(5000) : ''
        ), AccessLevel.SYSTEM_MODE);
    }
}
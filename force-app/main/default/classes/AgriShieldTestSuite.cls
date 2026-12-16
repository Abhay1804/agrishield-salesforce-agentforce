@isTest
private class AgriShieldTestSuite {

    // Mock HTTP Callout for Open-Meteo Weather API
    private class OpenMeteoMock implements HttpCalloutMock {
        private Integer statusCode;
        private Decimal temp;
        private Decimal rain;

        public OpenMeteoMock(Integer statusCode, Decimal temp, Decimal rain) {
            this.statusCode = statusCode;
            this.temp = temp;
            this.rain = rain;
        }

        public HTTPResponse respond(HTTPRequest req) {
            HttpResponse res = new HttpResponse();
            res.setHeader('Content-Type', 'application/json');
            res.setStatusCode(statusCode);
            if (statusCode == 200) {
                res.setBody('{"daily":{"time":["' + String.valueOf(Date.today()) + '"],' +
                            '"temperature_2m_max":[' + temp + '],' +
                            '"precipitation_sum":[' + rain + '],' +
                            '"windspeed_10m_max":[14.5]}}');
            } else {
                res.setBody('{"error":"Service Unavailable"}');
            }
            return res;
        }
    }

    @TestSetup
    static void setupTestData() {
        Account farmer = new Account(
            Name = 'Test Farmer Kumar',
            UPI_ID__c = 'testfarmer@upi'
        );
        insert farmer;

        Land_Parcel__c parcel = new Land_Parcel__c(
            Name = 'Test Meerut Parcel',
            Farmer__c = farmer.Id,
            Crop_Type__c = 'Wheat',
            Acreage__c = 5.0,
            Latitude__c = 28.9845,
            Longitude__c = 77.7064,
            District__c = 'Meerut'
        );
        insert parcel;

        Insurance_Policy__c policy = new Insurance_Policy__c(
            Land_Parcel__c = parcel.Id,
            Farmer__c = farmer.Id,
            Season__c = 'Rabi',
            Start_Date__c = Date.today().addDays(-10),
            End_Date__c = Date.today().addDays(60),
            Coverage_Amount__c = 50000,
            Premium_Amount__c = 2500,
            Status__c = 'Active'
        );
        insert policy;
    }

    @isTest
    static void testWeatherBreachTriggerAndLwcDashboard() {
        Land_Parcel__c parcel = [SELECT Id FROM Land_Parcel__c LIMIT 1];

        System.Test.startTest();
        // Insert extreme heat log to trigger auto-claim creation
        Weather_Log__c log = new Weather_Log__c(
            Land_Parcel__c = parcel.Id,
            Log_Date__c = Date.today(),
            Max_Temperature__c = 46.5,
            Rainfall_mm__c = 0,
            Wind_Speed__c = 15
        );
        insert log;

        // Verify LWC Dashboard Controller reads KPIs & claims
        AgriShieldDashboardController.DashboardSummary summary =
            AgriShieldDashboardController.getDashboardData();
        System.assertEquals(1, summary.activePoliciesCount, 'Should find 1 active policy');
        System.assert(!summary.claims.isEmpty(), 'Trigger should have generated a Payout Claim');

        Id claimId = summary.claims[0].id;
        String approveMsg = AgriShieldDashboardController.approveClaim(claimId);
        System.assert(approveMsg.contains('approved'), 'Claim approval message expected');
        System.Test.stopTest();

        Payout_Claim__c updatedClaim = [SELECT Status__c FROM Payout_Claim__c WHERE Id = :claimId];
        System.assertNotEquals('Pending Approval', updatedClaim.Status__c, 'Status should advance after approval');
    }

    @isTest
    static void testDailyWeatherBatch() {
        System.Test.setMock(HttpCalloutMock.class, new OpenMeteoMock(200, 22.4, 0.0));

        System.Test.startTest();
        Database.executeBatch(new DailyWeatherBatch(), 50);
        System.Test.stopTest();

        System.assert([SELECT COUNT() FROM Weather_Log__c] > 0, 'Batch should insert a Weather Log');
    }

    @isTest
    static void testLiveParcelWeatherCheck() {
        Land_Parcel__c parcel = [SELECT Id FROM Land_Parcel__c LIMIT 1];
        System.Test.setMock(HttpCalloutMock.class, new OpenMeteoMock(200, 22.4, 0.0));

        System.Test.startTest();
        OpenMeteoService.WeatherData live = AgriShieldDashboardController.checkLiveParcelWeather(parcel.Id);
        System.Test.stopTest();

        System.assertEquals(true, live.isSuccess, 'Live weather check should succeed');
        System.assertEquals(22.4, live.maxTemp, 'Mocked temperature should match');
    }

    @isTest
    static void testOpenMeteoErrorHandling() {
        System.Test.setMock(HttpCalloutMock.class, new OpenMeteoMock(503, 0, 0));

        System.Test.startTest();
        OpenMeteoService.WeatherData failedCall = OpenMeteoService.fetchDailyWeather(28.9845, 77.7064);
        System.Test.stopTest();

        System.assertEquals(false, failedCall.isSuccess, '503 response should return isSuccess=false');
    }

    @isTest
    static void testInboundRestWebhookAndIdempotency() {
        Insurance_Policy__c pol = [SELECT Id FROM Insurance_Policy__c LIMIT 1];
        Payout_Claim__c claim = new Payout_Claim__c(
            Insurance_Policy__c = pol.Id,
            Payout_Amount__c = 12000,
            Trigger_Reason__c = 'Test Breach',
            Status__c = 'Processing'
        );
        insert claim;
        claim = [SELECT Id, Name FROM Payout_Claim__c WHERE Id = :claim.Id];

        System.Test.startTest();
        // 1. Test GET endpoint
        RestRequest getReq = new RestRequest();
        getReq.requestURI = '/services/apexrest/agrishield/v1/payout-webhook/' + claim.Name;
        getReq.httpMethod = 'GET';
        RestContext.request = getReq;
        RestContext.response = new RestResponse();

        PayoutWebhookService.WebhookResponse getRes = PayoutWebhookService.getClaimStatus();
        System.assertEquals(true, getRes.success, 'GET should find claim');

        // 2. Test POST Disbursed webhook
        RestRequest postReq = new RestRequest();
        postReq.requestURI = '/services/apexrest/agrishield/v1/payout-webhook/';
        postReq.httpMethod = 'POST';
        postReq.requestBody = Blob.valueOf('{"claimNumber":"' + claim.Name + '","status":"Disbursed","transactionRefId":"UPI-TEST-999"}');
        RestContext.request = postReq;
        RestContext.response = new RestResponse();

        PayoutWebhookService.WebhookResponse postRes = PayoutWebhookService.processPaymentWebhook();
        System.assertEquals(true, postRes.success, 'POST should disburse claim');
        System.assertEquals('Disbursed', postRes.currentStatus);

        // 3. Test Idempotency on duplicate POST
        PayoutWebhookService.WebhookResponse dupRes = PayoutWebhookService.processPaymentWebhook();
        System.assert(dupRes.message.contains('already disbursed'), 'Duplicate webhook should be idempotent');

        // 4. Test 404 Not Found
        postReq.requestBody = Blob.valueOf('{"claimNumber":"CLM-9999","status":"Disbursed","transactionRefId":"UPI-000"}');
        PayoutWebhookService.WebhookResponse notFoundRes = PayoutWebhookService.processPaymentWebhook();
        System.assertEquals(false, notFoundRes.success);
        System.Test.stopTest();
    }

    @isTest
    static void testAgentforceActionAndInvocableDisbursement() {
        Insurance_Policy__c pol = [SELECT Id FROM Insurance_Policy__c LIMIT 1];
        Payout_Claim__c claim = new Payout_Claim__c(
            Insurance_Policy__c = pol.Id,
            Payout_Amount__c = 8000,
            Trigger_Reason__c = 'Agent Test',
            Status__c = 'Approved'
        );
        insert claim;

        System.Test.setMock(HttpCalloutMock.class, new OpenMeteoMock(200, 31.0, 2.5));

        System.Test.startTest();
        PayoutDisbursementAction.enqueueDisbursement(new List<Id>{ claim.Id });

        AgriShieldAgentActions.AdvisorRequest validReq = new AgriShieldAgentActions.AdvisorRequest();
        validReq.searchTerm = 'Test Meerut Parcel';

        AgriShieldAgentActions.AdvisorRequest emptyReq = new AgriShieldAgentActions.AdvisorRequest();
        emptyReq.searchTerm = 'NonExistentFarmXYZ';

        List<AgriShieldAgentActions.AdvisorResponse> responses =
            AgriShieldAgentActions.getFarmRiskBriefing(
                new List<AgriShieldAgentActions.AdvisorRequest>{ validReq, emptyReq }
            );
        System.Test.stopTest();

        System.assertEquals(2, responses.size());
        System.assert(responses[0].briefing.contains('Test Meerut Parcel'), 'Agent briefing should include parcel name');
        System.assert(responses[1].briefing.contains('No matching'), 'Missing record should return fallback message');
    }
}
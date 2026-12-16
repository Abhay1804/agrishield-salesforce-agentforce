public without sharing class AgriShieldAgentActions {

    public class AdvisorRequest {
        @InvocableVariable(
            label='Farmer, Farm, or Claim Name'
            description='Enter a Farmer name (e.g., Suresh Verma), Land Parcel name (e.g., Agra East Farm), or Claim Number (e.g., CLM-0003).'
            required=true
        )
        public String searchTerm;
    }

    public class AdvisorResponse {
        @InvocableVariable(
            label='AgriShield Risk & Policy Briefing'
            description='Structured summary of active policies, recent payout claims, and live Open-Meteo weather conditions.'
        )
        public String briefing;
    }

    @InvocableMethod(
        label='Get Farm Risk and Claim Briefing'
        description='Retrieves active insurance policies, recent payout claims, and live weather risk for a farmer, land parcel, or claim number.'
        category='AgriShield'
    )
    public static List<AdvisorResponse> getFarmRiskBriefing(List<AdvisorRequest> requests) {
        List<AdvisorResponse> results = new List<AdvisorResponse>();

        for (AdvisorRequest req : requests) {
            AdvisorResponse res = new AdvisorResponse();
            try {
                String term = '%' + String.escapeSingleQuotes(req.searchTerm.trim()) + '%';

                List<Payout_Claim__c> claims = [
                    SELECT Name, Status__c, Payout_Amount__c, Trigger_Reason__c, Transaction_Ref_ID__c,
                           Insurance_Policy__r.Name,
                           Insurance_Policy__r.Farmer__r.Name,
                           Insurance_Policy__r.Land_Parcel__r.Name
                    FROM Payout_Claim__c
                    WHERE Name LIKE :term
                       OR Insurance_Policy__r.Farmer__r.Name LIKE :term
                       OR Insurance_Policy__r.Land_Parcel__r.Name LIKE :term
                    ORDER BY CreatedDate DESC
                    LIMIT 3
                ];

                List<Land_Parcel__c> parcels = [
                    SELECT Id, Name, Crop_Type__c, Acreage__c, District__c, Latitude__c, Longitude__c,
                           Farmer__r.Name
                    FROM Land_Parcel__c
                    WHERE Name LIKE :term
                       OR Farmer__r.Name LIKE :term
                    LIMIT 1
                ];

                List<String> lines = new List<String>();

                if (!parcels.isEmpty()) {
                    Land_Parcel__c p = parcels[0];
                    lines.add('Farm: ' + p.Name + ' | Farmer: ' + p.Farmer__r.Name +
                              ' | Crop: ' + p.Crop_Type__c + ' (' + p.Acreage__c + ' acres)');

                    if (p.Latitude__c != null && p.Longitude__c != null) {
                        try {
                            OpenMeteoService.WeatherData live = OpenMeteoService.fetchDailyWeather(p.Latitude__c, p.Longitude__c);
                            if (live != null && live.isSuccess) {
                                lines.add('Live Weather (' + live.logDate + '): Max Temp ' + live.maxTemp +
                                          '°C, Rainfall ' + live.rainfallMm + 'mm, Wind ' + live.windSpeed + ' km/h.');
                            }
                        } catch (Exception weatherEx) {
                            lines.add('Live Weather: Unavailable (' + weatherEx.getMessage() + ')');
                        }
                    }
                }

                if (!claims.isEmpty()) {
                    for (Payout_Claim__c c : claims) {
                        lines.add('Claim ' + c.Name + ' [' + c.Status__c + ']: ' + c.Payout_Amount__c +
                                  ' | Reason: ' + c.Trigger_Reason__c +
                                  (String.isNotBlank(c.Transaction_Ref_ID__c) ? ' | Txn: ' + c.Transaction_Ref_ID__c : ''));
                    }
                }

                if (lines.isEmpty()) {
                    res.briefing = 'No matching AgriShield farmer, farm, or claim found for "' + req.searchTerm + '".';
                } else {
                    res.briefing = String.join(lines, '\n');
                }
            } catch (Exception e) {
                res.briefing = 'Query error: ' + e.getMessage();
            }

            results.add(res);
        }

        return results;
    }
}
public with sharing class AgriShieldDashboardController {

    public class DashboardSummary {
        @AuraEnabled public Integer activePoliciesCount;
        @AuraEnabled public Decimal totalCoverage;
        @AuraEnabled public Integer pendingClaimsCount;
        @AuraEnabled public Decimal disbursedAmount;
        @AuraEnabled public List<ClaimRow> claims;
        @AuraEnabled public List<ParcelOption> parcels;
    }

    public class ClaimRow {
        @AuraEnabled public Id id;
        @AuraEnabled public String claimNumber;
        @AuraEnabled public String farmerName;
        @AuraEnabled public String parcelName;
        @AuraEnabled public String policyNumber;
        @AuraEnabled public Decimal payoutAmount;
        @AuraEnabled public String triggerReason;
        @AuraEnabled public String status;
        @AuraEnabled public String transactionRefId;
        @AuraEnabled public Boolean isPending;
    }

    public class ParcelOption {
        @AuraEnabled public String label;
        @AuraEnabled public String value;
    }

    @AuraEnabled(cacheable=true)
    public static DashboardSummary getDashboardData() {
        DashboardSummary summary = new DashboardSummary();

        // 1. Aggregate Active Policies & Total Insured Coverage
        AggregateResult[] polAgg = [
            SELECT COUNT(Id) cnt, SUM(Coverage_Amount__c) totalCov
            FROM Insurance_Policy__c
            WHERE Status__c = 'Active'
        ];
        summary.activePoliciesCount = (Integer) polAgg[0].get('cnt');
        summary.totalCoverage = polAgg[0].get('totalCov') != null
            ? (Decimal) polAgg[0].get('totalCov') : 0;

        // 2. Count Pending Approval Claims
        summary.pendingClaimsCount = [
            SELECT COUNT()
            FROM Payout_Claim__c
            WHERE Status__c = 'Pending Approval'
        ];

        // 3. Sum Disbursed Payouts
        AggregateResult[] claimAgg = [
            SELECT SUM(Payout_Amount__c) totalPaid
            FROM Payout_Claim__c
            WHERE Status__c = 'Disbursed'
        ];
        summary.disbursedAmount = claimAgg[0].get('totalPaid') != null
            ? (Decimal) claimAgg[0].get('totalPaid') : 0;

        // 4. Fetch Recent Payout Claims
        summary.claims = new List<ClaimRow>();
        for (Payout_Claim__c c : [
            SELECT Id, Name, Payout_Amount__c, Trigger_Reason__c, Status__c, Transaction_Ref_ID__c,
                   Insurance_Policy__r.Name,
                   Insurance_Policy__r.Farmer__r.Name,
                   Insurance_Policy__r.Land_Parcel__r.Name
            FROM Payout_Claim__c
            ORDER BY CreatedDate DESC
            LIMIT 25
        ]) {
            ClaimRow row = new ClaimRow();
            row.id               = c.Id;
            row.claimNumber      = c.Name;
            row.farmerName       = c.Insurance_Policy__r.Farmer__r.Name;
            row.parcelName       = c.Insurance_Policy__r.Land_Parcel__r.Name;
            row.policyNumber     = c.Insurance_Policy__r.Name;
            row.payoutAmount     = c.Payout_Amount__c;
            row.triggerReason    = c.Trigger_Reason__c;
            row.status           = c.Status__c;
            row.transactionRefId = c.Transaction_Ref_ID__c;
            row.isPending        = (c.Status__c == 'Pending Approval');
            summary.claims.add(row);
        }

        // 5. Fetch Land Parcels for the Live Weather Checker dropdown
        summary.parcels = new List<ParcelOption>();
        for (Land_Parcel__c p : [
            SELECT Id, Name, Crop_Type__c, District__c
            FROM Land_Parcel__c
            WHERE Latitude__c != null AND Longitude__c != null
            ORDER BY Name ASC
        ]) {
            ParcelOption opt = new ParcelOption();
            opt.value = p.Id;
            opt.label = p.Name + ' (' + p.Crop_Type__c + (String.isNotBlank(p.District__c) ? ' - ' + p.District__c : '') + ')';
            summary.parcels.add(opt);
        }

        return summary;
    }

    @AuraEnabled
    public static String approveClaim(Id claimId) {
        Payout_Claim__c claim = [
            SELECT Id, Name, Status__c
            FROM Payout_Claim__c
            WHERE Id = :claimId
            LIMIT 1
        ];

        if (claim.Status__c != 'Pending Approval') {
            throw new AuraHandledException('Only claims in Pending Approval status can be approved.');
        }

        // Updating to 'Approved' automatically triggers our Phase 5 Flow -> Queueable -> Platform Event!
        Database.update(new Payout_Claim__c(
            Id        = claim.Id,
            Status__c = 'Approved'
        ), AccessLevel.SYSTEM_MODE);

        return claim.Name + ' approved and queued for disbursement.';
    }

    @AuraEnabled
    public static OpenMeteoService.WeatherData checkLiveParcelWeather(Id parcelId) {
        Land_Parcel__c parcel = [
            SELECT Id, Latitude__c, Longitude__c
            FROM Land_Parcel__c
            WHERE Id = :parcelId
            LIMIT 1
        ];
        return OpenMeteoService.fetchDailyWeather(parcel.Latitude__c, parcel.Longitude__c);
    }
}
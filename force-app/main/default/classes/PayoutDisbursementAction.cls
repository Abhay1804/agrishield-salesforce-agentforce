public with sharing class PayoutDisbursementAction {

    @InvocableMethod(
        label='Enqueue Payout Disbursement'
        description='Queues approved Payout Claims for asynchronous UPI disbursement.'
        category='AgriShield'
    )
    public static void enqueueDisbursement(List<Id> claimIds) {
        if (claimIds == null || claimIds.isEmpty()) {
            return;
        }
        Set<Id> claimIdSet = new Set<Id>(claimIds);
        System.enqueueJob(new PayoutDisbursementQueueable(claimIdSet));
    }
}
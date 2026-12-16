trigger PurchaseOrderTrigger on Purchase_Order__c (before update) {
    if (Trigger.isBefore && Trigger.isUpdate) {
        PurchaseOrderTriggerHandler.handleStatusChange(Trigger.new, Trigger.oldMap);
    }
}
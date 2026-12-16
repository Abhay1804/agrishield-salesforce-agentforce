trigger InsurancePolicyTrigger on Insurance_Policy__c (before insert, before update) {
    if (TriggerControl.bypassAll) {
        return;
    }

    if (Trigger.isBefore && Trigger.isInsert) {
        InsurancePolicyTriggerHandler.handleBeforeInsert(Trigger.new);
    } else if (Trigger.isBefore && Trigger.isUpdate) {
        InsurancePolicyTriggerHandler.handleBeforeUpdate(Trigger.new, Trigger.oldMap);
    }
}
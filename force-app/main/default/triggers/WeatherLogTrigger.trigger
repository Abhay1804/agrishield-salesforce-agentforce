trigger WeatherLogTrigger on Weather_Log__c (before insert, after insert) {
    if (TriggerControl.bypassAll) {
        return;
    }

    if (Trigger.isBefore && Trigger.isInsert) {
        WeatherLogTriggerHandler.handleBeforeInsert(Trigger.new);
    } else if (Trigger.isAfter && Trigger.isInsert) {
        WeatherLogTriggerHandler.handleAfterInsert(Trigger.new);
    }
}
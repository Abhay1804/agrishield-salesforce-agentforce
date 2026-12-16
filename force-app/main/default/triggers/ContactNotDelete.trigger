trigger ContactNotDelete on Contact (before delete) {
    for (Contact c : Trigger.old) {
        if (c.Important_or_not__c == true) {
            c.addError('You cannot delete an Important Contact.');
        }
    }
}
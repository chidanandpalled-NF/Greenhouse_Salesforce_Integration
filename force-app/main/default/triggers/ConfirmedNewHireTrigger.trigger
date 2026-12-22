/**
 * Event routing only. All logic lives in ConfirmedNewHireTriggerHandler.
 */
trigger ConfirmedNewHireTrigger on Confirmed_New_Hire__c (after insert, after update) {
    if (Trigger.isInsert) {
        ConfirmedNewHireTriggerHandler.handleAfterInsert(Trigger.newMap);
    } else if (Trigger.isUpdate) {
        ConfirmedNewHireTriggerHandler.handleAfterUpdate(Trigger.newMap, Trigger.oldMap);
    }
}
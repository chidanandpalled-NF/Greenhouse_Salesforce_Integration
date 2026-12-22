/**
 * Routes Confirmed_New_Hire__c trigger events. Decides which hires need
 * weekly Resource_Capacity__c work and delegates to ResourceCapacityService.
 * A failure rolls back that capacity work only, is recorded through
 * ApexErrorLogger (saved here, after the rollback), and does not block the
 * hire save.
 */
public with sharing class ConfirmedNewHireTriggerHandler {

    /**
     * Creates weekly capacity records for newly inserted hires that are in an
     * eligible department and have an offer start date.
     *
     * @param newHireByIdMap Trigger.newMap from the after insert context
     */
    public static void handleAfterInsert(Map<Id, Confirmed_New_Hire__c> newHireByIdMap) {
        if (newHireByIdMap == null || newHireByIdMap.isEmpty()) {
            return;
        }

        Savepoint savepoint = Database.setSavepoint();
        try {
            Map<Id, Confirmed_New_Hire__c> eligibleHireByIdMap = new Map<Id, Confirmed_New_Hire__c>();
            for (Confirmed_New_Hire__c hire : newHireByIdMap.values()) {
                if (isEligible(hire)) {
                    eligibleHireByIdMap.put(hire.Id, hire);
                }
            }

            if (eligibleHireByIdMap.isEmpty()) {
                return;
            }
            ResourceCapacityService.createWeeklyCapacities(eligibleHireByIdMap);
        } catch (Exception e) {
            Database.rollback(savepoint);
            ApexErrorLogger.logException(e);
            ApexErrorLogger.saveLogs();
        }
    }

    /**
     * Keeps capacity records in step with Offer_Status__c and Offer_Start_Date__c:
     * a refused hire, or a cleared start date, zeroes all capacity; a changed
     * start date on an eligible hire rebuilds the 16-week window. When the date
     * moves to the past, new earlier weeks are created and later weeks keep
     * their values; when it moves to the future, weeks before the new start are zeroed.
     *
     * @param newHireByIdMap Trigger.newMap from the after update context
     * @param oldHireByIdMap Trigger.oldMap from the after update context
     */
    public static void handleAfterUpdate(
        Map<Id, Confirmed_New_Hire__c> newHireByIdMap,
        Map<Id, Confirmed_New_Hire__c> oldHireByIdMap
    ) {
        if (newHireByIdMap == null || newHireByIdMap.isEmpty() || oldHireByIdMap == null) {
            return;
        }

        Savepoint savepoint = Database.setSavepoint();
        try {
            String refusedStatus = ResourceCapacityConfig.getRefusedStatus();
            Set<Id> hireIdsToZero = new Set<Id>();
            Map<Id, Confirmed_New_Hire__c> hireToSyncByIdMap = new Map<Id, Confirmed_New_Hire__c>();
            Set<Id> movedToPastHireIds = new Set<Id>();
            for (Id hireId : newHireByIdMap.keySet()) {
                Confirmed_New_Hire__c hire = newHireByIdMap.get(hireId);
                Confirmed_New_Hire__c oldHire = oldHireByIdMap.get(hireId);
                if (oldHire == null) {
                    continue;
                }
                Boolean isStatusChanged = hire.Offer_Status__c != oldHire.Offer_Status__c;
                Boolean isStartDateChanged = hire.Offer_Start_Date__c != oldHire.Offer_Start_Date__c;

                if (isStatusChanged && hire.Offer_Status__c == refusedStatus) {
                    hireIdsToZero.add(hireId);
                }
                if (isStartDateChanged && hire.Offer_Status__c != refusedStatus) {
                    if (hire.Offer_Start_Date__c == null) {
                        hireIdsToZero.add(hireId);
                    } else if (isEligible(hire)) {
                        hireToSyncByIdMap.put(hireId, hire);
                        if (oldHire.Offer_Start_Date__c != null && hire.Offer_Start_Date__c < oldHire.Offer_Start_Date__c) {
                            movedToPastHireIds.add(hireId);
                        }
                    }
                }
            }

            ResourceCapacityService.zeroCapacities(hireIdsToZero);
            ResourceCapacityService.syncWeeklyCapacities(hireToSyncByIdMap, movedToPastHireIds);
        } catch (Exception e) {
            Database.rollback(savepoint);
            ApexErrorLogger.logException(e);
            ApexErrorLogger.saveLogs();
        }
    }

    private static Boolean isEligible(Confirmed_New_Hire__c hire) {
        return hire.Offer_Start_Date__c != null
            && ResourceCapacityConfig.isEligibleDepartment(hire.Department__c);
    }
}
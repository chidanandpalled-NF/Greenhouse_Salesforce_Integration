/**
 * Query layer for Resource_Capacity__c. Runs in user mode.
 */
public inherited sharing class ResourceCapacitySelector {

    /**
     * @param hireIds Confirmed_New_Hire__c Ids
     * @return All capacity records linked to those hires, keyed by capacity Id (unordered)
     */
    public static Map<Id, Resource_Capacity__c> selectByHireIds(Set<Id> hireIds) {
        if (hireIds == null || hireIds.isEmpty()) {
            return new Map<Id, Resource_Capacity__c>();
        }
        return new Map<Id, Resource_Capacity__c>([
            SELECT Id, Confirmed_New_Hire__c, Delivery_Resource__c, Start_Date__c, Total_Capacity__c, Total_Customer_Capacity__c
            FROM Resource_Capacity__c
            WHERE Confirmed_New_Hire__c IN :hireIds
            WITH USER_MODE
        ]);
    }

    /**
     * @param userIds User Ids used as Delivery_Resource__c
     * @return All capacity records of those users, keyed by capacity Id (unordered)
     */
    public static Map<Id, Resource_Capacity__c> selectByDeliveryResourceIds(Set<Id> userIds) {
        if (userIds == null || userIds.isEmpty()) {
            return new Map<Id, Resource_Capacity__c>();
        }
        return new Map<Id, Resource_Capacity__c>([
            SELECT Id, Delivery_Resource__c, Start_Date__c
            FROM Resource_Capacity__c
            WHERE Delivery_Resource__c IN :userIds
            WITH USER_MODE
        ]);
    }

    /**
     * Reads in system mode: used by the User-to-hire link, a provisioning process that must work
     * for whoever creates the User, like the matching query in ConfirmedNewHireSelector.
     *
     * @param hireIds Confirmed_New_Hire__c Ids
     * @return Capacity records of those hires that have no Delivery_Resource__c yet, keyed by capacity Id
     */
    public static Map<Id, Resource_Capacity__c> selectUnlinkedByHireIds(Set<Id> hireIds) {
        if (hireIds == null || hireIds.isEmpty()) {
            return new Map<Id, Resource_Capacity__c>();
        }
        return new Map<Id, Resource_Capacity__c>([
            SELECT Id, Confirmed_New_Hire__c
            FROM Resource_Capacity__c
            WHERE Confirmed_New_Hire__c IN :hireIds AND Delivery_Resource__c = NULL
        ]);
    }
}
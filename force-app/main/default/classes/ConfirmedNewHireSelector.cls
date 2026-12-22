/**
 * Query layer for Confirmed_New_Hire__c used when a User is matched to a hire.
 * Matching is a platform process that runs while a User is being provisioned, so it must not
 * depend on the provisioning user's own visibility of hire fields: a missed match would
 * silently create a second set of weekly records. Reads therefore run in system mode (the
 * class default at this API version) and only return the minimum fields.
 */
public inherited sharing class ConfirmedNewHireSelector {

    /**
     * @param fullNames Full names to look for (matched case-insensitively by SOQL)
     * @return Hires with those Full_Name__c values that are not yet linked to a User
     */
    public static List<Confirmed_New_Hire__c> selectUnlinkedByFullNames(Set<String> fullNames) {
        if (fullNames == null || fullNames.isEmpty()) {
            return new List<Confirmed_New_Hire__c>();
        }
        return [
            SELECT Id, Full_Name__c
            FROM Confirmed_New_Hire__c
            WHERE Full_Name__c IN :fullNames AND Delivery_Resource__c = NULL
        ];
    }

    /**
     * @param hireIds Confirmed_New_Hire__c Ids
     * @return The hires among them that are still not linked to a User
     */
    public static Map<Id, Confirmed_New_Hire__c> selectUnlinkedByIds(Set<Id> hireIds) {
        if (hireIds == null || hireIds.isEmpty()) {
            return new Map<Id, Confirmed_New_Hire__c>();
        }
        return new Map<Id, Confirmed_New_Hire__c>([
            SELECT Id, Delivery_Resource__c
            FROM Confirmed_New_Hire__c
            WHERE Id IN :hireIds AND Delivery_Resource__c = NULL
        ]);
    }
}
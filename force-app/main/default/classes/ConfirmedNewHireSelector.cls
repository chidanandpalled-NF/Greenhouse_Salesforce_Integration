/**
 * Query layer for Confirmed_New_Hire__c used when a User is matched to a hire.
 * Matching is a platform process that runs while a User is being provisioned, so it must not
 * depend on the provisioning user's own visibility of hire fields: a missed match would
 * silently create a second set of weekly records. Reads therefore run in system mode (the
 * class default at this API version) and only return the minimum fields.
 */
public inherited sharing class ConfirmedNewHireSelector {

    /**
     * @param emailKeys Lower-case, trimmed emails. Email__c is case-sensitive, so the match is made on the
     *                  Email_Key__c formula (lower-cased Email__c) to be case-insensitive.
     * @return Hires with those emails that are not yet linked to a User
     */
    public static List<Confirmed_New_Hire__c> selectUnlinkedByEmailKeys(Set<String> emailKeys) {
        if (emailKeys == null || emailKeys.isEmpty()) {
            return new List<Confirmed_New_Hire__c>();
        }
        return [
            SELECT Id, Email_Key__c
            FROM Confirmed_New_Hire__c
            WHERE Email_Key__c IN :emailKeys AND Delivery_Resource__c = NULL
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
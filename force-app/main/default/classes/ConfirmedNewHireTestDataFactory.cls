/**
 * Test data builders for Confirmed_New_Hire__c.
 */
@IsTest
public class ConfirmedNewHireTestDataFactory {

    /**
     * @param count Number of hires to build
     * @param department Department__c value
     * @param offerStartDate Offer_Start_Date__c value (may be null)
     * @param doInsert Whether to insert the hires
     * @return The hires
     */
    public static List<Confirmed_New_Hire__c> createHires(
        Integer count, String department, Date offerStartDate, Boolean doInsert
    ) {
        List<Confirmed_New_Hire__c> hireList = new List<Confirmed_New_Hire__c>();
        for (Integer i = 0; i < count; i++) {
            hireList.add(new Confirmed_New_Hire__c(
                First_Name__c = 'Test',
                Last_Name__c = 'Hire' + i,
                Email__c = 'test.hire.' + i + '.' + department.deleteWhitespace().left(6) + '@example.com',
                Department__c = department,
                Offer_Start_Date__c = offerStartDate
            ));
        }
        if (doInsert) {
            insert hireList;
        }
        return hireList;
    }

    /**
     * @param firstName First_Name__c value
     * @param lastName Last_Name__c value
     * @param department Department__c value
     * @param offerStartDate Offer_Start_Date__c value (may be null)
     * @param doInsert Whether to insert the hire
     * @return One hire whose Full_Name__c is built from the given names
     */
    public static Confirmed_New_Hire__c createNamedHire(
        String firstName, String lastName, String department, Date offerStartDate, Boolean doInsert
    ) {
        Confirmed_New_Hire__c hire = new Confirmed_New_Hire__c(
            First_Name__c = firstName,
            Last_Name__c = lastName,
            Email__c = firstName + '.' + lastName + '.' + System.currentTimeMillis() + '@example.com',
            Department__c = department,
            Offer_Start_Date__c = offerStartDate
        );
        if (doInsert) {
            insert hire;
        }
        return hire;
    }

    /**
     * Builds, without saving, a User carrying only what the capacity logic reads. It can stand in
     * for a freshly inserted user without a User insert, which the org's User triggers make costly in tests.
     *
     * @param userId Id the in-memory user reports (use a real User Id when records will be linked to it)
     * @param firstName FirstName
     * @param lastName LastName
     * @return An active, Include-in-Capacity user with an employment date and no termination date
     */
    public static User buildCapacityUser(Id userId, String firstName, String lastName) {
        return new User(
            Id = userId,
            FirstName = firstName,
            LastName = lastName,
            IsActive = true,
            Include_in_Capacity__c = true,
            Employment_Date__c = Date.today().addDays(-30),
            Capacity_Start_Date__c = Date.today().addDays(-16),
            Project_Hours_Capacity__c = 35,
            Total_Hours_Capacity__c = 40
        );
    }

    /**
     * Resource_Capacity__c.Delivery_Resource__c only accepts active delivery team users, so tests that
     * link records to the running user first mark that user as a delivery team user. User is a setup
     * object: call this from @TestSetup, before any other DML.
     */
    public static void makeRunningUserDeliveryResource() {
        update new User(Id = UserInfo.getUserId(), Delivery_Team_User__c = true);
    }
}
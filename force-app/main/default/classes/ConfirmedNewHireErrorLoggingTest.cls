@IsTest
private class ConfirmedNewHireErrorLoggingTest {

    // Wednesday 2027-01-13 => first week Sunday 2027-01-10, last of the 16 weeks 2027-04-25.
    private static final Date START_DATE = Date.newInstance(2027, 1, 13);
    // Sunday 2027-05-02 is the first new week needed when the start moves 2 weeks later.
    private static final Date FIRST_NEW_WEEK = Date.newInstance(2027, 5, 2);

    @IsTest
    static void shouldLogAndNotThrow_WhenCapacityInsertFails() {
        // An Id of the right type with no record behind it makes the lookup insert fail.
        Id missingHireId = Id.valueOf(Confirmed_New_Hire__c.SObjectType.getDescribe().getKeyPrefix() + '000000000001');
        Confirmed_New_Hire__c missingHire = new Confirmed_New_Hire__c(
            Id = missingHireId, Department__c = 'Solutions', Offer_Start_Date__c = START_DATE
        );
        Map<Id, Confirmed_New_Hire__c> hireByIdMap = new Map<Id, Confirmed_New_Hire__c>{ missingHireId => missingHire };

        Test.startTest();
        ConfirmedNewHireTriggerHandler.handleAfterInsert(hireByIdMap);
        Test.stopTest();

        List<LogEntry__c> logEntryList = [
            SELECT ApexClassName__c, ApexMethodName__c, Message__c, StackTrace__c FROM LogEntry__c
        ];
        Assert.areEqual(1, logEntryList.size(), 'One error row is saved');
        Assert.areEqual('ResourceCapacityService', logEntryList[0].ApexClassName__c, 'Class where the failure happened');
        Assert.areEqual('createWeeklyCapacities', logEntryList[0].ApexMethodName__c, 'Method where the failure happened');
        Assert.isNotNull(logEntryList[0].Message__c, 'Exception message is stored');
        Assert.isTrue(logEntryList[0].StackTrace__c.contains('line'), 'Stack trace carries line numbers: ' + logEntryList[0].StackTrace__c);
    }

    @IsTest
    static void shouldLogRollBackAndNotThrow_WhenSyncFails() {
        Confirmed_New_Hire__c hire = ConfirmedNewHireTestDataFactory.createHires(1, 'Solutions', START_DATE, true)[0];
        // A record that is not linked to the hire but already holds the key the sync must create.
        insert new Resource_Capacity__c(
            Start_Date__c = FIRST_NEW_WEEK,
            RC_Key__c = hire.Id + '_' + String.valueOf(FIRST_NEW_WEEK)
        );

        hire.Offer_Start_Date__c = START_DATE.addDays(14);
        Test.startTest();
        update hire;
        Test.stopTest();

        Assert.areEqual(START_DATE.addDays(14), [SELECT Offer_Start_Date__c FROM Confirmed_New_Hire__c WHERE Id = :hire.Id].Offer_Start_Date__c, 'The hire save is not blocked');
        List<Resource_Capacity__c> capacityList = [
            SELECT Start_Date__c, Total_Capacity__c FROM Resource_Capacity__c WHERE Confirmed_New_Hire__c = :hire.Id
        ];
        Assert.areEqual(16, capacityList.size(), 'The failed sync is rolled back');
        for (Resource_Capacity__c capacity : capacityList) {
            Assert.areEqual(40, capacity.Total_Capacity__c, 'No partial zeroing survives the rollback');
        }
        List<LogEntry__c> logEntryList = [SELECT ApexClassName__c, ApexMethodName__c FROM LogEntry__c];
        Assert.areEqual(1, logEntryList.size(), 'One error row is saved');
        Assert.areEqual('ResourceCapacityService', logEntryList[0].ApexClassName__c, 'Class where the failure happened');
        Assert.areEqual('syncWeeklyCapacities', logEntryList[0].ApexMethodName__c, 'Method where the failure happened');
    }

    @IsTest
    static void shouldStoreEntryPerCall_WhenLoggingAnException() {
        Test.startTest();
        try {
            throw new DmlException('Sample failure');
        } catch (DmlException e) {
            ApexErrorLogger.logException(e);
            ApexErrorLogger.logException(e);
        }
        ApexErrorLogger.logException(null);
        Assert.areEqual(0, [SELECT COUNT() FROM LogEntry__c], 'Nothing is saved before saveLogs');
        ApexErrorLogger.saveLogs();
        Test.stopTest();

        List<LogEntry__c> logEntryList = [SELECT ApexClassName__c, ApexMethodName__c, Message__c FROM LogEntry__c];
        Assert.areEqual(1, logEntryList.size(), 'A repeated or null exception adds no extra row');
        Assert.areEqual('ConfirmedNewHireErrorLoggingTest', logEntryList[0].ApexClassName__c, 'Class read from the stack trace');
        Assert.areEqual('shouldStoreEntryPerCall_WhenLoggingAnException', logEntryList[0].ApexMethodName__c, 'Method read from the stack trace');
        Assert.areEqual('Sample failure', logEntryList[0].Message__c, 'Exception message');
    }

    @IsTest
    static void shouldStoreEntryWithoutClass_WhenStackTraceIsEmpty() {
        Test.startTest();
        ApexErrorLogger.logException(new DmlException('Never thrown'));
        ApexErrorLogger.saveLogs();
        Test.stopTest();

        List<LogEntry__c> logEntryList = [SELECT ApexClassName__c, ApexMethodName__c, Message__c FROM LogEntry__c];
        Assert.areEqual(1, logEntryList.size(), 'The error is still recorded');
        Assert.areEqual('Never thrown', logEntryList[0].Message__c, 'Exception message');
    }

    @IsTest
    static void shouldHoldOneEntryUntilSaved_WhenServiceLogsAndRethrows() {
        Id missingHireId = Id.valueOf(Confirmed_New_Hire__c.SObjectType.getDescribe().getKeyPrefix() + '000000000001');
        Map<Id, Confirmed_New_Hire__c> hireByIdMap = new Map<Id, Confirmed_New_Hire__c>{
            missingHireId => new Confirmed_New_Hire__c(Id = missingHireId, Department__c = 'Solutions', Offer_Start_Date__c = START_DATE)
        };

        Test.startTest();
        DmlException thrown;
        try {
            ResourceCapacityService.createWeeklyCapacities(hireByIdMap);
        } catch (DmlException e) {
            thrown = e;
            ApexErrorLogger.logException(e);
        }
        Assert.isNotNull(thrown, 'The service rethrows after logging');
        Assert.areEqual(0, [SELECT COUNT() FROM LogEntry__c], 'The service only holds the entry');
        ApexErrorLogger.saveLogs();
        Test.stopTest();

        Assert.areEqual(1, [SELECT COUNT() FROM LogEntry__c], 'Logged at the service and again by the caller: one row');
    }
}
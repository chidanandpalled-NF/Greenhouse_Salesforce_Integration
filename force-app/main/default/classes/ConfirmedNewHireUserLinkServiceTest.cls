@IsTest
private class ConfirmedNewHireUserLinkServiceTest {

    private static final String ELIGIBLE_DEPARTMENT = 'Solutions';
    private static final String FIRST_NAME = 'Tyrion';
    private static final String LAST_NAME = 'Lannister';
    private static final Integer WEEKS = 16;
    private static final Id OTHER_USER_ID = '005000000000001AAA';
    private static final Id THIRD_USER_ID = '005000000000002AAA';

    @TestSetup
    static void setupRunningUser() {
        ConfirmedNewHireTestDataFactory.makeRunningUserDeliveryResource();
    }

    private static Date offerStartDate() {
        return Date.today().addDays(60);
    }

    private static Confirmed_New_Hire__c createHire(String firstName, String lastName) {
        return ConfirmedNewHireTestDataFactory.createNamedHire(firstName, lastName, ELIGIBLE_DEPARTMENT, offerStartDate(), true);
    }

    private static List<Resource_Capacity__c> queryCapacityByHire(Id hireId) {
        return [SELECT Id, Delivery_Resource__c, Start_Date__c FROM Resource_Capacity__c WHERE Confirmed_New_Hire__c = :hireId];
    }

    @IsTest
    static void linkMatchedUsers_ExactNameMatch_LinksHireAndAllWeeks() {
        // Given: names differ only by case
        Confirmed_New_Hire__c hire = createHire(FIRST_NAME, LAST_NAME);
        User matchingUser = ConfirmedNewHireTestDataFactory.buildCapacityUser(UserInfo.getUserId(), 'TYRION', 'lannister');

        // When
        Test.startTest();
        List<User> usersToCreate = ConfirmedNewHireUserLinkService.linkMatchedUsers(new List<User>{ matchingUser });
        Test.stopTest();

        // Then
        Assert.isTrue(usersToCreate.isEmpty(), 'A matched user must not get new weekly records');
        List<LogEntry__c> failureList = [SELECT Message__c, StackTrace__c FROM LogEntry__c];
        Assert.areEqual(0, failureList.size(), 'The link must not fail: ' + JSON.serialize(failureList));
        Confirmed_New_Hire__c linkedHire = [SELECT Delivery_Resource__c FROM Confirmed_New_Hire__c WHERE Id = :hire.Id];
        Assert.areEqual(UserInfo.getUserId(), linkedHire.Delivery_Resource__c, 'Hire must point at the user');
        List<Resource_Capacity__c> capacityList = queryCapacityByHire(hire.Id);
        Assert.areEqual(WEEKS, capacityList.size(), 'The hire keeps its existing weekly records');
        for (Resource_Capacity__c capacity : capacityList) {
            Assert.areEqual(UserInfo.getUserId(), capacity.Delivery_Resource__c, 'Every weekly record must be relinked');
        }
        Assert.areEqual(WEEKS, [SELECT COUNT() FROM Resource_Capacity__c WHERE Delivery_Resource__c = :UserInfo.getUserId()],
            'No additional weekly records may exist for the user');
        Assert.areEqual(0, [SELECT COUNT() FROM LogEntry__c], 'A clean link logs nothing');
    }

    @IsTest
    static void linkMatchedUsers_NoMatchingHire_ReturnsUserUntouched() {
        // Given
        Confirmed_New_Hire__c hire = createHire(FIRST_NAME, LAST_NAME);
        User otherUser = ConfirmedNewHireTestDataFactory.buildCapacityUser(UserInfo.getUserId(), 'Jon', 'Snow');

        // When
        Test.startTest();
        List<User> usersToCreate = ConfirmedNewHireUserLinkService.linkMatchedUsers(new List<User>{ otherUser });
        Test.stopTest();

        // Then
        Assert.areEqual(1, usersToCreate.size(), 'A user without a matching hire keeps the normal creation path');
        Assert.isNull([SELECT Delivery_Resource__c FROM Confirmed_New_Hire__c WHERE Id = :hire.Id].Delivery_Resource__c,
            'The hire must stay unlinked');
        for (Resource_Capacity__c capacity : queryCapacityByHire(hire.Id)) {
            Assert.isNull(capacity.Delivery_Resource__c, 'Weekly records must stay unlinked');
        }
    }

    @IsTest
    static void linkMatchedUsers_MatchedHireWithoutWeeklyRecords_ReturnsUserForNormalCreation() {
        // Given: a hire in a department that does not qualify, so it has no weekly records
        Confirmed_New_Hire__c hire = ConfirmedNewHireTestDataFactory.createNamedHire(
            FIRST_NAME, LAST_NAME, 'Sales', offerStartDate(), true
        );
        User matchingUser = ConfirmedNewHireTestDataFactory.buildCapacityUser(UserInfo.getUserId(), FIRST_NAME, LAST_NAME);

        // When
        Test.startTest();
        List<User> usersToCreate = ConfirmedNewHireUserLinkService.linkMatchedUsers(new List<User>{ matchingUser });
        Test.stopTest();

        // Then
        Assert.areEqual(0, queryCapacityByHire(hire.Id).size(), 'Precondition: the hire has no weekly records');
        Assert.areEqual(1, usersToCreate.size(), 'With nothing to hand over, the user keeps the normal creation path');
        Assert.isNull([SELECT Delivery_Resource__c FROM Confirmed_New_Hire__c WHERE Id = :hire.Id].Delivery_Resource__c,
            'The hire must stay unlinked');
    }

    @IsTest
    static void linkMatchedUsers_TerminatedUser_IsNotMatched() {
        // Given
        createHire(FIRST_NAME, LAST_NAME);
        User terminatedUser = ConfirmedNewHireTestDataFactory.buildCapacityUser(UserInfo.getUserId(), FIRST_NAME, LAST_NAME);
        terminatedUser.Termination_Date__c = Date.today();

        // When
        Test.startTest();
        List<User> usersToCreate = ConfirmedNewHireUserLinkService.linkMatchedUsers(new List<User>{ terminatedUser });
        Test.stopTest();

        // Then
        Assert.areEqual(1, usersToCreate.size(), 'A user outside the capacity conditions is left to the existing logic');
        Assert.areEqual(0, [SELECT COUNT() FROM Confirmed_New_Hire__c WHERE Delivery_Resource__c != NULL],
            'Nothing may be linked');
    }

    @IsTest
    static void linkMatchedUsers_HireAlreadyLinked_IsNotMatchedAgain() {
        // Given
        Confirmed_New_Hire__c hire = createHire(FIRST_NAME, LAST_NAME);
        hire.Delivery_Resource__c = UserInfo.getUserId();
        update hire;
        User sameNameUser = ConfirmedNewHireTestDataFactory.buildCapacityUser(OTHER_USER_ID, FIRST_NAME, LAST_NAME);

        // When
        Test.startTest();
        List<User> usersToCreate = ConfirmedNewHireUserLinkService.linkMatchedUsers(new List<User>{ sameNameUser });
        Test.stopTest();

        // Then
        Assert.areEqual(1, usersToCreate.size(), 'A hire that already has its user cannot be claimed by another user');
        Assert.areEqual(UserInfo.getUserId(), [SELECT Delivery_Resource__c FROM Confirmed_New_Hire__c WHERE Id = :hire.Id].Delivery_Resource__c,
            'The existing link must not change');
    }

    @IsTest
    static void linkMatchedUsers_TwoHiresSameName_LogsAndLinksNothing() {
        // Given
        Confirmed_New_Hire__c firstHire = createHire(FIRST_NAME, LAST_NAME);
        Confirmed_New_Hire__c secondHire = createHire(FIRST_NAME, LAST_NAME);
        User matchingUser = ConfirmedNewHireTestDataFactory.buildCapacityUser(UserInfo.getUserId(), FIRST_NAME, LAST_NAME);

        // When
        Test.startTest();
        List<User> usersToCreate = ConfirmedNewHireUserLinkService.linkMatchedUsers(new List<User>{ matchingUser });
        Test.stopTest();

        // Then
        Assert.isTrue(usersToCreate.isEmpty(), 'An ambiguous user must not get new weekly records either');
        Assert.areEqual(0, [SELECT COUNT() FROM Confirmed_New_Hire__c WHERE Delivery_Resource__c != NULL], 'Nothing may be linked');
        Assert.areEqual(0, [SELECT COUNT() FROM Resource_Capacity__c WHERE Delivery_Resource__c != NULL], 'No record may be relinked');
        List<LogEntry__c> logEntryList = [SELECT Message__c, ApexClassName__c, ApexMethodName__c FROM LogEntry__c];
        Assert.areEqual(1, logEntryList.size(), 'One log entry for the ambiguous user');
        Assert.isTrue(logEntryList[0].Message__c.contains(String.valueOf(UserInfo.getUserId())), 'Message names the user Id');
        Assert.isTrue(logEntryList[0].Message__c.contains(String.valueOf(firstHire.Id)), 'Message names the first hire');
        Assert.isTrue(logEntryList[0].Message__c.contains(String.valueOf(secondHire.Id)), 'Message names the second hire');
        Assert.areEqual('ConfirmedNewHireUserLinkService.LinkJob', logEntryList[0].ApexClassName__c, 'Class comes from the caller frame');
        Assert.areEqual('execute', logEntryList[0].ApexMethodName__c, 'Method comes from the caller frame');
    }

    @IsTest
    static void linkMatchedUsers_TwoUsersSameName_LogsBothAndLinksNothing() {
        // Given
        Confirmed_New_Hire__c hire = createHire(FIRST_NAME, LAST_NAME);
        List<User> sameNameUsers = new List<User>{
            ConfirmedNewHireTestDataFactory.buildCapacityUser(OTHER_USER_ID, FIRST_NAME, LAST_NAME),
            ConfirmedNewHireTestDataFactory.buildCapacityUser(THIRD_USER_ID, FIRST_NAME, LAST_NAME)
        };

        // When
        Test.startTest();
        List<User> usersToCreate = ConfirmedNewHireUserLinkService.linkMatchedUsers(sameNameUsers);
        Test.stopTest();

        // Then
        Assert.isTrue(usersToCreate.isEmpty(), 'Neither same-name user may create weekly records');
        Assert.isNull([SELECT Delivery_Resource__c FROM Confirmed_New_Hire__c WHERE Id = :hire.Id].Delivery_Resource__c,
            'The hire cannot be given to either user');
        Assert.areEqual(2, [SELECT COUNT() FROM LogEntry__c], 'One entry per ambiguous user');
    }

    @IsTest
    static void afterInsert_MatchedUser_ReusesHireWeeksInsteadOfCreatingNew() {
        // Given
        Confirmed_New_Hire__c hire = createHire(FIRST_NAME, LAST_NAME);
        User matchingUser = ConfirmedNewHireTestDataFactory.buildCapacityUser(UserInfo.getUserId(), FIRST_NAME, LAST_NAME);

        // When
        Test.startTest();
        new UserTriggerHandler().afterInsert(new List<User>{ matchingUser });
        Test.stopTest();

        // Then
        Assert.areEqual(WEEKS, [SELECT COUNT() FROM Resource_Capacity__c WHERE Delivery_Resource__c = :UserInfo.getUserId()],
            'The user holds exactly the hire\'s weeks, no second set');
        Assert.areEqual(UserInfo.getUserId(), [SELECT Delivery_Resource__c FROM Confirmed_New_Hire__c WHERE Id = :hire.Id].Delivery_Resource__c,
            'Hire is linked');
    }

    @IsTest
    static void afterInsert_UnmatchedUser_StillGetsNewWeeklyRecords() {
        // Given
        Confirmed_New_Hire__c hire = createHire(FIRST_NAME, LAST_NAME);
        User otherUser = ConfirmedNewHireTestDataFactory.buildCapacityUser(UserInfo.getUserId(), 'Jon', 'Snow');

        // When
        Test.startTest();
        new UserTriggerHandler().afterInsert(new List<User>{ otherUser });
        Test.stopTest();

        // Then
        Assert.isTrue([SELECT COUNT() FROM Resource_Capacity__c WHERE Delivery_Resource__c = :UserInfo.getUserId()] > 0,
            'The existing creation path still runs for users without a hire');
        Assert.isNull([SELECT Delivery_Resource__c FROM Confirmed_New_Hire__c WHERE Id = :hire.Id].Delivery_Resource__c,
            'The unrelated hire stays unlinked');
    }

    @IsTest
    static void syncWeeklyCapacities_LinkedHireMovedEarlier_NewWeeksCarryUser() {
        // Given: a hire linked to the user
        Confirmed_New_Hire__c hire = createHire(FIRST_NAME, LAST_NAME);
        hire.Delivery_Resource__c = UserInfo.getUserId();
        update hire;

        // When: the offer start date moves two weeks earlier
        Test.startTest();
        hire.Offer_Start_Date__c = offerStartDate().addDays(-14);
        update hire;
        Test.stopTest();

        // Then
        Date newFirstWeek = ResourceCapacityService.getWeekStartSunday(offerStartDate().addDays(-14));
        List<Resource_Capacity__c> newWeekList = [
            SELECT Delivery_Resource__c FROM Resource_Capacity__c
            WHERE Confirmed_New_Hire__c = :hire.Id AND Start_Date__c IN :new List<Date>{ newFirstWeek, newFirstWeek.addDays(7) }
        ];
        Assert.areEqual(2, newWeekList.size(), 'The two new earlier weeks are created');
        for (Resource_Capacity__c capacity : newWeekList) {
            Assert.areEqual(UserInfo.getUserId(), capacity.Delivery_Resource__c, 'New weeks carry the linked user');
        }
    }

    @IsTest
    static void syncWeeklyCapacities_UserAlreadyHoldsWeek_DoesNotCreateSecondRecord() {
        // Given: a linked hire, and a user week (as the scheduler would create) that the hire would need after moving earlier
        Confirmed_New_Hire__c hire = createHire(FIRST_NAME, LAST_NAME);
        hire.Delivery_Resource__c = UserInfo.getUserId();
        update hire;
        Date newFirstWeek = ResourceCapacityService.getWeekStartSunday(offerStartDate().addDays(-14));
        insert new Resource_Capacity__c(
            Delivery_Resource__c = UserInfo.getUserId(), Start_Date__c = newFirstWeek, Type__c = 'Individual',
            Total_Capacity__c = 40, Total_Customer_Capacity__c = 35
        );

        // When
        Test.startTest();
        hire.Offer_Start_Date__c = offerStartDate().addDays(-14);
        update hire;
        Test.stopTest();

        // Then
        Assert.areEqual(1, [SELECT COUNT() FROM Resource_Capacity__c WHERE Delivery_Resource__c = :UserInfo.getUserId() AND Start_Date__c = :newFirstWeek],
            'The user\'s existing week is reused, not duplicated');
        Assert.areEqual(0, [SELECT COUNT() FROM LogEntry__c], 'The sync must not fail');
    }

    @IsTest
    static void getAmbiguousHireMatchMessage_BlankTemplate_FallsBackToFieldLabel() {
        // Given
        ResourceCapacityConfig.isCustomValueOverridden = true;
        ResourceCapacityConfig.customValueOverride = new Confirmed_New_Hire_Custom_Value__mdt();

        // When
        String message = ResourceCapacityConfig.getAmbiguousHireMatchMessage(OTHER_USER_ID, new List<Id>{ THIRD_USER_ID });

        // Then
        Assert.areEqual(Confirmed_New_Hire_Custom_Value__mdt.Ambiguous_Hire_Match_Message__c.getDescribe().getLabel(), message,
            'The label names the problem when the template is missing');
    }

    @IsTest
    static void logMessage_BlankMessage_RecordsNothing() {
        // When
        ApexErrorLogger.logMessage(null);
        ApexErrorLogger.logMessage('  ');
        ApexErrorLogger.saveLogs();

        // Then
        Assert.areEqual(0, [SELECT COUNT() FROM LogEntry__c], 'A blank message is not worth a row');
    }
}
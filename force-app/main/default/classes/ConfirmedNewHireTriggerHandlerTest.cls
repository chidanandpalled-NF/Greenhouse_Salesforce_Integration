@IsTest
private class ConfirmedNewHireTriggerHandlerTest {

    // Wednesday; the week starts Sunday 2027-01-10
    private static final Date MID_WEEK_START = Date.newInstance(2027, 1, 13);
    private static final Date SUNDAY_OF_WEEK = Date.newInstance(2027, 1, 10);
    private static final Date SATURDAY_START = Date.newInstance(2027, 1, 16);
    // Monday; the week starts Sunday 2027-01-03
    private static final Date MONDAY_START = Date.newInstance(2027, 1, 4);
    private static final Date SUNDAY_BEFORE_MONDAY = Date.newInstance(2027, 1, 3);
    private static final Integer BULK_HIRE_COUNT = 251;

    @IsTest
    static void shouldCreate16Weeks_WhenDepartmentIsAccountPortfolio() {
        assertSixteenWeeksCreated('Account Portfolio');
    }

    @IsTest
    static void shouldCreate16Weeks_WhenDepartmentIsSolutions() {
        assertSixteenWeeksCreated('Solutions');
    }

    @IsTest
    static void shouldCreate16Weeks_WhenDepartmentIsOnward() {
        assertSixteenWeeksCreated('Onward');
    }

    @IsTest
    static void shouldNotCreateCapacity_WhenDepartmentIsNotEligible() {
        Test.startTest();
        ConfirmedNewHireTestDataFactory.createHires(1, 'Sales', MID_WEEK_START, true);
        Test.stopTest();

        Assert.areEqual(0, [SELECT COUNT() FROM Resource_Capacity__c], 'Ineligible department must not create capacity');
    }

    @IsTest
    static void shouldNotCreateCapacity_WhenOfferStartDateIsBlank() {
        Test.startTest();
        ConfirmedNewHireTestDataFactory.createHires(1, 'Solutions', null, true);
        Test.stopTest();

        Assert.areEqual(0, [SELECT COUNT() FROM Resource_Capacity__c], 'Blank offer start date must not create capacity');
    }

    @IsTest
    static void shouldStartOnSunday_WhenOfferStartIsMidWeek() {
        Confirmed_New_Hire__c hire = insertOne('Solutions', MID_WEEK_START);

        List<Resource_Capacity__c> capacityList = queryCapacities(hire.Id);
        Assert.areEqual(SUNDAY_OF_WEEK, capacityList[0].Start_Date__c, 'First week must be the Sunday of the start week');
        Assert.areEqual(SUNDAY_OF_WEEK.addDays(105), capacityList[15].Start_Date__c, 'Sixteenth week is 15 weeks after the first');
    }

    @IsTest
    static void shouldStartOnSameDay_WhenOfferStartIsSunday() {
        Confirmed_New_Hire__c hire = insertOne('Solutions', SUNDAY_OF_WEEK);

        Assert.areEqual(SUNDAY_OF_WEEK, queryCapacities(hire.Id)[0].Start_Date__c, 'A Sunday start is its own week start');
    }

    @IsTest
    static void shouldStartOnPriorSunday_WhenOfferStartIsSaturday() {
        Confirmed_New_Hire__c hire = insertOne('Solutions', SATURDAY_START);

        Assert.areEqual(SUNDAY_OF_WEEK, queryCapacities(hire.Id)[0].Start_Date__c, 'Saturday belongs to the week that began the prior Sunday');
    }

    @IsTest
    static void shouldStartOnPriorSunday_WhenOfferStartIsMonday() {
        Confirmed_New_Hire__c hire = insertOne('Solutions', MONDAY_START);

        Assert.areEqual(SUNDAY_BEFORE_MONDAY, queryCapacities(hire.Id)[0].Start_Date__c, 'Monday belongs to the week that began the prior Sunday');
    }

    @IsTest
    static void shouldSetCapacityValuesAndLink_WhenCreated() {
        Confirmed_New_Hire__c hire = insertOne('Onward', MID_WEEK_START);

        for (Resource_Capacity__c capacity : queryCapacities(hire.Id)) {
            Assert.areEqual(40, capacity.Total_Capacity__c, 'Total capacity');
            Assert.areEqual(35, capacity.Total_Customer_Capacity__c, 'Total customer capacity');
            Assert.areEqual('Individual', capacity.Type__c, 'Type');
            Assert.areEqual(hire.Id + '_' + String.valueOf(capacity.Start_Date__c), capacity.RC_Key__c, 'Unique key');
        }
    }

    @IsTest
    static void shouldCreateCapacityForEligibleHiresOnly_WhenMixedBulk() {
        List<Confirmed_New_Hire__c> hireList = new List<Confirmed_New_Hire__c>();
        hireList.addAll(ConfirmedNewHireTestDataFactory.createHires(2, 'Solutions', MID_WEEK_START, false));
        hireList.addAll(ConfirmedNewHireTestDataFactory.createHires(2, 'Sales', MID_WEEK_START, false));
        hireList.addAll(ConfirmedNewHireTestDataFactory.createHires(2, 'Onward', null, false));
        // Distinct emails across groups
        for (Integer i = 0; i < hireList.size(); i++) {
            hireList[i].Email__c = 'mixed.' + i + '@example.com';
        }

        Test.startTest();
        insert hireList;
        Test.stopTest();

        Assert.areEqual(32, [SELECT COUNT() FROM Resource_Capacity__c], 'Only the 2 eligible hires get 16 weeks each');
    }

    @IsTest
    static void shouldHandle251Hires_WhenBulkInserted() {
        Test.startTest();
        ConfirmedNewHireTestDataFactory.createHires(BULK_HIRE_COUNT, 'Account Portfolio', MID_WEEK_START, true);
        Test.stopTest();

        Assert.areEqual(BULK_HIRE_COUNT * 16, [SELECT COUNT() FROM Resource_Capacity__c], '16 weeks for each of 251 hires');
    }

    @IsTest
    static void shouldDoNothing_WhenMapIsNullOrEmpty() {
        ConfirmedNewHireTriggerHandler.handleAfterInsert(null);
        ConfirmedNewHireTriggerHandler.handleAfterInsert(new Map<Id, Confirmed_New_Hire__c>());

        Assert.areEqual(0, [SELECT COUNT() FROM Resource_Capacity__c], 'No records for null or empty input');
    }

    @IsTest
    static void shouldDoNothing_WhenServiceReceivesNullOrEmptyHireMap() {
        ResourceCapacityService.createWeeklyCapacities(null);
        ResourceCapacityService.createWeeklyCapacities(new Map<Id, Confirmed_New_Hire__c>());

        Assert.areEqual(0, [SELECT COUNT() FROM Resource_Capacity__c], 'No records for null or empty service input');
    }

    @IsTest
    static void shouldReturnSundayOnOrBefore_ForEveryWeekday() {
        for (Integer offset = 0; offset < 7; offset++) {
            Date input = SUNDAY_OF_WEEK.addDays(offset);
            Assert.areEqual(SUNDAY_OF_WEEK, ResourceCapacityService.getWeekStartSunday(input), 'Offset ' + offset);
        }
    }

    // ---------- after update ----------

    // Offer start MID_WEEK_START (Wed) => first week SUNDAY_OF_WEEK; moves below are in whole weeks.
    @IsTest
    static void shouldZeroEarlyWeeksAndAddWeeksAtEnd_WhenStartDateMovedToFuture() {
        Confirmed_New_Hire__c hire = createHire('Solutions', MID_WEEK_START);

        // +14 days => new first week is SUNDAY_OF_WEEK + 14; last active week is +119.
        moveStartDate(hire, MID_WEEK_START.addDays(14));

        List<Resource_Capacity__c> capacityList = queryCapacities(hire.Id);
        Assert.areEqual(18, capacityList.size(), '16 original weeks plus 2 new weeks at the end');
        assertZeroed(capacityList[0], SUNDAY_OF_WEEK);
        assertZeroed(capacityList[1], SUNDAY_OF_WEEK.addDays(7));
        Assert.areEqual(16, countStandard(capacityList), '16 active weeks remain');
        assertStandard(capacityList[2], SUNDAY_OF_WEEK.addDays(14));
        assertStandard(capacityList[17], SUNDAY_OF_WEEK.addDays(119));
    }

    @IsTest
    static void shouldNotChangeAnything_WhenStartDateMovesWithinSameWeek() {
        Confirmed_New_Hire__c hire = createHire('Solutions', MID_WEEK_START);

        moveStartDate(hire, MID_WEEK_START.addDays(1));

        List<Resource_Capacity__c> capacityList = queryCapacities(hire.Id);
        Assert.areEqual(16, capacityList.size(), 'No new weeks for a same-week move');
        Assert.areEqual(16, countStandard(capacityList), 'All weeks still standard');
    }

    @IsTest
    static void shouldAddWeeksAtFrontAndKeepLaterWeeks_WhenStartDateMovedToPast() {
        Confirmed_New_Hire__c hire = createHire('Solutions', MID_WEEK_START);

        // -14 days => new first week is SUNDAY_OF_WEEK - 14; later weeks keep their values.
        moveStartDate(hire, MID_WEEK_START.addDays(-14));

        List<Resource_Capacity__c> capacityList = queryCapacities(hire.Id);
        Assert.areEqual(18, capacityList.size(), '16 original weeks plus 2 new weeks at the front');
        assertStandard(capacityList[0], SUNDAY_OF_WEEK.addDays(-14));
        assertStandard(capacityList[1], SUNDAY_OF_WEEK.addDays(-7));
        assertStandard(capacityList[16], SUNDAY_OF_WEEK.addDays(98));
        assertStandard(capacityList[17], SUNDAY_OF_WEEK.addDays(105));
        Assert.areEqual(18, countStandard(capacityList), 'Nothing is zeroed when the start moves to the past');
    }

    @IsTest
    static void shouldKeepManualValuesInLaterWeeks_WhenStartDateMovedToPast() {
        Confirmed_New_Hire__c hire = createHire('Solutions', MID_WEEK_START);
        Resource_Capacity__c lastWeek = queryCapacities(hire.Id)[15];
        lastWeek.Total_Capacity__c = 20;
        update lastWeek;

        moveStartDate(hire, MID_WEEK_START.addDays(-14));

        Resource_Capacity__c refreshed = [SELECT Total_Capacity__c, Total_Customer_Capacity__c, RC_Key__c FROM Resource_Capacity__c WHERE Id = :lastWeek.Id];
        Assert.areEqual(20, refreshed.Total_Capacity__c, 'A later week keeps its manual value');
        Assert.areEqual(35, refreshed.Total_Customer_Capacity__c, 'Customer capacity untouched');
        Assert.isNotNull(refreshed.RC_Key__c, 'Key untouched');
    }

    @IsTest
    static void shouldRestoreZeroedWeeks_WhenStartDateMovedBack() {
        Confirmed_New_Hire__c hire = createHire('Solutions', MID_WEEK_START);
        hire.Offer_Start_Date__c = MID_WEEK_START.addDays(14);
        update hire;

        moveStartDate(hire, MID_WEEK_START);

        List<Resource_Capacity__c> capacityList = queryCapacities(hire.Id);
        Assert.areEqual(18, capacityList.size(), 'No records are ever deleted');
        assertStandard(capacityList[0], SUNDAY_OF_WEEK);
        assertStandard(capacityList[1], SUNDAY_OF_WEEK.addDays(7));
        assertStandard(capacityList[16], SUNDAY_OF_WEEK.addDays(112));
        assertStandard(capacityList[17], SUNDAY_OF_WEEK.addDays(119));
        Assert.areEqual(18, countStandard(capacityList), 'Moving back is a move to the past: the tail weeks keep their values');
    }

    @IsTest
    static void shouldZeroAllWeeks_WhenOfferStatusBecomesRefused() {
        Confirmed_New_Hire__c hire = createHire('Onward', MID_WEEK_START);

        hire.Offer_Status__c = 'Refused';
        Test.startTest();
        update hire;
        Test.stopTest();

        List<Resource_Capacity__c> capacityList = queryCapacities(hire.Id);
        Assert.areEqual(16, capacityList.size(), 'Records are kept');
        Assert.areEqual(16, countZeroed(capacityList), 'All weeks zeroed');
        Assert.areEqual(16, [SELECT COUNT() FROM Resource_Capacity__c WHERE Confirmed_New_Hire__c = :hire.Id AND RC_Key__c = NULL], 'All keys cleared');
    }

    @IsTest
    static void shouldKeepWeeksZeroed_WhenRefusedHireStartDateChanges() {
        Confirmed_New_Hire__c hire = createHire('Onward', MID_WEEK_START);
        hire.Offer_Status__c = 'Refused';
        update hire;

        moveStartDate(hire, MID_WEEK_START.addDays(14));

        List<Resource_Capacity__c> capacityList = queryCapacities(hire.Id);
        Assert.areEqual(16, capacityList.size(), 'No new weeks for a refused hire');
        Assert.areEqual(16, countZeroed(capacityList), 'All weeks stay zeroed');
    }

    @IsTest
    static void shouldZeroAllWeeksWithoutRebuilding_WhenRefusedAndStartDateChangeTogether() {
        Confirmed_New_Hire__c hire = createHire('Onward', MID_WEEK_START);

        hire.Offer_Status__c = 'Refused';
        hire.Offer_Start_Date__c = MID_WEEK_START.addDays(14);
        Test.startTest();
        update hire;
        Test.stopTest();

        List<Resource_Capacity__c> capacityList = queryCapacities(hire.Id);
        Assert.areEqual(16, capacityList.size(), 'No new weeks for a refused hire');
        Assert.areEqual(16, countZeroed(capacityList), 'All weeks zeroed');
    }

    @IsTest
    static void shouldZeroAllWeeks_WhenOfferStartDateCleared() {
        Confirmed_New_Hire__c hire = createHire('Solutions', MID_WEEK_START);

        moveStartDate(hire, null);

        List<Resource_Capacity__c> capacityList = queryCapacities(hire.Id);
        Assert.areEqual(16, capacityList.size(), 'Records are kept');
        Assert.areEqual(16, countZeroed(capacityList), 'All weeks zeroed');
    }

    @IsTest
    static void shouldCreateWeeks_WhenStartDateFirstSetOnEligibleHire() {
        Confirmed_New_Hire__c hire = createHire('Solutions', null);

        moveStartDate(hire, MID_WEEK_START);

        Assert.areEqual(16, countStandard(queryCapacities(hire.Id)), 'Weeks created when the date is first populated');
    }

    @IsTest
    static void shouldNotCreateCapacity_WhenIneligibleHireStartDateChanges() {
        Confirmed_New_Hire__c hire = createHire('Sales', MID_WEEK_START);

        moveStartDate(hire, MID_WEEK_START.addDays(14));

        Assert.areEqual(0, queryCapacities(hire.Id).size(), 'Ineligible department gets no capacity on update');
    }

    @IsTest
    static void shouldNotChangeCapacity_WhenUnrelatedFieldUpdated() {
        Confirmed_New_Hire__c hire = createHire('Solutions', MID_WEEK_START);

        hire.Last_Name__c = 'Renamed';
        Test.startTest();
        update hire;
        Test.stopTest();

        List<Resource_Capacity__c> capacityList = queryCapacities(hire.Id);
        Assert.areEqual(16, capacityList.size(), 'Same record count');
        Assert.areEqual(16, countStandard(capacityList), 'Values untouched');
    }

    @IsTest
    static void shouldKeepNonZeroManualValues_WhenWeekStaysInWindow() {
        Confirmed_New_Hire__c hire = createHire('Solutions', MID_WEEK_START);
        Resource_Capacity__c edited = queryCapacities(hire.Id)[5];
        edited.Total_Capacity__c = 20;
        update edited;

        moveStartDate(hire, MID_WEEK_START.addDays(14));

        Assert.areEqual(20, [SELECT Total_Capacity__c FROM Resource_Capacity__c WHERE Id = :edited.Id].Total_Capacity__c,
            'A non-zero manual value inside the window is not overwritten');
    }

    @IsTest
    static void shouldHandle251Hires_WhenStartDateMovedToFuture() {
        List<Confirmed_New_Hire__c> hireList = ConfirmedNewHireTestDataFactory.createHires(BULK_HIRE_COUNT, 'Solutions', MID_WEEK_START, true);
        for (Confirmed_New_Hire__c hire : hireList) {
            hire.Offer_Start_Date__c = MID_WEEK_START.addDays(7);
        }

        Test.startTest();
        update hireList;
        Test.stopTest();

        Assert.areEqual(BULK_HIRE_COUNT * 17, [SELECT COUNT() FROM Resource_Capacity__c], '16 original plus 1 new week per hire');
        Assert.areEqual(BULK_HIRE_COUNT, [SELECT COUNT() FROM Resource_Capacity__c WHERE Total_Capacity__c = 0], 'One zeroed week per hire');
    }

    @IsTest
    static void shouldDoNothing_WhenAfterUpdateInputIsNullOrEmpty() {
        ConfirmedNewHireTriggerHandler.handleAfterUpdate(null, null);
        ConfirmedNewHireTriggerHandler.handleAfterUpdate(new Map<Id, Confirmed_New_Hire__c>(), new Map<Id, Confirmed_New_Hire__c>());
        ResourceCapacityService.syncWeeklyCapacities(null, null);
        ResourceCapacityService.zeroCapacities(null);
        ResourceCapacityService.zeroCapacities(new Set<Id>());

        Assert.areEqual(0, [SELECT COUNT() FROM Resource_Capacity__c], 'No records for null or empty input');
    }

    private static Confirmed_New_Hire__c createHire(String department, Date offerStartDate) {
        return ConfirmedNewHireTestDataFactory.createHires(1, department, offerStartDate, true)[0];
    }

    private static void moveStartDate(Confirmed_New_Hire__c hire, Date newStartDate) {
        hire.Offer_Start_Date__c = newStartDate;
        Test.startTest();
        update hire;
        Test.stopTest();
    }

    private static Integer countStandard(List<Resource_Capacity__c> capacityList) {
        Integer standardCount = 0;
        for (Resource_Capacity__c capacity : capacityList) {
            if (capacity.Total_Capacity__c == 40 && capacity.Total_Customer_Capacity__c == 35) {
                standardCount++;
            }
        }
        return standardCount;
    }

    private static Integer countZeroed(List<Resource_Capacity__c> capacityList) {
        Integer zeroedCount = 0;
        for (Resource_Capacity__c capacity : capacityList) {
            if (capacity.Total_Capacity__c == 0 && capacity.Total_Customer_Capacity__c == 0) {
                zeroedCount++;
            }
        }
        return zeroedCount;
    }

    private static void assertStandard(Resource_Capacity__c capacity, Date expectedWeekStart) {
        Assert.areEqual(expectedWeekStart, capacity.Start_Date__c, 'Week start');
        Assert.areEqual(40, capacity.Total_Capacity__c, 'Total capacity for ' + expectedWeekStart);
        Assert.areEqual(35, capacity.Total_Customer_Capacity__c, 'Customer capacity for ' + expectedWeekStart);
        Assert.areEqual(capacity.Confirmed_New_Hire__c + '_' + String.valueOf(expectedWeekStart), capacity.RC_Key__c, 'Key for ' + expectedWeekStart);
    }

    private static void assertZeroed(Resource_Capacity__c capacity, Date expectedWeekStart) {
        Assert.areEqual(expectedWeekStart, capacity.Start_Date__c, 'Week start');
        Assert.areEqual(0, capacity.Total_Capacity__c, 'Total capacity for ' + expectedWeekStart);
        Assert.areEqual(0, capacity.Total_Customer_Capacity__c, 'Customer capacity for ' + expectedWeekStart);
        Assert.isNull(capacity.RC_Key__c, 'Key must be cleared for zeroed week ' + expectedWeekStart);
    }

    private static void assertSixteenWeeksCreated(String department) {
        Confirmed_New_Hire__c hire = insertOne(department, MID_WEEK_START);
        Assert.areEqual(16, queryCapacities(hire.Id).size(), 'Sixteen weekly records for ' + department);
    }

    private static Confirmed_New_Hire__c insertOne(String department, Date offerStartDate) {
        Test.startTest();
        List<Confirmed_New_Hire__c> hireList = ConfirmedNewHireTestDataFactory.createHires(1, department, offerStartDate, true);
        Test.stopTest();
        return hireList[0];
    }

    private static List<Resource_Capacity__c> queryCapacities(Id hireId) {
        return [
            SELECT Confirmed_New_Hire__c, Start_Date__c, Total_Capacity__c, Total_Customer_Capacity__c, Type__c, RC_Key__c
            FROM Resource_Capacity__c
            WHERE Confirmed_New_Hire__c = :hireId
            ORDER BY Start_Date__c
        ];
    }
}
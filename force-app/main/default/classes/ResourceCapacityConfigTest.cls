@IsTest
private class ResourceCapacityConfigTest {

    // Wednesday 2027-01-13 => first week Sunday 2027-01-10.
    private static final Date START_DATE = Date.newInstance(2027, 1, 13);

    @IsTest
    static void shouldReturnDeployedValues_WhenNoOverride() {
        Assert.areEqual(16, ResourceCapacityConfig.getWeeksToCreate(), 'Weeks');
        Assert.areEqual(40, ResourceCapacityConfig.getTotalCapacityHours(), 'Total capacity');
        Assert.areEqual(35, ResourceCapacityConfig.getTotalCustomerCapacityHours(), 'Customer capacity');
        Assert.areEqual('Individual', ResourceCapacityConfig.getCapacityType(), 'Type');
        Assert.areEqual('Refused', ResourceCapacityConfig.getRefusedStatus(), 'Refused status');
    }

    @IsTest
    static void shouldTreatDeployedDepartmentsAsEligible_WhenNoOverride() {
        Assert.isTrue(ResourceCapacityConfig.isEligibleDepartment('Account Portfolio'), 'Account Portfolio');
        Assert.isTrue(ResourceCapacityConfig.isEligibleDepartment('Solutions'), 'Solutions');
        Assert.isTrue(ResourceCapacityConfig.isEligibleDepartment('Onward'), 'Onward');
        Assert.isTrue(ResourceCapacityConfig.isEligibleDepartment('Data & AI'), 'Data & AI');
        Assert.isFalse(ResourceCapacityConfig.isEligibleDepartment('Sales'), 'Sales is not configured');
        Assert.isFalse(ResourceCapacityConfig.isEligibleDepartment(null), 'Null department');
        Assert.isFalse(ResourceCapacityConfig.isEligibleDepartment(' '), 'Blank department');
    }

    @IsTest
    static void shouldFallBackToDefaults_WhenSettingRecordIsMissing() {
        ResourceCapacityConfig.isSettingOverridden = true;
        ResourceCapacityConfig.settingOverride = null;

        Assert.areEqual(16, ResourceCapacityConfig.getWeeksToCreate(), 'Weeks');
        Assert.areEqual(40, ResourceCapacityConfig.getTotalCapacityHours(), 'Total capacity');
        Assert.areEqual(35, ResourceCapacityConfig.getTotalCustomerCapacityHours(), 'Customer capacity');
        Assert.areEqual('Individual', ResourceCapacityConfig.getCapacityType(), 'Type');
        Assert.areEqual('Refused', ResourceCapacityConfig.getRefusedStatus(), 'Refused status');
    }

    @IsTest
    static void shouldFallBackToDefaults_WhenValuesAreInvalid() {
        ResourceCapacityConfig.isSettingOverridden = true;
        ResourceCapacityConfig.settingOverride = new Resource_Capacity_Setting__mdt(
            Weeks_To_Create__c = 0,
            Total_Capacity__c = -1,
            Total_Customer_Capacity__c = null,
            Capacity_Type__c = '',
            Refused_Status__c = ' '
        );

        Assert.areEqual(16, ResourceCapacityConfig.getWeeksToCreate(), 'Weeks');
        Assert.areEqual(40, ResourceCapacityConfig.getTotalCapacityHours(), 'Total capacity');
        Assert.areEqual(35, ResourceCapacityConfig.getTotalCustomerCapacityHours(), 'Customer capacity');
        Assert.areEqual('Individual', ResourceCapacityConfig.getCapacityType(), 'Type');
        Assert.areEqual('Refused', ResourceCapacityConfig.getRefusedStatus(), 'Refused status');
    }

    @IsTest
    static void shouldCreateConfiguredWeeksAndValues_WhenSettingChanged() {
        overrideSetting(8, 30, 25, 'Role / Skill', 'Refused');

        Test.startTest();
        Confirmed_New_Hire__c hire = ConfirmedNewHireTestDataFactory.createHires(1, 'Solutions', START_DATE, true)[0];
        Test.stopTest();

        List<Resource_Capacity__c> capacityList = [
            SELECT Total_Capacity__c, Total_Customer_Capacity__c, Type__c
            FROM Resource_Capacity__c WHERE Confirmed_New_Hire__c = :hire.Id
        ];
        Assert.areEqual(8, capacityList.size(), 'Configured number of weeks');
        for (Resource_Capacity__c capacity : capacityList) {
            Assert.areEqual(30, capacity.Total_Capacity__c, 'Configured total capacity');
            Assert.areEqual(25, capacity.Total_Customer_Capacity__c, 'Configured customer capacity');
            Assert.areEqual('Role / Skill', capacity.Type__c, 'Configured type');
        }
    }

    @IsTest
    static void shouldUseConfiguredDepartments_WhenDepartmentListChanged() {
        ResourceCapacityConfig.eligibleDepartmentOverride = new Set<String>{ 'Sales' };

        Test.startTest();
        Confirmed_New_Hire__c salesHire = ConfirmedNewHireTestDataFactory.createHires(1, 'Sales', START_DATE, true)[0];
        Confirmed_New_Hire__c solutionsHire = ConfirmedNewHireTestDataFactory.createHires(1, 'Solutions', START_DATE, true)[0];
        Test.stopTest();

        Assert.areEqual(16, [SELECT COUNT() FROM Resource_Capacity__c WHERE Confirmed_New_Hire__c = :salesHire.Id], 'Newly configured department gets weeks');
        Assert.areEqual(0, [SELECT COUNT() FROM Resource_Capacity__c WHERE Confirmed_New_Hire__c = :solutionsHire.Id], 'Department removed from the list gets none');
    }

    @IsTest
    static void shouldZeroOnConfiguredRefusedStatus_WhenStatusMatches() {
        overrideSetting(16, 40, 35, 'Individual', 'Declined');
        Confirmed_New_Hire__c hire = ConfirmedNewHireTestDataFactory.createHires(1, 'Solutions', START_DATE, true)[0];

        hire.Offer_Status__c = 'Refused';
        update hire;
        Assert.areEqual(0, [SELECT COUNT() FROM Resource_Capacity__c WHERE Confirmed_New_Hire__c = :hire.Id AND Total_Capacity__c = 0],
            'The old status text no longer zeroes anything');

        hire.Offer_Status__c = 'Declined';
        Test.startTest();
        update hire;
        Test.stopTest();

        Assert.areEqual(16, [SELECT COUNT() FROM Resource_Capacity__c WHERE Confirmed_New_Hire__c = :hire.Id AND Total_Capacity__c = 0],
            'The configured status zeroes all weeks');
    }

    @IsTest
    static void shouldReturnDeployedCustomValues_WhenNoOverride() {
        Assert.areEqual(Date.newInstance(1900, 1, 7), ResourceCapacityConfig.getWeekStartReferenceDate(), 'Reference date');
        Assert.areEqual(7, ResourceCapacityConfig.getDaysPerWeek(), 'Days per week');
        Assert.areEqual(0, ResourceCapacityConfig.getZeroedCapacityValue(), 'Zeroed value');
    }

    @IsTest
    static void shouldReadFallbackDefaultsFromCustomValues_WhenSettingIsMissing() {
        ResourceCapacityConfig.isSettingOverridden = true;
        ResourceCapacityConfig.settingOverride = null;
        overrideCustomValues(new Confirmed_New_Hire_Custom_Value__mdt(
            Default_Weeks_To_Create__c = 12,
            Default_Total_Capacity_Hours__c = 30.5,
            Default_Customer_Capacity_Hours__c = 25,
            Default_Capacity_Type__c = 'Role / Skill',
            Default_Refused_Status__c = 'Declined'
        ));

        Assert.areEqual(12, ResourceCapacityConfig.getWeeksToCreate(), 'Weeks');
        Assert.areEqual(30.5, ResourceCapacityConfig.getTotalCapacityHours(), 'Total capacity');
        Assert.areEqual(25, ResourceCapacityConfig.getTotalCustomerCapacityHours(), 'Customer capacity');
        Assert.areEqual('Role / Skill', ResourceCapacityConfig.getCapacityType(), 'Type');
        Assert.areEqual('Declined', ResourceCapacityConfig.getRefusedStatus(), 'Refused status');
    }

    @IsTest
    static void shouldThrowWithMetadataTemplate_WhenRequiredCustomValueIsMissing() {
        overrideCustomValues(new Confirmed_New_Hire_Custom_Value__mdt(
            Missing_Value_Message__c = 'Missing: {0}'
        ));

        NoDataFoundException thrown;
        try {
            ResourceCapacityConfig.getDaysPerWeek();
        } catch (NoDataFoundException e) {
            thrown = e;
        }

        Assert.isNotNull(thrown, 'A missing value must throw');
        Assert.areEqual('Missing: ' + Confirmed_New_Hire_Custom_Value__mdt.Days_Per_Week__c.getDescribe().getLabel(), thrown.getMessage(), 'Template from metadata, field label filled in');
    }

    @IsTest
    static void shouldThrowWithFieldLabel_WhenCustomValueRecordIsMissing() {
        overrideCustomValues(null);

        NoDataFoundException thrown;
        try {
            ResourceCapacityConfig.getWeekStartReferenceDate();
        } catch (NoDataFoundException e) {
            thrown = e;
        }

        Assert.isNotNull(thrown, 'A missing record must throw');
        Assert.areEqual(Confirmed_New_Hire_Custom_Value__mdt.Week_Start_Reference_Date__c.getDescribe().getLabel(), thrown.getMessage(), 'Without a template the field label names the problem');
    }

    @IsTest
    static void shouldThrowWithMetadataTemplate_WhenDaysPerWeekIsBelowOne() {
        overrideCustomValues(new Confirmed_New_Hire_Custom_Value__mdt(
            Days_Per_Week__c = 0,
            Invalid_Value_Message__c = 'Invalid: {0} = {1}'
        ));

        NoDataFoundException thrown;
        try {
            ResourceCapacityConfig.getDaysPerWeek();
        } catch (NoDataFoundException e) {
            thrown = e;
        }

        Assert.isNotNull(thrown, 'A value below 1 must throw');
        Assert.areEqual('Invalid: ' + Confirmed_New_Hire_Custom_Value__mdt.Days_Per_Week__c.getDescribe().getLabel() + ' = 0', thrown.getMessage(), 'Template from metadata, label and value filled in');
    }

    @IsTest
    static void shouldWriteConfiguredZeroValue_WhenCapacityIsZeroed() {
        Confirmed_New_Hire__c hire = ConfirmedNewHireTestDataFactory.createHires(1, 'Solutions', START_DATE, true)[0];
        overrideCustomValues(new Confirmed_New_Hire_Custom_Value__mdt(
            Week_Start_Reference_Date__c = Date.newInstance(1900, 1, 7),
            Days_Per_Week__c = 7,
            Zeroed_Capacity_Value__c = 5
        ));

        hire.Offer_Status__c = 'Refused';
        Test.startTest();
        update hire;
        Test.stopTest();

        List<Resource_Capacity__c> capacityList = [
            SELECT Total_Capacity__c, Total_Customer_Capacity__c, RC_Key__c
            FROM Resource_Capacity__c WHERE Confirmed_New_Hire__c = :hire.Id
        ];
        Assert.areEqual(16, capacityList.size(), 'Records are kept');
        for (Resource_Capacity__c capacity : capacityList) {
            Assert.areEqual(5, capacity.Total_Capacity__c, 'Configured zero value');
            Assert.areEqual(5, capacity.Total_Customer_Capacity__c, 'Configured zero value');
            Assert.isNull(capacity.RC_Key__c, 'Key cleared');
        }
    }

    private static void overrideCustomValues(Confirmed_New_Hire_Custom_Value__mdt customValues) {
        ResourceCapacityConfig.isCustomValueOverridden = true;
        ResourceCapacityConfig.customValueOverride = customValues;
    }

    private static void overrideSetting(Integer weeks, Decimal totalHours, Decimal customerHours, String capacityType, String refusedStatus) {
        ResourceCapacityConfig.isSettingOverridden = true;
        ResourceCapacityConfig.settingOverride = new Resource_Capacity_Setting__mdt(
            Weeks_To_Create__c = weeks,
            Total_Capacity__c = totalHours,
            Total_Customer_Capacity__c = customerHours,
            Capacity_Type__c = capacityType,
            Refused_Status__c = refusedStatus
        );
    }
}
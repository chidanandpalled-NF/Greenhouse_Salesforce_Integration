/**
 * Single read point for the weekly-capacity configuration held in Custom
 * Metadata: Resource_Capacity_Setting__mdt (the working values),
 * Eligible_Department__mdt (which departments qualify) and
 * Confirmed_New_Hire_Custom_Value__mdt (calendar rules, fallback defaults and
 * error and log message templates). The two single-record types hold one record each and
 * are read with getAll(), so no record name is needed in code.
 *
 * A working value that is missing or invalid falls back to its
 * Confirmed_New_Hire_Custom_Value__mdt default. A custom value that is missing
 * or out of range throws a NoDataFoundException, so a configuration mistake is
 * reported instead of silently producing wrong weeks.
 */
public with sharing class ResourceCapacityConfig {

    private static Set<String> eligibleDepartmentCache;

    // Test seams: custom metadata records cannot be inserted in tests.
    @TestVisible
    private static Boolean isSettingOverridden = false;
    @TestVisible
    private static Resource_Capacity_Setting__mdt settingOverride;
    @TestVisible
    private static Set<String> eligibleDepartmentOverride;
    @TestVisible
    private static Boolean isCustomValueOverridden = false;
    @TestVisible
    private static Confirmed_New_Hire_Custom_Value__mdt customValueOverride;

    /**
     * @return Number of weekly records kept active per hire (at least 1)
     */
    public static Integer getWeeksToCreate() {
        Decimal weeks = getSetting()?.Weeks_To_Create__c;
        if (weeks == null || weeks < 1) {
            weeks = (Decimal) required(
                getCustomValues()?.Default_Weeks_To_Create__c, Confirmed_New_Hire_Custom_Value__mdt.Default_Weeks_To_Create__c
            );
        }
        return weeks.intValue();
    }

    /**
     * @return Total_Capacity__c hours for an active weekly record
     */
    public static Decimal getTotalCapacityHours() {
        Decimal hours = getSetting()?.Total_Capacity__c;
        if (hours == null || hours < 0) {
            hours = (Decimal) required(
                getCustomValues()?.Default_Total_Capacity_Hours__c, Confirmed_New_Hire_Custom_Value__mdt.Default_Total_Capacity_Hours__c
            );
        }
        return hours;
    }

    /**
     * @return Total_Customer_Capacity__c hours for an active weekly record
     */
    public static Decimal getTotalCustomerCapacityHours() {
        Decimal hours = getSetting()?.Total_Customer_Capacity__c;
        if (hours == null || hours < 0) {
            hours = (Decimal) required(
                getCustomValues()?.Default_Customer_Capacity_Hours__c, Confirmed_New_Hire_Custom_Value__mdt.Default_Customer_Capacity_Hours__c
            );
        }
        return hours;
    }

    /**
     * @return Type__c value for weekly records created for a hire
     */
    public static String getCapacityType() {
        String capacityType = getSetting()?.Capacity_Type__c;
        if (String.isBlank(capacityType)) {
            capacityType = (String) required(
                getCustomValues()?.Default_Capacity_Type__c, Confirmed_New_Hire_Custom_Value__mdt.Default_Capacity_Type__c
            );
        }
        return capacityType;
    }

    /**
     * @return Offer_Status__c value that zeroes all of a hire's capacity
     */
    public static String getRefusedStatus() {
        String refusedStatus = getSetting()?.Refused_Status__c;
        if (String.isBlank(refusedStatus)) {
            refusedStatus = (String) required(
                getCustomValues()?.Default_Refused_Status__c, Confirmed_New_Hire_Custom_Value__mdt.Default_Refused_Status__c
            );
        }
        return refusedStatus;
    }

    /**
     * @param department Department__c picklist value of a hire
     * @return True when the department has an active Eligible_Department__mdt record
     */
    public static Boolean isEligibleDepartment(String department) {
        return String.isNotBlank(department) && getEligibleDepartments().contains(department);
    }

    /**
     * @return A known Sunday that weeks are counted from
     * @throws NoDataFoundException When the custom value is missing
     */
    public static Date getWeekStartReferenceDate() {
        return (Date) required(
            getCustomValues()?.Week_Start_Reference_Date__c, Confirmed_New_Hire_Custom_Value__mdt.Week_Start_Reference_Date__c
        );
    }

    /**
     * @return Length of a week in days (at least 1)
     * @throws NoDataFoundException When the custom value is missing or below 1
     */
    public static Integer getDaysPerWeek() {
        Decimal days = (Decimal) required(
            getCustomValues()?.Days_Per_Week__c, Confirmed_New_Hire_Custom_Value__mdt.Days_Per_Week__c
        );
        if (days < 1) {
            throw invalidValueError(Confirmed_New_Hire_Custom_Value__mdt.Days_Per_Week__c, days);
        }
        return days.intValue();
    }

    /**
     * @return Value written to both capacity fields when a week is zeroed
     * @throws NoDataFoundException When the custom value is missing
     */
    public static Decimal getZeroedCapacityValue() {
        return (Decimal) required(
            getCustomValues()?.Zeroed_Capacity_Value__c, Confirmed_New_Hire_Custom_Value__mdt.Zeroed_Capacity_Value__c
        );
    }

    /**
     * @param userId The User that could not be linked
     * @param hireIds The hires whose email matched
     * @return Log text from the Ambiguous_Hire_Match_Message__c template (the field label when the template is blank)
     */
    public static String getAmbiguousHireMatchMessage(Id userId, List<Id> hireIds) {
        return getMessageTemplate(
            getCustomValues()?.Ambiguous_Hire_Match_Message__c,
            Confirmed_New_Hire_Custom_Value__mdt.Ambiguous_Hire_Match_Message__c.getDescribe().getLabel(),
            new List<String>{ String.valueOf(userId), String.join(hireIds, ', ') }
        );
    }

    private static Resource_Capacity_Setting__mdt getSetting() {
        if (isSettingOverridden) {
            return settingOverride;
        }
        List<Resource_Capacity_Setting__mdt> settingList = Resource_Capacity_Setting__mdt.getAll().values();
        return settingList.isEmpty() ? null : settingList[0];
    }

    private static Confirmed_New_Hire_Custom_Value__mdt getCustomValues() {
        if (isCustomValueOverridden) {
            return customValueOverride;
        }
        List<Confirmed_New_Hire_Custom_Value__mdt> customValueList = Confirmed_New_Hire_Custom_Value__mdt.getAll().values();
        return customValueList.isEmpty() ? null : customValueList[0];
    }

    private static Set<String> getEligibleDepartments() {
        if (eligibleDepartmentOverride != null) {
            return eligibleDepartmentOverride;
        }
        if (eligibleDepartmentCache == null) {
            eligibleDepartmentCache = new Set<String>();
            for (Eligible_Department__mdt department : Eligible_Department__mdt.getAll().values()) {
                if (department.Is_Active__c && String.isNotBlank(department.Department_Value__c)) {
                    eligibleDepartmentCache.add(department.Department_Value__c);
                }
            }
        }
        return eligibleDepartmentCache;
    }

    private static Object required(Object value, Schema.SObjectField field) {
        if (value == null || (value instanceof String && String.isBlank((String) value))) {
            throw missingValueError(field);
        }
        return value;
    }

    private static NoDataFoundException missingValueError(Schema.SObjectField field) {
        String fieldLabel = field.getDescribe().getLabel();
        return configError(
            getMessageTemplate(getCustomValues()?.Missing_Value_Message__c, fieldLabel, new List<String>{ fieldLabel })
        );
    }

    private static NoDataFoundException invalidValueError(Schema.SObjectField field, Object value) {
        String fieldLabel = field.getDescribe().getLabel();
        return configError(
            getMessageTemplate(getCustomValues()?.Invalid_Value_Message__c, fieldLabel, new List<String>{ fieldLabel, String.valueOf(value) })
        );
    }

    // The template lives in metadata; when even the template is unavailable the field label alone names the problem.
    private static String getMessageTemplate(String template, String fallback, List<String> arguments) {
        return String.isBlank(template) ? fallback : String.format(template, arguments);
    }

    private static NoDataFoundException configError(String message) {
        NoDataFoundException configException = new NoDataFoundException();
        configException.setMessage(message);
        return configException;
    }
}
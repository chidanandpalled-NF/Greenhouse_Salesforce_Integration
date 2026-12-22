/**
 * Creates and maintains weekly Resource_Capacity__c records for hires.
 * Weeks always start on Sunday, independent of the running user's locale.
 * Records are staged in Id- or key-keyed maps so a duplicate can never reach DML.
 * A hire that has been linked to a User (Delivery_Resource__c) passes that User on to the weeks
 * it creates and does not create a week the User already holds.
 */
public with sharing class ResourceCapacityService {

    /**
     * Creates the configured number of weekly capacity records per hire, starting on the
     * Sunday of the week containing Offer_Start_Date__c. Runs as one DML
     * statement and is all-or-nothing. Failures propagate to the handler, which
     * rolls back and logs.
     *
     * @param hireByIdMap Hires that already passed eligibility checks (Offer_Start_Date__c populated)
     */
    public static void createWeeklyCapacities(Map<Id, Confirmed_New_Hire__c> hireByIdMap) {
        if (hireByIdMap == null || hireByIdMap.isEmpty()) {
            return;
        }
        try {
            Map<String, Resource_Capacity__c> capacityByKeyMap = buildWeeklyCapacities(hireByIdMap);
            if (capacityByKeyMap.isEmpty()) {
                return;
            }
            Database.insert(capacityByKeyMap.values(), AccessLevel.USER_MODE);
        } catch (Exception e) {
            ApexErrorLogger.logException(e);
            throw e;
        }
    }

    /**
     * Rebuilds each hire's 16-week window from its current Offer_Start_Date__c:
     * weeks in the window that are missing are created and zeroed weeks inside the
     * window are restored to the standard capacity (their RC_Key__c is rebuilt).
     * Weeks outside the window are set to 0 / 0 with RC_Key__c cleared (never
     * deleted), except for hires whose start date moved to the past: their later
     * weeks keep their values. Non-zero values inside the window are left untouched.
     *
     * @param hireByIdMap Eligible hires whose Offer_Start_Date__c changed to a non-null value
     * @param movedToPastHireIds Hires whose start date moved earlier; their out-of-window weeks are not zeroed
     */
    public static void syncWeeklyCapacities(Map<Id, Confirmed_New_Hire__c> hireByIdMap, Set<Id> movedToPastHireIds) {
        if (hireByIdMap == null || hireByIdMap.isEmpty()) {
            return;
        }
        try {
            Map<Id, Map<Date, Resource_Capacity__c>> existingByHireAndWeekMap = groupByHireAndWeek(
                ResourceCapacitySelector.selectByHireIds(hireByIdMap.keySet())
            );
            Map<Id, Set<Date>> userWeeksByUserIdMap = groupWeeksByUser(
                ResourceCapacitySelector.selectByDeliveryResourceIds(getLinkedUserIds(hireByIdMap.values()))
            );

            Map<Id, Resource_Capacity__c> capacityToUpdateByIdMap = new Map<Id, Resource_Capacity__c>();
            Map<String, Resource_Capacity__c> capacityToInsertByKeyMap = new Map<String, Resource_Capacity__c>();
            Integer weeksToCreate = ResourceCapacityConfig.getWeeksToCreate();
            Integer daysPerWeek = ResourceCapacityConfig.getDaysPerWeek();
            for (Confirmed_New_Hire__c hire : hireByIdMap.values()) {
                if (hire.Offer_Start_Date__c == null) {
                    continue;
                }
                Date windowStart = getWeekStartSunday(hire.Offer_Start_Date__c);
                Date windowEndExclusive = windowStart.addDays(weeksToCreate * daysPerWeek);
                Map<Date, Resource_Capacity__c> existingByWeekMap =
                    existingByHireAndWeekMap.get(hire.Id) ?? new Map<Date, Resource_Capacity__c>();
                // A linked hire's User may already hold a record for a week (for example from the weekly
                // scheduler); that week is covered, and a second record would repeat the unique key.
                Set<Date> linkedUserWeekSet = userWeeksByUserIdMap.get(hire.Delivery_Resource__c) ?? new Set<Date>();

                Boolean isMovedToPast = movedToPastHireIds != null && movedToPastHireIds.contains(hire.Id);
                for (Resource_Capacity__c existing : existingByWeekMap.values()) {
                    Boolean isInWindow = existing.Start_Date__c >= windowStart
                        && existing.Start_Date__c < windowEndExclusive;
                    if (isInWindow && isZeroed(existing)) {
                        restoreCapacity(existing);
                        capacityToUpdateByIdMap.put(existing.Id, existing);
                    } else if (!isInWindow && !isMovedToPast && !isZeroed(existing)) {
                        zeroCapacity(existing);
                        capacityToUpdateByIdMap.put(existing.Id, existing);
                    }
                }

                for (Integer weekIndex = 0; weekIndex < weeksToCreate; weekIndex++) {
                    Date weekStart = windowStart.addDays(weekIndex * daysPerWeek);
                    if (!existingByWeekMap.containsKey(weekStart) && !linkedUserWeekSet.contains(weekStart)) {
                        Resource_Capacity__c newCapacity = buildCapacity(hire, weekStart);
                        capacityToInsertByKeyMap.put(newCapacity.RC_Key__c, newCapacity);
                    }
                }
            }

            if (!capacityToUpdateByIdMap.isEmpty()) {
                Database.update(capacityToUpdateByIdMap.values(), AccessLevel.USER_MODE);
            }
            if (!capacityToInsertByKeyMap.isEmpty()) {
                Database.insert(capacityToInsertByKeyMap.values(), AccessLevel.USER_MODE);
            }
        } catch (Exception e) {
            ApexErrorLogger.logException(e);
            throw e;
        }
    }

    /**
     * Sets Total_Capacity__c and Total_Customer_Capacity__c to 0 on every
     * capacity record of the given hires and clears RC_Key__c. Records already at
     * 0 / 0 are skipped.
     *
     * @param hireIds Hires whose capacity must be zeroed
     */
    public static void zeroCapacities(Set<Id> hireIds) {
        if (hireIds == null || hireIds.isEmpty()) {
            return;
        }
        try {
            Map<Id, Resource_Capacity__c> capacityToUpdateByIdMap = new Map<Id, Resource_Capacity__c>();
            for (Resource_Capacity__c existing : ResourceCapacitySelector.selectByHireIds(hireIds).values()) {
                if (!isZeroed(existing)) {
                    zeroCapacity(existing);
                    capacityToUpdateByIdMap.put(existing.Id, existing);
                }
            }
            if (!capacityToUpdateByIdMap.isEmpty()) {
                Database.update(capacityToUpdateByIdMap.values(), AccessLevel.USER_MODE);
            }
        } catch (Exception e) {
            ApexErrorLogger.logException(e);
            throw e;
        }
    }

    /**
     * Builds, without saving, the weekly capacity records for the given hires.
     *
     * @param hireByIdMap Hires with Id and Offer_Start_Date__c populated
     * @return Unsaved weekly capacity records keyed by RC_Key__c, one per configured week per hire
     */
    @TestVisible
    private static Map<String, Resource_Capacity__c> buildWeeklyCapacities(Map<Id, Confirmed_New_Hire__c> hireByIdMap) {
        Map<String, Resource_Capacity__c> capacityByKeyMap = new Map<String, Resource_Capacity__c>();
        Integer weeksToCreate = ResourceCapacityConfig.getWeeksToCreate();
        Integer daysPerWeek = ResourceCapacityConfig.getDaysPerWeek();
        for (Confirmed_New_Hire__c hire : hireByIdMap.values()) {
            if (hire.Offer_Start_Date__c == null) {
                continue;
            }
            Date firstWeekStart = getWeekStartSunday(hire.Offer_Start_Date__c);
            for (Integer weekIndex = 0; weekIndex < weeksToCreate; weekIndex++) {
                Resource_Capacity__c newCapacity = buildCapacity(hire, firstWeekStart.addDays(weekIndex * daysPerWeek));
                capacityByKeyMap.put(newCapacity.RC_Key__c, newCapacity);
            }
        }
        return capacityByKeyMap;
    }

    /**
     * Finds the start of the week for a date, treating Sunday as day one.
     *
     * @param inputDate Any date
     * @return The Sunday on or before inputDate
     */
    @TestVisible
    private static Date getWeekStartSunday(Date inputDate) {
        Integer daysPerWeek = ResourceCapacityConfig.getDaysPerWeek();
        Integer daysSinceSunday = Math.mod(ResourceCapacityConfig.getWeekStartReferenceDate().daysBetween(inputDate), daysPerWeek);
        if (daysSinceSunday < 0) {
            daysSinceSunday += daysPerWeek;
        }
        return inputDate.addDays(-daysSinceSunday);
    }

    // A hire already linked to a User passes that User on to every week it creates.
    private static Resource_Capacity__c buildCapacity(Confirmed_New_Hire__c hire, Date weekStart) {
        return new Resource_Capacity__c(
            Confirmed_New_Hire__c = hire.Id,
            Delivery_Resource__c = hire.Delivery_Resource__c,
            Start_Date__c = weekStart,
            Type__c = ResourceCapacityConfig.getCapacityType(),
            Total_Capacity__c = ResourceCapacityConfig.getTotalCapacityHours(),
            Total_Customer_Capacity__c = ResourceCapacityConfig.getTotalCustomerCapacityHours(),
            RC_Key__c = buildKey(hire.Id, weekStart)
        );
    }

    /**
     * Sets capacity to the configured zero value and clears RC_Key__c. The key is left blank (not '0')
     * because the field is unique; only active weeks carry a key.
     */
    private static void zeroCapacity(Resource_Capacity__c capacity) {
        Decimal zeroedValue = ResourceCapacityConfig.getZeroedCapacityValue();
        capacity.Total_Capacity__c = zeroedValue;
        capacity.Total_Customer_Capacity__c = zeroedValue;
        capacity.RC_Key__c = null;
    }

    /**
     * Sets capacity back to the standard hours and rebuilds RC_Key__c from the
     * record's hire and week.
     */
    private static void restoreCapacity(Resource_Capacity__c capacity) {
        capacity.Total_Capacity__c = ResourceCapacityConfig.getTotalCapacityHours();
        capacity.Total_Customer_Capacity__c = ResourceCapacityConfig.getTotalCustomerCapacityHours();
        capacity.RC_Key__c = buildKey(capacity.Confirmed_New_Hire__c, capacity.Start_Date__c);
    }

    private static String buildKey(Id hireId, Date weekStart) {
        return hireId + '_' + String.valueOf(weekStart);
    }

    private static Boolean isZeroed(Resource_Capacity__c capacity) {
        Decimal zeroedValue = ResourceCapacityConfig.getZeroedCapacityValue();
        return (capacity.Total_Capacity__c == null || capacity.Total_Capacity__c == zeroedValue)
            && (capacity.Total_Customer_Capacity__c == null || capacity.Total_Customer_Capacity__c == zeroedValue);
    }

    private static Set<Id> getLinkedUserIds(List<Confirmed_New_Hire__c> hires) {
        Set<Id> userIds = new Set<Id>();
        for (Confirmed_New_Hire__c hire : hires) {
            if (hire.Delivery_Resource__c != null) {
                userIds.add(hire.Delivery_Resource__c);
            }
        }
        return userIds;
    }

    private static Map<Id, Set<Date>> groupWeeksByUser(Map<Id, Resource_Capacity__c> capacityByIdMap) {
        Map<Id, Set<Date>> weeksByUserIdMap = new Map<Id, Set<Date>>();
        for (Resource_Capacity__c capacity : capacityByIdMap.values()) {
            Set<Date> weekSet = weeksByUserIdMap.get(capacity.Delivery_Resource__c) ?? new Set<Date>();
            weekSet.add(capacity.Start_Date__c);
            weeksByUserIdMap.put(capacity.Delivery_Resource__c, weekSet);
        }
        return weeksByUserIdMap;
    }

    private static Map<Id, Map<Date, Resource_Capacity__c>> groupByHireAndWeek(Map<Id, Resource_Capacity__c> capacityByIdMap) {
        Map<Id, Map<Date, Resource_Capacity__c>> capacityByHireAndWeekMap = new Map<Id, Map<Date, Resource_Capacity__c>>();
        for (Resource_Capacity__c capacity : capacityByIdMap.values()) {
            Map<Date, Resource_Capacity__c> capacityByWeekMap = capacityByHireAndWeekMap.get(capacity.Confirmed_New_Hire__c);
            if (capacityByWeekMap == null) {
                capacityByWeekMap = new Map<Date, Resource_Capacity__c>();
                capacityByHireAndWeekMap.put(capacity.Confirmed_New_Hire__c, capacityByWeekMap);
            }
            capacityByWeekMap.put(capacity.Start_Date__c, capacity);
        }
        return capacityByHireAndWeekMap;
    }
}
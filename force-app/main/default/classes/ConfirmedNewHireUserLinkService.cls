/**
 * Reuses a hire's weekly Resource_Capacity__c records when that hire becomes a User.
 *
 * Called from the User after-insert capacity logic for users that would otherwise get new
 * weekly records. A user whose full name equals the Full_Name__c of exactly one unlinked
 * Confirmed_New_Hire__c is linked to that hire: the hire's Delivery_Resource__c and the
 * Delivery_Resource__c of the hire's weekly records are set, and no new weekly records are
 * created for the user. A user matching no hire gets weekly records as before. A name that
 * matches more than one hire (or more than one user in the same load) links nothing, creates
 * nothing and is written to LogEntry__c for someone to resolve.
 *
 * The writes run in a Queueable because User is a setup object: changing Resource_Capacity__c
 * in the same transaction as the User insert raises MIXED_DML_OPERATION. For the same reason
 * log rows are saved by the Queueable, never by the trigger.
 */
public with sharing class ConfirmedNewHireUserLinkService {

    private static final String NAME_SEPARATOR = ' ';

    /**
     * Matches the users to hires by name and queues the link for every exactly-one match.
     * Users that are not eligible for weekly records, or that match no hire, are returned
     * so the existing logic still handles them. Matched and ambiguous users are not returned.
     * A failure while matching is recovered by returning every user, so user creation is
     * never blocked and behaves as it did before this logic existed.
     *
     * @param users Active, Include-in-Capacity users from the after-insert trigger
     * @return The users that still need weekly records created
     */
    public static List<User> linkMatchedUsers(List<User> users) {
        if (users == null || users.isEmpty()) {
            return new List<User>();
        }
        try {
            return queueLinks(users);
        } catch (Exception e) {
            // Held only: the User insert is still open, so saving a log row here would be a mixed DML.
            ApexErrorLogger.logException(e);
            return users;
        }
    }

    private static List<User> queueLinks(List<User> users) {
        Map<String, List<User>> eligibleUsersByNameMap = new Map<String, List<User>>();
        for (User candidate : users) {
            String nameKey = buildNameKey(candidate);
            if (isCapacityEligible(candidate) && nameKey != null) {
                List<User> sameNameUsers = eligibleUsersByNameMap.get(nameKey) ?? new List<User>();
                sameNameUsers.add(candidate);
                eligibleUsersByNameMap.put(nameKey, sameNameUsers);
            }
        }
        Map<String, List<Id>> hireIdsByNameMap = groupHireIdsByName(
            ConfirmedNewHireSelector.selectUnlinkedByFullNames(buildFullNames(users))
        );

        // First pass: users whose name matches exactly one hire (and no other user in this load).
        Map<Id, Id> candidateHireIdByUserIdMap = new Map<Id, Id>();
        Map<Id, List<Id>> ambiguousHireIdsByUserIdMap = new Map<Id, List<Id>>();
        for (User candidate : users) {
            String nameKey = buildNameKey(candidate);
            List<Id> matchedHireIds = nameKey == null ? null : hireIdsByNameMap.get(nameKey);
            if (!isCapacityEligible(candidate) || matchedHireIds == null) {
                continue;
            }
            if (matchedHireIds.size() == 1 && eligibleUsersByNameMap.get(nameKey).size() == 1) {
                candidateHireIdByUserIdMap.put(candidate.Id, matchedHireIds[0]);
            } else {
                ambiguousHireIdsByUserIdMap.put(candidate.Id, matchedHireIds);
            }
        }

        // Only a hire that has weekly records to hand over replaces the user's own creation.
        Set<Id> hireIdsWithCapacitySet = new Set<Id>();
        for (Resource_Capacity__c capacity : ResourceCapacitySelector.selectUnlinkedByHireIds(
            new Set<Id>(candidateHireIdByUserIdMap.values())
        ).values()) {
            hireIdsWithCapacitySet.add(capacity.Confirmed_New_Hire__c);
        }

        List<User> usersWithoutHireList = new List<User>();
        Map<Id, Id> hireIdByUserIdMap = new Map<Id, Id>();
        for (User candidate : users) {
            Id candidateHireId = candidateHireIdByUserIdMap.get(candidate.Id);
            if (ambiguousHireIdsByUserIdMap.containsKey(candidate.Id)) {
                continue;
            }
            if (candidateHireId != null && hireIdsWithCapacitySet.contains(candidateHireId)) {
                hireIdByUserIdMap.put(candidate.Id, candidateHireId);
            } else {
                usersWithoutHireList.add(candidate);
            }
        }
        if (!hireIdByUserIdMap.isEmpty() || !ambiguousHireIdsByUserIdMap.isEmpty()) {
            System.enqueueJob(new LinkJob(hireIdByUserIdMap, ambiguousHireIdsByUserIdMap));
        }
        return usersWithoutHireList;
    }

    /**
     * Writes the links. Runs in its own transaction, after the User insert has committed.
     */
    public class LinkJob implements Queueable {
        private final Map<Id, Id> hireIdByUserIdMap;
        private final Map<Id, List<Id>> ambiguousHireIdsByUserIdMap;

        /**
         * @param hireIdByUserIdMap User Id to the one hire to link it to
         * @param ambiguousHireIdsByUserIdMap User Id to the several hires its name matched; logged, not linked
         */
        public LinkJob(Map<Id, Id> hireIdByUserIdMap, Map<Id, List<Id>> ambiguousHireIdsByUserIdMap) {
            this.hireIdByUserIdMap = hireIdByUserIdMap;
            this.ambiguousHireIdsByUserIdMap = ambiguousHireIdsByUserIdMap;
        }

        public void execute(QueueableContext context) {
            for (Id userId : ambiguousHireIdsByUserIdMap.keySet()) {
                ApexErrorLogger.logMessage(
                    ResourceCapacityConfig.getAmbiguousHireMatchMessage(userId, ambiguousHireIdsByUserIdMap.get(userId))
                );
            }
            Savepoint savepoint = Database.setSavepoint();
            try {
                linkHiresToUsers(hireIdByUserIdMap);
            } catch (Exception e) {
                Database.rollback(savepoint);
                ApexErrorLogger.logException(e);
            }
            ApexErrorLogger.saveLogs();
        }
    }

    // All-or-nothing: the hire and its weekly records are linked together or not at all.
    private static void linkHiresToUsers(Map<Id, Id> hireIdByUserIdMap) {
        if (hireIdByUserIdMap.isEmpty()) {
            return;
        }
        Map<Id, Confirmed_New_Hire__c> unlinkedHireByIdMap =
            ConfirmedNewHireSelector.selectUnlinkedByIds(new Set<Id>(hireIdByUserIdMap.values()));
        Map<Id, Id> userIdByHireIdMap = new Map<Id, Id>();
        for (Id userId : hireIdByUserIdMap.keySet()) {
            Id hireId = hireIdByUserIdMap.get(userId);
            if (unlinkedHireByIdMap.containsKey(hireId)) {
                userIdByHireIdMap.put(hireId, userId);
            }
        }

        List<Confirmed_New_Hire__c> hiresToUpdateList = new List<Confirmed_New_Hire__c>();
        for (Id hireId : userIdByHireIdMap.keySet()) {
            hiresToUpdateList.add(new Confirmed_New_Hire__c(Id = hireId, Delivery_Resource__c = userIdByHireIdMap.get(hireId)));
        }
        List<Resource_Capacity__c> capacityToUpdateList = new List<Resource_Capacity__c>();
        for (Resource_Capacity__c capacity : ResourceCapacitySelector.selectUnlinkedByHireIds(userIdByHireIdMap.keySet()).values()) {
            capacityToUpdateList.add(new Resource_Capacity__c(
                Id = capacity.Id,
                Delivery_Resource__c = userIdByHireIdMap.get(capacity.Confirmed_New_Hire__c)
            ));
        }
        // System mode (the default at this API version): linking is part of provisioning the User, so it
        // must not depend on the provisioning user holding field access to the link fields.
        if (!hiresToUpdateList.isEmpty()) {
            update hiresToUpdateList;
        }
        if (!capacityToUpdateList.isEmpty()) {
            update capacityToUpdateList;
        }
    }

    // Same conditions the existing User logic applies before it creates weekly records.
    private static Boolean isCapacityEligible(User candidate) {
        return candidate.Employment_Date__c != null
            && candidate.Capacity_Start_Date__c != null
            && candidate.Termination_Date__c == null;
    }

    private static Set<String> buildFullNames(List<User> users) {
        Set<String> fullNames = new Set<String>();
        for (User candidate : users) {
            String fullName = buildFullName(candidate);
            if (fullName != null) {
                fullNames.add(fullName);
            }
        }
        return fullNames;
    }

    // First and last name joined by one space, the value Confirmed_New_Hire__c.Full_Name__c holds; null when both are blank.
    private static String buildFullName(User candidate) {
        List<String> nameParts = new List<String>();
        for (String namePart : new List<String>{ candidate.FirstName, candidate.LastName }) {
            if (String.isNotBlank(namePart)) {
                nameParts.add(namePart.trim());
            }
        }
        return nameParts.isEmpty() ? null : String.join(nameParts, NAME_SEPARATOR);
    }

    private static String buildNameKey(User candidate) {
        return buildFullName(candidate)?.toLowerCase();
    }

    private static Map<String, List<Id>> groupHireIdsByName(List<Confirmed_New_Hire__c> hires) {
        Map<String, List<Id>> hireIdsByNameMap = new Map<String, List<Id>>();
        for (Confirmed_New_Hire__c hire : hires) {
            String nameKey = hire.Full_Name__c?.trim().toLowerCase();
            if (nameKey != null) {
                List<Id> sameNameHireIds = hireIdsByNameMap.get(nameKey) ?? new List<Id>();
                sameNameHireIds.add(hire.Id);
                hireIdsByNameMap.put(nameKey, sameNameHireIds);
            }
        }
        return hireIdsByNameMap;
    }
}
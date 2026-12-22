/**
 * Single place where Apex errors are recorded. Each failure becomes one
 * LogEntry__c row (under a Log__c parent, which LogEntry__c requires) with the
 * failing class and method, exception message and stack trace (line numbers).
 * The class and method are read from the exception's own stack trace, so they
 * name where the failure happened and need no hardcoded text at the call site.
 *
 * Any class may call logException() where it catches an exception, then rethrow. A condition that
 * is not an exception (for example an ambiguous match) is recorded with logMessage(), which names
 * the calling class and method.
 * Entries are only held in memory until saveLogs(), which the code that finally
 * handles the failure calls after its rollback, so the rows are not rolled back
 * with the failed work. An exception rethrown through several layers is held
 * once, however many of them log it.
 */
public with sharing class ApexErrorLogger {

    private static final Integer STACK_TRACE_MAX_LENGTH = 5000;
    private static final Integer FIRST_NAME_SEGMENT = 1; // segment 0 is the frame type (Class / Trigger)
    private static final Integer THROWING_FRAME = 0;
    private static final Integer CALLER_FRAME = 1; // frame 0 is logMessage() itself

    private static Map<String, LogEntry__c> pendingEntryByKeyMap = new Map<String, LogEntry__c>();

    /**
     * Holds a LogEntry__c for the exception until saveLogs() is called. Logging
     * the same exception again (same type, message and stack trace) is a no-op.
     *
     * @param caughtException The exception to record
     */
    public static void logException(Exception caughtException) {
        holdEntry(caughtException, THROWING_FRAME);
    }

    /**
     * Holds a LogEntry__c for a condition that is not an exception. The class and method recorded
     * are those of the caller. Logging the same message from the same place again is a no-op.
     *
     * @param message The text to record
     */
    public static void logMessage(String message) {
        if (String.isBlank(message)) {
            return;
        }
        try {
            HandledException messageException = new HandledException();
            messageException.setMessage(message);
            throw messageException;
        } catch (HandledException caughtException) {
            holdEntry(caughtException, CALLER_FRAME);
        }
    }

    private static void holdEntry(Exception caughtException, Integer failingFrameIndex) {
        if (caughtException == null) {
            return;
        }
        try {
            String stackTrace = caughtException.getStackTraceString();
            String entryKey = caughtException.getTypeName() + caughtException.getMessage() + stackTrace;
            if (pendingEntryByKeyMap.containsKey(entryKey)) {
                return;
            }
            List<String> nameSegmentList = getFrameSegments(stackTrace, failingFrameIndex);
            pendingEntryByKeyMap.put(entryKey, new LogEntry__c(
                ApexClassName__c = getClassName(nameSegmentList),
                ApexMethodName__c = getMethodName(nameSegmentList),
                Message__c = caughtException.getMessage(),
                StackTrace__c = stackTrace?.abbreviate(STACK_TRACE_MAX_LENGTH)
            ));
        } catch (Exception loggingException) {
            // Intentionally empty: error logging must never fail the transaction it reports on.
            return;
        }
    }

    /**
     * Saves every held entry under one new Log__c parent. Call it after any
     * rollback. A failure while saving is swallowed so it can never mask the
     * original error or block the user's save.
     */
    public static void saveLogs() {
        if (pendingEntryByKeyMap.isEmpty()) {
            return;
        }
        List<LogEntry__c> entryList = pendingEntryByKeyMap.values();
        pendingEntryByKeyMap = new Map<String, LogEntry__c>();
        try {
            Log__c log = new Log__c();
            insert log;
            for (LogEntry__c entry : entryList) {
                entry.Log__c = log.Id;
            }
            insert entryList;
        } catch (Exception loggingException) {
            // Intentionally empty: error logging must never fail the transaction it reports on.
            return;
        }
    }

    // One stack frame, e.g. "Class.Outer.Inner.method: line 12, column 1" -> [Class, Outer, Inner, method].
    private static List<String> getFrameSegments(String stackTrace, Integer frameIndex) {
        if (String.isBlank(stackTrace)) {
            return new List<String>();
        }
        List<String> frameList = stackTrace.split('\n');
        if (frameList.size() <= frameIndex) {
            return new List<String>();
        }
        return frameList[frameIndex].substringBefore(': ').split('\\.');
    }

    private static String getClassName(List<String> nameSegmentList) {
        if (nameSegmentList.size() <= FIRST_NAME_SEGMENT) {
            return null;
        }
        // A trigger frame has no method segment, so every remaining segment belongs to the name.
        Integer lastClassSegment = nameSegmentList.size() > FIRST_NAME_SEGMENT + 1
            ? nameSegmentList.size() - 2
            : FIRST_NAME_SEGMENT;
        List<String> classSegmentList = new List<String>();
        for (Integer segmentIndex = FIRST_NAME_SEGMENT; segmentIndex <= lastClassSegment; segmentIndex++) {
            classSegmentList.add(nameSegmentList[segmentIndex]);
        }
        return String.join(classSegmentList, '.');
    }

    private static String getMethodName(List<String> nameSegmentList) {
        return nameSegmentList.size() > FIRST_NAME_SEGMENT + 1 ? nameSegmentList[nameSegmentList.size() - 1] : null;
    }
}
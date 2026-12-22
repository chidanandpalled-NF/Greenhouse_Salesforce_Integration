public with sharing class UserTriggerHandler {
    
    public INTEGER  weekCount = 13;
    
    public void afterInsert(List<User> afterInsertRecords){
        List<User> activeUsersList = new List<User>();
        List<Resource_Capacity__c> rcRecordsToInsert = new List<Resource_Capacity__c>();
        List<Project_Member_Forecast__c> pmfRecordsToUpdate = new List<Project_Member_Forecast__c>();
        for(User eachUser : afterInsertRecords){
            if(eachUser.isActive == True && eachUser.Include_in_Capacity__c == True){
                activeUsersList.add(eachUser);
            }
        }
        if(!activeUsersList.isEmpty()){
            // A user whose full name matches one Confirmed New Hire reuses that hire's weekly records
            // (linked asynchronously); only the remaining users get new weekly records.
            List<User> usersWithoutHireList = ConfirmedNewHireUserLinkService.linkMatchedUsers(activeUsersList);
            rcRecordsToInsert = createRCRecords(usersWithoutHireList,weekCount,true);
        }

        if(!rcRecordsToInsert.isEmpty()){
            System.enqueueJob(new MixedDMLRecordsInsert(rcRecordsToInsert,pmfRecordsToUpdate));
        }

    }

    public void checkDuplicateAlias(List<User> newList){

        Set<String> newUserAliasSet = new Set<String>();
        Set<String> newUserIdSet = new Set<String>();

        for(User usr : newList){
            newUserAliasSet.add(usr.Alias);
            newUserIdSet.add(usr.Id);
        }

        List<User> existingUserList = [SELECT Id, Alias FROM User WHERE Alias IN :newUserAliasSet AND Id NOT IN :newUserIdSet];

        if(!existingUserList.isEmpty()){
            Set<String> userAliasSet = new Set<String>();
        
            for(User usr : existingUserList){
                userAliasSet.add(usr.Alias);
            }

            for(User usr : newList){
                if(userAliasSet.contains(usr.Alias)){
                    usr.addError('Cannot create user with duplicate Alias.');
                }
            }
        }
    }

    public void afterUpdate(Map<id,User> oldMap, Map<id,User> newMap){
        
        List<Resource_Capacity__c> rcRecordsToInsert = new List<Resource_Capacity__c>();
        List<Resource_Capacity__c> rcRecordsToDelete = new List<Resource_Capacity__c>();
        List<Project_Member_Forecast__c> pmfRecordsToUpdate = new List<Project_Member_Forecast__c>();
        Map<Id,User> newResourcesMap = new Map<Id,User>();
        List<ID> oldResoruceIds     = new List<ID>();
        List<Id> notIncldInCapcityResIds = new List<Id>();
        Map<Id,User> userIdsMap     = new Map<ID,User>();
        Set<Id> TerminatedUsers = new Set<Id>();
        Set<Id> UpdatedWeeklyResourceCapacities = new Set<Id>();
        for(User eachUser : newMap.values()){
            
            User oldMapUser =  oldMap.get(eachUser.Id);
            // New Capacity Start Date cannot be set to null
            if(eachUser.Capacity_Start_Date__c == null && oldMap.get(eachUser.Id).Capacity_Start_Date__c != null ){

                eachUser.Capacity_Start_Date__c.addError('Capacity Start Date cannot be set to null');
            }


            //Scenario 1: Users are updated, when Active AND Include in Capacity = True
            
            if((eachUser.IsActive == TRUE && oldMap.get(eachUser.Id).isActive == FALSE 
                && eachUser.Include_in_Capacity__c == TRUE) || (eachUser.Include_in_Capacity__c == TRUE 
                                                                && oldMapUser.Include_in_Capacity__c == FALSE 
                                                                && eachUser.isActive == TRUE)){
                
                    newResourcesMap.put(eachUser.Id,eachUser);
                    System.debug('newResourcesMap > '+newResourcesMap);
                    if(eachUser.Capacity_Planning_Notes__c == null){

                        eachUser.Capacity_Planning_Notes__c.addError(' \"Capacity Planning Notes\" field should be filled before updating \"Include in Capacity\" to true ');
                    }
            }

            //Scenario 2: Users are updated, when Inactive OR Include in Capacity = False
            if((eachUser.IsActive == FALSE && oldMapUser.isActive == TRUE ) 
                || (eachUser.Include_in_Capacity__c == FALSE && oldMapUser.Include_in_Capacity__c == TRUE)){
                    System.debug('in second scenario ');
                 if((eachUser.Include_in_Capacity__c == FALSE && oldMapUser.Include_in_Capacity__c == TRUE) && eachUser.IsActive == TRUE ){
                    notIncldInCapcityResIds.add(eachUser.Id);
                    System.debug('notIncldInCapcityResIds '+notIncldInCapcityResIds);
                    if(eachUser.Capacity_Planning_Notes__c == null){

                        eachUser.Capacity_Planning_Notes__c.addError(' \"Capacity Planning Notes\" field should be filled before updating \"Include in Capacity\" to False');
                    }

                }
                else{ 
                    oldResoruceIds.add(eachUser.ID);
                    System.debug('oldResoruceIds '+oldResoruceIds);
                }
            }

            //Scenario 3: Users' Role/Skill/Hours, Update the same on RC records
            if(eachUser.IsActive == TRUE && eachUser.Include_in_Capacity__c == TRUE 
                && (eachUser.Project_Hours_Capacity__c != oldMapUser.Project_Hours_Capacity__c 
                    || eachUser.Primary_Role__c != oldMapUser.Primary_Role__c
                    || eachUser.Primary_Skill__c != oldMapUser.Primary_Skill__c)){
                        System.debug('in third scenario ');
                        userIdsMap.put(eachUser.Id,eachUser);
            }

            //when user's capacity start date is updated
            if(eachUser.Capacity_Start_Date__c != null && oldMapUser.Capacity_Start_Date__c != eachUser.Capacity_Start_Date__c){
               UpdatedWeeklyResourceCapacities.add(eachUser.Id);
               System.debug('in four scenario ');
            }

            //when user's termination date is updated
            if(eachUser.Capacity_Start_Date__c != null && oldMapUser.Termination_Date__c != eachUser.Termination_Date__c && eachUser.Termination_Date__c != null){
               TerminatedUsers.add(eachUser.Id);
            }

            if(newMap.get(eachUser.Id).isActive == FALSE  && oldMap.get(eachUser.Id).isActive == TRUE){
                List<Resource_Skill__c> resourceSkillList = [Select id from Resource_Skill__c where Related_Resource__c =: eachUser.Id];
                system.debug('resourceSkillList::'+resourceSkillList);
                if(!resourceSkillList.isEmpty()){
                    ResourceSkillDeletionHandler.deleteResourceSkills(resourceSkillList);
                }
            }

        }

        if(!newResourcesMap.isEmpty()){
            rcRecordsToInsert = createRCRecords(newResourcesMap.values(),weekCount,false);
           // pmfRecordsToUpdate = removeRCOnPMFRecords(newResourcesMap.keySet());
        }

        if(!oldResoruceIds.isEmpty()){
            deleteRCRecords(oldResoruceIds,weekCount);
        }
        if(!notIncldInCapcityResIds.isEmpty()){
            updateRCRecordsCapacityAs0(notIncldInCapcityResIds,weekCount);
        }

        if(!userIdsMap.isEmpty()){
            updateRCRecords(userIdsMap);
        }

        if(!TerminatedUsers.isEmpty()){
            updatedAndDeleteRCRecords(TerminatedUsers);
        }

        if(!UpdatedWeeklyResourceCapacities.isEmpty()){
            UpdateWeeklyResourceCapacities(UpdatedWeeklyResourceCapacities);
        }

        if(!rcRecordsToInsert.isEmpty()){
            System.enqueueJob(new MixedDMLRecordsInsert(rcRecordsToInsert,pmfRecordsToUpdate));
        }
    }

    @future
    public static void UpdateWeeklyResourceCapacities(Set<Id> userIds){

        List<User> resourceList = [Select Id, Capacity_Start_Date__c, Total_Hours_Capacity__c, Project_Hours_Capacity__c from User where Id IN: userIds];
        //get all the user ids and their current capacity start dates
        Map<Id, User> users = new Map<Id, User>(resourceList);
        Map<Id, Date> userCapactiyStartDates = new Map<Id, Date>();
        Map<Id, List<Resource_Capacity__c>> userResourceCapacities = new Map<Id, List<Resource_Capacity__c>>();
        List<Resource_Capacity__c> resourceCapacities;
        List<Resource_Capacity__c> updatedResourceCapacities = new List<Resource_Capacity__c>();
        Datetime capacityStartDt;
        String capacityStartDay;
        Integer capacityHrs = 0;
        //Date userEmploymentStartOfWeekDate = user.Employment_Date__c.toStartOfWeek();
        for(User user: resourceList){
            userCapactiyStartDates.put(user.id, user.Capacity_Start_Date__c);
        }
        //get their weekly resource capacities
        for(Resource_Capacity__c resourceCapacity : [SELECT Id, Delivery_Resource__c, Start_Date__c, Resource_Skill__c, Resource_Role__c,Total_Customer_Capacity__c FROM Resource_Capacity__c WHERE Delivery_Resource__c IN: userCapactiyStartDates.keySet() order by Start_Date__c]){
            if(userResourceCapacities.containsKey(resourceCapacity.Delivery_Resource__c)){
                resourceCapacities = userResourceCapacities.get(resourceCapacity.Delivery_Resource__c);
                resourceCapacities.add(resourceCapacity);
                userResourceCapacities.put(resourceCapacity.Delivery_Resource__c,resourceCapacities);
            }else{
                resourceCapacities = new List<Resource_Capacity__c>();
                resourceCapacities.add(resourceCapacity);
                userResourceCapacities.put(resourceCapacity.Delivery_Resource__c,resourceCapacities);
            }
        }
        //iterate over each user's weekly resource capacities and compare their Start_Date__c with that of the capacity startdate of the user. if the startdate of the WRC record is lower to the user's capacity startdate then the capacityhrs = 0 and if its equal - calculate the value
        for(Id userId : userResourceCapacities.keySet()){


            for(Resource_Capacity__c userResourceCapacity : userResourceCapacities.get(userId)){
                if(userResourceCapacity.Start_Date__c < userCapactiyStartDates.get(userId).toStartOfWeek()){
                    userResourceCapacity.Total_Capacity__c = 0;
                    userResourceCapacity.Total_Customer_Capacity__c = 0;
                    updatedResourceCapacities.add(userResourceCapacity);
                }
                else if(userResourceCapacity.Start_Date__c == userCapactiyStartDates.get(userId).toStartOfWeek()){
                    capacityStartDt = (Datetime) userCapactiyStartDates.get(userId).addDays(1);
                    //capacityStartDt = capacityStartDt.addHours(1);
                    capacityStartDay = capacityStartDt.format('EEEE');
                    switch on capacityStartDay{
                        when 'Monday' { capacityHrs = Integer.valueOf(users.get(userId).Project_Hours_Capacity__c);
                        }
                        when 'Tuesday'{ capacityHrs = Integer.valueOf(0.8*users.get(userId).Project_Hours_Capacity__c);
                        }
                        when 'Wednesday'{ capacityHrs =  Integer.valueOf(0.6*users.get(userId).Project_Hours_Capacity__c);
                        }
                        when 'Thursday'{ capacityHrs = Integer.valueOf( 0.4*users.get(userId).Project_Hours_Capacity__c);
                        }
                        when 'Friday'{ capacityHrs = Integer.valueOf( 0.2*users.get(userId).Project_Hours_Capacity__c);
                        }
                    }
                    userResourceCapacity.Total_Capacity__c = users.get(userId).Total_Hours_Capacity__c;
                    userResourceCapacity.Total_Customer_Capacity__c = capacityHrs;
                    updatedResourceCapacities.add(userResourceCapacity);
                }
                else{
                    userResourceCapacity.Total_Capacity__c = users.get(userId).Total_Hours_Capacity__c;
                    userResourceCapacity.Total_Customer_Capacity__c = users.get(userId).Project_Hours_Capacity__c;
                    updatedResourceCapacities.add(userResourceCapacity);
                }
            }
        }
        update updatedResourceCapacities;
        
    }

    public static List<Resource_Capacity__c> createRCRecords(List<User> resourceList, Integer weekCount, Boolean isNewUser){

        Date capacityStartDate;
        Date terminationDate;
        Datetime capacityStartDt;
        Datetime terminationDt;
        String capacityStartDay;
        String terminationDay;
        Integer weeksCount;

        Integer capacityHrs = 0;
        Resource_Capacity__c capacityRecord;
        List<Resource_Capacity__c> rcRecordsToInsertList = new List<Resource_Capacity__c>();
        Map<Date,Resource_Capacity__c> dateVsexistingRCs = new Map<Date,Resource_Capacity__c>();
        // get existing RCs if exists
        if(!isNewUser){
            List<Resource_Capacity__c> existingRCs = [SELECT Id, Name, Start_Date__c, Delivery_Resource__c FROM Resource_Capacity__c WHERE Delivery_Resource__c IN : (resourceList) ];
            for (Resource_Capacity__c rc :existingRCs ){
                dateVsexistingRCs.put(rc.Start_Date__c,rc);
            }
            
        }
        for(User user : resourceList){
            //in case the termination date is not yet decided, create resource capacity records for 13 weeks.
            if(user.Employment_Date__c != null && user.Capacity_Start_Date__c != null && user.Termination_Date__c == null){
                //create RC records for weeks between the Employment start date and Capacity StartDate 
                //from the employment start week to the week before the capacity startweek
                //calculate the number of week first
                Date userEmploymentStartOfWeekDate = user.Employment_Date__c.toStartOfWeek();
                Date userCapacityStartOfWeekDate = user.Capacity_Start_Date__c.toStartOfWeek();
                Integer weeksBtwn = userEmploymentStartOfWeekDate.daysBetween(userCapacityStartOfWeekDate)/7;
                if(isNewUser){
                    System.debug('new user Capacity date');
                    capacityStartDate = user.Capacity_Start_Date__c; }
                else {
                  
                    capacityStartDate = (Date)System.today(); 
                    System.debug('today Capacity date >>>'+capacityStartDate );}
                capacityStartDt = (Datetime) capacityStartDate.addDays(1);
                //capacityStartDt = capacityStartDt.addHours(1);
                capacityStartDay = capacityStartDt.format('EEEE');
                switch on capacityStartDay{
                    when 'Monday' { capacityHrs = Integer.valueOf(user.Project_Hours_Capacity__c);
                    }
                    when 'Tuesday'{ capacityHrs = Integer.valueOf(0.8*user.Project_Hours_Capacity__c);
                    }
                    when 'Wednesday'{ capacityHrs =  Integer.valueOf(0.6*user.Project_Hours_Capacity__c);
                    }
                    when 'Thursday'{ capacityHrs = Integer.valueOf( 0.4*user.Project_Hours_Capacity__c);
                    }
                    when 'Friday'{capacityHrs = Integer.valueOf( 0.2*user.Project_Hours_Capacity__c);
                    }
                }
                //for weeks between employmentstartdate and capacitystartdate
                if(isNewUser){
                    System.debug('new user extra 2 weeks Rc ceation');
                    for(Integer i = 0; i<weeksBtwn ;i++){
                        capacityRecord  = ResourceCapacityScheduler.createRCRecords(user,userEmploymentStartOfWeekDate,0);
                        rcRecordsToInsertList.add(capacityRecord);  
                        userEmploymentStartOfWeekDate = userEmploymentStartOfWeekDate.addDays(7); 
                    }
                //for first week
                //Added by JV
                System.debug('new user extra 2 +1 week Rc ceation');
               // rcRecordsToInsertList.add(ResourceCapacityScheduler.createRCRecords(user,userCapacityStartOfWeekDate,capacityHrs));
                 rcRecordsToInsertList.add(ResourceCapacityScheduler.createRCRecords(user,userCapacityStartOfWeekDate,Integer.valueOf(user.Project_Hours_Capacity__c)));
                 weekCount = 12;
                }
                else{
                    if( (dateVsexistingRCs != null && !dateVsexistingRCs.isEmpty()) && dateVsexistingRCs.containskey(capacityStartDate.toStartOfWeek())){
                        Resource_Capacity__c rc = dateVsexistingRCs.get(capacityStartDate.toStartOfWeek());
                        rc.Total_Customer_Capacity__c      = capacityHrs;
                        rc.Total_Capacity__c               = user.Total_Hours_Capacity__c;
                        rcRecordsToInsertList.add(rc);
                    }
                    else {
                    System.debug('old user extra 1 week Rc ceation');
                    rcRecordsToInsertList.add(ResourceCapacityScheduler.createRCRecords(user, capacityStartDate.toStartOfWeek(),capacityHrs)); 
                    }
                    if( (dateVsexistingRCs != null && !dateVsexistingRCs.isEmpty()) && dateVsexistingRCs.keySet().size() >12){
                    weekCount = dateVsexistingRCs.keySet().size();}
                    else{
                        weekCount = 12;
                    }

                }
                //assuming the termination date is not yet decided, we create resource capacity records for next 12 weeks
                for(Integer i = 0; i < weekCount; i++){
                    capacityStartDate = capacityStartDate.toStartOfWeek().addDays(7);
                    //capacityRecord  = ResourceCapacityScheduler.createRCRecords(user,capacityStartDate,40);
                    //Added by JV
                    if( (dateVsexistingRCs != null && !dateVsexistingRCs.isEmpty()) && dateVsexistingRCs.containskey(capacityStartDate)){
                        Resource_Capacity__c rc = dateVsexistingRCs.get(capacityStartDate);
                        rc.Total_Customer_Capacity__c      = user.Project_Hours_Capacity__c;
                        rc.Total_Capacity__c               = user.Total_Hours_Capacity__c;
                        rcRecordsToInsertList.add(rc);
                    }
                    else {
                    capacityRecord  = ResourceCapacityScheduler.createRCRecords(user,capacityStartDate,Integer.valueOf(user.Project_Hours_Capacity__c)); 
                    rcRecordsToInsertList.add(capacityRecord); }
                }
            }
        } 
        return rcRecordsToInsertList;
    }

    public static void updateRCRecords(Map<Id,User> userIdsMap){
        List<Resource_Capacity__c> rcRecordsToUpdate = new List<Resource_Capacity__c>();
        for (Resource_Capacity__c reRecord : [SELECT Id, Delivery_Resource__c, Start_Date__c, Resource_Skill__c, 
                                                Resource_Role__c,Total_Customer_Capacity__c
                                                FROM Resource_Capacity__c
                                                WHERE Delivery_Resource__c IN: userIdsMap.keySet()
                                                AND Start_Date__c > THIS_WEEK]) {
            
            User userRecord = userIdsMap.get(reRecord.Delivery_Resource__c);
            reRecord.Resource_Role__c                = userRecord.Primary_Role__c;
            reRecord.Resource_Skill__c               = userRecord.Primary_Skill__c;
            reRecord.Total_Capacity__c               = userRecord.Total_Hours_Capacity__c;
            reRecord.Total_Customer_Capacity__c      = userRecord.Project_Hours_Capacity__c;
            rcRecordsToUpdate.add(reRecord);
        }
        if(!rcRecordsToUpdate.isEmpty()){
            update rcRecordsToUpdate;
        }
    }

    public static List<Project_Member_Forecast__c> removeRCOnPMFRecords(Set<Id> memberIdSet){
        List<Project_Member_Forecast__c> pmfRecordsToUpdate = new List<Project_Member_Forecast__c>();
        //find the Project Member Forecast where Resource Capacity Records are tagged.
        for(Project_Member_Forecast__c pmfRecords : [SELECT id,Resource_Capacity__c FROM Project_Member_Forecast__c 
                                                        WHERE Resource_Capacity__c !=null AND Project_Member__c !=null
                                                        AND Start_Date__c >= THIS_WEEK
                                                        AND Project_Member__r.Member__c IN: memberIdSet]){
            pmfRecords.Resource_Capacity__c = null;
            pmfRecordsToUpdate.add(pmfRecords);
        }

            return pmfRecordsToUpdate;
    } 

    @future
    public static void updatedAndDeleteRCRecords(Set<Id> terminatedUsers){

        Integer capacityHrs = 0;
        Date userTerminationStartOfWeekDate;
        Date terminationDate;
        Datetime terminationDt;
        String terminationDay;
        List<Resource_Capacity__c> updateResourceCapacities = new List<Resource_Capacity__c>();
        List<Resource_Capacity__c> deleteResourceCapacities = new List<Resource_Capacity__c>();
        for(User user : [Select Id, Capacity_Start_Date__c,Termination_Date__c, Total_Hours_Capacity__c, Project_Hours_Capacity__c,  (Select Id, Start_Date__c, Delivery_Resource__c, Total_Customer_Capacity__c from Resource_Capacities__r ORDER BY Start_Date__c) from User where Id IN: terminatedUsers]){
            
            //check if the termination date and capacity start date are in the same week 
            if(user.Capacity_Start_Date__c.toStartOfWeek() == user.Termination_Date__c.toStartOfWeek()){
                capacityHrs = (user.Termination_Date__c.daysBetween(user.Capacity_Start_Date__c)+2)*8;
            }
            else{
                //termination week is a couple of weeks away from capacity start week
                //find what day is the termination date?
                userTerminationStartOfWeekDate = user.Termination_Date__c.toStartOfWeek();
                terminationDate = user.Termination_Date__c;
                terminationDt = (Datetime) terminationDate.addDays(1);
                terminationDay = terminationDt.format('EEEE');
                switch on terminationDay{
                    when 'Monday' { capacityHrs = Integer.valueOf(0.2*user.Project_Hours_Capacity__c);
                    }
                    when 'Tuesday'{ capacityHrs = Integer.valueOf(0.4*user.Project_Hours_Capacity__c);
                    }
                    when 'Wednesday'{ capacityHrs = Integer.valueOf(0.6*user.Project_Hours_Capacity__c);
                    }
                    when 'Thursday'{ capacityHrs = Integer.valueOf(0.8*user.Project_Hours_Capacity__c);
                    }
                    when 'Friday'{ capacityHrs = Integer.valueOf(user.Project_Hours_Capacity__c);
                    }
                }
            }
            for(Resource_Capacity__c resourceCapacity : user.Resource_Capacities__r){
                if(resourceCapacity.Start_Date__c == user.Termination_Date__c.toStartOfWeek()){
                    resourceCapacity.Total_Capacity__c = user.Total_Hours_Capacity__c;
                    resourceCapacity.Total_Customer_Capacity__c = capacityHrs;
                    updateResourceCapacities.add(resourceCapacity);
                }
                else if(resourceCapacity.Start_Date__c > user.Termination_Date__c.toStartOfWeek()){
                    deleteResourceCapacities.add(resourceCapacity);
                }
            }   
        }
        update updateResourceCapacities;
        delete deleteResourceCapacities;
    }

    @future
    public static void deleteRCRecords(List<ID> resourceIdList, Integer weekCount){
        List<Project_Member_Forecast__c> pmfToUpdate = new List<Project_Member_Forecast__c>();
        List<Resource_Capacity__c> allRSRecords =  [SELECT Id, Delivery_Resource__c, Start_Date__c FROM Resource_Capacity__c WHERE     Delivery_Resource__c IN: resourceIdList AND (Start_Date__c > THIS_WEEK)];
        System.debug('deleteRCRecords Step1 >>>');
        if(!allRSRecords.isEmpty()){
            for(Project_Member_Forecast__c pmf : [SELECT Id,Resource_Capacity__c FROM Project_Member_Forecast__c
                                                    WHERE Resource_Capacity__c IN: allRSRecords]){
                                                        
                pmf.Resource_Capacity__c = null;
                pmfToUpdate.add(pmf);
            }
            update pmfToUpdate;
            delete allRSRecords;
        }
    }
    
    @future
    public static void updateRCRecordsCapacityAs0(List<ID> resourceIdList, Integer weekCount){

        List<Project_Member_Forecast__c> pmfToUpdate = new List<Project_Member_Forecast__c>();
        List<Resource_Capacity__c> allRcRecs =  [SELECT Id, Delivery_Resource__c, Start_Date__c FROM Resource_Capacity__c WHERE  Delivery_Resource__c IN: resourceIdList AND (Start_Date__c > =THIS_WEEK)];
        List<Resource_Capacity__c> updatedRcRecs = new List<Resource_Capacity__c>();
        System.debug('updateRCRecordsCapacityAs0 Step1 >>>');
        if(!allRcRecs.isEmpty()){
            // update all Rc capacity to 0;
            for(Resource_Capacity__c resCap : allRcRecs ){
                resCap.Total_Capacity__c = 0;
                resCap.Total_Customer_Capacity__c = 0;
                updatedRcRecs.add(resCap);
                System.debug('updateRCRecordsCapacityAs0 Step2 >>>');
                
            }
            for(Project_Member_Forecast__c pmf : [SELECT Id,Resource_Capacity__c FROM Project_Member_Forecast__c
                                                    WHERE Resource_Capacity__c IN: allRcRecs]){
               pmf.Forecast_Hours__c =0;                                         
               pmfToUpdate.add(pmf);
               System.debug(' updateRCRecordsCapacityAs0Step3 >>>');
            }
            update updatedRcRecs;
            update pmfToUpdate;
            
        }
    }   

    //Used to avoid MIXED DML operation error
    public class MixedDMLRecordsInsert implements Queueable{
        List<Resource_Capacity__c> recordsToInsert;
        List<Project_Member_Forecast__c> pmfRecordsToUpdate = new List<Project_Member_Forecast__c>();
        MixedDMLRecordsInsert(List<Resource_Capacity__c> recordsToInsert,List<Project_Member_Forecast__c> pmfRecordsToUpdate){
            this.recordsToInsert = recordsToInsert;
            this.pmfRecordsToUpdate = pmfRecordsToUpdate;
        }

        public void execute(QueueableContext ctx){
            Database.upsert(recordsToInsert,false);
            if(pmfRecordsToUpdate!= null){
                update pmfRecordsToUpdate;
            }
        }
    }
}
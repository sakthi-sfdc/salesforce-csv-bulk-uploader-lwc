public with sharing class CSVDataUploadController {

    @AuraEnabled(cacheable=true)
    public static List<String> getObjectList() {
        Map<String, Schema.SObjectType> globalDescribe = Schema.getGlobalDescribe();
        List<String> objectNames = new List<String>();

        for (String sObjectName : globalDescribe.keySet()) {
            Schema.DescribeSObjectResult describe = globalDescribe.get(sObjectName).getDescribe();
            if (!shouldSkipObject(sObjectName, describe)) {
                objectNames.add(sObjectName);
            }
        }

        objectNames.sort();
        return objectNames;
    }

    private static Boolean shouldSkipObject(String objName, Schema.DescribeSObjectResult describeResult) {
        return
            objName.toLowerCase().contains('history') ||
            objName.toLowerCase().contains('tag') ||
            objName.toLowerCase().contains('changeevent') ||
            objName.toLowerCase().contains('share') ||
            objName.toLowerCase().contains('feed') ||
            describeResult.isCustomSetting() ||
            describeResult.isDeprecatedAndHidden() ||
            !describeResult.isQueryable() ||
            describeResult.getRecordTypeInfos().isEmpty() ||
            skipObjects().containsKey(objName);
    }

    private static Map<String, Boolean> skipObjects() {
        return new Map<String, Boolean>{
            'Attachment' => true,
            'Note' => true,
            'User' => true,
            'ContentDocumentLink' => true,
            'ContentVersion' => true,
            'FeedItem' => true,
            'EventRelationChangeEvent' => true,
            'ProcessInstance' => true,
            'ProcessInstanceHistory' => true,
            'TaskChangeEvent' => true,
            'EmailMessageChangeEvent' => true,
            'AuthFormRequestRecord' => true,
            'AuthorizationForm' => true,
            'Integration__c' => true,
            'Integration_Transaction__c' => true,
            'Filter__c' => true
        };
    }

    @AuraEnabled
    public static Map<String, Integer> parseCSVAndCreateRecords(Id contentDocumentId, String objectApiName) {
        ContentVersion cv = [
            SELECT VersionData FROM ContentVersion WHERE ContentDocumentId = :contentDocumentId 
            ORDER BY CreatedDate DESC LIMIT 1
        ];

        String csvContent = cv.VersionData.toString();
        List<String> lines = csvContent.split('\n');
        if (lines.isEmpty()) throw new AuraHandledException('CSV file is empty.');

        List<String> rawHeaders = lines[0].replace('\r','').replace('"','').split(',');
        List<String> fieldApiNames = new List<String>();
        for (String header : rawHeaders) {
            fieldApiNames.add(header.trim());
        }

        Schema.SObjectType sObjType = Schema.getGlobalDescribe().get(objectApiName);
        if (sObjType == null) throw new AuraHandledException('Invalid object: ' + objectApiName);

        Map<String, Schema.SObjectField> fieldMap = sObjType.getDescribe().fields.getMap();
        List<String> validFields = new List<String>();
        for (String field : fieldApiNames) {
            if (fieldMap.containsKey(field) && fieldMap.get(field).getDescribe().isCreateable()) {
                validFields.add(field);
            }
        }
        if (validFields.isEmpty()) throw new AuraHandledException('None of the CSV fields are valid/creatable for ' + objectApiName);

        List<SObject> recordsToInsert = new List<SObject>();
        for (Integer i = 1; i < lines.size(); i++) {
            List<String> values = lines[i].replace('\r','').replace('"','').split(',');
            if (values.size() != fieldApiNames.size()) continue;

            SObject record = sObjType.newSObject();
            for (Integer j = 0; j < fieldApiNames.size(); j++) {
                String field = fieldApiNames[j];
                if (validFields.contains(field)) {
                    Schema.DescribeFieldResult fieldDescribe = fieldMap.get(field).getDescribe();
                    String value = values[j].trim();

                    if (String.isNotBlank(value)) {
                        try {
                            switch on fieldDescribe.getType() {
                                when Double, Currency, Percent {
                                    record.put(field, Decimal.valueOf(value));
                                }
                                when Integer {
                                    record.put(field, Integer.valueOf(value));
                                }
                                when Boolean {
                                    record.put(field, Boolean.valueOf(value));
                                }
                                when Date {
                                    record.put(field, Date.valueOf(value));
                                }
                                when DateTime {
                                    record.put(field, Datetime.valueOf(value));
                                }
                                when else {
                                    record.put(field, value);
                                }
                            }
                        } catch (Exception e) {
                            System.debug('Skipping invalid value "' + value + '" for field ' + field + ': ' + e.getMessage());
                        }
                    }
                }
            }
            recordsToInsert.add(record);
        }

        Integer successCount = 0;
        Integer failCount = 0;

        if (!recordsToInsert.isEmpty()) {
            Database.SaveResult[] results = Database.insert(recordsToInsert, false);
            for (Database.SaveResult result : results) {
                if (result.isSuccess()) {
                    successCount++;
                } else {
                    failCount++;
                }
            }
        }
        Map<String, Integer> resultMap = new Map<String, Integer>{
            'totalRecords' => recordsToInsert.size(),
            'successCount' => successCount,
            'failCount' => failCount
        };
        return resultMap;
    }
}

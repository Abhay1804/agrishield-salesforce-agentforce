public with sharing class DailyWeatherBatch
    implements Database.Batchable<SObject>, Database.AllowsCallouts, Schedulable {

    public Database.QueryLocator start(Database.BatchableContext bc) {
        return Database.getQueryLocator([
            SELECT Id, Name, Latitude__c, Longitude__c
            FROM Land_Parcel__c
            WHERE Latitude__c != null
            AND Longitude__c != null
            AND Id IN (
                SELECT Land_Parcel__c
                FROM Insurance_Policy__c
                WHERE Status__c = 'Active'
            )
        ]);
    }

    public void execute(Database.BatchableContext bc, List<Land_Parcel__c> scope) {
        Map<String, OpenMeteoService.WeatherData> weatherCache = new Map<String, OpenMeteoService.WeatherData>();
        List<Weather_Log__c> logsToInsert = new List<Weather_Log__c>();
        List<Integration_Log__c> apiLogs = new List<Integration_Log__c>();

        for (Land_Parcel__c parcel : scope) {
            String coordKey = parcel.Latitude__c.setScale(2) + ',' + parcel.Longitude__c.setScale(2);

            if (!weatherCache.containsKey(coordKey)) {
                OpenMeteoService.WeatherData data = OpenMeteoService.fetchDailyWeather(
                    parcel.Latitude__c,
                    parcel.Longitude__c
                );
                weatherCache.put(coordKey, data);

                apiLogs.add(new Integration_Log__c(
                    Endpoint__c      = data.endpoint.left(255),
                    Status_Code__c   = data.statusCode,
                    Status__c        = data.isSuccess ? 'Success' : 'Failed',
                    Retry_Count__c   = 0,
                    Response_Body__c = data.isSuccess
                        ? ('MaxTemp: ' + data.maxTemp + 'C, Rain: ' + data.rainfallMm + 'mm, Wind: ' + data.windSpeed + 'km/h')
                        : (data.errorMessage != null ? data.errorMessage.left(5000) : 'Unknown error')
                ));
            }

            OpenMeteoService.WeatherData weather = weatherCache.get(coordKey);
            if (weather != null && weather.isSuccess) {
                logsToInsert.add(new Weather_Log__c(
                    Land_Parcel__c     = parcel.Id,
                    Log_Date__c        = weather.logDate,
                    Max_Temperature__c = weather.maxTemp,
                    Rainfall_mm__c     = weather.rainfallMm,
                    Wind_Speed__c      = weather.windSpeed
                ));
            }
        }

        // Inserting Weather_Log__c automatically fires our Phase 2 Auto-Payout Trigger!
        if (!logsToInsert.isEmpty()) {
            insert logsToInsert;
        }
        if (!apiLogs.isEmpty()) {
            insert apiLogs;
        }
    }

    public void finish(Database.BatchableContext bc) {
        System.debug('DailyWeatherBatch completed successfully.');
    }

    // Allows scheduling nightly via Apex Scheduler (batch size 50 to respect callout limits)
    public void execute(SchedulableContext sc) {
        Database.executeBatch(new DailyWeatherBatch(), 50);
    }
}
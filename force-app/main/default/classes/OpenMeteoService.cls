public with sharing class OpenMeteoService {

    // Wrapper class to pass clean weather data to Batch Apex, LWC, and Agentforce
    public class WeatherData {
        @AuraEnabled public Date logDate;
        @AuraEnabled public Decimal maxTemp;
        @AuraEnabled public Decimal rainfallMm;
        @AuraEnabled public Decimal windSpeed;
        @AuraEnabled public Boolean isSuccess;
        @AuraEnabled public Integer statusCode;
        @AuraEnabled public String errorMessage;
        @AuraEnabled public String endpoint;
    }

    public static WeatherData fetchDailyWeather(Decimal latitude, Decimal longitude) {
        WeatherData result = new WeatherData();
        result.isSuccess = false;

        String path = '/v1/forecast?latitude=' + latitude +
                      '&longitude=' + longitude +
                      '&daily=temperature_2m_max,precipitation_sum,windspeed_10m_max' +
                      '&timezone=auto&forecast_days=1';

        result.endpoint = 'callout:OpenMeteo_Weather_API' + path;

        HttpRequest req = new HttpRequest();
        req.setEndpoint(result.endpoint);
        req.setMethod('GET');
        req.setTimeout(20000);

        try {
            Http http = new Http();
            HttpResponse res = http.send(req);
            result.statusCode = res.getStatusCode();

            if (res.getStatusCode() == 200) {
                Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
                Map<String, Object> daily = (Map<String, Object>) body.get('daily');

                List<Object> dates  = (List<Object>) daily.get('time');
                List<Object> temps  = (List<Object>) daily.get('temperature_2m_max');
                List<Object> rains  = (List<Object>) daily.get('precipitation_sum');
                List<Object> winds  = (List<Object>) daily.get('windspeed_10m_max');

                result.logDate    = Date.valueOf((String) dates[0]);
                result.maxTemp    = temps[0] != null ? Decimal.valueOf(String.valueOf(temps[0])) : 0;
                result.rainfallMm = rains[0] != null ? Decimal.valueOf(String.valueOf(rains[0])) : 0;
                result.windSpeed  = winds[0] != null ? Decimal.valueOf(String.valueOf(winds[0])) : 0;
                result.isSuccess  = true;
            } else {
                result.errorMessage = 'HTTP ' + res.getStatusCode() + ': ' + res.getBody();
            }
        } catch (Exception ex) {
            result.statusCode = 500;
            result.errorMessage = ex.getMessage();
        }

        return result;
    }
}
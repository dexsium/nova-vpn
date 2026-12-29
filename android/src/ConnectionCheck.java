package io.github.dexsium.novavpn;

import org.json.*;

/** The engine's classified results only: never copy raw exception messages. */
final class ConnectionCheck {
    static String stage(String value){
        switch(value){
            case "ok":return "Контрольный HTTPS-ответ получен";
            case "selection":return "Проверка выбранного выхода";
            case "tcp":case "node.tcp":return "TCP до сервера";
            case "tls":case "node.tls":return "TLS";
            case "reality":case "node.reality":return "REALITY";
            case "transport":case "node.transport":return "Транспорт сервера";
            case "site.certificate":return "Сертификат контрольного сайта";
            case "dispatch":return "Передача запроса в Xray";
            case "response":return "Ожидание HTTPS-ответа";
            case "http":return "HTTP-ответ";
            case "timeout":return "Истёк срок проверки";
            default:return "Проверка соединения";
        }
    }
    static String code(String v){return v.matches("ok|DNS|timeout|cancelled|POSIX [0-9]{1,6}|TLS [0-9]{1,6}|x509|hostname|untrusted|UnexpectedEOF|EOF|unknown|pending")?v:"";}
    static String summary(JSONObject report){
        String s=stage(report.optString("Stage")),code=code(report.optString("Code"));
        if(!code.isEmpty())s+=" · "+code;
        int status=report.optInt("Status");if(status>=100&&status<=599)s+=" · HTTP "+status;
        JSONArray steps=report.optJSONArray("Steps");
        for(int i=0;steps!=null&&i<steps.length()&&i<12;i++){
            JSONObject row=steps.optJSONObject(i);if(row==null)continue;String kind=row.optString("Stage"),outcome=code(row.optString("Code"));
            if(!kind.matches("tcp|tls|reality|transport")||outcome.isEmpty())continue;
            s+="; "+stage(kind)+" · "+outcome;
        }
        return s;
    }
}

// SPDX-License-Identifier: MIT
package app.wxen.vey;

/** JVM-only checks. No WebView, account, device or network. */
public final class ReportRoutesTest {
    private static void check(boolean ok) {
        if (!ok) throw new AssertionError("Report routing expectation failed");
    }

    public static void main(String[] args) {
        String start = ReportRoutes.START;
        String submit = start.replace("viewform","formResponse");
        check(start.matches("https://docs\\.google\\.com/forms/d/e/[A-Za-z0-9_-]{20,}/viewform\\?embedded=true"));
        check(ReportRoutes.page(start) && ReportRoutes.allow("GET",start,true));
        check(!ReportRoutes.allow("GET",start,false) && !ReportRoutes.allow("POST",start,true));
        check(ReportRoutes.page(submit) && ReportRoutes.allow("POST",submit,true));
        check(!ReportRoutes.allow("GET",submit,true) && !ReportRoutes.allow("POST",submit,false));
        for (String url : new String[]{"https://www.gstatic.com/_/freebird/_/js/k=freebird.v.en",
                "https://www.gstatic.com/_/freebird/_/ss/k=freebird.v", "https://fonts.gstatic.com/s/roboto/file.woff2",
                "https://fonts.googleapis.com/icon?family=Material+Icons+Extended",
                "https://fonts.googleapis.com/css?family=Google+Sans_old:400,500",
                "https://fonts.googleapis.com/css?family=Product+Sans&subset=latin",
                "https://www.gstatic.com/images/branding/googlelogo/svg/googlelogo_dark_clr_74x24px.svg"}) {
            check(ReportRoutes.allow("GET",url,false));
            check(!ReportRoutes.allow("GET",url,true) && !ReportRoutes.allow("POST",url,false));
        }
        for (String url : new String[]{start+"&entry.1=private",submit+"&email=private",
                submit.replace("?embedded=true",""),start.replace("?embedded=true",""),
                start.replace("docs.google.com","docs.google.com.invalid"),
                start.replace("https:","http:"),start.replace("/d/e/","/d/e/other/"),
                "https://accounts.google.com/ServiceLogin","https://docs.google.com/forms/u/0/",
                "https://www.google-analytics.com/collect","https://www.gstatic.com.invalid/_/freebird/_/js/k=freebird",
                "https://appassets.androidplatform.net/index.html","file:///android_asset/index.html",
                "content://example.invalid/test","intent://example.invalid","about:blank","data:text/html,test"}) {
            check(!ReportRoutes.page(url));
            for (boolean main : new boolean[]{false,true})
                for (String method : new String[]{"GET","POST"})check(!ReportRoutes.allow(method,url,main));
        }
        System.out.println("Report routes passed.");
    }
}

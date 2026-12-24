// SPDX-License-Identifier: MIT
package app.wxen.vey;

/** The bundled renderer cannot choose the form, supply query fields or open other sites. */
final class ReportRoutes {
    private ReportRoutes() {}

    private static final String FORM = "https://docs.google.com/forms/d/e/1FAIpQLSf_0Y1mXw5MCorJmcOdQLr474SFKvi3nHhuIchMN5bE6HvifQ/";
    static final String START = FORM + "viewform?embedded=true";
    private static final String SUBMIT = FORM + "formResponse?embedded=true";

    static boolean page(String url) {
        return START.equals(url) || SUBMIT.equals(url);
    }

    static boolean allow(String method, String url, boolean mainFrame) {
        if (mainFrame) {
            return ("GET".equals(method) && START.equals(url)) || ("POST".equals(method) && SUBMIT.equals(url));
        }
        // No sign-in, analytics beacons, other forms, uploads or third-party frames.
        return "GET".equals(method) && (url.startsWith("https://www.gstatic.com/_/freebird/_/js/k=freebird.")
                || url.startsWith("https://www.gstatic.com/_/freebird/_/ss/k=freebird.")
                || url.equals("https://www.gstatic.com/images/branding/googlelogo/svg/googlelogo_dark_clr_74x24px.svg")
                || url.equals("https://fonts.googleapis.com/icon?family=Material+Icons+Extended")
                || url.startsWith("https://fonts.googleapis.com/css?family=Google+Sans")
                || url.startsWith("https://fonts.googleapis.com/css?family=Product+Sans")
                || url.startsWith("https://fonts.gstatic.com/s/"));
    }
}

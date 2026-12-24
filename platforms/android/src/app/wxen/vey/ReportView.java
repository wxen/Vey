// SPDX-License-Identifier: MIT
package app.wxen.vey;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Color;
import android.net.Uri;
import android.os.Build;
import android.os.Message;
import android.view.Gravity;
import android.view.View;
import android.webkit.CookieManager;
import android.webkit.PermissionRequest;
import android.webkit.RenderProcessGoneDetail;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceError;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.io.ByteArrayInputStream;
import java.util.Collections;

/** One disposable, unprivileged browser for a user-requested anonymous report. */
final class ReportView extends LinearLayout {
    private final WebView form;

    ReportView(Context context, String locale, Runnable close, Runnable failed) {
        super(context);
        setOrientation(VERTICAL);
        setBackgroundColor(Color.WHITE);
        LinearLayout bar = new LinearLayout(context);
        bar.setGravity(Gravity.CENTER_VERTICAL);
        TextView title = new TextView(context);
        title.setText("Google Forms · docs.google.com");
        title.setTextColor(Color.rgb(32,33,36));
        title.setPadding(Math.round(16*getResources().getDisplayMetrics().density),0,0,0);
        bar.addView(title,new LayoutParams(0,LayoutParams.WRAP_CONTENT,1));
        Button done = new Button(context);
        done.setText("zh".equals(locale) ? "关闭" : "ja".equals(locale) ? "閉じる" : "Close");
        done.setOnClickListener(v -> close.run());
        bar.addView(done);
        addView(bar,new LayoutParams(LayoutParams.MATCH_PARENT,LayoutParams.WRAP_CONTENT));

        // Never give this view a message port, JS interface, app URL or chat/document context.
        form = new WebView(context);
        form.setSaveEnabled(false);
        form.setImportantForAutofill(View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS);
        if (Build.VERSION.SDK_INT >= 29)
            form.setImportantForContentCapture(View.IMPORTANT_FOR_CONTENT_CAPTURE_NO_EXCLUDE_DESCENDANTS);
        CookieManager.getInstance().setAcceptThirdPartyCookies(form,false);
        WebSettings settings = form.getSettings();
        // Omit the device model and build listed in the standard Android user agent.
        settings.setUserAgentString(settings.getUserAgentString().replaceFirst("\\([^)]*\\)", "(Linux; Android; wv)"));
        settings.setAllowFileAccess(false);
        settings.setAllowContentAccess(false);
        settings.setAllowFileAccessFromFileURLs(false);
        settings.setAllowUniversalAccessFromFileURLs(false);
        settings.setDomStorageEnabled(false);
        settings.setGeolocationEnabled(false);
        settings.setSaveFormData(false);
        settings.setCacheMode(WebSettings.LOAD_NO_CACHE);
        settings.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
        settings.setJavaScriptCanOpenWindowsAutomatically(false);
        settings.setSupportMultipleWindows(true); // WebChromeClient refuses popup requests.
        settings.setJavaScriptEnabled(true); // Google Forms controls require scripts.
        form.setDownloadListener((url,agent,disposition,type,size) -> {});
        form.setWebChromeClient(new WebChromeClient() {
            @Override public boolean onCreateWindow(WebView view, boolean dialog, boolean gesture, Message result) {
                return false;
            }
            @Override public void onPermissionRequest(PermissionRequest request) {request.deny();}
            @Override public boolean onShowFileChooser(WebView view, ValueCallback<Uri[]> files,
                                                       FileChooserParams params) {
                files.onReceiveValue(null);
                return true;
            }
        });
        form.setWebViewClient(new WebViewClient() {
            @Override public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest req) {
                boolean allowed = req.isForMainFrame() &&
                        ReportRoutes.allow(req.getMethod(),req.getUrl().toString(),true);
                if (!allowed && req.isForMainFrame() && req.isRedirect()) failed.run();
                return !allowed;
            }
            @Override public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest req) {
                // WebView skips shouldOverrideUrlLoading for POST requests.
                if (ReportRoutes.allow(req.getMethod(),req.getUrl().toString(),req.isForMainFrame())) return null;
                return new WebResourceResponse("text/plain","UTF-8",403,"Forbidden",
                        Collections.emptyMap(),new ByteArrayInputStream(new byte[0]));
            }
            @Override public void onPageStarted(WebView view, String url, Bitmap icon) {
                if (!ReportRoutes.page(url)) {view.stopLoading(); failed.run();}
            }
            @Override public void onReceivedError(WebView view, WebResourceRequest req, WebResourceError error) {
                if (req.isForMainFrame()) failed.run();
            }
            @Override public void onReceivedHttpError(WebView view, WebResourceRequest req, WebResourceResponse response) {
                if (req.isForMainFrame()) failed.run();
            }
            @Override public boolean onRenderProcessGone(WebView view, RenderProcessGoneDetail detail) {
                failed.run();
                return true;
            }
        });
        addView(form,new LayoutParams(LayoutParams.MATCH_PARENT,0,1));
    }

    void open() {form.loadUrl(ReportRoutes.START);}
    void dispose() {
        removeView(form);
        form.destroy();
    }
}

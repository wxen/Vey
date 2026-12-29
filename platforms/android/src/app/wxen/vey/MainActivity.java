// SPDX-License-Identifier: MIT
package app.wxen.vey;

import android.Manifest;
import android.app.Activity;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.content.res.Configuration;
import android.graphics.Color;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.speech.SpeechRecognizer;
import android.view.Gravity;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.webkit.CookieManager;
import android.webkit.RenderProcessGoneDetail;
import android.webkit.WebMessage;
import android.webkit.WebMessagePort;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.Collections;
import java.util.HashMap;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import org.json.JSONObject;

/** Only a bundled, fixed-origin document receives a platform message port. */
public final class MainActivity extends Activity {
    private static final String ORIGIN = "https://appassets.androidplatform.net";
    private static final String START = ORIGIN + "/index.html";
    private static final int PICK = 10, SAVE = 11, RECORD = 12, IMAGE = 13;
    private static final int TRANSFER_PICK = 14, TRANSFER_SAVE = 15;
    private static final int MAX_ATTACHMENT = 256 * 1024;
    private static final Map<String,String> ASSETS;
    static {
        Map<String,String> allow = new HashMap<>();
        allow.put("/index.html","text/html");
        allow.put("/app.css","text/css");
        allow.put("/app.js","text/javascript");
        allow.put("/transfer.js","text/javascript");
        allow.put("/transfer-ui.js","text/javascript");
        allow.put("/words.js","text/javascript");
        allow.put("/mark.png","image/png");
        allow.put("/fold.png","image/png");
        allow.put("/bloom.png","image/png");
        ASSETS = Collections.unmodifiableMap(allow);
    }

    private final Handler main = new Handler(Looper.getMainLooper());
    private final ExecutorService files = Executors.newSingleThreadExecutor();
    private FrameLayout root;
    private WebView web;
    private ReportView report;
    private String reportId;
    private WebMessagePort port;
    private Bridge bridge;
    private Launcher launcher;
    private String sharedText;
    private String fileId, export;
    private int fileRequest;
    private String microphonePermission;
    private DeviceDictation speech;
    private Recordings recordings;
    private OfflineReader reader;
    private boolean resumed;
    private boolean ready;
    private final RendererRecovery renderer = new RendererRecovery();
    private String uiLanguage = Locale.getDefault().getLanguage();
    private boolean dark;
    private static final String SHARE_HANDLED = "vey.launchShareHandled";

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        root = new FrameLayout(this);
        setContentView(root);
        web = new WebView(this);
        root.addView(web, new FrameLayout.LayoutParams(-1,-1));
        launcher = new Launcher(this);
        recordings = new Recordings(getApplicationContext(),main,this::result,this::recordingEvent,
                ()->event("recordings.changed",""));
        bridge = new Bridge(getApplicationContext(), this::deliver, main, this::deliverNow);
        reader = new OfflineReader(getApplicationContext(),main,
                (id,error) -> result(id,error == null ? Boolean.TRUE : null,error));
        restoreBars((getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK)
                == Configuration.UI_MODE_NIGHT_YES);
        if (Build.VERSION.SDK_INT >= 30) {
            getWindow().setDecorFitsSystemWindows(false);
            root.setOnApplyWindowInsetsListener((v,i) -> {
                android.graphics.Insets in = i.getInsets(WindowInsets.Type.systemBars()
                        | WindowInsets.Type.ime() | WindowInsets.Type.displayCutout());
                v.setPadding(in.left,in.top,in.right,in.bottom);
                return WindowInsets.CONSUMED;
            });
        }
        if (Build.VERSION.SDK_INT >= 33) {
            getOnBackInvokedDispatcher().registerOnBackInvokedCallback(
                android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT, this::back);
        }
        WebSettings settings = web.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setAllowFileAccess(false);
        settings.setAllowContentAccess(false);
        settings.setDomStorageEnabled(false);
        settings.setGeolocationEnabled(false);
        settings.setBlockNetworkLoads(true);
        settings.setSaveFormData(false);
        settings.setJavaScriptCanOpenWindowsAutomatically(false);
        settings.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
        settings.setCacheMode(WebSettings.LOAD_NO_CACHE);
        // The local renderer and the optional report form both run without browser cookies.
        CookieManager.getInstance().setAcceptCookie(false);
        CookieManager.getInstance().setAcceptThirdPartyCookies(web,false);
        web.setImportantForAutofill(View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS);
        web.setWebViewClient(new WebViewClient() {
            @Override public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                return true;
            }
            @Override public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest req) {
                String url = req.getUrl().toString();
                String path = req.getUrl().getPath();
                String mime = ASSETS.get(path);
                if ("GET".equals(req.getMethod()) && mime != null && url.equals(ORIGIN+path)) {
                    try {
                        Map<String,String> headers = new HashMap<>();
                        headers.put("Cache-Control","no-store");
                        headers.put("X-Content-Type-Options","nosniff");
                        return new WebResourceResponse(mime,"UTF-8",200,"OK",headers,
                                getAssets().open(path.substring(1)));
                    } catch (Exception ignored) {}
                }
                return new WebResourceResponse("text/plain","UTF-8",403,"Forbidden",
                        Collections.emptyMap(),new ByteArrayInputStream(new byte[0]));
            }
            @Override public boolean onRenderProcessGone(WebView view, RenderProcessGoneDetail detail) {
                // The report form owns its own renderer callback. It may still be
                // active, or its callback may arrive before or after this one.
                renderer.lost(view == web, isFinishing() || isDestroyed(),
                        MainActivity.this::releaseMainView, MainActivity.this::showRecovery);
                return true;
            }
            @Override public void onPageFinished(WebView view, String url) {
                if (!renderer.attached() || view != web || !START.equals(url)
                        || !START.equals(view.getUrl()) || port != null) return;
                WebMessagePort[] pair = view.createWebMessageChannel();
                port = pair[0];
                port.setWebMessageCallback(new WebMessagePort.WebMessageCallback() {
                    @Override public void onMessage(WebMessagePort source, WebMessage message) {
                        if (renderer.attached() && source == port && START.equals(web.getUrl()))
                            receive(message.getData());
                    }
                });
                web.postWebMessage(new WebMessage("vey",new WebMessagePort[]{pair[1]}),Uri.parse(ORIGIN));
            }
        });
        // Recreating an activity must not append the original share a second
        // time. Persist only a consumed flag, never a private or unsent draft.
        if (state == null || !state.getBoolean(SHARE_HANDLED)) acceptShare(getIntent());
        web.loadUrl(START);
    }

    @Override protected void onSaveInstanceState(Bundle state) {
        super.onSaveInstanceState(state);
        state.putBoolean(SHARE_HANDLED,true);
    }

    private void restoreBars(boolean dark) {
        this.dark = dark;
        int color = dark ? Color.rgb(20,20,20) : Color.rgb(252,252,252);
        root.setBackgroundColor(color);
        web.setBackgroundColor(color);
        if (Build.VERSION.SDK_INT >= 30) {
            int bars = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS |
                    WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
            WindowInsetsController wc = getWindow().getInsetsController();
            if (wc != null) wc.setSystemBarsAppearance(dark ? 0 : bars,bars);
        } else {
            getWindow().setStatusBarColor(color);
            getWindow().setNavigationBarColor(color);
            getWindow().getDecorView().setSystemUiVisibility(dark ? 0 :
                    View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR | View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR);
        }
    }

    @Override protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        if (!renderer.attached()) return;
        acceptShare(intent);
        dispatchShare();
    }

    private void acceptShare(Intent intent) {
        String action = intent.getAction();
        if (!"text/plain".equals(intent.getType())) return;
        if (!Intent.ACTION_PROCESS_TEXT.equals(action) && !Intent.ACTION_SEND.equals(action)) return;
        CharSequence text = intent.getCharSequenceExtra(Intent.ACTION_PROCESS_TEXT.equals(action)
                ? Intent.EXTRA_PROCESS_TEXT : Intent.EXTRA_TEXT);
        if (text != null && text.length() > 0 && text.length() <= MAX_ATTACHMENT) sharedText = text.toString();
    }

    private void dispatchShare() {
        if (ready && sharedText != null) {
            event("share",sharedText);
            sharedText = null;
        }
    }

    private void deliver(String value) {
        if (!renderer.attached()) return;
        main.post(() -> deliverNow(value));
    }

    private void deliverNow(String value) {
        if (renderer.attached() && port != null && !isDestroyed() && START.equals(web.getUrl())) {
            try {port.postMessage(new WebMessage(value));} catch (IllegalStateException ignored) {}
        }
    }

    private void result(String id, Object value, String error) {
        if (id == null) return;
        try {
            JSONObject reply = new JSONObject().put("id",id).put("ok",error == null);
            if (error != null) reply.put("error",error);
            else reply.put("value",value);
            deliver(reply.toString());
        } catch (Exception ignored) {}
    }

    private void event(String name, String value) {
        try {deliver(new JSONObject().put("event",name).put("value",value).toString());}
        catch (Exception ignored) {}
    }

    private void receive(String raw) {
        if (raw == null || raw.length() > 12*1024*1024) return;
        String id = null;
        try {
            JSONObject request = new JSONObject(raw);
            id = request.getString("id");
            if (!id.matches("[a-zA-Z0-9_-]{1,64}")) return;
            switch (request.getString("op")) {
                case "ready":
                    ready = true;
                    result(id,new JSONObject().put("platform","android").put("locale",Locale.getDefault().toLanguageTag())
                            .put("launcher",launcher.current())
                            .put("dictation",dictationAvailable()).put("speech",true).put("recordings",true)
                            .put("archiveDictation",recordings.archiveDictation()?1:0),null);
                    dispatchShare();
                    return;
                case "launcher":
                    boolean ok = launcher.choose(request.getString("name"));
                    result(id,ok,ok ? null : "launcher_unavailable");
                    return;
                case "web.withdrawFinish":
                    bridge.withdrawFinish(id);
                    return;
                case "cancel":
                    bridge.stop(request.getString("target"));
                    result(id,true,null);
                    return;
                case "answer":
                    bridge.decide(request.getString("target"),request.getString("challenge"),request.getBoolean("allow"));
                    result(id,true,null);
                    return;
                case "bars":
                    uiLanguage = request.optString("language",uiLanguage);
                    restoreBars(request.optBoolean("dark"));
                    result(id,true,null);
                    return;
                case "background":
                    moveTaskToBack(true);
                    result(id,true,null);
                    return;
                case "privacyPolicy":
                    readPrivacyPolicy(id,request.optString("locale"));
                    return;
                case "reportAI":
                    if (report != null || !ready || isFinishing() || isDestroyed()) {
                        result(id,null,"busy");
                        return;
                    }
                    openReport(id,request.optString("locale"));
                    return;
                case "copy":
                    ClipboardManager board = getSystemService(ClipboardManager.class);
                    board.setPrimaryClip(ClipData.newPlainText("Vey",request.getString("text")));
                    result(id,true,null);
                    return;
                case "share":
                    Intent share = new Intent(Intent.ACTION_SEND).setType("text/plain")
                            .putExtra(Intent.EXTRA_TEXT,request.getString("text"));
                    startActivity(Intent.createChooser(share,"Vey"));
                    result(id,true,null);
                    return;
                case "transfer.guard":
                    if (request.optBoolean("privateView"))
                        getWindow().addFlags(android.view.WindowManager.LayoutParams.FLAG_SECURE);
                    else getWindow().clearFlags(android.view.WindowManager.LayoutParams.FLAG_SECURE);
                    result(id,true,null);
                    return;
                case "transfer.open":
                case "transfer.save":
                case "image":
                case "open":
                case "export":
                    if (fileId != null) {result(id,null,"busy"); return;}
                    String operation = request.getString("op");
                    boolean transfer = operation.startsWith("transfer.");
                    boolean save = "export".equals(operation) || "transfer.save".equals(operation);
                    boolean image = "image".equals(operation);
                    if (save && transfer && !TransferFile.valid(request.optString("text",null))) {
                        result(id,null,"transferInvalid");
                        return;
                    }
                    Intent picker = new Intent(save ? Intent.ACTION_CREATE_DOCUMENT : Intent.ACTION_OPEN_DOCUMENT);
                    picker.addCategory(Intent.CATEGORY_OPENABLE);
                    if (transfer) {
                        picker.setType(save ? "application/octet-stream" : "*/*")
                              .putExtra(Intent.EXTRA_LOCAL_ONLY,true);
                        if (save) {
                            picker.putExtra(Intent.EXTRA_TITLE,TransferFile.NAME);
                            export = request.getString("text");
                        }
                    } else if (save) {
                        picker.setType("text/markdown").putExtra(Intent.EXTRA_TITLE,"Vey.md");
                        export = request.getString("text");
                    } else if (image) {
                        picker.setType("image/*").putExtra(Intent.EXTRA_MIME_TYPES,new String[]{"image/jpeg","image/png"})
                              .putExtra(Intent.EXTRA_LOCAL_ONLY,true);
                    } else {
                        picker.setType("*/*").putExtra(Intent.EXTRA_MIME_TYPES,new String[]{"text/*","application/json"});
                        if (request.optBoolean("offlineDemo",false)) picker.putExtra(Intent.EXTRA_LOCAL_ONLY,true);
                    }
                    fileId = id;
                    fileRequest = transfer ? (save ? TRANSFER_SAVE : TRANSFER_PICK) : (save ? SAVE : image ? IMAGE : PICK);
                    try {startActivityForResult(picker,fileRequest);}
                    catch (Exception ex) {fileId=export=null;fileRequest=0;throw ex;}
                    return;
                case "recordings":
                    if (!"close".equals(request.optString("action")) &&
                            (!resumed || !ready || report!=null || speech!=null || microphonePermission!=null)) {
                        result(id,null,"busy");return;
                    }
                    if ("open".equals(request.optString("action"))) reader.cancel();
                    recordings.submit(id,request,this::canRecord);
                    return;
                case "listen":
                    if (!resumed || !ready || report != null || speech != null || recordings.open() || microphonePermission != null) {
                        result(id,null,"busy");
                        return;
                    }
                    // The optional finite-input path owns the only mic. Never fall back to
                    // another recognizer after a permission, capture, save or decoder failure.
                    if (request.opt("archive")!=null) {
                        reader.cancel();
                        recordings.listen(id,request,this::canRecord);
                        return;
                    }
                    if (!dictationAvailable()) {result(id,null,"dictation"); return;}
                    reader.cancel();
                    if (!canRecord(id)) return;
                    Object lease=new Object();
                    if (!Microphone.claim(lease)) {result(id,null,"busy");return;}
                    speech=new DeviceDictation(id,main,web,this::dictationEvent,(target,text,error)->{
                        Microphone.release(lease);
                        if (speech!=null && speech.id.equals(target)) {
                            speech=null;
                            result(target,text,error);
                        }
                    });
                    speech.start(request.optString("locale"));
                    return;
                case "finishListening":
                    if (speech!=null && speech.id.equals(request.optString("target"))) {
                        speech.stop(request.optBoolean("cancel"));
                        result(id,true,null);
                    } else recordings.finishListening(id,request);
                    return;
                case "speak":
                    if (!resumed || !ready || report != null || speech != null || microphonePermission != null
                            || recordings.open() || (request.optBoolean("automatic") && request.optBoolean("temporary"))) {
                        result(id,null,"cancelled");
                        return;
                    }
                    reader.speak(id,request.getString("text"),request.optString("locale","en"));
                    return;
                case "stopSpeaking":
                    reader.stop(request.getString("target"));
                    result(id,true,null);
                    return;
                default:
                    bridge.submit(id,raw);
            }
        } catch (Exception e) {result(id,null,"platform");}
    }

    private boolean protectedSelection(Uri uri) {
        if (TransferFile.protectedName(uri.getLastPathSegment())) return true;
        String name = android.provider.OpenableColumns.DISPLAY_NAME;
        try (android.database.Cursor cursor = getContentResolver().query(
                uri, new String[]{name}, null, null, null)) {
            if (cursor != null && cursor.moveToFirst()) {
                int index = cursor.getColumnIndex(name);
                return index >= 0 && TransferFile.protectedName(cursor.getString(index));
            }
        } catch (RuntimeException ignored) {
            // Some providers omit DISPLAY_NAME. The byte-level check still applies.
        }
        return false;
    }

    @Override protected void onActivityResult(int code, int state, Intent data) {
        super.onActivityResult(code,state,data);
        if (fileId == null || code != fileRequest) return;
        fileRequest = 0;
        String id = fileId, contents = export;
        fileId = export = null;
        if (state != RESULT_OK || data == null || data.getData() == null) {
            result(id,null,"cancelled");
            return;
        }
        Uri uri = data.getData();
        if (!"content".equals(uri.getScheme())) {result(id,null,"file"); return;}
        files.execute(() -> {
            try {
                if ((code == PICK || code == SAVE) && protectedSelection(uri)) {
                    result(id,null,"transferWrongPicker");
                    return;
                }
                if (code == TRANSFER_PICK || code == TRANSFER_SAVE) {
                    try {
                        if (code == TRANSFER_PICK) {
                            try (InputStream in = getContentResolver().openInputStream(uri)) {
                                result(id,TransferFile.read(in),null);
                            }
                        } else {
                            try (OutputStream out = getContentResolver().openOutputStream(uri,"wt")) {
                                TransferFile.write(out,contents);
                            }
                            result(id,true,null);
                        }
                    } catch (TransferFile.TooLarge e) { result(id,null,"transferLarge"); }
                    catch (Exception e) { result(id,null,"transferInvalid"); }
                } else if (code == IMAGE) {
                    try {
                        byte[][] photo=Photo.prepare(getContentResolver(),uri);
                        result(id,bridge.stage(id,photo),null);
                    } catch (Photo.Limit | OutOfMemoryError error) {
                        result(id,null,"image_large");
                    } catch (Exception error) {
                        result(id,null,"image");
                    }
                } else if (code == PICK) {
                    try (InputStream in = getContentResolver().openInputStream(uri)) {
                        ByteArrayOutputStream bytes = new ByteArrayOutputStream();
                        byte[] chunk = new byte[8192];
                        int count;
                        while ((count = in.read(chunk)) != -1) {
                            if (bytes.size()+count > MAX_ATTACHMENT) {result(id,null,"large"); return;}
                            bytes.write(chunk,0,count);
                        }
                        String text = StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes.toByteArray())).toString();
                        if (text.indexOf('\0') != -1) { result(id,null,"file"); return; }
                        if (TransferFile.containsEnvelope(text)) {result(id,null,"transferWrongPicker");return;}
                        result(id,text,null);
                    }
                } else {
                    try (OutputStream out = getContentResolver().openOutputStream(uri,"wt")) {
                        out.write(contents.getBytes(StandardCharsets.UTF_8));
                    }
                    result(id,true,null);
                }
            } catch (Exception ex) {result(id,null,"file");}
        });
    }

    private boolean canRecord(String id) {
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO)==PackageManager.PERMISSION_GRANTED) return true;
        microphonePermission=id;
        dictationEvent(id,"voicePermission",true);
        try {requestPermissions(new String[]{Manifest.permission.RECORD_AUDIO},RECORD);}
        catch (RuntimeException ex) {microphonePermission=null;result(id,null,"permission");}
        return false;
    }

    private boolean dictationAvailable() {
        try {return Build.VERSION.SDK_INT >= 31 && SpeechRecognizer.isOnDeviceRecognitionAvailable(this);}
        catch (RuntimeException unavailable) {return false;}
    }

    @Override public void onRequestPermissionsResult(int code, String[] names, int[] results) {
        super.onRequestPermissionsResult(code,names,results);
        if (code == RECORD && microphonePermission != null) {
            // A permission sheet interrupts the gesture. Never start listening on a late grant.
            String id=microphonePermission;
            microphonePermission=null;
            result(id,null,results.length>0 && results[0]==PackageManager.PERMISSION_GRANTED?
                    "dictation_granted":"permission");
        }
    }

    private void dictationEvent(String id,String name,Object value) {
        if (!id.equals(microphonePermission) && (speech==null || !speech.id.equals(id))) return;
        recordingEvent(id,name,value);
    }

    private void recordingEvent(String id,String name,Object value) {
        try {deliver(new JSONObject().put("id",id).put("event",name).put("value",value).toString());}
        catch (Exception ignored) {}
    }

    private void readPrivacyPolicy(String id, String locale) {
        String name = "zh".equals(locale) ? "PRIVACY.zh-CN.md" : "ja".equals(locale) ? "PRIVACY.ja.md" : "PRIVACY.md";
        files.execute(() -> {
            try (InputStreamReader reader = new InputStreamReader(getAssets().open(name),StandardCharsets.UTF_8)) {
                StringBuilder text = new StringBuilder();
                char[] buffer = new char[4096];
                int count;
                while ((count = reader.read(buffer)) != -1) text.append(buffer,0,count);
                result(id,text.toString(),null);
            } catch (Exception e) {result(id,null,"file");}
        });
    }

    private void openReport(String id, String locale) {
        recordings.close();
        if (speech != null) speech.stop(true);
        reader.cancel();
        report = new ReportView(this,locale,() -> closeReport(false),() -> main.post(() -> {
            if (id.equals(reportId)) closeReport(true);
        }));
        reportId = id;
        web.setVisibility(View.INVISIBLE);
        root.addView(report,new FrameLayout.LayoutParams(-1,-1));
        try {report.open();}
        catch (RuntimeException e) {closeReport(true);}
    }

    private void closeReport(boolean failed) {
        if (report == null) return;
        String id = reportId;
        reportId = null;
        root.removeView(report);
        report.dispose();
        report = null;
        if (!renderer.attached()) return;
        web.setVisibility(View.VISIBLE);
        result(id,!failed,failed ? "reportUnavailable" : null);
    }

    private void back() {
        if (report != null) {closeReport(false);return;}
        if (ready) event("back","");
        else moveTaskToBack(true);
    }
    @Override public void onBackPressed() {back();}
    @Override protected void onResume() {
        super.onResume();
        resumed = true;
        if (renderer.attached()) recordings.foreground(true);
        if (ready && launcher != null) {
            String selected=launcher.current();
            event("launcher",selected==null?"":selected);
        }
    }
    @Override protected void onPause() {
        resumed = false;
        recordings.foreground(false);
        if (speech != null) speech.stop(true);
        if (reader != null) reader.cancel();
        if (ready) event("speech.hide","");
        super.onPause();
    }
    @Override protected void onStop() {
        super.onStop();
        if (ready && fileId == null) event("transfer.hide","");
    }
    // Release exactly once. The old Activity will never own another port.
    private void releaseMainView() {
        WebView gone = web;
        web = null;
        ready = false;
        fileId = export = sharedText = microphonePermission = null;
        fileRequest = 0;
        WebMessagePort old = port;
        port = null;
        if (old != null) {
            try {old.close();} catch (IllegalStateException ignored) {}
        }
        if (gone != null) {
            root.removeView(gone);
            gone.destroy();
        }
        if (bridge != null) bridge.close();
        recordings.foreground(false);
        // Let an already approved file export finish. No result can be sent
        // to the new page, which has a new Activity and a separate port.
        files.shutdown();
        if (reader != null) reader.cancel();
        if (speech != null) speech.stop(true);
    }

    // Do not retry automatically. A new renderer may be under the same
    // memory pressure. Users must be able to read the warning without HTML.
    private void showRecovery() {
        ScrollView surface = new ScrollView(this);
        surface.setFillViewport(true);
        LinearLayout column = new LinearLayout(this);
        column.setOrientation(LinearLayout.VERTICAL);
        column.setGravity(Gravity.CENTER);
        int inset = Math.round(24 * getResources().getDisplayMetrics().density);
        column.setPadding(inset,inset,inset,inset);
        TextView message = new TextView(this);
        message.setText(RendererRecovery.explanation(uiLanguage));
        message.setTextColor(dark ? Color.WHITE : Color.BLACK);
        message.setTextSize(16);
        message.setGravity(Gravity.CENTER);
        message.setPadding(0,0,0,inset);
        column.addView(message);
        Button reopen = new Button(this);
        reopen.setText(RendererRecovery.action(uiLanguage));
        reopen.setAllCaps(false);
        reopen.setOnClickListener(v -> renderer.reopen(isFinishing() || isDestroyed(),() -> {
            v.setEnabled(false);
            recreate();
        }));
        column.addView(reopen);
        surface.addView(column);
        // A separately running report form must remain in front until closed.
        root.addView(surface,0,new FrameLayout.LayoutParams(-1,-1));
    }

    @Override protected void onDestroy() {
        renderer.close(this::releaseMainView);
        if (report != null) closeReport(false);
        super.onDestroy();
    }
}

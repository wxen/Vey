// SPDX-License-Identifier: MIT
package app.wxen.vey.qa;

import android.app.Activity;
import android.app.Application;
import android.app.Instrumentation;
import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.Rect;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.util.Base64;
import android.view.PixelCopy;
import android.view.View;
import android.view.ViewGroup;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.Button;
import java.io.ByteArrayOutputStream;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicReference;
import org.json.JSONObject;

/** Instrument a fresh development installation with the real shell and native SDKs. */
public final class DeviceTest extends Instrumentation {
    private WebView web;
    private Activity activity;
    private Fixture fixture;
    private boolean staging;
    private static final android.net.Uri SYNTHETIC=android.net.Uri.parse("content://app.wxen.vey.staging.image/test");
    private String stage="setup";
    private boolean ownService;
    private boolean rendererRecovery;

    @Override public void onCreate(Bundle args) {
        super.onCreate(args);
        rendererRecovery = args != null && "1".equals(args.getString("rendererRecovery"));
        start();
    }
    private void status(String key,String value) {
        Bundle packet=new Bundle();
        packet.putString(key,value);
        sendStatus(0,packet);
    }
    private void step(String name) {
        stage=name;
        status("veyStage",stage);
    }
    private static WebView find(View v) {
        if (v instanceof WebView) return (WebView)v;
        if (v instanceof ViewGroup) {
            ViewGroup group=(ViewGroup)v;
            for(int i=0;i<group.getChildCount();i++) {
                WebView child=find(group.getChildAt(i));
                if(child!=null) return child;
            }
        }
        return null;
    }
    private String js(String script) throws Exception {
        CountDownLatch done=new CountDownLatch(1);
        AtomicReference<String> output=new AtomicReference<>();
        runOnMainSync(()->web.evaluateJavascript("(()=>{"+script+"})()",response->{
            output.set(response);
            done.countDown();
        }));
        if(!done.await(4,TimeUnit.SECONDS)) throw new IllegalStateException("No renderer response");
        return output.get();
    }
    private String query(String selector) {return "document.querySelector("+JSONObject.quote(selector)+")";}
    private void waitFor(String expression) throws Exception {
        long end=SystemClock.elapsedRealtime()+9500;
        while(SystemClock.elapsedRealtime()<end) {
            if("true".equals(js("return !!("+expression+")")))return;
            SystemClock.sleep(60);
        }
        throw new IllegalStateException("Condition failed");
    }
    private void click(String selector) throws Exception {
        String expression=query(selector);
        waitFor(expression);
        js(expression+".click()");
    }
    private void waitGone(String selector) throws Exception {waitFor("!"+query(selector));}
    private void setDraft(String message) throws Exception {
        js("const d=document.getElementById('draft');d.value="+JSONObject.quote(message)+
            ";d.dispatchEvent(new Event('input',{bubbles:true}))");
    }
    private void send(String message) throws Exception {
        setDraft(message);
        click("#send");
        waitFor(query("#confirm .recipient")+".textContent.includes("+JSONObject.quote(fixture.modelHost())+")");
        click("#confirm .primary");
    }
    private void capture(String name) throws Exception {
        waitFor(query("#toast")+".hidden");
        SystemClock.sleep(320);
        CountDownLatch copied=new CountDownLatch(1);
        final Bitmap[] frames = new Bitmap[1];
        runOnMainSync(()->{
            int[] pos=new int[2];
            web.getLocationInWindow(pos);
            int w=web.getWidth(),h=web.getHeight();
            Rect rect=new Rect(pos[0],pos[1],pos[0]+w,pos[1]+h);
            Bitmap image=Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888);
            PixelCopy.request(activity.getWindow(),rect,image,code->{
                if(code==PixelCopy.SUCCESS) frames[0]=image;
                copied.countDown();
            },new Handler(Looper.getMainLooper()));
        });
        if(!copied.await(4,TimeUnit.SECONDS)||frames[0]==null) throw new IllegalStateException("Capture failed");
        ByteArrayOutputStream bytes=new ByteArrayOutputStream();
        frames[0].compress(Bitmap.CompressFormat.PNG,100,bytes);
        frames[0].recycle();
        String encoded=Base64.encodeToString(bytes.toByteArray(),Base64.NO_WRAP);
        for(int i=0;i<encoded.length();i+=24000)
            status("veyImage",name+":"+encoded.substring(i,Math.min(encoded.length(),i+24000)));
        status("veyImageDone",name);
    }

    private void selectLanguage(String value) throws Exception {
        waitFor(query("#footnote button:last-child"));
        click("#footnote button:last-child");
        waitFor(query("#panel select"));
        js("const s=document.querySelector('#panel select');s.value="+JSONObject.quote(value)+
           ";s.dispatchEvent(new Event('change',{bubbles:true}));");
        waitFor(query("#panel select")+".value==="+JSONObject.quote(value));
        click("#panel header button:last-child");
    }

    private void addService() throws Exception {
        click("#actions .model.setup");
        waitFor(query("#panel form"));
        js("const f=document.querySelector('#panel form');const fields=f.querySelectorAll('input:not([type=checkbox])');"+
            "fields[0].value='Vey Lab';fields[1].value="+JSONObject.quote(fixture.endpoint())+";fields[3].value='demo';"+
            (staging?"document.querySelector('#modelImages input').click();":
              "fields[2].value="+JSONObject.quote(fixture.localKey)+";")+"f.requestSubmit()");
        waitFor(query("#actions .model")+".textContent==='Vey Lab'");
        ownService=true;
        waitGone("#panel[open]");
    }

    private void deleteService() throws Exception {
        click("#actions .model");
        click("#panel .panel-body > button:last-child");
        waitFor(query("#panel .row")+".textContent.includes('Vey Lab')");
        click("#panel .row");
        waitFor(query("#panel input")+".value==='Vey Lab'");
        click("#panel form .danger");
        click("#confirm button.danger");
        waitFor(query("#actions .model.setup"));
        click("#panel header button:last-child");
        ownService=false;
    }

    private void deleteCurrentChat() throws Exception {
        click("#bar .heading");
        click("#panel .row.danger");
        click("#confirm button.danger");
        waitGone(".turn");
    }

    private void picture(String language) throws Exception {
        step(language+"-image-pick");
        final boolean[] intercepted = {false};
        ActivityMonitor monitor = new ActivityMonitor() {
            @Override public ActivityResult onStartActivity(Intent intent) {
                // Consume every outgoing activity while this monitor is installed.
                // No real picker, user media, or permission dialog is opened.
                if (Intent.ACTION_OPEN_DOCUMENT.equals(intent.getAction()) &&
                        "image/*".equals(intent.getType()) && intent.hasCategory(Intent.CATEGORY_OPENABLE)
                        && intent.getBooleanExtra(Intent.EXTRA_LOCAL_ONLY,false)) {
                    intercepted[0]=true;
                    return new ActivityResult(Activity.RESULT_OK,new Intent().setData(SYNTHETIC));
                }
                return new ActivityResult(Activity.RESULT_CANCELED,null);
            }
        };
        step(language+"-image-visible");
        if(getTargetContext().getPackageManager().resolveContentProvider("app.wxen.vey.staging.image",0)==null)
            throw new IllegalStateException("Provider unavailable");
        step(language+"-image-provider");
        try(java.io.InputStream fake=getTargetContext().getContentResolver().openInputStream(SYNTHETIC)) {
            if(fake==null||fake.read()!=255)throw new IllegalStateException("Fixture missing");
        }
        step(language+"-image-open");
        addMonitor(monitor);
        try {
            click("#actions button:first-child");
            click("#panel .row:first-child");
            step(language+"-image-render");
            waitFor(query("#attachment .photo-receipt img")+".naturalWidth>0");
            if(!intercepted[0])throw new IllegalStateException("Picker monitor was not called");
        } finally {removeMonitor(monitor);}
        int count=fixture.calls.get();
        String question="en".equals(language)?"Which colors are at the top and bottom?":
                "zh".equals(language)?"图片上半部分和下半部分分别是什么颜色？":"上半分と下半分は何色ですか？";
        step(language+"-image-decline");
        setDraft(question);
        click("#send");
        waitFor(query("#confirm .photo-receipt img")+".naturalWidth>0");
        waitFor(query("#confirm .recipient")+".textContent.includes("+JSONObject.quote(fixture.modelHost())+")");
        capture("android-"+language+"-consent");
        click("#confirm .secondary");
        waitGone("#confirm[open]");
        if(fixture.calls.get()!=count || !"true".equals(js("return !!document.querySelector('#attachment img') && "+
           "document.querySelector('#draft').value==="+JSONObject.quote(question))))
            throw new IllegalStateException("Declined request changed state");
        step(language+"-image-submit");
        send(question);
        waitFor(query("#messages .assistant .prose"));
        waitFor(query("#messages .turn-image"));
        waitGone("#attachment img");
        if(fixture.calls.get()!=count+1)throw new IllegalStateException("Image count mismatch");
        step(language+"-image-not-replayed");
        send("follow up");
        waitFor(query("#messages .assistant:last-child .prose")+".textContent==='Ready.'");
        if(fixture.calls.get()!=count+2 || !fixture.failure.isEmpty())
            throw new IllegalStateException("Unexpected data in follow-up");
        deleteCurrentChat();
    }

    private void historyPreference(boolean expected,boolean next) throws Exception {
        click("#bar .expand");
        click("#sidebar .side-bottom button:last-child");
        click("#panel .rows:nth-child(2) button:first-child");
        waitFor(query("#panel form"));
        String box="[...document.querySelectorAll('#panel .toggle')].find(x=>"+
                   "x.textContent.includes('Find earlier exchanges')).querySelector('input')";
        if(!"true".equals(js("return "+box+".checked==="+expected)))
            throw new IllegalStateException("Unexpected retrieval setting");
        if(expected!=next)js(box+".click()");
        waitFor(box+".checked==="+next);
        click("#panel header button:last-child");
        waitGone("#panel[open]");
    }

    private void olderExchanges(boolean recover) throws Exception {
        step(recover?"history-opt-in":"history-off-by-default");
        historyPreference(false,recover);
        fixture.expectEvidence=recover;
        send("Record the airport allocation.");
        waitFor(query("#messages .assistant:last-child .prose")+".textContent.includes('QUARTZ-9284')");
        send("Create a long unrelated section.");
        waitFor(query("#messages .assistant:last-child .prose")+".textContent.length>105000");
        setDraft("Which gate did we choose for LANTERN73?");
        click("#send");
        waitFor(query("#confirm .recipient"));
        if(!"true".equals(js("return document.querySelector('#confirm .scope').textContent.includes("+
                "'Find earlier exchanges')==="+recover)))
            throw new IllegalStateException("Incorrect sharing scope");
        click("#confirm .primary");
        waitFor(query("#messages .assistant:last-child .prose")+
                (recover?".textContent==='Older evidence received.'":".textContent==='No older evidence.'"));
        if(recover) {
            click("#messages .assistant:last-child .turn-actions button:last-child");
            waitFor(query("#panel .stats")+".textContent.includes('1 earlier exchange included')");
            capture("android-en-history");
            click("#panel header button:last-child");
        }
        deleteCurrentChat();
        if(recover)historyPreference(true,false);
    }

    private void round(String language,String question) throws Exception {
        fixture.language=language;
        selectLanguage(language);
        capture("android-"+language+"-home");
        click("#actions .depth");
        capture("android-"+language+"-depth");
        click("#panel header button:last-child");
        click("#footnote button:last-child");
        if(android.os.Build.VERSION.SDK_INT<33 && !"0".equals(js("return document.querySelectorAll('#panel .launcher').length")))
            throw new IllegalStateException("Icon control below Android 13");
        capture("android-"+language+"-appearance");
        click("#panel header button:last-child");
        step(language+"-service");
        addService();
        fixture.finish=new CountDownLatch(1);
        int calls=fixture.calls.get();
        step(language+"-sse");
        send(question);
        waitFor(query("#output")+".textContent.includes('6 × 7')");
        if (fixture.calls.get()!=calls+2) throw new IllegalStateException("Expected one calculator call");
        fixture.finish.countDown();
        waitFor(query(".assistant .prose strong")+".textContent==='42'");
        waitFor(query("#partial")+".hidden");
        capture("android-"+language+"-calculator");
        step(language+"-diagnostics");
        click(".assistant .turn-actions button:last-child");
        waitFor(query("#panel .stats"));
        capture("android-"+language+"-diagnostics");
        click("#panel header button:last-child");
        if ("en".equals(language)) {
            step("branch");
            js("[...document.querySelectorAll('.assistant .turn-actions button')].find(b=>b.getAttribute('aria-label')===lexicon.branch[0]).click()");
            waitFor("document.querySelectorAll('#history .side-row').length===2");
            step("interrupt");
            fixture.finish=new CountDownLatch(1);
            send("interrupt");
            waitFor(query("#output")+".textContent==='Unfinished response'");
            click("#send");
            waitFor(query(".failure"));
            fixture.finish.countDown();
            step("resume");
            send("resume");
            waitFor(query("#messages .assistant:last-child .prose")+".textContent==='Ready.'");
            deleteCurrentChat();
            waitFor("document.querySelectorAll('#history .side-row').length===1");
            click("#history .side-row button");
            waitFor(query(".assistant .prose strong"));
        }
        step(language+"-remove");
        deleteCurrentChat();
        if(staging)picture(language);
        if(staging&&language.equals("en")) {
            olderExchanges(false);
            olderExchanges(true);
        }
        deleteService();
        waitFor("document.querySelectorAll('#history .side-row').length===0");
    }

    private void proxyPage() throws Exception {
        click("#bar .expand");
        click("#sidebar .side-bottom button:last-child");
        click("#panel .rows:first-child button:nth-child(2)");
        waitFor(query("#panel .panel-body .primary"));
    }

    private void assignProxy(boolean fallback) throws Exception {
        click("#panel .panel-body > button.secondary");
        waitFor(query("#panel form select"));
        js("const form=document.querySelector('#panel form');const choose=form.querySelector('input');"+
           "choose.click(); const route=form.querySelector('select');route.selectedIndex=1;"+
           "route.dispatchEvent(new Event('change'));"+
           (fallback?"[...form.querySelectorAll('input')].at(-1).click();":"")+"form.requestSubmit()");
        waitFor(query("#panel .panel-body > button.primary"));
        waitGone("#panel form");
        click("#panel header button:last-child");
    }

    private void routes() throws Exception {
        step("proxy-setup");
        selectLanguage("en");
        addService();
        proxyPage();
        if (!"true".equals(js("return !document.querySelector('#panel .card')")))
            throw new IllegalStateException("Empty proxy list required");
        click("#panel .panel-body .primary");
        waitFor(query("#panel form"));
        js("const f=document.querySelector('#panel form'); const fields=f.querySelectorAll('input');"+
           "fields[0].value='Loopback QA';fields[1].value="+JSONObject.quote(fixture.proxy())+";f.requestSubmit()");
        waitFor(query("#panel .card"));
        assignProxy(false);
        int baseline=fixture.calls.get();
        step("proxy-decline");
        send("deny");
        waitFor(query(".failure")+".textContent.includes('proxy refused')");
        if(fixture.connects.get()!=1 || fixture.calls.get()!=baseline)
            throw new IllegalStateException("Implicit direct retry");
        step("proxy-opt-in");
        proxyPage();
        assignProxy(true);
        send("permitted");
        waitFor(query("#messages .assistant:last-child .prose")+".textContent==='Ready.'");
        if(fixture.connects.get()!=2 || fixture.calls.get()!=baseline+1)
            throw new IllegalStateException("Expected one direct retry");
        step("proxy-cleanup");
        deleteCurrentChat();
        deleteService();
        proxyPage();
        waitFor(query("#panel .card .row")+".textContent.includes('Loopback QA')");
        click("#panel .card .row");
        click("#panel form .danger");
        click("#confirm button.danger");
        // Wait until the async delete has actually returned to the proxy
        // list. The form also has a primary button, so a descendant selector
        // alone can race the storage callback and close the wrong panel.
        waitFor(query("#panel .panel-body > button.primary"));
        waitGone("#panel form");
        waitGone("#panel .card");
        click("#panel header button:last-child");
        waitGone("#panel[open]");
    }

    private void privateCatalog() throws Exception {
        step("private-registry");
        click("#bar .expand");
        click("#sidebar .side-bottom button:last-child");
        click("#panel .rows:first-child button:nth-child(4)");
        click("#panel .panel-body > button:last-child");
        click("#panel .panel-body > button.primary");
        waitFor(query("#registryURL"));
        String root=fixture.endpoint();
        js("const f=document.querySelector('#panel form'); f.querySelector('input').value='QA Registry';"+
           "f.querySelector('#registryURL').value="+JSONObject.quote(root+"/catalog.json")+";"+
           "f.querySelector('#registryKey').value='qa-primary';"+
           "f.querySelector('#mirrorURL').value="+JSONObject.quote(root+"/mirror.json")+";"+
           "f.querySelector('#mirrorKey').value='qa-secondary';f.requestSubmit()");
        waitFor(query("#panel .registry"));
        if(fixture.registryPrimary.get()!=0 || fixture.registryMirror.get()!=0)
            throw new IllegalStateException("Unexpected catalog request before check");
        step("private-registry-mirror");
        click("#panel .registry .inline-actions button:last-child");
        waitFor(query("#panel .registry-result")+".textContent.includes('Sub2API')");
        if(fixture.registryPrimary.get()!=1 || fixture.registryMirror.get()!=1 || !fixture.failure.isEmpty())
            throw new IllegalStateException("Expected one authenticated mirror request");
        step("private-registry-auth-failure");
        fixture.denyPrimary=true;
        click("#panel .registry .inline-actions button:last-child");
        waitFor(query("#panel .registry-result")+".textContent.includes('401')");
        if(fixture.registryPrimary.get()!=2 || fixture.registryMirror.get()!=1)
            throw new IllegalStateException("Authentication failure fell back");
        step("private-registry-secret-redaction");
        click("#panel .registry .inline-actions button:first-child");
        waitFor(query("#registryKey"));
        if(!"true".equals(js("return !document.querySelector('#registryKey').value && "+
                "!document.querySelector('#mirrorKey').value && !document.querySelector('#panel').innerText.includes('qa-primary')")))
            throw new IllegalStateException("A credential reached the presentation layer");
        click("#panel form .danger");
        click("#confirm button.danger");
        waitGone("#panel form");
        waitGone("#panel .registry");
        click("#panel header button:last-child");
        waitGone("#panel[open]");
    }

    private void transferRound() throws Exception {
        step("transfer-setup");
        selectLanguage("en");
        addService();
        send("Archive a short ferry note.");
        waitFor(query("#messages .assistant:last-child .prose")+".textContent==='Ready.'");
        int count=fixture.calls.get();
        final int[] requests={0,0,0};
        ActivityMonitor monitor=new ActivityMonitor() {
            @Override public ActivityResult onStartActivity(Intent intent) {
                if(!intent.hasCategory(Intent.CATEGORY_OPENABLE))return new ActivityResult(Activity.RESULT_CANCELED,null);
                if(Intent.ACTION_CREATE_DOCUMENT.equals(intent.getAction()) &&
                        intent.getBooleanExtra(Intent.EXTRA_LOCAL_ONLY,false) &&
                        "Vey.veytransfer".equals(intent.getStringExtra(Intent.EXTRA_TITLE)))requests[0]++;
                else if(Intent.ACTION_OPEN_DOCUMENT.equals(intent.getAction())) {
                    if(intent.getBooleanExtra(Intent.EXTRA_LOCAL_ONLY,false))requests[1]++;
                    else requests[2]++;
                } else return new ActivityResult(Activity.RESULT_CANCELED,null);
                return new ActivityResult(Activity.RESULT_OK,new Intent().setData(
                    android.net.Uri.parse("content://app.wxen.vey.staging.image/document")));
            }
        };
        addMonitor(monitor);
        try {
            String driver;
            try(java.io.InputStream input=getContext().getAssets().open("transfer-device.js")) {
                ByteArrayOutputStream out=new ByteArrayOutputStream();
                byte[] buffer=new byte[4096];
                int n;
                while((n=input.read(buffer))!=-1)out.write(buffer,0,n);
                driver=out.toString("UTF-8");
            }
            step("transfer-start");
            js(driver+";return true;");
            long until=SystemClock.elapsedRealtime()+65000;
            boolean protectedWindow=false;
            String phase="";
            while(SystemClock.elapsedRealtime()<until) {
                String label=js("return globalThis.veyTransferQA || 'startup'").replace(String.valueOf((char)34),"");
                if(!label.matches("[a-z-]{2,24}"))throw new IllegalStateException();
                if(!phase.equals(label)){phase=label;step("transfer-"+phase);}
                if(label.endsWith("-failed"))throw new IllegalStateException();
                final boolean[] guard={false};
                runOnMainSync(()->guard[0]=(activity.getWindow().getAttributes().flags &
                    android.view.WindowManager.LayoutParams.FLAG_SECURE)!=0);
                protectedWindow|=guard[0];
                if(label.equals("passed")&&!guard[0])break;
                SystemClock.sleep(25);
            }
            if(!phase.equals("passed") || requests[0]!=1 || requests[1]!=2 || requests[2]!=1 ||
                    !protectedWindow || fixture.calls.get()!=count) {
                step("transfer-count-"+requests[0]+"-"+requests[1]+"-"+requests[2]+"-"+protectedWindow);
                throw new IllegalStateException();
            }
        }finally {removeMonitor(monitor);}
    }

    private static Button recoveryButton(View root) {
        if (root instanceof Button) return (Button)root;
        if (root instanceof ViewGroup) {
            ViewGroup group = (ViewGroup)root;
            for (int i=0; i<group.getChildCount(); i++) {
                Button found = recoveryButton(group.getChildAt(i));
                if (found != null) return found;
            }
        }
        return null;
    }

    // Invoke the real callback with the staging view. No crash URL, process
    // kill, outside activity, client navigation or provider request is needed.
    private void interruptedView() throws Exception {
        step("renderer-original-share");
        waitFor(query("#draft")+".value==='Vey synthetic handoff'");
        setDraft("Vey unsent text");
        final Activity original=activity;
        final Application owner=original.getApplication();
        final AtomicReference<Activity> next=new AtomicReference<>();
        final CountDownLatch recreated=new CountDownLatch(1);
        final AtomicReference<Throwable> problem=new AtomicReference<>();
        Application.ActivityLifecycleCallbacks observer=new Application.ActivityLifecycleCallbacks() {
            @Override public void onActivityResumed(Activity seen) {
                if (seen!=original && seen.getClass()==original.getClass()) {
                    next.set(seen);
                    recreated.countDown();
                }
            }
            @Override public void onActivityCreated(Activity v, Bundle b) {}
            @Override public void onActivityStarted(Activity v) {}
            @Override public void onActivityPaused(Activity v) {}
            @Override public void onActivityStopped(Activity v) {}
            @Override public void onActivitySaveInstanceState(Activity v, Bundle b) {}
            @Override public void onActivityDestroyed(Activity v) {}
        };
        owner.registerActivityLifecycleCallbacks(observer);
        try {
            step("renderer-lost");
            runOnMainSync(()->{
                try {
                    ViewGroup root=(ViewGroup)web.getParent();
                    WebViewClient client=web.getWebViewClient();
                    if (!client.onRenderProcessGone(web,null) || find(root)!=null)
                        throw new AssertionError("The previous view is still attached");
                    client.onPageFinished(web,"https://appassets.androidplatform.net/index.html");
                    if (!client.onRenderProcessGone(web,null)) throw new AssertionError("Duplicate signal");
                    Button button=recoveryButton(root);
                    if (button==null || !button.isEnabled() || !button.performClick() || button.isEnabled())
                        throw new AssertionError("Missing single recovery action");
                } catch (Throwable t) {problem.set(t);}
            });
            if (problem.get()!=null) throw new IllegalStateException(problem.get());
            if (!recreated.await(15,TimeUnit.SECONDS)) throw new IllegalStateException("No replacement activity");
            step("renderer-reopened");
            activity=next.get();
            WebView originalView=web;
            runOnMainSync(()->web=find(activity.getWindow().getDecorView()));
            if (web==null || web==originalView) throw new IllegalStateException("Stale view");
            waitFor(query("#app")+"&&!"+query("#app")+".hidden");
            waitForIdleSync();
            if (!"true".equals(js("return !document.querySelector('#draft').value &&"+
                    "!document.querySelector('#messages .turn') && !document.querySelector('#confirm[open]')")))
                throw new IllegalStateException("Stale share or pending operation");
            setDraft("Vey recovery check");
            waitFor("!"+query("#send")+".disabled");
            setDraft("");
        } finally {owner.unregisterActivityLifecycleCallbacks(observer);}
    }

    @Override public void onStart() {
        Bundle result = new Bundle();
        int code=Activity.RESULT_CANCELED;
        try {
            if (rendererRecovery && !"app.wxen.vey.staging".equals(getTargetContext().getPackageName()))
                throw new IllegalStateException("Staging only");
            if (!rendererRecovery) fixture = new Fixture(getContext());
            Intent start = new Intent(Intent.ACTION_MAIN).setClassName(getTargetContext().getPackageName(),"app.wxen.vey.MainActivity")
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TASK);
            if (rendererRecovery) start.setAction(Intent.ACTION_SEND).setType("text/plain")
                .putExtra(Intent.EXTRA_TEXT,"Vey synthetic handoff");
            activity=startActivitySync(start);
            runOnMainSync(()->web=find(activity.getWindow().getDecorView()));
            step("empty-profile");
            waitFor(query("#app")+"&&!"+query("#app")+".hidden");
            if (!"true".equals(js("return !document.querySelector('#history .side-row')&&!!document.querySelector('#actions .model.setup')")))
                throw new IllegalStateException("Fresh installation required");
            staging=getTargetContext().getPackageName().equals("app.wxen.vey.staging");
            if (rendererRecovery) {
                interruptedView();
                result.putString("veyResult","pass");
                code=Activity.RESULT_OK;
                return;
            }
            fixture.externalProfile=staging;
            if(staging){
            step("probe-image-provider");
            try (java.io.InputStream image=getTargetContext().getContentResolver().openInputStream(SYNTHETIC)) {
                if (image.read()!=255)throw new IllegalStateException("Badge");
            }
            }
            round("en","Calculate 6 × 7 and explain how.");
            round("zh","计算 6 × 7，并说明方法。");
            round("ja","6 × 7 を計算して、方法も説明してください。");
            if(staging)routes();
            privateCatalog();
            step("restore");
            selectLanguage("system");
            if(staging)transferRound();
            waitGone("#panel[open]");
            step("counts");
            if (fixture.toolResults.get()!=3||fixture.turns.get()!=(staging?18:4)||fixture.historyChecks.get()!=(staging?2:0)||fixture.imageResults.get()!=(staging?3:0)) throw new IllegalStateException("Count mismatch");
            result.putString("veyResult","pass");
            code=Activity.RESULT_OK;
        } catch (Throwable e) {
            result.putString("veyResult","failed-"+stage+"-"+e.getClass().getSimpleName());
            if(stage.endsWith("-image-provider") && e.getMessage()!=null) result.putString("veyCause",
                e.getMessage().matches("[A-Za-z]{1,55}")?e.getMessage():"provider_unavailable");
            result.putString("veyCleanup",ownService?"fixture-present":"no-service");
            if(ownService)try {
                result.putString("veyView",js("return [!!document.querySelector('#panel[open]'),!!document.querySelector('#attachment img'),"+
                  "document.querySelector('#toast').textContent.includes('image'),document.querySelector('#toast').textContent.includes('large')]"));
            } catch(Exception ignored){}
            if(fixture!=null)result.putString("veyServer",fixture.failure+"-calls-"+fixture.calls.get()+
                    "-tools-"+fixture.toolResults.get()+"-turns-"+fixture.turns.get());
        } finally {
            if(fixture!=null)fixture.close();
            finish(code,result);
        }
    }
}

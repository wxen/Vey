// SPDX-License-Identifier: MIT
package app.wxen.vey.qa;

import android.app.Activity;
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
    private String stage="setup";
    private boolean ownService;

    @Override public void onCreate(Bundle args) {
        super.onCreate(args);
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
    private void send(String message) throws Exception {
        js("const d=document.getElementById('draft');d.value="+JSONObject.quote(message)+
            ";d.dispatchEvent(new Event('input',{bubbles:true}))");
        click("#send");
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
            "f.requestSubmit()");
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

    private void round(String language,String question) throws Exception {
        fixture.language=language;
        selectLanguage(language);
        capture("android-"+language+"-home");
        click("#actions .depth");
        capture("android-"+language+"-depth");
        click("#panel header button:last-child");
        click("#footnote button:last-child");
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
            click(".assistant .turn-actions button:nth-child(4)");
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
        waitFor(query("#panel .panel-body .primary"));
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

    @Override public void onStart() {
        Bundle result = new Bundle();
        int code=Activity.RESULT_CANCELED;
        try {
            fixture = new Fixture(getContext());
            Intent start = new Intent(Intent.ACTION_MAIN).setClassName("app.wxen.vey","app.wxen.vey.MainActivity")
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TASK);
            activity=startActivitySync(start);
            runOnMainSync(()->web=find(activity.getWindow().getDecorView()));
            step("empty-profile");
            waitFor(query("#app")+"&&!"+query("#app")+".hidden");
            if (!"true".equals(js("return !document.querySelector('#history .side-row')&&!!document.querySelector('#actions .model.setup')")))
                throw new IllegalStateException("Fresh installation required");
            round("en","Calculate 6 × 7 and explain how.");
            round("zh","计算 6 × 7，并说明方法。");
            round("ja","6 × 7 を計算して、方法も説明してください。");
            routes();
            step("restore");
            selectLanguage("system");
            waitGone("#panel[open]");
            step("counts");
            if (fixture.toolResults.get()!=3||fixture.turns.get()!=5) throw new IllegalStateException("Count mismatch");
            result.putString("veyResult","pass");
            code=Activity.RESULT_OK;
        } catch (Throwable e) {
            result.putString("veyResult","failed-"+stage+"-"+e.getClass().getSimpleName());
            result.putString("veyCleanup",ownService?"fixture-present":"no-service");
            if(fixture!=null)result.putString("veyServer",fixture.failure+"-calls-"+fixture.calls.get()+
                    "-tools-"+fixture.toolResults.get()+"-turns-"+fixture.turns.get());
        } finally {
            if(fixture!=null)fixture.close();
            finish(code,result);
        }
    }
}

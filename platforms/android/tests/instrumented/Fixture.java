// SPDX-License-Identifier: MIT
package app.wxen.vey.qa;

import android.content.Context;
import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetAddress;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import java.util.Locale;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import javax.net.ssl.KeyManagerFactory;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLServerSocket;
import javax.net.ssl.TrustManagerFactory;
import org.json.JSONArray;
import org.json.JSONObject;

/** Only this instrumented process uses a throwaway certificate for its loopback server. */
final class Fixture implements AutoCloseable {
    private final SSLServerSocket listener;
    private final SSLContext original;
    private volatile boolean running = true;
    volatile String language = "en";
    volatile String failure = "";
    volatile CountDownLatch finish = new CountDownLatch(1);
    final AtomicInteger calls = new AtomicInteger();
    final AtomicInteger registryPrimary = new AtomicInteger();
    final AtomicInteger registryMirror = new AtomicInteger();
    volatile boolean denyPrimary;
    final AtomicInteger turns = new AtomicInteger();
    final AtomicInteger historyChecks = new AtomicInteger();
    volatile boolean expectEvidence=false;
    final AtomicInteger imageResults = new AtomicInteger();
    final AtomicInteger connects = new AtomicInteger();
    final AtomicInteger toolResults = new AtomicInteger();

    Fixture(Context context) throws Exception {
        original = SSLContext.getDefault();
        char[] password = "loopback-fixture".toCharArray();
        KeyStore store = KeyStore.getInstance("PKCS12");
        try (InputStream input = context.getAssets().open("fixture.p12")) {store.load(input,password);}
        KeyManagerFactory keys = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm());
        keys.init(store,password);
        TrustManagerFactory trust = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm());
        trust.init(store);
        SSLContext tls = SSLContext.getInstance("TLS");
        tls.init(keys.getKeyManagers(),trust.getTrustManagers(),null);
        SSLContext.setDefault(tls);
        listener = (SSLServerSocket)tls.getServerSocketFactory().createServerSocket(0,8,InetAddress.getByName("127.0.0.1"));
        Thread accept = new Thread(() -> {
            while (running) {
                try {
                    Socket client=listener.accept();
                    Thread work = new Thread(() -> {
                        try(Socket socket=client) {serve(socket);}
                        catch (Exception e) {if(running)failure=e.getClass().getSimpleName();}
                    });
                    work.setDaemon(true);
                    work.start();
                } catch (Exception e) {if(running)failure=e.getClass().getSimpleName();}
            }
        });
        accept.setDaemon(true);
        accept.start();
    }

    volatile boolean externalProfile=false;
    final String localKey=java.util.UUID.randomUUID().toString();
    String modelHost() {return externalProfile?"qa.vey.invalid":"127.0.0.1";}
    String endpoint() {return "https://"+modelHost()+":"+listener.getLocalPort()+"/v1";}
    String proxy() {return "https://fixture:temporary@127.0.0.1:"+listener.getLocalPort();}

    @Override public void close() {
        running = false;
        finish.countDown();
        try {listener.close();} catch (Exception ignored) {}
        SSLContext.setDefault(original);
    }

    private static String line(InputStream in) throws Exception {
        ByteArrayOutputStream output = new ByteArrayOutputStream();
        while(output.size()<8192) {
            int b=in.read();
            if(b<0) throw new IllegalArgumentException();
            if (b=='\r') {
                if (in.read()!='\n') throw new IllegalArgumentException();
                return output.toString("US-ASCII");
            }
            output.write(b);
        }
        throw new IllegalArgumentException();
    }

    private static void write(OutputStream out,String text) throws Exception {
        out.write(text.getBytes(StandardCharsets.UTF_8));out.flush();
    }

    private static String event(JSONObject delta,String reason) throws Exception {
        JSONObject choice = new JSONObject().put("index",0).put("delta",delta);
        if (reason!=null) choice.put("finish_reason",reason);
        return "data: "+new JSONObject().put("choices",new JSONArray().put(choice)).toString()+"\n\n";
    }

    private void serve(Socket socket) throws Exception {
        socket.setSoTimeout(10000);
        InputStream in=socket.getInputStream();
        OutputStream out=socket.getOutputStream();
        String start=line(in);
        int length=0;
        boolean proxyAuth=false;
        String authorization="";
        for(int i=0;i<50;i++) {
            String header=line(in);
            if(header.isEmpty()) break;
            if (header.toLowerCase(Locale.ROOT).startsWith("content-length:"))
                length=Integer.parseInt(header.split(":",2)[1].trim());
            if (header.toLowerCase(Locale.ROOT).startsWith("proxy-authorization: basic ")) {
                proxyAuth=true;
                continue;
            }
            if (header.toLowerCase(Locale.ROOT).startsWith("authorization:")) {
                if(!authorization.isEmpty()) throw new IllegalStateException("Repeated credential");
                authorization=header.substring(header.indexOf(':')+1).trim();
            }
        }
        if (start.equals("GET /v1/catalog.json HTTP/1.1")||start.equals("GET /v1/mirror.json HTTP/1.1")) {
            boolean primary=start.contains("catalog.json");
            if (!(primary?"Bearer qa-primary":"Bearer qa-secondary").equals(authorization))
                throw new IllegalStateException("Unexpected credential slot");
            if(primary) {
                registryPrimary.incrementAndGet();
                write(out,"HTTP/1.1 "+(denyPrimary?"401 Unauthorized":"503 Unavailable")+
                    "\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
            } else {
                registryMirror.incrementAndGet();
                String result="{\"schema\":1,\"plugins\":[{\"kind\":\"model-provider\",\"adapter\":\"sub2api\","+
                        "\"id\":\"sub2api\",\"name\":\"Sub2API\",\"version\":\"1.0.0\","+
                        "\"description\":{\"en\":\"Gateway\",\"zh\":\"网关\",\"ja\":\"ゲートウェイ\"}}]}";
                write(out,"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: "+
                    result.getBytes(StandardCharsets.UTF_8).length+"\r\nConnection: close\r\n\r\n"+result);
            }
            return;
        }
        String expected=!externalProfile&&start.startsWith("POST /v1/chat/completions ")? "Bearer "+localKey:"";
        if(!authorization.equals(expected))throw new IllegalStateException("Incorrect credential scope");
        if (start.startsWith("CONNECT ")) {
            if (!proxyAuth || !start.equals("CONNECT "+modelHost()+":"+listener.getLocalPort()+" HTTP/1.1"))
                throw new IllegalStateException("Proxy route mismatch");
            connects.incrementAndGet();
            write(out,"HTTP/1.1 407 Denied\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
            return;
        }
        if (proxyAuth) throw new IllegalStateException("Proxy header leaked");
        if (start.equals("GET /v1/models HTTP/1.1")) {
            String body="{\"data\":[{\"id\":\"demo\"}]}";
            write(out,"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: "+body.length()+"\r\n\r\n"+body);
            return;
        }
        if(!start.equals("POST /v1/chat/completions HTTP/1.1") || length<1 || length>3200*1024)
            throw new IllegalArgumentException();
        byte[] raw=new byte[length];
        for(int n=0; n<length;) {
            int size=in.read(raw,n,length-n);
            if(size<=0) throw new IllegalArgumentException();
            n+=size;
        }
        JSONObject body=new JSONObject(new String(raw,StandardCharsets.UTF_8));
        if(!body.getBoolean("stream") || !"demo".equals(body.getString("model"))) throw new IllegalStateException();
        JSONArray messages=body.getJSONArray("messages");
        JSONObject last=messages.getJSONObject(messages.length()-1);
        String role=last.getString("role"), content=last.getString("content");
        calls.incrementAndGet();
        write(out,"HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nConnection: close\r\n\r\n");
        if (last.optJSONArray("content")!=null) {
            JSONArray parts=last.getJSONArray("content");
            if (parts.length()!=2 || !parts.getJSONObject(0).getString("type").equals("text") ||
                    !parts.getJSONObject(1).getString("type").equals("image_url"))
                throw new IllegalArgumentException("Unexpected content parts");
            String url=parts.getJSONObject(1).getJSONObject("image_url").getString("url");
            String prefix="data:image/jpeg;base64,";
            if (!url.startsWith(prefix))throw new IllegalStateException("Expected JPEG");
            byte[] pixels=android.util.Base64.decode(url.substring(prefix.length()),android.util.Base64.DEFAULT);
            if (pixels.length>2*1024*1024 || new String(pixels,StandardCharsets.ISO_8859_1).contains("VEYSYNTHETICMARKER"))
                throw new IllegalStateException("Metadata or size");
            android.media.ExifInterface metadata=new android.media.ExifInterface(new java.io.ByteArrayInputStream(pixels));
            if (metadata.getAttribute(android.media.ExifInterface.TAG_MAKE)!=null ||
                    metadata.getAttribute(android.media.ExifInterface.TAG_GPS_LATITUDE)!=null)
                throw new IllegalStateException("Unexpected EXIF data");
            android.graphics.Bitmap image=android.graphics.BitmapFactory.decodeByteArray(pixels,0,pixels.length);
            if (image==null || image.getWidth()!=768 || image.getHeight()!=1536 ||
                    android.graphics.Color.red(image.getPixel(200,200))>60 ||
                    android.graphics.Color.red(image.getPixel(200,1300))<200)
                throw new IllegalStateException("Incorrect image size or orientation");
            image.recycle();
            imageResults.incrementAndGet();
            String answer=language.equals("zh")?"上半部分是青绿色，下半部分是珊瑚红。":
                    language.equals("ja")?"上半分は青緑色で、下半分はコーラルレッドです。":
                    "The upper half is teal and the lower half is coral.";
            write(out,event(new JSONObject().put("content",answer),null));
            turns.incrementAndGet();
            write(out,event(new JSONObject(),"stop")+"data: [DONE]\n\n");
            return;
        }
        if (body.toString().contains("data:image/"))throw new IllegalStateException("Image replayed");
        if (content.equals("Record the airport allocation.") ||
                content.equals("Create a long unrelated section.") ||
                content.endsWith("Which gate did we choose for LANTERN73?")) {
            String answer;
            if(content.equals("Record the airport allocation."))answer="The LANTERN73 gate is QUARTZ-9284.";
            else if(content.equals("Create a long unrelated section.")) {
                StringBuilder longText=new StringBuilder();
                while(longText.length()<106000)longText.append("A later section on a different topic. ");
                answer=longText.toString();
            } else {
                if (content.contains("QUARTZ-9284")!=expectEvidence)
                    throw new IllegalStateException("Unexpected history selection");
                for(int i=0;i<messages.length()-1;i++) {
                    if(messages.getJSONObject(i).optString("content").contains("QUARTZ-9284"))
                        throw new IllegalStateException("Evidence outside the active user message");
                }
                answer=expectEvidence?"Older evidence received.":"No older evidence.";
                historyChecks.incrementAndGet();
            }
            write(out,event(new JSONObject().put("content",answer),null));
            turns.incrementAndGet();
            write(out,event(new JSONObject(),"stop")+"data: [DONE]\n\n");
            return;
        }
        if("user".equals(role) && content.contains("6 × 7")) {
            if (!body.optString("tools").contains("calculate")) throw new IllegalStateException("Tool not selected");
            String args="{\"a\":6,\"b\":7,\"operation\":\"multiply\"}";
            JSONObject call=new JSONObject().put("type","function").put("id","fixture-call-"+calls.get())
                    .put("index",0).put("function",new JSONObject().put("name","calculate").put("arguments",args));
            write(out,event(new JSONObject().put("tool_calls",new JSONArray().put(call)),null));
            write(out,event(new JSONObject(),"tool_calls")+"data: [DONE]\n\n");
            return;
        }
        if ("tool".equals(role)) {
            if (new JSONObject(content).getInt("result")!=42) throw new IllegalStateException();
            toolResults.incrementAndGet();
            write(out,event(new JSONObject().put("content","6 × 7 = **42**."),null));
            if (!finish.await(12,TimeUnit.SECONDS)) throw new IllegalStateException("Stream timeout");
            String explanation=language.equals("zh")?"每排 7 个，共 6 排。把相邻两排合在一起，就是 3 组 14 个。":
                    language.equals("ja")?"1 列に 7 個ずつ、全部で 6 列あります。2 列ずつまとめると、14 個の組が 3 つです。":
                    "There are six rows of seven. Pair the rows to make three groups of fourteen.";
            write(out,event(new JSONObject().put("content","\n\n"+explanation+"\n\n14 + 14 + 14 = 42"),null));
        } else if ("interrupt".equals(content)) {
            write(out,event(new JSONObject().put("content","Unfinished response"),null));
            finish.await(12,TimeUnit.SECONDS);
            return;
        } else {
            for (int i=0;i<messages.length();i++)
                if (messages.getJSONObject(i).optString("content").contains("Unfinished response") ||
                        messages.getJSONObject(i).optString("content").equals("interrupt"))
                    throw new IllegalStateException("Incomplete output was replayed");
            write(out,event(new JSONObject().put("content","Ready."),null));
        }
        turns.incrementAndGet();
        write(out,event(new JSONObject(),"stop")+"data: [DONE]\n\n");
    }
}

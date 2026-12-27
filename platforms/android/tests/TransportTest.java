// SPDX-License-Identifier: MIT
// Isolated loopback test. The trust context lives only in this test process.
package app.wxen.vey;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.FileInputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetAddress;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.FutureTask;
import java.util.concurrent.TimeUnit;
import javax.net.ssl.KeyManagerFactory;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLServerSocket;
import javax.net.ssl.TrustManagerFactory;
import org.json.JSONObject;

public final class TransportTest {
    static void check(boolean condition) {
        if (!condition) throw new AssertionError("Transport expectation failed");
    }
    static void init(String path) throws Exception {
        char[] password = "loopback-fixture".toCharArray();
        KeyStore store = KeyStore.getInstance("PKCS12");
        try (InputStream input = new FileInputStream(path)) {store.load(input,password);}
        KeyManagerFactory keys = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm());
        keys.init(store,password);
        TrustManagerFactory trust = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm());
        trust.init(store);
        SSLContext context = SSLContext.getInstance("TLS");
        context.init(keys.getKeyManagers(),trust.getTrustManagers(),null);
        SSLContext.setDefault(context);
    }
    static SSLServerSocket listener() throws Exception {
        SSLServerSocket s = (SSLServerSocket)SSLContext.getDefault().getServerSocketFactory()
                .createServerSocket(0,2,InetAddress.getByName("127.0.0.1"));
        s.setSoTimeout(7000);
        return s;
    }
    static String readLine(InputStream input) throws Exception {
        StringBuilder line = new StringBuilder();
        while (line.length()<4096) {
            int b = input.read();
            check(b != -1);
            if (b == '\r') {check(input.read()=='\n');return line.toString();}
            line.append((char)b);
        }
        throw new AssertionError("Line too long");
    }
    static String readHeaders(Socket socket) throws Exception {
        socket.setSoTimeout(7000);
        StringBuilder headers = new StringBuilder();
        String line;
        while (!(line=readLine(socket.getInputStream())).isEmpty()) headers.append(line).append('\n');
        return headers.toString();
    }
    static void send(Socket socket,String data) throws Exception {
        OutputStream out=socket.getOutputStream();
        out.write(data.getBytes(StandardCharsets.US_ASCII));
        out.flush();
    }
    static void forward(Socket from,Socket to) {
        try {
            byte[] buf = new byte[16384];
            int count;
            InputStream in = from.getInputStream();
            OutputStream out = to.getOutputStream();
            while ((count=in.read(buf))!=-1) {out.write(buf,0,count);out.flush();}
        } catch (Exception ignored) {}
    }
    static FutureTask<Void> serve(SSLServerSocket listener,boolean proxy,boolean refuse,int originPort) {
        FutureTask<Void> task = new FutureTask<>(()->{
            try (Socket client=listener.accept()) {
                String headers=readHeaders(client);
                if (proxy) {
                    check(headers.startsWith("CONNECT 127.0.0.1:"+originPort+" HTTP/1.1\n"));
                    check(headers.contains("Proxy-Authorization: Basic ") && !headers.contains("Bearer fixture"));
                    if(refuse) {send(client,"HTTP/1.1 407 Denied\r\nContent-Length: 0\r\n\r\n");return null;}
                    try(Socket target=new Socket("127.0.0.1",originPort)) {
                        target.setSoTimeout(7000);
                        send(client,"HTTP/1.1 200 Connection Established\r\n\r\n");
                        Thread relay=new Thread(()->forward(client,target));
                        relay.setDaemon(true);
                        relay.start();
                        forward(target,client);
                    }
                } else {
                    check(headers.contains("Authorization: Bearer fixture") && !headers.contains("Proxy-Authorization"));
                    send(client,"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\nMcp-Session-Id: lab\r\n\r\n");
                    send(client,"3\r\nabc\r\n4\r\ndefg\r\n0\r\n\r\n");
                }
            }
            return null;
        });
        Thread t = new Thread(task);
        t.setDaemon(true);
        t.start();
        return task;
    }
    static void exchange(boolean viaProxy,boolean refuse) throws Exception {
        try (SSLServerSocket origin=listener(); SSLServerSocket proxy=listener(); Transport transport=new Transport()) {
            FutureTask<Void> backend=refuse?null:serve(origin,false,false,0);
            FutureTask<Void> relay=viaProxy?serve(proxy,true,refuse,origin.getLocalPort()):null;
            JSONObject spec=new JSONObject().put("id","test").put("method","GET")
                .put("url","https://127.0.0.1:"+origin.getLocalPort()+"/v1/models")
                .put("headers",new JSONObject().put("Authorization","Bearer fixture"))
                .put("proxy",viaProxy?"https://fixture:temporary@127.0.0.1:"+proxy.getLocalPort():"").put("body","");
            ByteArrayOutputStream output=new ByteArrayOutputStream();
            String result=new String(transport.perform(spec,new Transport.Stream() {
                public boolean cancelled() {return false;}
                public boolean receive(byte[] bytes,int n) {output.write(bytes,0,n);return true;}
            }),StandardCharsets.UTF_8);
            JSONObject reply=new JSONObject(result);
            System.out.println((viaProxy ? "CONNECT" : "direct")+" -> "+result);
            if (backend != null) backend.get(9,TimeUnit.SECONDS);
            if (relay != null) relay.get(9,TimeUnit.SECONDS);
            if (refuse) check(reply.optInt("proxyStatus")==407 && !reply.has("status") && output.size()==0);
            else {
                check(reply.getInt("status")==200 && reply.getString("session").equals("lab") && !reply.has("error"));
                check(output.toString("US-ASCII").equals("abcdefg"));
            }
        }
    }
    static void localChat(int code) throws Exception {
        try(SSLServerSocket server=listener();Transport transport=new Transport()) {
            final String address="https://127.0.0.1:"+server.getLocalPort()+"/v1/chat/completions";
            final String temporary=java.util.UUID.randomUUID().toString();
            Transport.Stream stream=new Transport.Stream() {
                public boolean cancelled(){return false;}
                public boolean receive(byte[] bytes,int count){return true;}
            };
            JSONObject spec=new JSONObject().put("id","local").put("localChat",true).put("method","POST")
                .put("url",address).put("headers",new JSONObject().put("Authorization","Bearer "+temporary))
                .put("body","{}").put("proxy","");
            for(String invalid:new String[]{address.replace("https:","http:"),address.replace("127.0.0.1","localhost"),
                    address+"/",address+"?test",address+"#other",address.replace("chat/completions","models")}) {
                spec.put("url",invalid);
                try {transport.perform(spec,stream);throw new AssertionError("Expected local rejection");}
                catch(java.io.IOException expected){}
            }
            spec.put("url",address).put("proxy","https://127.0.0.1:"+server.getLocalPort());
            try {transport.perform(spec,stream);throw new AssertionError("Unexpected proxy");}
            catch(java.io.IOException expected){}
            spec.put("proxy","").put("method","GET");
            try {transport.perform(spec,stream);throw new AssertionError("Unexpected method");}
            catch(java.io.IOException expected){}
            spec.put("method","POST");
            final FutureTask<Void> verify=new FutureTask<>(()->{
                try(Socket client=server.accept()) {
                    String request=readHeaders(client);
                    check(request.startsWith("POST /v1/chat/completions HTTP/1.1"));
                    check(request.contains("Authorization: Bearer "+temporary));
                    check(!request.contains("Proxy-Authorization"));
                    check(client.getInputStream().read()=='{'&&client.getInputStream().read()=='}');
                    send(client,"HTTP/1.1 "+code+" Test\r\nContent-Length: 0\r\nLocation: "+address+"/no\r\n\r\n");
                }
                return null;
            });
            Thread runner=new Thread(verify);runner.setDaemon(true);runner.start();
            JSONObject result=new JSONObject(new String(transport.perform(spec,stream),StandardCharsets.UTF_8));
            check(result.getInt("status")==code&&!result.has("error"));
            verify.get(9,TimeUnit.SECONDS);
        }
    }
    static void modelProblems() throws Exception {
        final Transport.Stream sink=new Transport.Stream() {
            public boolean cancelled(){return false;}
            public boolean receive(byte[] bytes,int count){throw new AssertionError("Not a 2xx response");}
        };
        for (int status : new int[]{400,402,403,422,429}) check(Transport.modelErrorStatus(status));
        for (int status : new int[]{200,401,407,500}) check(!Transport.modelErrorStatus(status));
        Map<String,String> fields=new HashMap<>();
        fields.put("content-length","1");
        try {
            Transport.modelProblem(new ByteArrayInputStream(new byte[]{(byte)0xff}),fields,sink);
            throw new AssertionError("Invalid UTF-8 accepted");
        } catch (java.nio.charset.CharacterCodingException expected) {}
        for(int n:new int[]{1,8192,8193,65536}) {
            byte[] body=new byte[n];
            fields.put("content-length",Integer.toString(n));
            String result=Transport.modelProblem(new ByteArrayInputStream(body),fields,sink);
            check(result.length()==(n<=8192?n:0));
        }
        fields.clear();fields.put("transfer-encoding","chunked");
        byte[] body="3\r\nabc\r\n4\r\ndefg\r\n0\r\n\r\n".getBytes(StandardCharsets.UTF_8);
        check(Transport.modelProblem(new ByteArrayInputStream(body),fields,sink).equals("abcdefg"));
        fields.clear();fields.put("content-length","6");
        try {
            Transport.modelProblem(new ByteArrayInputStream(new byte[5]),fields,sink);
            throw new AssertionError("Partial error body accepted");
        } catch(java.io.EOFException expected) {}
        System.out.println("Model error body framing and 8 KiB limit passed.");
    }
    public static void main(String[] args) throws Exception {
        modelProblems();
        if(args.length==1&&args[0].equals("--body-only"))return;
        init(args[0]);
        localChat(200);
        localChat(307);
        exchange(false,false);
        exchange(true,false);
        exchange(true,true);
        System.out.println("Transport checks passed.");
    }
}

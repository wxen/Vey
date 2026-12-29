#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Offline JNI contract check. Use a JDK and C++17 on macOS or Linux.
The transport gets only synthetic headers and in-memory bytes. No DNS or network calls."""
from pathlib import Path
import os
import platform
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parents[3]
android = root / "platforms/android"
java = shutil.which("javac")
if not java:
    raise SystemExit("Set JAVA_HOME and PATH to JDK 17 or newer")
jdk = Path(os.environ["JAVA_HOME"]) if "JAVA_HOME" in os.environ else Path(java).resolve().parents[1]
if not (jdk / 'include/jni.h').is_file() and platform.system() == "Darwin":
    jdk = Path(subprocess.check_output(['/usr/libexec/java_home'], text=True).strip())
osname = platform.system().lower()
assert osname in ("darwin", "linux")

# Only a type stub for compiling Transport on the host. The socket entry point is not used.
json_type = '''package org.json;
public final class JSONObject {
    public JSONObject() {throw new AssertionError();}
    public JSONObject(String data) {throw new AssertionError();}
    public int length() {throw new AssertionError();}
    public JSONObject put(String key,Object item){throw new AssertionError();}
    public String getString(String key){throw new AssertionError();}
    public JSONObject getJSONObject(String key){throw new AssertionError();}
    public java.util.Iterator<String> keys(){throw new AssertionError();}
    public boolean optBoolean(String key,boolean v){throw new AssertionError();}
    public int optInt(String key,int v){throw new AssertionError();}
    public String optString(String key,String v){throw new AssertionError();}
}
'''

driver = r'''#include "engine.h"
#include <cassert>
namespace vey::client {
DeltaStatus takeDelta(const std::string&,uint64_t,const std::function<bool(std::string_view)>&,
                      const std::function<bool(const std::string&)>&,DeltaPass) {std::abort();}
void cancel(const std::string&) {std::abort();}
bool answer(const std::string&,const std::string&,bool) {std::abort();}
std::string run(Host& host,std::string_view scenario) {
    Request q{"test","GET","https://reader.example.org/article",{{"Accept","text/html,text/plain"}},"",""};
    if(scenario=="nested") {
        // Exercise a normal streaming callback while exchange() is still
        // on the Java stack. Public pages buffer until it returns.
        int emitted=0;
        std::atomic_bool cancelled{false};
        auto result=host.request(q,[&](std::string_view data){
            assert(data=="fixture");
            host.emit({{"event","delta"},{"value",data}});
            ++emitted;
            return true;
        },cancelled);
        assert(result.status==200&&emitted==1);
        return "nested";
    }
    q.publicPage=true;
    if(scenario=="other-header")q.headers["X-Other"]="unused";
    std::atomic_bool cancelled{false};
    int writes=0;
    const auto out=host.request(q,[&](std::string_view text){
        ++writes;
        assert(text=="日本" || text=="Plain");
        return true;
    },cancelled);
    assert(out.session.empty()&&out.modelError.empty()&&!out.proxyStatus);
    return std::to_string(writes)+"/"+out.pageMime+"/"+out.error;
}
}
'''

test = r'''package app.wxen.vey;
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.Inet6Address;
import java.net.UnknownHostException;
import java.net.SocketTimeoutException;
import java.util.concurrent.CancellationException;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.FutureTask;
import java.util.concurrent.TimeUnit;
import java.nio.charset.StandardCharsets;
import java.util.HashMap;
import java.util.Map;

public final class Bridge {
    private native byte[] run(byte[] data);
    private static native boolean receive(long handle,byte[] data,int size);
    private String current;
    private int exchanges;
    private int emitted;
    private void emit(byte[] message) {
        check("nested".equals(current));
        check(new String(message,StandardCharsets.UTF_8).equals("{\"event\":\"delta\",\"value\":\"fixture\"}"));
        ++emitted;
    }
    private int checks;
    private void check(boolean ok) {
        ++checks;
        if(!ok) throw new AssertionError("Page transport check "+checks);
    }
    private static byte[] data(String value) {return value.getBytes(StandardCharsets.UTF_8);}
    private void checkPeer(byte[] bytes,boolean expected) throws IOException {
        InetAddress given=InetAddress.getByAddress(bytes);
        try {
            InetSocketAddress result=Transport.pagePeer(given);
            check(expected&&result.getAddress()==given&&result.getPort()==443&&!result.isUnresolved());
        } catch(IOException error){check(!expected);}
    }
    private String header(String fields) throws IOException {
        Map<String,String> values=new HashMap<>();
        int code=Transport.headers(new ByteArrayInputStream(data("HTTP/1.1 200 OK\r\n"+fields+"\r\n")),values,true);
        check(code==200);
        return Transport.pageFormat(values);
    }
    private byte[] exchange(byte[] request,long handle) throws Exception {
        ++exchanges;
        if("nested".equals(current)) {
            byte[] payload=data("fixture");
            check(receive(handle,payload,payload.length));
            return data("{\"status\":200}");
        }
        String text=new String(request,StandardCharsets.UTF_8);
        check(text.contains("\"publicPage\":true")&&text.contains("\"method\":\"GET\"")
            &&text.contains("\"proxy\":\"\"")&&text.contains("\"body\":\"\""));
        if("redirect".equals(current))return data("{\"status\":302}");
        String mime=header("Content-Type: "+(current.startsWith("ascii")?"text/plain;charset=US-ASCII":
            "Text/HTML; ChArSeT = \"utf-8\"")+"\r\nContent-Encoding: identity\r\n");
        Map<String,String> fields=new HashMap<>();
        byte[] payload="ascii".equals(current)?data("Plain") : data("日本");
        if("broken".equals(current))payload=new byte[]{0x61,(byte)0xe4};
        if("large".equals(current))payload=new byte[1400001];
        Transport.Stream stream=new Transport.Stream(){
            public boolean cancelled(){return false;}
            public boolean receive(byte[] bytes,int count){return Bridge.receive(handle,bytes,count);}
        };
        if("split".equals(current)) {
            fields.put("transfer-encoding","chunked");
            payload="1\r\n\u00e6\r\n2\r\n\u0097\u00a5\r\n3\r\n\u00e6\u009c\u00ac\r\n0\r\n\r\n"
                .getBytes(StandardCharsets.ISO_8859_1);
        }
        Transport.body(new ByteArrayInputStream(payload),fields,stream);
        String error="interrupted".equals(current)?",\"error\":\"network\"":"";
        return data("{\"status\":200,\"pageMime\":\""+mime.split(";")[0]+"\",\"pageASCII\":"+
                    mime.endsWith(";ascii")+error+"}");
    }
    private void test(String name,String expected){
        current=name;
        check(new String(run(data(name)),StandardCharsets.UTF_8).equals(expected));
    }
    private void resolution() throws Exception {
        final Transport.Stream stream=new Transport.Stream(){
            public boolean cancelled(){return false;}
            public boolean receive(byte[] bytes,int n){throw new AssertionError("Unexpected transfer");}
        };
        try(Transport host=new Transport()) {
            InetAddress peer=InetAddress.getByAddress(new byte[]{(byte)172,32,0,1});
            check(host.resolvePage("ok",()->new InetAddress[]{peer},stream,2000).getAddress()==peer);
            try {host.resolvePage("empty",()->new InetAddress[0],stream,2000);throw new AssertionError();}
            catch(UnknownHostException expected){check(true);}
            try {host.resolvePage("failed",()->{throw new UnknownHostException();},stream,2000);throw new AssertionError();}
            catch(UnknownHostException expected){check(true);}
            CountDownLatch pending=new CountDownLatch(1);
            try {host.resolvePage("late",()->{pending.await();return new InetAddress[]{peer};},stream,50);
                 throw new AssertionError();}
            catch(SocketTimeoutException expected){check(true);}
            CountDownLatch started=new CountDownLatch(1);
            FutureTask<InetSocketAddress> stop=new FutureTask<>(()->host.resolvePage("stop",()->{
                started.countDown();pending.await();return new InetAddress[]{peer};},stream,10000));
            new Thread(stop).start();
            check(started.await(2,TimeUnit.SECONDS));
            host.cancel("stop");
            try {stop.get(2,TimeUnit.SECONDS);throw new AssertionError();}
            catch(ExecutionException e){check(e.getCause() instanceof CancellationException);}
            finally {pending.countDown();}
            check(host.resolvePage("stop",()->new InetAddress[]{peer},stream,2000).getAddress()==peer);
        }
    }
    private void prepare() throws Exception {
        resolution();
        checkPeer(new byte[]{(byte)172,32,0,1},true);
        checkPeer(new byte[]{(byte)192,(byte)168,1,1},false);
        byte[] v6=new byte[16];v6[15]=1;
        checkPeer(v6,false);
        v6[0]=0x26;checkPeer(v6,true);
        try {Transport.pagePeer(Inet6Address.getByAddress(null,v6,1));throw new AssertionError();}
        catch(IOException expected){check(true);}
        check(header("Content-Type: text/plain\r\n").equals("text/plain"));
        check(header("Content-Type: text/html; charset=utf8\r\n").equals("text/html"));
        for (String field:new String[]{"","Content-Type: application/json\r\n","Content-Type: text/html;charset=utf-16\r\n",
                "Content-Type: text/plain\r\nContent-Encoding: gzip\r\n","Content-Type: text/html\r\nContent-Type: text/plain\r\n",
                "Content-Type: text/html\r\nContent-Length: 1400001\r\n","Content-Type: text/plain\r\nContent-Range: bytes 1-20/40\r\n"}) {
            try {header(field);throw new AssertionError("Expected unsupported content");}
            catch(IOException expected){check(true);}
        }
        test("other-header","0//page_destination");
        check(exchanges==0);
        test("split","1/text/html/");
        test("ascii","1/text/plain/");
        test("ascii-invalid","0//page_type");
        test("broken","0//page_type");
        test("large","0//large");
        test("redirect","0//");
        test("interrupted","0//network");
        check(exchanges==7);
        test("nested","nested");
        check(exchanges==8&&emitted==1);
        System.out.println(checks+" synthetic public page JNI and Java checks passed.");
    }
    public static void main(String[] args)throws Exception {
        System.load(args[0]);
        new Bridge().prepare();
    }
}
'''

with tempfile.TemporaryDirectory(prefix='vey-page-') as tmp:
    stage = Path(tmp)
    for name, value in [('JSONObject.java',json_type),('Bridge.java',test),('fixture.cpp',driver)]:
        (stage/name).write_text(value, encoding='utf-8')
    lib = stage/('libtest.dylib' if osname == 'darwin' else 'libtest.so')
    subprocess.run([os.environ.get('CXX','c++'), '-std=c++17', '-fPIC', '-shared',
                    '-Wall','-Wextra','-Wpedantic','-Werror',
                    '-I'+str(jdk/'include'), '-I'+str(jdk/'include'/osname), '-I'+str(root/'vendor'),
                    '-I'+str(root/'platforms/shared/native'), android/'bridge.cpp', stage/'fixture.cpp',
                    '-o',lib], check=True)
    subprocess.run([jdk/'bin/javac','--release','8','-encoding','UTF-8','-Xlint:all','-Werror',
                    '-d',stage,android/'src/app/wxen/vey/Transport.java',stage/'JSONObject.java',
                    stage/'Bridge.java'],check=True)
    subprocess.run([jdk/'bin/java','-Xcheck:jni','-cp',stage,'app.wxen.vey.Bridge',lib],cwd=stage,check=True)

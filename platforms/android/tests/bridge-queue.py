#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Run the Android Bridge queue and Stop contracts with a host JDK 17 and C++17.
Use python3 platforms/android/tests/bridge-queue.py on macOS or Linux.
An optional case name runs one scenario. The actual Bridge.java is compiled
unchanged. The test ABI supplies only latch-controlled actions. Storage,
content checks, real native requests, UI rendering and sockets are unreachable.
"""
from pathlib import Path
import os
import platform
import shutil
import subprocess
import sys
import tempfile

cases = ("stop-gap", "no-slot", "reject", "queued-close", "queued-check",
         "queued-stop", "waiting-stop", "capacity",
         "two-checks", "two-ordinary", "two-limited",
         "replace-delayed", "replace-staged", "replace-twice", "replace-stop", "replace-close")
if len(sys.argv) > 2 or (len(sys.argv) == 2 and sys.argv[1] not in cases):
    raise SystemExit("Optional case name must be one of " + ", ".join(cases))
selected = sys.argv[1:] or cases
system = platform.system().lower()
if system not in ("darwin", "linux"):
    raise SystemExit("Use a Linux or macOS host")
if "JAVA_HOME" in os.environ:
    jdk = Path(os.environ["JAVA_HOME"])
elif system == "darwin":
    jdk = Path(subprocess.check_output(["/usr/libexec/java_home"], text=True).strip())
else:
    compiler = shutil.which("javac")
    if not compiler:
        raise SystemExit("Set JAVA_HOME to a local JDK 17")
    jdk = Path(compiler).resolve().parents[1]
if not (jdk / "include/jni.h").is_file():
    raise SystemExit("Set JAVA_HOME to a local JDK 17")
bridge = Path(__file__).resolve().parents[1] / "src/app/wxen/vey/Bridge.java"
sources = {
    'Context.java': r'''package android.content;
public final class Context {}
''',
    'Dependencies.java': r'''package app.wxen.vey;
final class Vault {
    Vault(android.content.Context context){}
    byte[] read(String name){throw new AssertionError();}
    void write(String name,byte[] data){throw new AssertionError();}
    void erase(String name){throw new AssertionError();}
}
final class Transport {
    interface Stream{boolean receive(byte[] data,int count);boolean cancelled();}
    byte[] perform(org.json.JSONObject q,Stream s){throw new AssertionError();}
    void cancel(String id){}
    void close(){}
}
final class ContentCheck {
    static boolean restricted(String text){throw new AssertionError();}
}
''',
    'Handler.java': r'''package android.os;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ConcurrentLinkedQueue;
public final class Handler {
    final ConcurrentLinkedQueue<Runnable> pending=new ConcurrentLinkedQueue<>(),retired=new ConcurrentLinkedQueue<>();
    public final CountDownLatch posted=new CountDownLatch(1);
    public boolean postDelayed(Runnable r,long ignored){return pending.add(r);}
    public boolean post(Runnable r){pending.add(r);posted.countDown();return true;}
    public void removeCallbacks(Runnable r){if(pending.remove(r))retired.add(r);}
    public void runNext(){pending.remove().run();}
    public void forceRetired(){for(Runnable r;(r=retired.poll())!=null;)r.run();}
    public int pending(){return pending.size();}
}
''',
    'JSONObject.java': r'''package org.json;
public final class JSONObject {
    public JSONObject(String raw){throw new AssertionError();}
    public String getString(String key){throw new AssertionError();}
    public static String quote(String s){return "\""+s+"\"";}
}
''',
    'QueueCheck.java': r'''// SPDX-License-Identifier: MIT
package app.wxen.vey;

import android.content.Context;
import android.os.Handler;
import java.lang.reflect.Field;
import java.lang.reflect.Method;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.*;

public final class QueueCheck {
    static final CountDownLatch release=new CountDownLatch(1),screen=new CountDownLatch(1),
        retired=new CountDownLatch(1);
    static final Handler main=new Handler();
    static final ConcurrentLinkedQueue<String> replies=new ConcurrentLinkedQueue<>();
    static CountDownLatch active;
    static String mode;
    static Bridge bridge;
    static void check(boolean ok){if(!ok)throw new AssertionError(mode);}
    static void await(CountDownLatch event){
        try {check(event.await(5,TimeUnit.SECONDS));}
        catch(InterruptedException ignored){Thread.currentThread().interrupt();}
    }
    static Field field(String key)throws Exception {
        Field f=Bridge.class.getDeclaredField(key);
        f.setAccessible(true);
        return f;
    }
    static Object value(String key)throws Exception {return field(key).get(bridge);}
    static void replace(String key,Object o)throws Exception {field(key).set(bridge,o);}
    static byte[] bytes(String s){return s.getBytes(StandardCharsets.UTF_8);}

    // The JNI shim holds only test requests. It cannot issue a real command.
    static byte[] command(byte[] label){
        String name=new String(label,StandardCharsets.UTF_8);
        if(name.startsWith("hold")){active.countDown();await(release);}
        return label;
    }
    static byte[] delta(boolean stage){
        if(!stage)return new byte[1];
        screen.countDown();
        if(!mode.equals("waiting-stop")&&!mode.equals("replace-staged"))await(release);
        return bytes("checked");
    }
    static byte[] ready(long ticket){
        check(mode.startsWith("replace-"));
        return bytes("new"+ticket);
    }
    static void stopGap(){
        release.countDown();
        await(retired);
    }
    // Interleave the final worker cleanup immediately after the atomic
    // stop operation, before control returns to the caller.
    static final class States extends ConcurrentHashMap<String,Boolean>{
        @Override public Boolean replace(String id,Boolean state){
            Boolean old=super.replace(id,state);
            if(old!=null&&mode.equals("stop-gap"))stopGap();
            return old;
        }
    }
    static final class Slots extends Semaphore{
        Slots(){super(36);}
        @Override public boolean tryAcquire(){
            boolean ok=super.tryAcquire();
            if(!ok&&mode.equals("no-slot"))bridge.stop("same");
            return ok;
        }
        @Override public void release(){super.release();retired.countDown();}
    }
    // Also allow running the same check against a prior two-set bridge.
    static final class Legacy extends ConcurrentSkipListSet<String>{
        @Override public boolean contains(Object id){
            boolean active=super.contains(id);
            if(active&&mode.equals("stop-gap"))stopGap();
            return active;
        }
    }
    static void installStates()throws Exception {
        try {replace("stops",new States());}
        catch(NoSuchFieldException previous){replace("running",new Legacy());}
    }
    static int residual()throws Exception {
        try {return ((java.util.Map<?,?>)value("stops")).size();}
        catch(NoSuchFieldException previous){
            return ((java.util.Set<?>)value("running")).size()+((java.util.Set<?>)value("cancelled")).size();
        }
    }
    static void idle(ThreadPoolExecutor pool)throws Exception {
        Semaphore permits=(Semaphore)value("requestSlots");
        check(permits.tryAcquire(36,5,TimeUnit.SECONDS));
        permits.release(36);
        Semaphore screens=(Semaphore)value("screenSlots");
        check(screens.tryAcquire(2,5,TimeUnit.SECONDS));
        screens.release(2);
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(5);
        while((pool.getActiveCount()!=0||!pool.getQueue().isEmpty())&&System.nanoTime()<deadline)Thread.sleep(1);
        check(pool.getQueue().isEmpty()&&pool.getActiveCount()==0);
    }
    static void offer(String id,long ticket)throws Exception {
        Method method=Bridge.class.getDeclaredMethod("deferDelta",byte[].class,long.class);
        method.setAccessible(true);
        check((Boolean)method.invoke(bridge,bytes(id),ticket));
    }
    static void arm(String id)throws Exception {
        offer(id,1L);
        main.runNext();
    }
    static void finish(ThreadPoolExecutor pool)throws Exception {
        release.countDown();
        bridge.close();
        bridge.close();
        check(pool.awaitTermination(5,TimeUnit.SECONDS));
        main.forceRetired();
        check(main.pending()==0&&pool.getQueue().isEmpty()&&pool.getActiveCount()==0);
        check(((java.util.Map<?,?>)value("wakes")).isEmpty());
        check(((Semaphore)value("screenSlots")).availablePermits()==2);
        check(((Semaphore)value("requestSlots")).availablePermits()==36);
        check(residual()==0);
    }
    static void run()throws Exception {
        bridge=new Bridge(new Context(),replies::add,main,text->{
            if(!mode.startsWith("replace-"))throw new AssertionError("late preview");
            replies.add(text);
        });
        ThreadPoolExecutor pool=(ThreadPoolExecutor)value("workers");
        if(mode.startsWith("replace-")){
            active=new CountDownLatch(1);
            bridge.submit("hold","hold");
            await(active);
            offer("hold",1);
            if(mode.equals("replace-staged")){
                main.runNext();
                await(main.posted);
            }
            // The main queue is stalled past the first wake's due time.
            // A normal flush is now behind that callback. Ticket 2 is due
            // by the time dispatch resumes. Neither may overtake the flush.
            main.post(()->replies.add("first"));
            offer("hold",2);
            check(main.pending()==2);
            main.runNext();
            boolean stop=mode.equals("replace-stop"),close=mode.equals("replace-close");
            boolean twice=mode.equals("replace-twice");
            if(twice){
                main.post(()->replies.add("second"));
                offer("hold",3);
            }
            if(stop)bridge.stop("hold");
            if(close)bridge.close();
            main.forceRetired();
            for(int i=0;main.pending()>0&&i<8;i++)main.runNext();
            String expected=stop||close?"[first]":twice?"[first, second, new3]":"[first, new2]";
            if(!expected.equals(replies.toString()))throw new AssertionError(mode+" "+replies);
        }else if(mode.equals("stop-gap")||mode.equals("no-slot")||mode.equals("reject")){
            Slots slots=new Slots();
            replace("requestSlots",slots);
            installStates();
            if(mode.equals("stop-gap")){
                active=new CountDownLatch(1);
                bridge.submit("same","hold");
                await(active);
                bridge.stop("same");
            }else if(mode.equals("no-slot")){
                check(slots.tryAcquire(36));
                bridge.submit("same","unexpected");
                slots.release(36);
            }else{
                pool.setRejectedExecutionHandler((job,executor)->{
                    bridge.stop("same");
                    throw new RejectedExecutionException();
                });
                pool.shutdown();
                bridge.submit("same","unexpected");
            }
            check(residual()==0);
            if(!mode.equals("reject")){
                bridge.submit("same","fresh");
                idle(pool);
                check(replies.contains("fresh"));
            }
        }else if(mode.startsWith("two-")){
            // Freeze dequeueing with two busy cores. Decisions still use
            // the full configured maximum, as in the application.
            pool.setCorePoolSize(2);
            boolean ordinary=mode.equals("two-ordinary");
            boolean limited=mode.equals("two-limited");
            if(limited)pool.setMaximumPoolSize(3);
            active=new CountDownLatch(2);
            for(int i=0;i<2;i++)bridge.submit("hold"+i,"hold"+i);
            await(active);
            if(ordinary)bridge.submit("first","read");
            arm("hold0");
            arm("hold1");
            int checks=ordinary?0:limited?1:2;
            check(pool.getQueue().size()==checks+(ordinary?1:0));
            check(((Semaphore)value("screenSlots")).availablePermits()==2-checks);
            check(((Semaphore)value("requestSlots")).availablePermits()==(ordinary?33:34));
            bridge.close();
        }else{
            boolean withCheck=mode.equals("capacity")||mode.equals("waiting-stop")||mode.equals("queued-check");
            boolean queued=mode.equals("queued-check");
            int holds=withCheck?(mode.equals("capacity")?3:1):4;
            // Keep a check waiting deterministically without changing
            // the maximum pool size or executing its body during close.
            if(queued)pool.setCorePoolSize(1);
            active=new CountDownLatch(holds);
            for(int i=0;i<holds;i++)bridge.submit("hold"+i,"hold"+i);
            await(active);
            if(withCheck){
                arm("hold0");
                if(queued)check(pool.getQueue().size()==1);
                else await(screen);
            }
            if(mode.equals("waiting-stop")){
                check(main.posted.await(5,TimeUnit.SECONDS));
                bridge.stop("hold0");
                main.forceRetired();
            }else if(!queued){
                int count=36-holds;
                for(int i=0;i<count;i++)bridge.submit("read"+i,"read"+i);
                check(replies.isEmpty()&&pool.getQueue().size()==count);
                bridge.submit("extra","unexpected");
                check(replies.size()==1&&replies.peek().contains("internal"));
                if(!mode.equals("queued-close")){
                    bridge.stop("read0");
                    release.countDown();
                    idle(pool);
                    int cancelled=0;
                    for(String r:replies)if(r.contains("cancelled"))cancelled++;
                    check(cancelled==1&&replies.size()==37&&!replies.contains("read0"));
                }
            }
            if(queued||mode.equals("queued-close"))bridge.close();
        }
        finish(pool);
    }
    public static void main(String[] args)throws Exception{
        mode=args[0];
        try{run();}
        finally{release.countDown();if(bridge!=null)bridge.close();}
        System.out.println(mode+" passed");
    }
}
''',
    'bridge.cpp': r'''// SPDX-License-Identifier: MIT
#include <jni.h>
#include <cstdlib>
namespace {
jbyteArray fixture(JNIEnv* env,const char* name,const char* sig,jvalue arg){
    const auto cls=env->FindClass("app/wxen/vey/QueueCheck");
    if(!cls)return nullptr;
    const auto method=env->GetStaticMethodID(cls,name,sig);
    if(!method)return nullptr;
    return static_cast<jbyteArray>(env->CallStaticObjectMethodA(cls,method,&arg));
}
}
extern "C" JNIEXPORT jbyteArray JNICALL Java_app_wxen_vey_Bridge_run(
        JNIEnv* env,jobject,jbyteArray command) {
    jvalue arg{};arg.l=command;
    return fixture(env,"command","([B)[B",arg);
}
extern "C" JNIEXPORT jbyteArray JNICALL Java_app_wxen_vey_Bridge_takeDelta(
        JNIEnv* env,jobject,jbyteArray,jlong ticket,jboolean stage) {
    jvalue arg{};
    if(ticket>1){arg.j=ticket;return fixture(env,"ready","(J)[B",arg);}
    arg.z=stage;
    return fixture(env,"delta","(Z)[B",arg);
}
extern "C" JNIEXPORT jboolean JNICALL Java_app_wxen_vey_Bridge_claimDelta(
        JNIEnv*,jobject,jbyteArray,jlong) {std::abort();}
extern "C" JNIEXPORT void JNICALL Java_app_wxen_vey_Bridge_cancel(JNIEnv*,jclass,jbyteArray){}
extern "C" JNIEXPORT void JNICALL Java_app_wxen_vey_Bridge_discardPhoto(JNIEnv*,jclass){}
''',
}

with tempfile.TemporaryDirectory(prefix="vey-bridge-queue-") as tmp:
    work = Path(tmp)
    for name, contents in sources.items():
        (work / name).write_text(contents, encoding="utf-8")
    library = work / ("libvey.dylib" if system == "darwin" else "libvey.so")
    subprocess.run([os.environ.get("CXX", "c++"), "-std=c++17", "-fPIC", "-shared",
                    "-Wall", "-Wextra", "-Wpedantic", "-Werror",
                    "-I" + str(jdk / "include"), "-I" + str(jdk / "include" / system),
                    work / "bridge.cpp", "-o", library], cwd=work, check=True)
    subprocess.run([jdk / "bin/javac", "--release", "8", "-proc:none", "-encoding", "UTF-8",
                    "-d", work, bridge, *sorted(work.glob("*.java"))], cwd=work, check=True)
    for case in selected:
        result = subprocess.run([jdk / "bin/java", "-Xcheck:jni", "-XX:-UsePerfData",
                                 "-Djava.library.path=" + str(work), "-cp", work,
                                 "app.wxen.vey.QueueCheck", case], cwd=work, timeout=25,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        if result.returncode or "WARNING" in result.stdout or case + " passed" not in result.stdout:
            raise SystemExit("Bridge queue check failed for " + case + "\\n" + result.stdout)
        print(case + " passed")

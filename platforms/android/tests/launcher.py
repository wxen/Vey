#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Execute Launcher.java on a JDK using controlled PackageManager outcomes.

These doubles test the decision logic, not OEM UI behavior or icon-cache refresh.
"""
from pathlib import Path
from tempfile import TemporaryDirectory
import subprocess, json

ROOT=Path(__file__).resolve().parents[3]
JAVA=Path("platforms/android/src/app/wxen/vey/Launcher.java")
stubs={
"android/os/Build.java":'''package android.os;
public final class Build {public static final class VERSION {public static int SDK_INT=33;}}''',
"android/content/ComponentName.java":'''package android.content;
public final class ComponentName {
 public final String pkg,name;
 public ComponentName(String p,String n){pkg=p;name=n;}
 public String getClassName(){return name;}
}''',
"android/content/Context.java":'''package android.content;
import android.content.pm.PackageManager;
public final class Context {
 public final PackageManager pm;public Context(PackageManager p){pm=p;}
 public String getPackageName(){return "app.wxen.vey";}
 public PackageManager getPackageManager(){return pm;}
}''',
"android/content/Intent.java":'''package android.content;
public final class Intent {
 public static final String ACTION_MAIN="main",CATEGORY_HOME="home",CATEGORY_LAUNCHER="launcher";
 public String category,pkg;
 public Intent(String action){if(!ACTION_MAIN.equals(action))throw new AssertionError();}
 public Intent addCategory(String name){category=name;return this;}
 public Intent setPackage(String name){pkg=name;return this;}
}''',
"android/content/pm/ActivityInfo.java":'''package android.content.pm;
public final class ActivityInfo {
 public String name,packageName,targetActivity;
 public boolean exported=true, enabled=true;
 public int icon;
}''',
"android/content/pm/ResolveInfo.java":'''package android.content.pm;
public final class ResolveInfo { public ActivityInfo activityInfo;public ResolveInfo(ActivityInfo a){activityInfo=a;} }''',
"app/wxen/vey/MainActivity.java":'''package app.wxen.vey; public final class MainActivity {}''',
"android/content/pm/PackageManager.java":'''package android.content.pm;
import java.util.*;
import android.content.*;
public class PackageManager {
 public static final int MATCH_DEFAULT_ONLY=65536,MATCH_DISABLED_COMPONENTS=512;
 public static final int COMPONENT_ENABLED_STATE_DEFAULT=0, COMPONENT_ENABLED_STATE_ENABLED=1, COMPONENT_ENABLED_STATE_DISABLED=2, DONT_KILL_APP=1;
 public static final String[] NAMES={"Script","Fold","Bloom"};
 public static final String PKG="app.wxen.vey";
 public int[] states={0,0,0};
 public String condition="ok"; public int batches=0,reads=0;
 public boolean exactlyOne=true;
 public static final class ComponentEnabledSetting{
  public final ComponentName component; public final int state,flags;
  public ComponentEnabledSetting(ComponentName c,int s,int f){component=c;state=s;flags=f;}
 }
 public ResolveInfo resolveActivity(Intent i,int flags) {
  reads++;if (!"home".equals(i.category)||flags!=MATCH_DEFAULT_ONLY)throw new AssertionError();
  if("no-home".equals(condition))return null;
  ActivityInfo a=new ActivityInfo();
  a.packageName="chooser".equals(condition)?"android":"org.launcher.test";
  if("unexported-home".equals(condition))a.exported=false;
  if("disabled-home".equals(condition))a.enabled=false;
  return new ResolveInfo(a);
 }
 public ActivityInfo getActivityInfo(ComponentName c,int flags) throws Exception {
  reads++;if(flags!=MATCH_DISABLED_COMPONENTS||!PKG.equals(c.pkg))throw new AssertionError();
  int index=Arrays.asList(NAMES).indexOf(c.name.substring(PKG.length()+1));
  if(index<0 || (index==1&&condition.equals("missing-alias")))throw new Exception();
  return info(index,false);
 }
 private ActivityInfo info(int index,boolean resolved){
  ActivityInfo a=new ActivityInfo();a.packageName=PKG;a.name=PKG+"."+NAMES[index];
  a.icon=index+11; a.targetActivity=PKG+".MainActivity";
  if (index==1&&condition.equals("wrong-target"))a.targetActivity=PKG+".Unknown";
  if (index==2&&condition.equals("duplicate-icon"))a.icon=11;
  if (index==2&&condition.equals("missing-icon"))a.icon=0;
  if (index==2&&condition.equals("alias-restricted"))a.exported=false;
  if (resolved&&condition.equals("not-our-package"))a.packageName="different";
  if (resolved&&condition.equals("masked-icon"))a.icon=11;
  return a;
 }
 public boolean enabled(int i){return states[i]==1 || (states[i]==0&&i==0);}
 public String active(){
  String result="none";for(int i=0;i<3;i++)if(enabled(i)){if(!"none".equals(result))return "multiple";result=NAMES[i];}return result;
 }
 public List<ResolveInfo> queryIntentActivities(Intent i,int flags) {
  reads++;if (!"launcher".equals(i.category)||!PKG.equals(i.pkg)||flags!=0)throw new AssertionError();
  ArrayList<ResolveInfo> list=new ArrayList<>();
  for(int k=0;k<3;k++)if(enabled(k))list.add(new ResolveInfo(info(k,true)));
  return list;
 }
 public void setComponentEnabledSettings(List<ComponentEnabledSetting> batch) {
  batches++;
  if(batch.size()!=3)throw new AssertionError();
  if("deny".equals(condition))throw new SecurityException();
  boolean[] used={false,false,false};int[] next={0,0,0};
  for(ComponentEnabledSetting c:batch){
   int i=Arrays.asList(NAMES).indexOf(c.component.name.substring(PKG.length()+1));
   if(i<0||used[i]||c.flags!=DONT_KILL_APP||!PKG.equals(c.component.pkg)||c.state<0||c.state>2)throw new AssertionError();
   used[i]=true;next[i]=c.state;
  }
  states=next;
  exactlyOne&=!active().equals("none")&&!active().equals("multiple");
  if (condition.equals("after-write-failure")&&batches==1)throw new RuntimeException();
 }
}''',
"app/wxen/vey/Legacy.java":'''package app.wxen.vey;
import android.content.*;import android.content.pm.*;import android.os.*;
public final class Legacy {
 public static void main(String[] args){
   for(int api:new int[]{26,28,30,31,32}){
    Build.VERSION.SDK_INT=api;
    PackageManager pm=new PackageManager();
    Launcher a=new Launcher(new Context(pm));
    if(a.current()!=null||a.choose("Fold")||pm.batches!=0||pm.reads!=0||!"Script".equals(pm.active()))throw new AssertionError();
   }
   System.out.println("API 26,28,30,31,32: no PM calls or alias changes");
 }
}''',
"app/wxen/vey/Probe.java":'''package app.wxen.vey;
import android.content.*;import android.content.pm.*;import android.os.*;import java.util.*;
public final class Probe {
 static void log(String scenario,Object value) {System.out.println(scenario+"="+value);}
 static void verify(boolean ok) {if(!ok)throw new AssertionError();}
 static Launcher make(PackageManager pm){return new Launcher(new Context(pm));}
 public static void main(String[] args){

  for(int api:new int[]{33,34,35,36}) {
   Build.VERSION.SDK_INT=api;PackageManager pm=new PackageManager();Launcher a=make(pm);
   verify("Script".equals(a.current())&&!a.choose("unknown")&&pm.batches==0);
   verify(a.choose("Fold")&&"Fold".equals(pm.active())&&pm.batches==1);
   verify(a.choose("Fold")&&pm.batches==1);
   Launcher upgraded=make(pm);
   verify("Fold".equals(upgraded.current())&&upgraded.choose("Bloom"));
   verify("Bloom".equals(make(pm).current())&&a.choose("Script")&&pm.exactlyOne);
   verify(pm.batches==3&&"Script".equals(pm.active()));
   boolean defaults=Arrays.equals(pm.states,new int[]{0,0,0});
   verify(defaults);
   log("api"+api+"_restore",defaults?"manifest defaults":"explicit on/off overrides");
   pm.states=new int[]{0,0,0};verify("Script".equals(make(pm).current()));
  }
  for(String problem:new String[]{"no-home","chooser","disabled-home","unexported-home","missing-alias","wrong-target",
     "missing-icon","duplicate-icon","alias-restricted","not-our-package","none","multiple"}){
   PackageManager pm=new PackageManager();pm.condition=problem;
   if("none".equals(problem))pm.states=new int[]{2,2,2};
   if("multiple".equals(problem))pm.states=new int[]{1,1,2};
   Launcher a=make(pm);boolean hidden=a.current()==null;
   verify(hidden&&!a.choose("Bloom")&&pm.batches==0);
   log(problem,hidden?"hidden":"offered");
  }
  PackageManager denied=new PackageManager();denied.condition="deny";
  Launcher a=make(denied);verify(!a.choose("Bloom")&&denied.active().equals("Script"));
  log("post-denial",a.current()==null?"hidden":"still offered");
  verify(a.current()==null);
  PackageManager interrupted=new PackageManager();interrupted.condition="after-write-failure";
  verify(!make(interrupted).choose("Fold")&&interrupted.batches==2&&interrupted.active().equals("Script")&&interrupted.exactlyOne);
  log("rollback","previous Script recovered");
  PackageManager masked=new PackageManager();masked.condition="masked-icon";Launcher m=make(masked);
  boolean accepted=m.choose("Fold");log("masked-icon",accepted?"accepted":"rolled back");
  verify(!accepted&&masked.active().equals("Script")&&masked.exactlyOne);
  PackageManager downgrade=new PackageManager();downgrade.states=new int[]{2,1,2};
  Build.VERSION.SDK_INT=31;
  verify(make(downgrade).current()==null&&downgrade.batches==0);
  log("hypothetical_pre33_existing_fold",downgrade.active()+" remains, control hidden");
 }
}'''
}
results={}
with TemporaryDirectory() as tmp:
    tmp=Path(tmp)
    src=tmp/"src";source=[]
    for relative,data in stubs.items():
        file=src/relative;file.parent.mkdir(parents=True,exist_ok=True);file.write_text(data);source.append(file)
    dest=tmp/"classes"
    dest.mkdir()
    subprocess.run(["javac","-J-Djava.io.tmpdir="+str(tmp),"--release","8","-proc:none","-d",dest,*source,ROOT/JAVA],check=True)
    def run(name):
        return subprocess.check_output(["java","-Djava.io.tmpdir="+str(tmp),"-cp",dest,"app.wxen.vey."+name],text=True)
    results.update(line.split("=",1) for line in run("Probe").splitlines())
    # Prove that the older code path does not require the Android 13 class.
    (dest/'android/content/pm/PackageManager$ComponentEnabledSetting.class').unlink()
    results["olderApi"]=run("Legacy").strip()
print(json.dumps(results,indent=2))

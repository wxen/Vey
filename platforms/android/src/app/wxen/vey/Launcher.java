// SPDX-License-Identifier: MIT
package app.wxen.vey;

import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ActivityInfo;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;
import android.os.Build;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Set;

/** Present only when the resolver and all app aliases expose a consistent state. */
final class Launcher {
    private static final String[] NAMES = {"Script","Fold","Bloom"};
    private final String application;
    private final PackageManager manager;
    private boolean unavailable;

    Launcher(Context context) {
        application = context.getPackageName();
        manager = context.getPackageManager();
    }

    private static ComponentName component(String application, String name) {
        return new ComponentName(application,application+"."+name);
    }

    private static boolean known(String name) {
        for (String candidate : NAMES) if(candidate.equals(name))return true;
        return false;
    }

    String current() {
        if (Build.VERSION.SDK_INT < 33 || unavailable) return null;
        try {
            Intent home = new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME);
            ResolveInfo resolver = manager.resolveActivity(home,PackageManager.MATCH_DEFAULT_ONLY);
            ActivityInfo launcher=resolver==null ? null : resolver.activityInfo;
            if (launcher==null || launcher.packageName==null || launcher.packageName.isEmpty()
                    || "android".equals(launcher.packageName) || !launcher.exported || !launcher.enabled)
                return null;
            Intent intent = new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
                    .setPackage(application);
            List<ResolveInfo> entries = manager.queryIntentActivities(intent,0);
            if (entries == null || entries.size()!=1 || entries.get(0)==null) return null;
            ActivityInfo selected = entries.get(0).activityInfo;
            if (selected==null || !application.equals(selected.packageName)) return null;
            Set<Integer> resources=new HashSet<>();
            String result=null;
            for (String name : NAMES) {
                ComponentName alias=component(application,name);
                ActivityInfo info=manager.getActivityInfo(alias,PackageManager.MATCH_DISABLED_COMPONENTS);
                if (!MainActivity.class.getName().equals(info.targetActivity) || !info.exported
                        || !application.equals(info.packageName) || !alias.getClassName().equals(info.name)
                        || info.icon==0 || !resources.add(info.icon)) return null;
                if (alias.getClassName().equals(selected.name) && selected.icon==info.icon) result=name;
            }
            return result;
        } catch (Exception ignored) {return null;}
    }

    boolean choose(String selected) {
        if (Build.VERSION.SDK_INT < 33 || !known(selected)) return false;
        String previous = current();
        if (previous == null) return false;
        if (previous.equals(selected)) return true;
        try {
            Api33.apply(manager,application,selected);
            if (selected.equals(current())) return true;
        } catch (RuntimeException ignored) {
            // Batch changes are atomic. Verify the old assignment before recovery.
        }
        if (!previous.equals(current())) {
            try {Api33.apply(manager,application,previous);} catch (RuntimeException ignored) {}
        }
        // Do not keep offering a feature after denial or an inconsistent refresh.
        unavailable=true;
        return false;
    }

    // Keep newer API references off the pre-33 path.
    private static final class Api33 {
        private static void apply(PackageManager manager,String application,String selected) {
            List<PackageManager.ComponentEnabledSetting> batch = new ArrayList<>();
            for (String name : NAMES) {
                // Returning to Script removes overrides and follows the stable
                // manifest defaults during further installs and restores.
                int state = "Script".equals(selected) ? PackageManager.COMPONENT_ENABLED_STATE_DEFAULT
                        : selected.equals(name) ? PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                        : PackageManager.COMPONENT_ENABLED_STATE_DISABLED;
                batch.add(new PackageManager.ComponentEnabledSetting(component(application,name),state,
                        PackageManager.DONT_KILL_APP));
            }
            manager.setComponentEnabledSettings(batch);
        }
    }
}

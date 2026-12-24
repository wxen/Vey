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
import java.util.List;

/** Never disable the only launcher entry in a separate package-manager call. */
final class Launcher {
    private static final String[] NAMES = {"Script","Fold","Bloom"};
    private final Context context;
    private final PackageManager manager;

    Launcher(Context context) {
        this.context = context;
        manager = context.getPackageManager();
    }

    private ComponentName component(String name) {
        return new ComponentName(context.getPackageName(),context.getPackageName()+"."+name);
    }

    String current() {
        if (Build.VERSION.SDK_INT < 33) return null;
        try {
            Intent home = new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME);
            ResolveInfo launcher = manager.resolveActivity(home,PackageManager.MATCH_DEFAULT_ONLY);
            if (launcher == null || launcher.activityInfo == null ||
                    "android".equals(launcher.activityInfo.packageName)) return null;
            for (String name : NAMES) {
                ActivityInfo info = manager.getActivityInfo(component(name),PackageManager.MATCH_DISABLED_COMPONENTS);
                if (!MainActivity.class.getName().equals(info.targetActivity) || !info.exported || info.icon == 0)
                    return null;
            }
            Intent intent = new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
                    .setPackage(context.getPackageName());
            List<ResolveInfo> entries = manager.queryIntentActivities(intent,0);
            if (entries.size() != 1) return null;
            for (String name : NAMES) if (component(name).getClassName().equals(entries.get(0).activityInfo.name))
                return name;
        } catch (Exception ignored) {}
        return null;
    }

    boolean choose(String selected) {
        if (Build.VERSION.SDK_INT < 33) return false;
        String previous = current();
        if (previous == null) return false;
        if (previous.equals(selected)) return true;
        boolean valid = false;
        for (String name : NAMES) valid |= name.equals(selected);
        if (!valid) return false;
        try {
            apply(selected);
            if (selected.equals(current())) return true;
            apply(previous);
        } catch (RuntimeException ignored) {
            // The package manager commits all entries atomically or none.
            if (!previous.equals(current())) {
                try {apply(previous);} catch (RuntimeException unavailable) {}
            }
        }
        return false;
    }

    private void apply(String selected) {
        List<PackageManager.ComponentEnabledSetting> batch = new ArrayList<>();
        for (String name : NAMES) {
            int state = selected.equals(name) ? PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                                              : PackageManager.COMPONENT_ENABLED_STATE_DISABLED;
            batch.add(new PackageManager.ComponentEnabledSetting(component(name),state,
                    PackageManager.DONT_KILL_APP));
        }
        manager.setComponentEnabledSettings(batch);
    }
}

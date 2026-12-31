package io.github.devadathanbijunath.lapdoc;

import android.annotation.TargetApi;
import android.app.ActivityManager;
import android.app.AppOpsManager;
import android.app.usage.StorageStatsManager;
import android.app.usage.UsageEvents;
import android.app.usage.UsageStatsManager;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;
import android.os.BatteryManager;
import android.os.Build;
import android.os.Environment;
import android.os.Handler;
import android.os.Looper;
import android.os.PowerManager;
import android.os.Process;
import android.os.ResultReceiver;
import android.os.StatFs;
import android.os.SystemClock;
import android.provider.Settings;
import android.webkit.WebView;
import java.io.File;
import java.util.Collections;
import java.util.List;
import java.util.Locale;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

/** Reads the phone. Changes nothing. Each part may fail by itself, and then stays unknown. */
final class Reader {
    private Reader() { }
    interface Told { void done(int part); }      // 0 storage and memory, 1 Google and WebView, 2 apps
    interface Part { void read() throws Exception; }
    private static void part(Part p) { try { p.read(); } catch (Throwable unknown) { } }

    static Facts read(Context c, long built, Told told) {
        Facts f = new Facts(); PackageManager pm = c.getPackageManager();
        String brand = Build.MANUFACTURER == null ? "" : Build.MANUFACTURER, model = Build.MODEL == null ? "" : Build.MODEL;
        f.model = model.toLowerCase(Locale.US).startsWith(brand.toLowerCase(Locale.US)) || brand.isEmpty() ? model : Character.toUpperCase(brand.charAt(0)) + brand.substring(1) + " " + model;
        f.sdk = Build.VERSION.SDK_INT; f.release = Build.VERSION.RELEASE; f.only32 = Build.SUPPORTED_64_BIT_ABIS.length == 0;
        if (f.sdk >= 23) f.patch = Build.VERSION.SECURITY_PATCH;
        f.clockWrong = System.currentTimeMillis() < Math.max(built, Build.TIME) - 2 * Rules.DAY;
        f.daysOn = SystemClock.elapsedRealtime() / (double) Rules.DAY;

        part(() -> { StatFs s = new StatFs(Environment.getDataDirectory().getPath()); f.free = s.getAvailableBytes(); f.total = s.getTotalBytes(); });
        part(() -> f.storageLow = c.registerReceiver(null, new IntentFilter(Intent.ACTION_DEVICE_STORAGE_LOW)) != null);
        part(() -> { ActivityManager.MemoryInfo m = new ActivityManager.MemoryInfo(); ((ActivityManager) c.getSystemService(Context.ACTIVITY_SERVICE)).getMemoryInfo(m); f.memoryFree = m.availMem; f.memoryLow = m.lowMemory; f.memory = m.totalMem; });
        part(() -> {
            Intent b = c.registerReceiver(null, new IntentFilter(Intent.ACTION_BATTERY_CHANGED)); if (b == null) return;
            int t = b.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, 0), h = b.getIntExtra(BatteryManager.EXTRA_HEALTH, 0);
            if (t > 0) f.heat = t / 10.0;
            if (h > BatteryManager.BATTERY_HEALTH_UNKNOWN) f.batteryBad = h == BatteryManager.BATTERY_HEALTH_DEAD || h == BatteryManager.BATTERY_HEALTH_OVER_VOLTAGE || h == BatteryManager.BATTERY_HEALTH_UNSPECIFIED_FAILURE;
        });
        PowerManager power = (PowerManager) c.getSystemService(Context.POWER_SERVICE);
        part(() -> f.saver = power.isPowerSaveMode());
        part(() -> { if (f.sdk >= 29) f.thermal = power.getCurrentThermalStatus(); });
        part(() -> f.forgetsApps = Settings.Global.getInt(c.getContentResolver(), Settings.Global.ALWAYS_FINISH_ACTIVITIES, 0) != 0);

        told.done(0);
        part(() -> google(f, pm));
        web(c, f, pm);
        told.done(1);
        part(() -> f.canSeeUse = canSeeUse(c));
        part(() -> apps(c, f, pm));
        Runtime.getRuntime().gc();      // reading every app's name opens every app's file; let go of them
        told.done(2);
        return f;
    }

    private static void google(Facts f, PackageManager pm) {
        try { PackageInfo p = pm.getPackageInfo("com.google.android.gms", 0); f.googleUpdated = p.lastUpdateTime; f.google = p.applicationInfo.enabled ? Facts.Web.WORKS : Facts.Web.OFF; }
        catch (PackageManager.NameNotFoundException none) { f.google = Facts.Web.MISSING; }
    }

    /** Which app provides WebView here, and does it work? */
    private static void web(Context c, Facts f, PackageManager pm) {
        PackageInfo[] p = {null};
        part(() -> { if (f.sdk >= 26) p[0] = WebView.getCurrentWebViewPackage(); });
        // On Android 7, Chrome does this job unless it is turned off, and the separate WebView app sleeps.
        if (f.sdk == 24 || f.sdk == 25) part(() -> { PackageInfo chrome = pm.getPackageInfo("com.android.chrome", 0); if (chrome.applicationInfo.enabled) p[0] = chrome; });
        for (String id : new String[]{"com.google.android.webview", "com.android.webview"}) if (p[0] == null && f.sdk < 26) part(() -> p[0] = pm.getPackageInfo(id, 0));
        if (p[0] != null) {
            f.webId = p[0].packageName; f.webVersion = p[0].versionName; f.webUpdated = p[0].lastUpdateTime;
            part(() -> f.webMajor = Integer.parseInt(f.webVersion.split("\\.")[0]));
        }
        CountDownLatch done = new CountDownLatch(1); int[] said = {-1};
        try {
            ResultReceiver ear = new ResultReceiver(new Handler(Looper.getMainLooper())) { @Override protected void onReceiveResult(int code, android.os.Bundle b) { said[0] = code; done.countDown(); } };
            c.startService(new Intent(c, WebTest.class).putExtra("to", plain(ear)));
            boolean answered = done.await(15, TimeUnit.SECONDS);
            f.web = said[0] == 1 ? Facts.Web.WORKS : Facts.Web.BROKEN;
            if (!answered && f.memoryLow) f.web = Facts.Web.UNKNOWN;      // perhaps only too slow
        } catch (Throwable couldNotAsk) { f.web = Facts.Web.UNKNOWN; }
        if (f.web == Facts.Web.BROKEN && f.sdk < 24) {
            if (p[0] == null) f.web = Facts.Web.MISSING; else if (!p[0].applicationInfo.enabled) f.web = Facts.Web.OFF;
        } else if (f.web == Facts.Web.BROKEN && p[0] == null && f.sdk >= 26) { f.web = Facts.Web.MISSING; }
        if (f.webId == null) f.webId = "com.google.android.webview";
    }
    /** The other process doesn't know this class, only Android's own. */
    private static ResultReceiver plain(ResultReceiver r) {
        android.os.Parcel p = android.os.Parcel.obtain(); r.writeToParcel(p, 0); p.setDataPosition(0);
        ResultReceiver out = ResultReceiver.CREATOR.createFromParcel(p); p.recycle(); return out;
    }

    static boolean canSeeUse(Context c) {
        AppOpsManager ops = (AppOpsManager) c.getSystemService(Context.APP_OPS_SERVICE);
        return ops.checkOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), c.getPackageName()) == AppOpsManager.MODE_ALLOWED;
    }

    private static void apps(Context c, Facts f, PackageManager pm) {
        List<ResolveInfo> all = pm.queryIntentActivities(new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER), 0);
        Rules.Visits visits = new Rules.Visits();
        for (ResolveInfo r : all) { visits.starts.add(r.activityInfo.packageName + "/" + r.activityInfo.name); if (r.activityInfo.targetActivity != null) visits.starts.add(r.activityInfo.packageName + "/" + r.activityInfo.targetActivity); }
        for (ResolveInfo r : pm.queryIntentActivities(new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME), 0)) if (!r.activityInfo.packageName.equals("com.android.settings")) visits.homes.add(r.activityInfo.packageName);
        if (f.canSeeUse) part(() -> visits(c, visits));
        for (ResolveInfo r : all) {
            ApplicationInfo i = r.activityInfo.applicationInfo; if (i.packageName.equals(c.getPackageName())) continue;
            boolean seen = false; for (Facts.App a : f.apps) if (a.id.equals(i.packageName)) seen = true;
            if (seen) continue;
            Facts.App a = new Facts.App(String.valueOf(r.loadLabel(pm)), i.packageName);
            a.removable = (i.flags & ApplicationInfo.FLAG_SYSTEM) == 0; a.onCard = (i.flags & ApplicationInfo.FLAG_EXTERNAL_STORAGE) != 0;
            part(() -> a.updated = pm.getPackageInfo(i.packageName, 0).lastUpdateTime);
            part(() -> a.fromStore = fromStore(f.sdk, pm, i.packageName));
            a.bytes = size(i.sourceDir); if (i.splitSourceDirs != null) for (String s : i.splitSourceDirs) a.bytes += size(s);
            if (f.canSeeUse && f.sdk >= 26) part(() -> a.bytes = Math.max(a.bytes, fullSize(c, i)));
            int[] v = visits.of.get(i.packageName); if (v != null) { a.opened = v[0]; a.closedAtOnce = v[1]; }
            f.apps.add(a);
        }
        Collections.sort(f.apps, (x, y) -> x.name.compareToIgnoreCase(y.name));
    }
    private static long size(String path) { return path == null ? 0 : new File(path).length(); }
    @SuppressWarnings("deprecation") private static Boolean fromStore(int sdk, PackageManager pm, String id) throws Exception {
        String by = sdk >= 30 ? pm.getInstallSourceInfo(id).getInstallingPackageName() : pm.getInstallerPackageName(id);
        // Other shops exist, and are fine. Only "somebody opened a file" is worth a remark.
        return by != null && !by.contains("packageinstaller") && !by.equals("com.android.shell");
    }
    @TargetApi(26) private static long fullSize(Context c, ApplicationInfo i) throws Exception {
        android.app.usage.StorageStats s = ((StorageStatsManager) c.getSystemService(Context.STORAGE_STATS_SERVICE)).queryStatsForPackage(i.storageUuid, i.packageName, Process.myUserHandle());
        return s.getAppBytes() + s.getDataBytes();
    }
    /** The last week's screens, in order. Rules.Visits decides which of them were an app closing by itself. */
    @SuppressWarnings("deprecation") private static void visits(Context c, Rules.Visits out) {
        long now = System.currentTimeMillis();
        UsageEvents all = ((UsageStatsManager) c.getSystemService(Context.USAGE_STATS_SERVICE)).queryEvents(now - 7 * Rules.DAY, now); UsageEvents.Event e = new UsageEvents.Event();
        while (all.hasNextEvent()) { all.getNextEvent(e); if (e.getEventType() == UsageEvents.Event.MOVE_TO_FOREGROUND) out.see(e.getPackageName(), e.getClassName(), e.getTimeStamp()); }
    }
}

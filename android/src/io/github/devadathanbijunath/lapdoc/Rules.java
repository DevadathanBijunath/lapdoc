package io.github.devadathanbijunath.lapdoc;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Locale;

/** Turns facts into one plain answer, and one app's crash into steps to try. No Android in here, so every case can be tested. */
final class Rules {
    static final long GB = 1000L * 1000 * 1000, MB = 1000L * 1000, DAY = 86400000L;      // phones count storage this way
    static final int PROBLEM = 40;
    enum Sure { MAYBE, LIKELY, SURE }
    enum Do { NONE, STORAGE, STORE, APP_INFO, CLOCK, UPDATE, DEVELOPER, BATTERY, TEST_APP, REMOVE, FEWER_ADS, MOTION, BACKGROUND, LIMIT, SETTINGS }

    static final class Finding {
        final String cause, title, why; final int weight; final Sure sure; final Do act; final String on, button;
        Finding(String cause, String title, String why, int weight, Sure sure, Do act, String on, String button) { this.cause = cause; this.title = title; this.why = why; this.weight = weight; this.sure = sure; this.act = act; this.on = on; this.button = button; }
        boolean isProblem() { return weight >= PROBLEM; }
    }
    static final class Answer {
        String headline, why, doubt, mood; Finding lead; final List<Finding> more = new ArrayList<>(), small = new ArrayList<>(); final List<String> fine = new ArrayList<>(), missing = new ArrayList<>();
    }
    static final class Step { final String title, text, button; final Do act; final String on; Step(String title, String text, Do act, String on, String button) { this.title = title; this.text = text; this.act = act; this.on = on; this.button = button; } }

    static String size(long b) { return b >= GB ? String.format(Locale.US, b >= 10 * GB ? "%.0f GB" : "%.1f GB", b / (double) GB) : Math.round(b / (double) MB) + " MB"; }
    static String memory(long b) { return String.format(Locale.US, "%.0f GB", Math.ceil(b / 1073741824.0)); }      // the number on the box

    static int year(int sdk) { int[] y = {2014, 2015, 2015, 2016, 2016, 2017, 2017, 2018, 2019, 2020, 2021, 2022, 2022, 2023, 2024, 2025}; return sdk < 21 ? 2013 : y[Math.min(sdk - 21, y.length - 1)]; }
    /** The last web part Google made for an old Android. 0 means it still gets new ones, as far as this list knows. */
    static int lastWeb(int sdk) { return sdk <= 22 ? 95 : sdk == 23 ? 106 : sdk <= 25 ? 119 : sdk <= 28 ? 138 : 0; }

    static Answer diagnose(Facts f, long now) {
        List<Finding> all = new ArrayList<>(); Answer a = new Answer();

        if (f.free == null || f.total == null) a.missing.add("Storage"); else {
            boolean none = f.storageLow || f.free < 500 * MB, tight = f.free < 1500 * MB, low = f.free < 3 * GB && f.free < f.total / 10;
            String has = "Only " + size(f.free) + " is free out of " + size(f.total) + ". ";
            if (none) all.add(new Finding("storage", "Your phone is full", has + "With no room left, apps can close as soon as you open them, and updates fail.", 95, Sure.SURE, Do.STORAGE, null, "See what takes up space"));
            else if (tight) all.add(new Finding("storage", "Your phone is almost full", has + "Apps need spare room to open and to update.", 72, Sure.LIKELY, Do.STORAGE, null, "See what takes up space"));
            else if (low) all.add(new Finding("storage", "Space is getting low", has + "It isn't a problem yet.", 38, Sure.MAYBE, Do.STORAGE, null, "See what takes up space"));
            else a.fine.add("Storage");
        }

        String many = "Many apps use it, and can close the moment they open without it.";
        int last = lastWeb(f.sdk); boolean newest = last > 0 && f.webMajor >= last;
        switch (f.web) {
            case BROKEN: all.add(new Finding("web", "A part that many apps need is broken", "It's called WebView, and it shows web pages inside apps. I just tested it and it didn't work. " + many, 90, Sure.LIKELY, newest ? Do.APP_INFO : Do.STORE, f.webId, newest ? "Open its settings" : "Update it")); break;
            case OFF: all.add(new Finding("web", "A part that many apps need is turned off", "It's called WebView, and it shows web pages inside apps. " + many, 90, Sure.LIKELY, Do.APP_INFO, f.webId, "Turn it on")); break;
            case MISSING: all.add(new Finding("web", "A part that many apps need is missing", "It's called WebView, and it shows web pages inside apps. " + many, 90, Sure.LIKELY, Do.STORE, "com.google.android.webview", "Get it")); break;
            case WORKS:
                if (!newest && f.webUpdated > 0 && now - f.webUpdated > 365 * DAY) all.add(new Finding("webOld", "A part that many apps need is old", "It's called WebView. It works, but it was last updated " + ago(now - f.webUpdated) + ". New apps can trip over an old one.", 52, Sure.MAYBE, Do.STORE, f.webId, "Update it"));
                else a.fine.add("The web part apps use"); break;
            default: a.missing.add("The web part apps use");
        }
        switch (f.google) {
            case OFF: all.add(new Finding("google", "Google Play services is turned off", "Most apps from the Play Store lean on it, and some close without it.", 84, Sure.LIKELY, Do.APP_INFO, "com.google.android.gms", "Turn it on")); break;
            case MISSING: all.add(new Finding("google", "This phone has no Google Play services", "Some apps need it and close without it. Some phones are sold without it, so that may be normal here.", 45, Sure.MAYBE, Do.NONE, null, null)); break;
            case WORKS: a.fine.add("Google Play services"); break;
            default: a.missing.add("Google Play services");
        }

        for (Facts.App p : f.apps) if (p.opened >= 3 && p.closedAtOnce * 10 >= p.opened * 7)
            all.add(new Finding("app:" + p.id, "Does " + p.name + " close by itself?", "In the last week, " + p.closedAtOnce + " of the " + p.opened + " times it was opened, the home screen was back within 3 seconds. That's normal if you left it yourself. I can't tell the difference.", 34, Sure.MAYBE, Do.TEST_APP, p.id, "Test " + p.name));
        if (!f.canSeeUse) a.missing.add("Which apps close straight away");

        if (f.clockWrong) all.add(new Finding("clock", "The date is wrong", "Apps can't sign in or connect safely when the phone thinks it's another year.", 80, Sure.SURE, Do.CLOCK, null, "Fix the date")); else a.fine.add("Date");
        if (f.forgetsApps) all.add(new Finding("forget", "A hidden setting closes apps when you leave them", "It's called \"Don't keep activities\", in the developer settings. It's meant for people who make apps.", 64, Sure.SURE, Do.DEVELOPER, null, "Open that setting"));

        if (f.memory == null) a.missing.add("Memory"); else {
            boolean small = f.memory <= 2200 * MB;
            if (f.memoryLow) all.add(new Finding("memory", "Memory is full right now", "Android has to close apps to make room." + (small ? " This phone has " + memory(f.memory) + " of memory, which is small for today's apps." : ""), 70, Sure.LIKELY, Do.NONE, null, null));
            else if (small) all.add(new Finding("memory", "It has little memory for today's apps", "This phone has " + memory(f.memory) + ". Big apps and games may close by themselves. Smaller \"Lite\" or \"Go\" versions work better.", 44, Sure.MAYBE, Do.NONE, null, null));
            else a.fine.add("Memory");
        }
        if (f.sdk > 0 && f.sdk <= 27) all.add(new Finding("android", "Its Android is old", "It has Android " + f.release + ", from " + year(f.sdk) + ". Some new apps no longer work on it, even when the store lets you install them.", f.sdk <= 25 ? 56 : 42, Sure.MAYBE, Do.UPDATE, null, "Look for an update"));
        else if (f.sdk > 0) a.fine.add("Android version");

        if (f.thermal != null && f.thermal >= 3 || f.heat != null && f.heat >= 45) all.add(new Finding("hot", "It's too hot", (f.heat != null ? "The battery is at " + Math.round(f.heat) + "°C. " : "") + "A hot phone slows itself down. Take it off the charger and let it cool.", 74, Sure.SURE, Do.NONE, null, null));
        else if (f.heat == null && f.thermal == null) a.missing.add("Heat"); else a.fine.add("Heat");
        if (f.batteryBad == null) a.missing.add("Battery"); else if (f.batteryBad) all.add(new Finding("battery", "The battery reports a fault", "A failing battery can make a phone slow or switch off. A repair shop can check it.", 58, Sure.LIKELY, Do.NONE, null, null)); else a.fine.add("Battery");
        if (f.saver) all.add(new Finding("saver", "Battery saver is on", "The phone holds itself back to save battery.", 32, Sure.LIKELY, Do.BATTERY, null, "Open battery settings"));
        if (f.daysOn >= 10) all.add(new Finding("restart", "It hasn't restarted in " + (int) f.daysOn + " days", "A restart clears out things that got stuck. Hold the power button and choose Restart.", 30, Sure.MAYBE, Do.NONE, null, null));
        int cards = 0; for (Facts.App p : f.apps) if (p.onCard) cards++;
        if (cards > 0) all.add(new Finding("card", (cards == 1 ? "1 app is" : cards + " apps are") + " on the memory card", "A slow or worn-out card makes apps slow, and can make them close.", 36, Sure.MAYBE, Do.STORAGE, null, "Open storage"));

        Collections.sort(all, (x, y) -> y.weight - x.weight);
        for (Finding x : all) if (a.lead == null && x.isProblem()) a.lead = x; else (x.isProblem() ? a.more : a.small).add(x);
        if (a.lead != null) {
            a.headline = a.lead.title; a.why = a.lead.why; a.mood = a.lead.weight >= 85 ? "very_sick" : a.lead.weight >= 60 ? "sick" : "tired";
            a.doubt = a.lead.sure == Sure.MAYBE ? "This could be the reason, but I'm not certain." : a.lead.sure == Sure.LIKELY ? "This is probably the main reason." : null;
        } else if (f.free == null || f.memory == null || f.web == Facts.Web.UNKNOWN) { a.headline = "I'm not sure"; a.why = "I couldn't check enough to give you an honest answer."; a.mood = "tired"; }
        else { a.headline = "I found nothing wrong"; a.why = "If one app keeps closing, test that app and I'll go through it with you."; a.mood = "healthy"; }
        return a;
    }
    static String ago(long ms) { long m = ms / (30 * DAY); return m >= 24 ? m / 12 + " years ago" : m >= 12 ? "over a year ago" : m > 1 ? m + " months ago" : "lately"; }

    /** What to try for one app that closes by itself, most useful first. After each one the person tries the app again. */
    static List<Step> steps(Facts.App p, Facts f, Answer phone) {
        List<Step> s = new ArrayList<>(); List<Finding> causes = new ArrayList<>(); if (phone.lead != null) causes.add(phone.lead); causes.addAll(phone.more);
        for (Finding x : causes) if (x.weight >= 60 && (x.cause.equals("storage") || x.cause.equals("web") || x.cause.equals("google") || x.cause.equals("clock") || x.cause.equals("memory") || x.cause.equals("forget")))
            s.add(new Step(x.title, x.why + (x.act == Do.NONE ? " Restart the phone, then try " + p.name + " before opening anything else." : ""), x.act, x.on, x.button));
        if (f.web == Facts.Web.BROKEN && f.webId != null) s.add(new Step("Undo the last WebView update", "If updating didn't help, the update itself may be the broken part. On the next screen, open the menu in the corner and choose \"Uninstall updates\". Then restart the phone.", Do.APP_INFO, f.webId, "Open its settings"));
        if (Boolean.FALSE.equals(p.fromStore) && p.removable) s.add(new Step("Get it from the Play Store", "This copy of " + p.name + " didn't come from the Play Store. A copy made for another kind of phone closes as soon as it opens. Remove it, then install it from the store.", Do.STORE, p.id, "Open the Play Store"));
        if (p.onCard) s.add(new Step("Move it off the memory card", p.name + " is on the memory card. On the next screen, choose Storage, then Change, and pick the phone's own storage.", Do.APP_INFO, p.id, "Open its settings"));
        s.add(new Step("Restart the phone", "It sounds too simple, but it often works. Hold the power button and choose Restart. Then come back here and test " + p.name + " again.", Do.NONE, null, null));
        s.add(new Step("Update " + p.name, "The people who make it may have fixed this already.", Do.STORE, p.id, "Open the Play Store"));
        for (Finding x : causes) if (x.cause.equals("webOld")) s.add(new Step("Update WebView", x.why, x.act, x.on, x.button));
        s.add(new Step("Clear its cache", "On the next screen, choose Storage, then \"Clear cache\". That only removes temporary files. Don't choose \"Clear storage\" or \"Clear data\": that removes what you saved in the app.", Do.APP_INFO, p.id, "Open its settings"));
        if (p.removable) s.add(new Step("Remove it and install it again", "Removing " + p.name + " also deletes what it saved on this phone. Make sure you can sign in again, or that you don't need what's in it.", Do.REMOVE, p.id, "Remove " + p.name));
        return s;
    }
    static final String AD_ADDRESS = "dns.adguard-dns.com";
    /** Things that really can make a phone feel faster. No "boosters", and nothing that isn't there to switch off. */
    static List<Step> faster(Facts f) {
        List<Step> s = new ArrayList<>();
        if (f.free != null && f.total != null && (f.storageLow || f.free < 3 * GB && f.free < f.total / 10)) s.add(new Step("Make some room", "Only " + size(f.free) + " is free. A nearly full phone gets slow. Start with videos and apps you don't use.", Do.STORAGE, null, "See what takes up space"));
        if (f.saver) s.add(new Step("Turn off battery saver", "It slows the phone down on purpose. Keep it for when the battery is low.", Do.BATTERY, null, "Open battery settings"));
        if (f.sdk >= 28) s.add(new Step("See fewer ads", "Android can stop many ads in games, apps and websites, so there is less to load. It won't stop ads in YouTube, Instagram or Facebook.\n\nI'll copy an address for you. In the next screen, find \"Private DNS\". It may be under more connection settings. Choose the provider hostname and paste it.\n\nThe address belongs to AdGuard, a company that blocks ads. It will be able to see which sites and services your phone looks up. If something stops working, set it back to Automatic.", Do.FEWER_ADS, null, "Copy it and open settings"));
        else if (f.sdk > 0) s.add(new Step("See fewer ads", "This Android has no setting for it. A web browser that blocks ads can still help on websites, if the Play Store has one that works on this phone.", Do.NONE, null, null));
        if (f.sdk >= 28) s.add(new Step("Turn off moving effects", "Screens then open at once instead of sliding in. The phone feels quicker. In the next screen, look for \"Remove animations\".", Do.MOTION, null, "Open accessibility settings"));
        if (f.sdk >= 28) s.add(new Step("Stop apps working in the background", "Apps you rarely open can still use memory and battery. In the next screen, look for \"Background usage limits\" or \"App battery usage\", and restrict those apps. Leave messaging and alarm apps alone, or their alerts may come late.", Do.BACKGROUND, null, "Open battery settings"));
        if (f.memory != null && f.memory <= 3300 * MB) s.add(new Step("Keep fewer apps open in the background", "This phone has " + memory(f.memory) + " of memory, so this can leave more for the app you're using. It won't fix an app that closes for another reason.\n\nThe setting is in a hidden menu. If I open \"About phone\", tap \"Build number\" 7 times. On some phones it's under \"Software information\", or you tap the system version instead. Then come back here and press the button again.\n\nIn \"Developer options\", find \"Background process limit\" and choose \"At most 1 process\". Leave everything else there alone. Don't choose \"No background processes\": messages and alarms could come late.\n\nApps will open more slowly when you switch between them. If something gets worse, choose \"Standard limit\". A restart may also set it back.", Do.LIMIT, null, "Open the setting"));
        s.add(new Step("Ads from the phone itself", "Some phone makers put ads in their own apps, on the lock screen or in notifications. You can often turn them off.\n\nIn Settings, search for \"ads\", then \"recommendations\". Turn off what you find. Then look in the settings of the maker's own apps, such as its browser, file manager and themes.\n\nIf one of those apps still shows ads and you never use it, open its page in Settings and choose Uninstall or Disable, if the phone lets you. Leave apps alone if you don't know what they do.", Do.SETTINGS, null, "Open settings"));
        s.add(new Step("If a game stutters", "Open the game's own settings. Set the graphics to low and the frame rate to 30. Close other apps first, and don't play while charging: a hot phone slows itself down.", Do.NONE, null, null));
        if (f.memory != null && f.memory <= 3300 * MB) s.add(new Step("Use smaller apps", "This phone has " + memory(f.memory) + " of memory. Look for \"Lite\" or \"Go\" versions in the Play Store, or use the website instead of the app.", Do.NONE, null, null));
        if (f.daysOn >= 5) s.add(new Step("Restart it", "It has been on for " + (int) f.daysOn + " days. Hold the power button and choose Restart.", Do.NONE, null, null));
        s.add(new Step("Remove apps you don't use", "They take up space, and some keep running. Drag big ones off the bunny's head on the first page, or remove them in Settings.", Do.STORAGE, null, "Open storage"));
        s.add(new Step("Skip the \"booster\" apps", "Apps that promise to clean memory rarely help, and many show ads themselves. Android looks after memory on its own.", Do.NONE, null, null));
        return s;
    }
    static String giveUp(Facts.App p, Facts f) {
        boolean old = f.sdk > 0 && f.sdk <= 27, small = f.memory != null && f.memory <= 2200 * MB;
        String why = old && small ? "This phone has old Android and little memory, so " + p.name + " may simply need a newer phone." : old ? p.name + " may need a newer Android than this phone can have." : small ? p.name + " may need more memory than this phone has." : "The fault may be in " + p.name + " itself.";
        return why + " You can try its website in your browser, or look for a \"Lite\" version in the Play Store.";
    }

    /** Plain text to send to someone who helps. No accounts, no numbers that identify the phone. */
    static String report(Facts f, Answer a, List<String> tested) {
        StringBuilder s = new StringBuilder("LapDoc checked my phone\n\n" + a.headline + "\n" + a.why + "\n");
        for (Finding x : a.more) s.append("\nAlso: ").append(x.title).append(". ").append(x.why);
        if (!a.more.isEmpty()) s.append("\n");
        for (String t : tested) s.append("\n").append(t);
        if (!tested.isEmpty()) s.append("\n");
        s.append("\nPhone: ").append(f.model).append("\nAndroid ").append(f.release).append(f.patch == null || f.patch.isEmpty() ? "" : ", security update " + f.patch).append(f.only32 ? ", 32-bit" : "");
        if (f.free != null) s.append("\nFree space: ").append(size(f.free)).append(" of ").append(size(f.total));
        if (f.memory != null) s.append("\nMemory: ").append(memory(f.memory));
        s.append("\nWebView: ").append(f.web.name().toLowerCase(Locale.US)).append(f.webVersion == null ? "" : ", version " + f.webVersion);
        if (!a.missing.isEmpty()) s.append("\nCouldn't check: ").append(join(a.missing));
        return s.toString();
    }
    static String low(String s) { return s.startsWith("Google") || s.startsWith("Android") ? s : Character.toLowerCase(s.charAt(0)) + s.substring(1); }
    static String join(List<String> l) { StringBuilder s = new StringBuilder(); for (String x : l) s.append(s.length() == 0 ? x : ", " + low(x)); return s + "."; }

    /** Counts how often an app was opened from the home screen, and how often the home screen was back within three seconds.
     *  Pop-ups (a caller's name, a recorder's buttons) and hops from one app to another are short too, but they are not crashes. */
    static final class Visits {
        final java.util.Set<String> starts = new java.util.HashSet<>(), homes = new java.util.HashSet<>();     // "app/first screen", and the home screens
        final java.util.Map<String, int[]> of = new java.util.HashMap<>();       // opened, closed at once
        private String in; private long since; private boolean real;
        void see(String id, String screen, long at) {
            if (id == null || id.equals(in)) return;       // moving between an app's own screens counts as staying
            if (real) { int[] v = of.get(in); if (v == null) of.put(in, v = new int[2]); v[0]++; if (homes.contains(id) && at - since < 3000) v[1]++; }
            real = homes.contains(in) && !homes.contains(id) && starts.contains(id + "/" + screen); in = id; since = at;
        }
    }
}

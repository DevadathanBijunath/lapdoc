package io.github.devadathanbijunath.lapdoc;

import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import java.util.function.Consumer;

/** android/build.sh runs this before it builds. */
public final class RulesTest {
    static int tests, failed; static final long NOW = 1798600000000L;
    interface Body { void run() throws Exception; }
    static void test(String name, Body b) { tests++; try { b.run(); } catch (Throwable t) { failed++; System.out.println("FAILED  " + name + ": " + t.getMessage()); } }
    static void is(Object a, Object b) { if (!String.valueOf(a).equals(String.valueOf(b))) throw new AssertionError("got " + a + ", wanted " + b); }
    static void yes(boolean b, String why) { if (!b) throw new AssertionError(why); }
    static Facts good() { Facts f = new Facts(); f.model = "Test Phone"; f.release = "14"; f.sdk = 34; f.total = 64 * Rules.GB; f.free = 30 * Rules.GB; f.memory = 5700 * Rules.MB; f.memoryFree = 2 * Rules.GB; f.web = Facts.Web.WORKS; f.webId = "com.google.android.webview"; f.webMajor = 140; f.webVersion = "140.0"; f.webUpdated = NOW - 20 * Rules.DAY; f.google = Facts.Web.WORKS; f.batteryBad = false; f.heat = 30.0; f.canSeeUse = true; return f; }
    static Rules.Answer with(Consumer<Facts> c) { Facts f = good(); c.accept(f); return Rules.diagnose(f, NOW); }
    static Rules.Finding find(Rules.Answer a, String cause) { if (a.lead != null && a.lead.cause.equals(cause)) return a.lead; for (List<Rules.Finding> l : Arrays.asList(a.more, a.small)) for (Rules.Finding x : l) if (x.cause.equals(cause)) return x; return null; }
    static Facts.App app(Consumer<Facts.App> c) { Facts.App p = new Facts.App("Game", "x.game"); p.removable = true; p.fromStore = true; c.accept(p); return p; }
    static List<Rules.Step> steps(Consumer<Facts> c, Consumer<Facts.App> d) { Facts f = good(); c.accept(f); return Rules.steps(app(d), f, Rules.diagnose(f, NOW)); }

    public static void main(String[] args) {
        test("a good phone", () -> { Rules.Answer a = with(f -> { }); is(a.lead, null); is(a.mood, "healthy"); is(a.missing, "[]"); });
        test("a full phone leads", () -> { Rules.Answer a = with(f -> { f.free = 200 * Rules.MB; f.web = Facts.Web.BROKEN; }); is(a.lead.cause, "storage"); is(a.lead.sure, "SURE"); is(a.mood, "very_sick"); is(a.more.get(0).cause, "web"); });
        test("Android's own low storage warning counts", () -> is(with(f -> { f.free = 2 * Rules.GB; f.storageLow = true; }).lead.cause, "storage"));
        test("a small phone with room is not full", () -> is(find(with(f -> { f.total = 16 * Rules.GB; f.free = 4 * Rules.GB; }), "storage"), null));
        test("broken WebView", () -> { Rules.Answer a = with(f -> f.web = Facts.Web.BROKEN); is(a.lead.cause, "web"); is(a.lead.act, "STORE"); is(a.lead.on, "com.google.android.webview"); });
        test("no update is offered when there can't be one", () -> { is(with(f -> { f.web = Facts.Web.BROKEN; f.sdk = 23; f.webMajor = 106; }).lead.act, "APP_INFO"); is(find(with(f -> { f.sdk = 23; f.webMajor = 106; f.webUpdated = NOW - 900 * Rules.DAY; }), "webOld"), null); });
        test("an old WebView is only a maybe", () -> { Rules.Finding x = find(with(f -> f.webUpdated = NOW - 800 * Rules.DAY), "webOld"); is(x.sure, "MAYBE"); yes(x.why.contains("2 years ago"), x.why); });
        test("old Android is said, never as certain", () -> { Rules.Answer a = with(f -> { f.sdk = 23; f.release = "6.0.1"; f.webMajor = 106; }); is(a.lead.cause, "android"); yes(a.why.contains("2015"), a.why); yes(a.doubt.contains("not certain"), a.doubt); });
        test("something fixable comes before old age", () -> is(with(f -> { f.sdk = 23; f.free = Rules.GB; f.memory = 1900 * Rules.MB; }).lead.cause, "storage"));
        test("apps that close at once are a question, never the answer", () -> { Rules.Answer a = with(f -> f.apps.add(app(x -> { x.opened = 6; x.closedAtOnce = 5; }))); is(a.lead, null); Rules.Finding x = find(a, "app:x.game"); is(x.act, "TEST_APP"); is(x.sure, "MAYBE"); yes(x.why.contains("can't tell"), x.why); });
        test("a few quick looks are not crashes", () -> { is(find(with(f -> f.apps.add(app(x -> { x.opened = 2; x.closedAtOnce = 2; }))), "app:x.game"), null); is(find(with(f -> f.apps.add(app(x -> { x.opened = 20; x.closedAtOnce = 9; }))), "app:x.game"), null); });
        test("pop-ups and hops are not crashes", () -> {
            Rules.Visits v = new Rules.Visits(); v.homes.add("home"); v.starts.add("call/Main"); v.starts.add("game/Main"); v.starts.add("shop/Main"); long t = 0;
            for (int n = 0; n < 5; n++) { v.see("home", "H", t += 9000); v.see("call", "Popup", t += 9000); v.see("home", "H", t += 1000); v.see("game", "Main", t += 9000); v.see("home", "H", t += 1000); v.see("shop", "Main", t += 9000); v.see("pay", "P", t += 1000); }
            is(v.of.get("call"), null); is(v.of.get("game")[0], 5); is(v.of.get("game")[1], 5); is(v.of.get("shop")[0], 5); is(v.of.get("shop")[1], 0);
        });
        test("the wrong date", () -> is(with(f -> f.clockWrong = true).lead.cause, "clock"));
        test("missing is never fine", () -> { Rules.Answer a = Rules.diagnose(new Facts(), NOW); is(a.headline, "I'm not sure"); for (String s : new String[]{"Storage", "Memory", "Heat", "Battery", "The web part apps use"}) { yes(a.missing.contains(s), s); yes(!a.fine.contains(s), s); } });
        test("small notes never lead", () -> is(with(f -> { f.saver = true; f.daysOn = 40; }).lead, null));
        test("steps start with the phone's real problem", () -> { is(steps(f -> f.free = 100 * Rules.MB, p -> { }).get(0).act, "STORAGE"); is(steps(f -> f.web = Facts.Web.BROKEN, p -> { }).get(0).on, "com.google.android.webview"); });
        test("a copy from elsewhere", () -> { is(steps(f -> { }, p -> p.fromStore = false).get(0).title, "Get it from the Play Store"); for (Rules.Step s : steps(f -> { }, p -> p.fromStore = null)) yes(!s.text.contains("didn't come from"), "guessed"); });
        test("removing comes last and warns", () -> { List<Rules.Step> s = steps(f -> { }, p -> { }); Rules.Step last = s.get(s.size() - 1); is(last.act, "REMOVE"); yes(last.text.contains("deletes"), last.text); });
        test("parts of the phone are never offered for removal", () -> { for (Rules.Step s : steps(f -> { }, p -> { p.removable = false; p.fromStore = false; })) yes(s.act != Rules.Do.REMOVE, s.title); });
        test("nobody is told to reset or clear data", () -> { for (Rules.Step s : steps(f -> { f.free = 1L; f.web = Facts.Web.BROKEN; f.sdk = 23; f.memoryLow = true; }, p -> p.onCard = true)) yes(!s.text.toLowerCase().contains("factory") && (!s.text.contains("Clear data") || s.text.contains("Don't choose")), s.text); });
        test("giving up is honest", () -> { Facts f = good(); f.sdk = 23; f.memory = 1500 * Rules.MB; yes(Rules.giveUp(app(p -> { }), f).contains("newer phone"), "old"); yes(Rules.giveUp(app(p -> { }), good()).contains("itself"), "new"); });
        test("the text for a friend", () -> { Facts f = good(); f.free = 200 * Rules.MB; f.sdk = 23; f.release = "6.0"; String r = Rules.report(f, Rules.diagnose(f, NOW), Collections.singletonList("Game: closed by itself after 1 second")); for (String s : new String[]{"Your phone is full", "Test Phone", "Android 6.0", "200 MB of 64 GB", "Game: closed", "WebView: works"}) yes(r.contains(s), s + " not in " + r); });
        test("names keep their capital letter", () -> is(Rules.join(Arrays.asList("Storage", "Google Play services", "Date")), "Storage, Google Play services, date."));
        test("fewer ads only where Android can do it", () -> { Facts f = good(); boolean on = false; for (Rules.Step x : Rules.faster(f)) on |= x.act == Rules.Do.FEWER_ADS; yes(on, "14"); f.sdk = 23; for (Rules.Step x : Rules.faster(f)) yes(x.act != Rules.Do.FEWER_ADS && x.act != Rules.Do.MOTION, x.title); });
        test("the ad tip says what it can't do and who sees what", () -> { for (Rules.Step x : Rules.faster(good())) if (x.act == Rules.Do.FEWER_ADS) for (String w : new String[]{"YouTube", "AdGuard", "will be able to see", "Automatic"}) yes(x.text.contains(w), w); });
        test("faster starts with what is really wrong", () -> { Facts f = good(); is(Rules.faster(f).get(0).title, "See fewer ads"); f.free = 300 * Rules.MB; f.saver = true; is(Rules.faster(f).get(0).act, "STORAGE"); is(Rules.faster(f).get(1).act, "BATTERY"); });
        test("background tip protects messages and alarms", () -> { boolean on = false; for (Rules.Step x : Rules.faster(good())) if (x.act == Rules.Do.BACKGROUND) { on = true; yes(x.text.contains("messaging and alarm"), x.text); } yes(on, "missing"); });
        test("the background limit is only for phones with little memory", () -> { Facts f = good(); for (Rules.Step x : Rules.faster(f)) yes(x.act != Rules.Do.LIMIT, x.title); f.memory = null; for (Rules.Step x : Rules.faster(f)) yes(x.act != Rules.Do.LIMIT, x.title); f.memory = 1900 * Rules.MB; f.sdk = 23; boolean on = false; for (Rules.Step x : Rules.faster(f)) if (x.act == Rules.Do.LIMIT) { on = true; for (String w : new String[]{"2 GB", "7 times", "At most 1 process", "Standard limit", "messages and alarms", "won't fix every app"}) yes(x.text.contains(w), w); } yes(on, "missing"); });
        test("the maker's ads", () -> { boolean on = false; for (Rules.Step x : Rules.faster(good())) if (x.title.equals("Ads from the phone itself")) { on = true; is(x.act, "SETTINGS"); for (String w : new String[]{"Some phone makers", "if the phone lets you", "don't know what they do"}) yes(x.text.contains(w), w); } yes(on, "missing"); });
        test("sizes", () -> { is(Rules.size(200 * Rules.MB), "200 MB"); is(Rules.size(1500 * Rules.MB), "1.5 GB"); is(Rules.memory(1900L * 1048576), "2 GB"); });
        System.out.println(tests + " tests, " + failed + " failed"); System.exit(failed == 0 ? 0 : 1);
    }
}

package io.github.devadathanbijunath.lapdoc;

import android.app.Activity;
import android.content.Intent;
import android.content.SharedPreferences;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Typeface;
import android.graphics.drawable.BitmapDrawable;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.StateListDrawable;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.provider.Settings;
import android.text.Editable;
import android.text.InputType;
import android.text.TextWatcher;
import android.view.Gravity;
import android.view.View;
import android.widget.EditText;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/** The one screen: a bunny, one answer, one thing to try. */
public final class MainActivity extends Activity {
    private static final int INK = 0xFF1E2B5C, NAVY = 0xFF2B3C78, CARAMEL = 0xFFF2A33C;
    private final Handler main = new Handler(Looper.getMainLooper());
    private SharedPreferences kept; private Stage stage; private LinearLayout words, page; private ScrollView scroll; private float dp; private String scene = "night"; private volatile String screen = "start";
    private Facts facts; private Rules.Answer answer; private boolean checking; private Runnable then;
    private Facts.App app; private List<Rules.Step> steps; private int step; private int insetTop;

    @Override protected void onCreate(Bundle b) {
        super.onCreate(b);
        dp = getResources().getDisplayMetrics().density; kept = getSharedPreferences("kept", MODE_PRIVATE);
        page = new LinearLayout(this); page.setOrientation(LinearLayout.VERTICAL);
        stage = new Stage(this); stage.pulled = this::askRemove; page.addView(stage, new LinearLayout.LayoutParams(-1, 0, 38));
        scroll = new ScrollView(this); scroll.setFillViewport(true); words = new LinearLayout(this); words.setOrientation(LinearLayout.VERTICAL); words.setPadding(px(22), px(24), px(22), px(26)); scroll.addView(words); scroll.setClipToOutline(true); page.addView(scroll, new LinearLayout.LayoutParams(-1, 0, 62));
        setContentView(page);
        if (Build.VERSION.SDK_INT >= 35) page.setOnApplyWindowInsetsListener((v, i) -> {      // newer Android draws under its own bars
            android.graphics.Insets in = i.getInsets(android.view.WindowInsets.Type.systemBars() | android.view.WindowInsets.Type.displayCutout());
            insetTop = in.top; stage.setInset(in.top); page.setPadding(in.left, 0, in.right, 0); words.setPadding(px(22), px(24), px(22), px(26) + in.bottom); return i;
        });
        if (kept.getString("testing", null) == null) start();
    }

    // ---- small parts

    private int px(float v) { return Math.round(v * dp); }
    private int ink() { return scene.equals("night") ? 0xFFFFFFFF : INK; }
    /** The card everything is written on. */
    private int sheet() { return scene.equals("night") ? 0xFF2D3C7B : scene.equals("fever") ? 0xFFFFF7F3 : scene.equals("fog") ? 0xFFF4F6FB : 0xFFF5F9FE; }
    private int tint() { return scene.equals("night") ? 0x1FFFFFFF : 0x121E2B5C; }
    private void paint(String s) {
        scene = s; stage.setColours(s); int sky = Stage.skyOf(s), ground = Stage.groundOf(s); boolean light = !s.equals("night");
        page.setBackgroundColor(ground); GradientDrawable card = new GradientDrawable(); card.setColor(sheet()); float r = px(28); card.setCornerRadii(new float[]{r, r, r, r, 0, 0, 0, 0}); scroll.setBackground(card);
        if (Build.VERSION.SDK_INT < 35) { getWindow().setStatusBarColor(Build.VERSION.SDK_INT < 23 && light ? NAVY : sky); getWindow().setNavigationBarColor(Build.VERSION.SDK_INT < 26 && light ? NAVY : sheet()); }
        int flags = 0; if (light && Build.VERSION.SDK_INT >= 23) flags |= View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR; if (light && Build.VERSION.SDK_INT >= 26) flags |= View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
        getWindow().getDecorView().setSystemUiVisibility(flags);
    }
    private void clear(String name) { screen = name; words.removeAllViews(); scroll.scrollTo(0, 0); words.animate().cancel(); words.setAlpha(0); words.setTranslationY(px(14)); words.animate().alpha(1).translationY(0).setDuration(240).start(); }
    private TextView text(String s, float size, boolean bold, float top) {
        TextView t = new TextView(this); t.setText(s); t.setTextSize(size); t.setTextColor(ink()); if (bold) t.setTypeface(Typeface.create("sans-serif-medium", Typeface.BOLD)); t.setLineSpacing(0, bold ? 1.05f : 1.18f);
        add(t, top); return t;
    }
    private void add(View v, float top) { LinearLayout.LayoutParams l = new LinearLayout.LayoutParams(-1, -2); l.topMargin = px(top); words.addView(v, l); }
    private GradientDrawable round(int colour, float r) { GradientDrawable g = new GradientDrawable(); g.setColor(colour); g.setCornerRadius(px(r)); return g; }
    private TextView button(String s, boolean strong, float top, Runnable f) {
        TextView t = new TextView(this); boolean night = scene.equals("night"); int back = strong ? (night ? CARAMEL : NAVY) : tint();
        t.setText(s); t.setTextSize(16); t.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL)); t.setTextColor(strong ? (night ? INK : 0xFFFFFFFF) : ink()); t.setGravity(Gravity.CENTER); t.setPadding(px(20), px(13), px(20), px(13)); t.setMinHeight(px(50));
        StateListDrawable d = new StateListDrawable(); GradientDrawable pressed = round(back, 25); pressed.setAlpha(170); GradientDrawable focus = round(back, 25); focus.setStroke(px(2.5f), ink());
        d.addState(new int[]{android.R.attr.state_pressed}, pressed); d.addState(new int[]{android.R.attr.state_focused}, focus); d.addState(new int[0], round(back, 25)); t.setBackground(d);
        t.setFocusable(true); t.setOnClickListener(v -> f.run()); add(t, top); return t;
    }
    private TextView link(String s, float top, Runnable f) { TextView t = text(s, 15, false, top); t.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL)); t.setPadding(0, px(12), 0, px(12)); t.setFocusable(true); t.setOnClickListener(v -> f.run()); return t; }
    private LinearLayout group;
    /** Lines that belong together share one box, with thin lines between them. */
    private void heading(String title) { TextView t = text(title, 13.5f, true, 22); t.setAlpha(.72f); group = null; }
    private void fold(String title, String body, Rules.Finding f) { fold(title, body, f == null || f.button == null ? null : f.button, f == null ? null : f.act, f == null ? null : f.on); }
    private void fold(String title, String body, String button, Rules.Do act, String on) {
        if (group == null || group.getParent() != words) { group = new LinearLayout(this); group.setOrientation(LinearLayout.VERTICAL); group.setBackground(round(tint(), 18)); add(group, 8); }
        else { View line = new View(this); line.setBackgroundColor(tint()); LinearLayout.LayoutParams l = new LinearLayout.LayoutParams(-1, Math.max(1, px(1))); l.leftMargin = l.rightMargin = px(16); group.addView(line, l); }
        LinearLayout head = new LinearLayout(this); head.setGravity(Gravity.CENTER_VERTICAL); head.setPadding(px(16), px(14), px(14), px(14)); head.setFocusable(true); group.addView(head);
        TextView t = new TextView(this); t.setText(title); t.setTextSize(15.5f); t.setTextColor(ink()); t.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL)); head.addView(t, new LinearLayout.LayoutParams(0, -2, 1));
        TextView arrow = new TextView(this); arrow.setText("›"); arrow.setTextSize(21); arrow.setTextColor(ink()); arrow.setAlpha(.6f); arrow.setGravity(Gravity.CENTER); arrow.setIncludeFontPadding(false); arrow.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO); head.addView(arrow, new LinearLayout.LayoutParams(px(24), px(24)));
        LinearLayout in = new LinearLayout(this); in.setOrientation(LinearLayout.VERTICAL); in.setVisibility(View.GONE); in.setPadding(px(16), 0, px(16), px(16)); group.addView(in);
        TextView more = new TextView(this); more.setText(body); more.setTextSize(15); more.setTextColor(ink()); more.setLineSpacing(0, 1.2f); in.addView(more);
        if (button != null) { TextView go = new TextView(this); go.setText(button); go.setTextSize(15); go.setTextColor(scene.equals("night") ? INK : 0xFFFFFFFF); go.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL)); go.setGravity(Gravity.CENTER); go.setPadding(px(18), px(12), px(18), px(12)); go.setMinHeight(px(46)); go.setBackground(round(scene.equals("night") ? CARAMEL : NAVY, 23)); go.setFocusable(true); LinearLayout.LayoutParams l = new LinearLayout.LayoutParams(-2, -2); l.topMargin = px(14); go.setOnClickListener(v -> go(act, on)); in.addView(go, l); }
        head.setOnClickListener(v -> { boolean open = in.getVisibility() != View.VISIBLE; in.setVisibility(open ? View.VISIBLE : View.GONE); arrow.animate().rotation(open ? 90 : 0).setDuration(160).start(); });
    }
    /** Three small readings: how full, how much memory is in use, how warm. */
    private void readings() {
        LinearLayout row = new LinearLayout(this); add(row, 18); Facts f = facts; boolean storage = f.free != null && f.total != null && f.total > 0, memory = f.memory != null && f.memoryFree != null && f.memory > 0;
        reading(row, "Free space", storage ? Rules.size(f.free) : "?", storage ? 1 - f.free / (float) f.total : -1, has("storage"));
        reading(row, "Memory used", memory ? Math.round(100 - 100f * f.memoryFree / f.memory) + "%" : "?", memory ? 1 - f.memoryFree / (float) f.memory : -1, has("memory") && f.memoryLow);
        reading(row, "Battery heat", f.heat != null ? Math.round(f.heat) + "°C" : "?", f.heat != null ? (float) Math.max(.04, Math.min(1, (f.heat - 15) / 35)) : -1, has("hot"));
    }
    private boolean has(String cause) { if (answer.lead != null && answer.lead.cause.equals(cause)) return true; for (Rules.Finding x : answer.more) if (x.cause.equals(cause)) return true; return false; }
    private void reading(LinearLayout row, String name, String value, float part, boolean bad) {
        LinearLayout box = new LinearLayout(this); box.setOrientation(LinearLayout.VERTICAL); box.setPadding(px(12), px(12), px(12), px(13)); box.setBackground(round(tint(), 16)); LinearLayout.LayoutParams l = new LinearLayout.LayoutParams(0, -1, 1); if (row.getChildCount() > 0) l.leftMargin = px(8); row.addView(box, l);
        TextView v = new TextView(this); v.setText(value); v.setTextSize(18); v.setTextColor(ink()); v.setTypeface(Typeface.create("sans-serif-medium", Typeface.BOLD)); v.setSingleLine(); box.addView(v);
        TextView n = new TextView(this); n.setText(name); n.setTextSize(12); n.setTextColor(ink()); n.setAlpha(.75f); box.addView(n);
        View space = new View(this); box.addView(space, new LinearLayout.LayoutParams(1, 0, 1));
        LinearLayout bar = new LinearLayout(this); bar.setBackground(round(tint(), 3)); LinearLayout.LayoutParams b = new LinearLayout.LayoutParams(-1, px(5)); b.topMargin = px(9); box.addView(bar, b); if (part < 0) return;
        float p = Math.max(.03f, Math.min(1, part)); View full = new View(this); full.setBackground(round(bad ? 0xFFE5573F : NAVY, 3)); bar.addView(full, new LinearLayout.LayoutParams(0, -1, p)); bar.addView(new View(this), new LinearLayout.LayoutParams(0, -1, 1 - p));
    }

    // ---- the start, and a check

    private void start() {
        paint("night"); clear("start"); stage.setLoads(Collections.<Stage.Load>emptyList()); stage.setMood("sleeping");
        text("What's wrong with my phone?", 28, true, 0);
        text("I'll check it and tell you the main problem, in plain words.", 16, false, 8);
        button("Check my phone", true, 18, () -> check(this::showAnswer));
        button("An app keeps closing", false, 10, () -> { if (facts == null) check(this::pick); else pick(); });
        button("Make it faster", false, 10, () -> { if (facts == null) check(this::faster); else faster(); });
        text("Nothing is changed. Nothing leaves this phone.", 13, false, 14).setAlpha(.8f);
    }
    private void check(Runnable after) {
        then = after; if (checking) return;
        checking = true; paint("day"); clear("checking"); stage.setLoads(Collections.<Stage.Load>emptyList()); stage.setMood("healthy");
        text("Looking around…", 28, true, 0); String[] parts = {"Storage, memory and battery", "Google and WebView", "Your apps"}; TextView[] lines = new TextView[3];
        for (int i = 0; i < 3; i++) { lines[i] = text(parts[i], 16.5f, false, i == 0 ? 16 : 12); lines[i].setAlpha(.45f); }
        long began = System.currentTimeMillis();
        new Thread(() -> {
            // Each tick appears when that part is really finished, but not faster than anyone can read.
            Facts f = Reader.read(getApplicationContext(), Long.parseLong(getString(R.string.built)), n -> main.postDelayed(() -> { lines[n].setText(parts[n] + "  ✓"); lines[n].animate().alpha(1).setDuration(200).start(); }, Math.max(0, 700L * (n + 1) - (System.currentTimeMillis() - began))));
            main.postDelayed(() -> { checking = false; if (isDestroyed()) return; facts = f; answer = Rules.diagnose(f, System.currentTimeMillis()); Runnable t = then; then = null; if (t != null) t.run(); }, Math.max(450, 2700 - (System.currentTimeMillis() - began)));
        }).start();
    }
    private void showAnswer() {
        paint(answer.lead != null ? "fever" : answer.mood.equals("healthy") ? "day" : "fog"); clear("answer"); stage.setMood(answer.mood); stage.setLoads(biggest());
        text(answer.headline, 27, true, 0); text(answer.why, 16, false, 8);
        if (answer.doubt != null) text(answer.doubt, 14, true, 8);
        readings();
        if (answer.lead != null && answer.lead.button != null) button(answer.lead.button, true, 16, () -> go(answer.lead.act, answer.lead.on));
        button("An app keeps closing", answer.lead == null || answer.lead.button == null, answer.lead == null || answer.lead.button == null ? 16 : 10, this::pick);
        button("Make it faster", false, 10, this::faster);
        if (!answer.more.isEmpty()) { heading(answer.more.size() == 1 ? "1 more thing" : answer.more.size() + " more things"); for (Rules.Finding f : answer.more) fold(f.title, f.why, f); }
        if (!answer.small.isEmpty()) { heading("Small things"); for (Rules.Finding f : answer.small) fold(f.title, f.why, f); }
        heading("The check itself");
        if (!facts.canSeeUse) fold("Let me see which apps close straight away", "Android can show me how long each app stays open. Turn on LapDoc in the next screen, then come back. It stays on this phone.", new Rules.Finding("use", "", "", 0, Rules.Sure.MAYBE, null, null, "Open that screen"));
        String more = (answer.fine.isEmpty() ? "" : "Checked and fine: " + Rules.low(Rules.join(answer.fine))) + (answer.missing.isEmpty() ? "" : "\n\nCouldn't check: " + Rules.low(Rules.join(answer.missing)));
        fold("What I checked", more.trim(), null);
        button("Send this to a friend who helps", false, 16, this::share);
        link("Check again", 4, () -> check(this::showAnswer));
        if (!biggest().isEmpty()) text("On its head: your biggest apps. Drag one off to remove it. Android asks first.", 13, false, 4).setAlpha(.8f);
    }
    private List<Stage.Load> biggest() {
        List<Facts.App> l = new ArrayList<>(); for (Facts.App a : facts.apps) if (a.removable && a.bytes > 40 * Rules.MB) l.add(a);
        Collections.sort(l, (x, y) -> Long.compare(y.bytes, x.bytes)); List<Stage.Load> out = new ArrayList<>();
        for (Facts.App a : l) if (out.size() < 3) out.add(new Stage.Load(a.name, a.id, Rules.size(a.bytes), icon(a.id)));
        return out;
    }
    /** A small copy of an app's icon. The full ones can fill an old phone's memory. */
    private Drawable icon(String id) {
        try {
            Drawable d = getPackageManager().getApplicationIcon(id); int n = px(36); Bitmap b = Bitmap.createBitmap(n, n, Bitmap.Config.ARGB_8888);
            d.setBounds(0, 0, n, n); d.draw(new Canvas(b)); return new BitmapDrawable(getResources(), b);
        } catch (Exception | OutOfMemoryError gone) { return null; }
    }
    private void askRemove(Stage.Load l) { go(Rules.Do.REMOVE, l.id); }
    private void share() {
        String said = kept.getString("tested", ""); List<String> tested = new ArrayList<>(); for (String s : said.split("\n")) if (!s.isEmpty()) tested.add(s);
        try { startActivity(Intent.createChooser(new Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, Rules.report(facts, answer, tested)), "Send with")); } catch (Exception none) { say("I couldn't open that."); }
    }

    private void faster() {
        paint("day"); clear("faster"); stage.setMood("healthy"); stage.setLoads(Collections.<Stage.Load>emptyList()); stage.hop();
        text("Make it faster", 27, true, 0); text("The most useful first. You make every change yourself. I only open the right screen.", 16, false, 8); group = null;
        for (Rules.Step x : Rules.faster(facts)) fold(x.title, x.text, x.button, x.act, x.on);
        link("Back", 8, this::home);
    }

    // ---- one app that keeps closing

    private void pick() {
        paint("day"); clear("pick"); stage.setLoads(Collections.<Stage.Load>emptyList()); stage.setMood(answer.lead == null ? "healthy" : "tired");
        text("Which app keeps closing?", 26, true, 0); text("I'll open it for you and see what happens.", 15.5f, false, 6);
        List<Facts.App> list = new ArrayList<>(facts.apps); Collections.sort(list, (x, y) -> (y.removable ? 1 : 0) - (x.removable ? 1 : 0));
        if (list.isEmpty()) text("I couldn't read the list of apps.", 15.5f, false, 14);
        List<ImageView> pictures = new ArrayList<>(); List<View> rows = new ArrayList<>(), titles = new ArrayList<>();
        if (list.size() > 8) {
            EditText find = new EditText(this); find.setHint("Search"); find.setSingleLine(); find.setTextSize(16); find.setTextColor(INK); find.setHintTextColor(0x991E2B5C); find.setPadding(px(18), px(12), px(18), px(12)); find.setBackground(round(tint(), 24)); find.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS); add(find, 14);
            find.addTextChangedListener(new TextWatcher() {
                @Override public void beforeTextChanged(CharSequence c, int a, int b, int d) { }
                @Override public void onTextChanged(CharSequence c, int a, int b, int d) { }
                @Override public void afterTextChanged(Editable e) { String q = e.toString().trim().toLowerCase(); for (int i = 0; i < rows.size(); i++) rows.get(i).setVisibility(list.get(i).name.toLowerCase().contains(q) ? View.VISIBLE : View.GONE); for (View t : titles) t.setVisibility(q.isEmpty() ? View.VISIBLE : View.GONE); }
            });
        }
        LinearLayout box = null; Boolean kind = null;
        for (Facts.App a : list) {
            if (kind == null || kind != a.removable) { kind = a.removable; TextView t = text(kind ? "Apps you added" : "Came with the phone", 13.5f, true, 20); t.setAlpha(.72f); titles.add(t); box = new LinearLayout(this); box.setOrientation(LinearLayout.VERTICAL); box.setBackground(round(tint(), 18)); add(box, 8); }
            LinearLayout row = new LinearLayout(this); row.setGravity(Gravity.CENTER_VERTICAL); row.setPadding(px(14), px(9), px(14), px(9)); row.setFocusable(true); rows.add(row);
            ImageView i = new ImageView(this); i.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO); row.addView(i, new LinearLayout.LayoutParams(px(34), px(34))); pictures.add(i);
            TextView t = new TextView(this); t.setText(a.name); t.setTextSize(16); t.setTextColor(INK); t.setPadding(px(14), px(6), 0, px(6)); row.addView(t);
            row.setOnClickListener(v -> choose(a)); box.addView(row, new LinearLayout.LayoutParams(-1, -2));
        }
        link("Back", 6, this::home);
        new Thread(() -> { for (int n = 0; n < pictures.size() && screen.equals("pick"); n++) { ImageView i = pictures.get(n); Drawable d = icon(list.get(n).id); main.post(() -> i.setImageDrawable(d)); } Runtime.getRuntime().gc(); }).start();
    }
    private void choose(Facts.App a) { app = a; steps = Rules.steps(a, facts, answer); step = -1; test(); }
    private void test() {
        paint("day"); clear("test"); stage.setMood("healthy");
        stage.setLoads(Collections.singletonList(new Stage.Load(app.name, app.id, "", icon(app.id))));
        text("Let's open " + app.name, 27, true, 4); text("Use it the way you normally do. If it closes by itself, you should land back here. If you don't, open LapDoc again.", 16, false, 8);
        button("Open " + app.name, true, 18, this::launch); link("Back", 6, step < 0 ? this::pick : this::showStep);
    }
    private void launch() {
        Intent i = getPackageManager().getLaunchIntentForPackage(app.id);
        if (i == null) { say(app.name + " isn't on this phone now."); return; }
        // On old Android, open it on top of LapDoc: then a crash falls back here instead of to the home screen. New Android also closes what is under a crash, so there it opens beside.
        if (Build.VERSION.SDK_INT < 29) i = new Intent(this, Door.class).putExtra("app", i.setFlags(0));
        // Written down first: on a phone short of memory, LapDoc itself may be closed meanwhile.
        kept.edit().putString("testing", app.id).putInt("step", step).putLong("at", System.currentTimeMillis()).commit();
        try { startActivity(i); } catch (Exception e) { kept.edit().remove("testing").commit(); say("Android couldn't open " + app.name + "."); }
    }
    @Override protected void onResume() {
        super.onResume(); String id = kept.getString("testing", null);
        if (id != null) {
            long gone = System.currentTimeMillis() - kept.getLong("at", 0); int was = kept.getInt("step", -1); kept.edit().remove("testing").commit();
            Runnable ask = () -> { if (app == null || !app.id.equals(id)) { app = null; for (Facts.App a : facts.apps) if (a.id.equals(id)) app = a; if (app == null) { showAnswer(); return; } steps = Rules.steps(app, facts, answer); } step = was; returned(gone); };
            if (facts == null) check(ask); else ask.run();
        } else if (screen.equals("answer") && facts != null && !facts.canSeeUse && Reader.canSeeUse(this)) check(this::showAnswer);
        else if (screen.equals("answer") && facts != null) for (Facts.App a : new ArrayList<>(facts.apps)) if (!here(a.id)) { facts.apps.remove(a); stage.remove(a.id); say(a.name + " is gone."); }
    }
    private boolean here(String id) { try { getPackageManager().getPackageInfo(id, 0); return true; } catch (Exception gone) { return false; } }
    private void returned(long ms) {
        paint("day"); clear("returned"); stage.setMood("tired"); stage.setLoads(Collections.singletonList(new Stage.Load(app.name, app.id, "", icon(app.id)))); long s = Math.max(1, Math.round(ms / 1000.0));
        text("Did it close by itself?", 27, true, 4);
        text(ms < 15000 ? "You were back here after " + (s == 1 ? "about 1 second." : s + " seconds.") : "I can't see that from here, so I have to ask.", 16, false, 8);
        button("Yes, it closed by itself", true, 18, () -> { note(app.name + ": closed by itself" + (ms < 15000 ? " after " + (s == 1 ? "1 second" : s + " seconds") : "") + (step >= 0 && step < steps.size() ? ", also after: " + steps.get(step).title : "")); step++; showStep(); });
        button("No, it works", false, 10, this::works);
    }
    private void note(String s) { String all = kept.getString("tested", "") + s + "\n"; String[] l = all.split("\n"); StringBuilder out = new StringBuilder(); for (int i = Math.max(0, l.length - 8); i < l.length; i++) out.append(l[i]).append("\n"); kept.edit().putString("tested", out.toString()).apply(); }
    private void showStep() {
        if (step >= steps.size()) { giveUp(); return; }
        if (step < 0) { test(); return; }
        Rules.Step s = steps.get(step); paint("fever"); clear("step"); stage.setMood("sick"); stage.setLoads(Collections.singletonList(new Stage.Load(app.name, app.id, "", icon(app.id))));
        text(step == 0 ? "Try this first" : "Try " + (step + 1) + " of " + steps.size(), 14, true, 2); text(s.title, 26, true, 4); text(s.text, 16, false, 8);
        if (s.button != null) button(s.button, true, 16, () -> go(s.act, s.on));
        if (s.act == Rules.Do.REMOVE) button("Get " + app.name + " again", false, 10, () -> go(Rules.Do.STORE, app.id));
        button("I did it. Test " + app.name, s.button == null, 10, this::test);
        link("Skip this one", 4, () -> { step++; showStep(); });
    }
    private void works() {
        if (step >= 0 && step < steps.size()) note(app.name + ": works again after: " + steps.get(step).title); else note(app.name + ": stayed open");
        paint("day"); clear("works"); stage.setMood("sleeping"); stage.setMood("healthy"); stage.setLoads(Collections.<Stage.Load>emptyList());
        text(step >= 0 ? app.name + " works again" : app.name + " works", 28, true, 4); text(step >= 0 ? "If other apps were closing too, try them now. The same fix may have helped them." : "It stayed open this time. If it closes again later, come back and test it.", 16, false, 8);
        button("Test another app", true, 18, this::pick); button("Done", false, 10, this::home);
    }
    private void giveUp() {
        paint("fog"); clear("giveup"); stage.setMood("tired"); stage.setLoads(Collections.<Stage.Load>emptyList());
        text("I couldn't fix " + app.name, 27, true, 4); text(Rules.giveUp(app, facts), 16, false, 8);
        button("Send what we tried to a friend", true, 18, this::share); button("Test another app", false, 10, this::pick); link("Done", 4, this::home);
    }
    private void home() { if (answer == null) start(); else showAnswer(); }
    @SuppressWarnings("deprecation") @Override public void onBackPressed() {
        switch (screen) { case "pick": case "faster": case "works": case "giveup": home(); break; case "test": case "returned": case "step": pick(); break; case "answer": start(); break; default: super.onBackPressed(); }
    }

    // ---- opening the right place. LapDoc never changes anything itself.

    private void go(Rules.Do act, String on) {
        Uri it = on == null ? null : Uri.parse("package:" + on); List<Intent> ways = new ArrayList<>();
        if (act == null) { ways.add(new Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS, Uri.parse("package:" + getPackageName()))); ways.add(new Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS)); }
        else switch (act) {
            case STORAGE: ways.add(new Intent(Settings.ACTION_INTERNAL_STORAGE_SETTINGS)); break;
            case STORE: ways.add(new Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=" + on)).setPackage("com.android.vending")); ways.add(new Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=" + on))); ways.add(new Intent(Intent.ACTION_VIEW, Uri.parse("https://play.google.com/store/apps/details?id=" + on))); break;
            case APP_INFO: ways.add(new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, it)); break;
            case CLOCK: ways.add(new Intent(Settings.ACTION_DATE_SETTINGS)); break;
            case UPDATE: ways.add(new Intent("android.settings.SYSTEM_UPDATE_SETTINGS")); ways.add(new Intent(Settings.ACTION_DEVICE_INFO_SETTINGS)); break;
            case DEVELOPER: ways.add(new Intent(Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS)); break;
            case BATTERY: ways.add(new Intent(Settings.ACTION_BATTERY_SAVER_SETTINGS)); break;
            case FEWER_ADS:
                ((android.content.ClipboardManager) getSystemService(CLIPBOARD_SERVICE)).setPrimaryClip(android.content.ClipData.newPlainText("Private DNS", Rules.AD_ADDRESS)); say("Copied: " + Rules.AD_ADDRESS);
                ways.add(new Intent(Settings.ACTION_WIRELESS_SETTINGS)); break;
            case MOTION: ways.add(new Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)); break;
            case LIMIT:      // the hidden menu, or the page where it is switched on
                if (Settings.Global.getInt(getContentResolver(), Settings.Global.DEVELOPMENT_SETTINGS_ENABLED, 0) == 1) ways.add(new Intent(Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS));
                ways.add(new Intent(Settings.ACTION_DEVICE_INFO_SETTINGS)); break;
            case SETTINGS: ways.add(new Intent(Settings.ACTION_SETTINGS)); break;
            case BACKGROUND: ways.add(new Intent(Intent.ACTION_POWER_USAGE_SUMMARY)); break;
            case REMOVE: ways.add(new Intent(Intent.ACTION_DELETE, it)); break;
            case TEST_APP: for (Facts.App a : facts.apps) if (a.id.equals(on)) { choose(a); return; } return;
            default: return;
        }
        if (act != Rules.Do.REMOVE) ways.add(new Intent(Settings.ACTION_SETTINGS));
        for (Intent i : ways) try { startActivity(i); return; } catch (Exception next) { }
        say("I couldn't open that. Look for it in Settings.");
    }
    private void say(String s) { android.widget.Toast.makeText(this, s, android.widget.Toast.LENGTH_LONG).show(); }
}

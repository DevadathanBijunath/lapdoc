package io.github.devadathanbijunath.lapdoc;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.graphics.drawable.Drawable;
import android.view.MotionEvent;
import android.view.View;
import java.util.ArrayList;
import java.util.List;

/** The sky, the bunny and what is on its head. The bunny is eight ready-made pictures for each mood: an old phone has better things to do than draw pencil lines. */
final class Stage extends View {
    static final int INK = 0xFF1E2B5C, LINE = 0xFF2B3C78;
    static final class Load { final String name, id, amount; final Drawable icon; float x, y, speed, dx, dy; boolean held, landed; Load(String name, String id, String amount, Drawable icon) { this.name = name; this.id = id; this.amount = amount; this.icon = icon; } }
    interface Pulled { void off(Load l); }

    private final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG); private final Path path = new Path(); private final float dp;
    private final List<Load> loads = new ArrayList<>(); private String mood = ""; private Bitmap[] frames; private int sky, ground, inset; private float hop, hopSpeed; private long last; private Load held; private float grabX, grabY; private boolean on;
    // Where the top of the head is, as a share of the picture, for each mood.
    private float head;
    Pulled pulled;

    Stage(Context c) { super(c); dp = getResources().getDisplayMetrics().density; setColours("night"); setMood("sleeping"); }
    static int skyOf(String scene) { return scene.equals("day") ? 0xFFBBD8F4 : scene.equals("fever") ? 0xFFF9CFC0 : scene.equals("fog") ? 0xFFD5DBEA : 0xFF24326C; }
    static int groundOf(String scene) { return scene.equals("day") ? 0xFF9CC5EA : scene.equals("fever") ? 0xFFF2B09F : scene.equals("fog") ? 0xFFBEC8DE : 0xFF1B2758; }
    void setColours(String scene) { sky = skyOf(scene); ground = groundOf(scene); invalidate(); }
    void setInset(int px) { inset = px; }

    void setMood(String m) {
        if (m.equals(mood)) return;
        mood = m; head = m.equals("healthy") ? .39f : m.equals("tired") ? .47f : m.equals("sick") ? .51f : m.equals("very_sick") ? .62f : .56f;
        int id = m.equals("healthy") ? R.drawable.bunny_healthy : m.equals("tired") ? R.drawable.bunny_tired : m.equals("sick") ? R.drawable.bunny_sick : m.equals("very_sick") ? R.drawable.bunny_very_sick : R.drawable.bunny_sleeping;
        BitmapFactory.Options o = new BitmapFactory.Options(); o.inSampleSize = side() <= 260 ? 2 : 1;
        frames = null; try { frames = cut(id, o); } catch (OutOfMemoryError tooBig) { o.inSampleSize = 4; try { frames = cut(id, o); } catch (OutOfMemoryError none) { frames = null; } }
        setContentDescription("A bunny, " + (m.equals("very_sick") ? "very sick" : m)); if (m.equals("healthy")) hop(); invalidate();
    }
    /** Old graphics chips can't draw one very wide picture, so it is cut into its eight frames. */
    private Bitmap[] cut(int id, BitmapFactory.Options o) {
        Bitmap all = BitmapFactory.decodeResource(getResources(), id, o); if (all == null) return null;
        Bitmap[] out = new Bitmap[8]; int n = all.getWidth() / 8; for (int i = 0; i < 8; i++) out[i] = Bitmap.createBitmap(all, i * n, 0, n, all.getHeight());
        all.recycle(); return out;
    }
    void hop() { if (hop == 0) hopSpeed = 620 * dp; stir(); }
    void setLoads(List<Load> l) { loads.clear(); loads.addAll(l); float h = 0; for (Load x : loads) { h += 90 * dp; x.y = -h - 200 * dp; x.speed = 0; x.landed = false; } stir(); }
    void remove(String id) { for (Load l : new ArrayList<>(loads)) if (l.id.equals(id)) { loads.remove(l); for (Load x : loads) x.landed = false; hop(); } }

    private float side() { int w = getWidth() > 0 ? getWidth() : getResources().getDisplayMetrics().widthPixels, h = getHeight() > 0 ? getHeight() - inset : w; return Math.min(w * .66f, h * .74f); }
    private float box() { return Math.min(46 * dp, side() * .2f); }
    private float floor() { return getHeight() - getHeight() * .06f; }
    private void stir() { last = 0; invalidate(); }
    @Override protected void onWindowVisibilityChanged(int v) { super.onWindowVisibilityChanged(v); on = v == VISIBLE; if (on) stir(); }

    @Override protected void onDraw(Canvas c) {
        int w = getWidth(), h = getHeight(); long now = System.nanoTime() / 1000000; float dt = last == 0 ? 0 : Math.min(.05f, (now - last) / 1000f); last = now;
        boolean busy = move(dt);
        c.drawColor(sky);
        if (sky == 0xFF24326C) stars(c, w, h);
        p.setStyle(Paint.Style.FILL); p.setColor(ground); path.reset(); path.moveTo(0, h * .82f); path.cubicTo(w * .3f, h * .74f, w * .62f, h * .9f, w, h * .86f); path.lineTo(w, h); path.lineTo(0, h); path.close(); c.drawPath(path, p);
        float s = side(), left = w * .5f - s * .5f, top = floor() - s * .94f - hop;
        if (frames != null) {
            int f = (int) (now / 220 % 8); p.setColor(0xFFFFFFFF); float squash = hop > 0 ? Math.max(-.05f, Math.min(.05f, hopSpeed / (9000 * dp))) : 0;
            c.drawBitmap(frames[f], null, new RectF(left + s * squash, top - s * squash, left + s - s * squash, top + s), p);
        }
        for (Load l : loads) if (l != held) draw(c, l);
        if (held != null) draw(c, held);
        if (!on) return;
        if (busy) postInvalidateOnAnimation(); else postInvalidateDelayed(220);
    }
    /** Things fall, land and stay. Returns whether anything still moves. */
    private boolean move(float dt) {
        boolean busy = held != null;
        if (hop > 0 || hopSpeed > 0) { hopSpeed -= 2600 * dp * dt; hop += hopSpeed * dt; if (hop <= 0) { hop = 0; hopSpeed = 0; } busy = true; }
        float b = box(), rest = floor() - side() * .94f + side() * head - b / 2 - hop;
        int i = 0;
        for (Load l : loads) {
            if (l.held) continue;
            float x = getWidth() * .485f + (i % 2 == 0 ? -1 : 1) * i * dp * 1.5f, y = rest - i * b * 1.06f; i++;
            l.x = l.x == 0 ? x : l.x + (x - l.x) * Math.min(1, dt * 14);
            if (l.landed && Math.abs(l.y - y) < 60 * dp) { l.y = y; continue; }
            l.speed += 2600 * dp * dt; l.y += l.speed * dt; busy = true;
            if (l.y >= y) { l.y = y; if (l.speed > 260 * dp) l.speed *= -.28f; else { l.speed = 0; l.landed = true; } }
        }
        return busy;
    }
    private void draw(Canvas c, Load l) {
        float b = box(), r = b * .24f; RectF q = new RectF(l.x - b / 2, l.y - b / 2, l.x + b / 2, l.y + b / 2);
        p.setStyle(Paint.Style.FILL); p.setColor(0x382B3C78); q.offset(2 * dp, 2 * dp); c.drawRoundRect(q, r, r, p); q.offset(-2 * dp, -2 * dp);
        p.setColor(0xFFFFFFFF); c.drawRoundRect(q, r, r, p);
        if (l.icon != null) { int k = (int) (b * .37f); l.icon.setBounds((int) l.x - k, (int) l.y - k, (int) l.x + k, (int) l.y + k); l.icon.draw(c); }
        p.setStyle(Paint.Style.STROKE); p.setStrokeWidth(2 * dp); p.setColor(LINE); c.drawRoundRect(q, r, r, p); p.setStyle(Paint.Style.FILL);
        if (l.held) return;
        // A small tag, so the name stays readable in front of an ear.
        p.setTextSize(12.5f * dp); p.setTypeface(Typeface.DEFAULT_BOLD); float at = l.x + b * .5f + 14 * dp, room = getWidth() - at - 16 * dp; boolean two = !l.amount.isEmpty();
        String n = l.name; while (n.length() > 3 && p.measureText(n) > room) n = n.substring(0, n.length() - 2).trim() + "…";
        float wide = p.measureText(n); p.setTypeface(Typeface.DEFAULT); p.setTextSize(11.5f * dp); wide = Math.max(wide, p.measureText(l.amount)); float half = (two ? 18 : 12) * dp;
        p.setColor(0xE6FFFFFF); c.drawRoundRect(new RectF(at - 8 * dp, l.y - half, at + wide + 8 * dp, l.y + half), 9 * dp, 9 * dp, p);
        p.setColor(INK); if (two) c.drawText(l.amount, at, l.y + 13 * dp, p);
        p.setTextSize(12.5f * dp); p.setTypeface(Typeface.DEFAULT_BOLD); c.drawText(n, at, l.y + (two ? -2 : 4.5f) * dp, p); p.setTypeface(Typeface.DEFAULT);
    }
    private void stars(Canvas c, int w, int h) {
        p.setColor(0xCCFFFFFF); p.setStrokeWidth(1.4f * dp); float[] at = {.1f, .3f, .22f, .52f, .3f, .24f, .56f, .3f, .66f, .5f, .9f, .56f, .08f, .68f, .45f, .42f};
        for (int i = 0; i < at.length; i += 2) { float x = at[i] * w, y = inset + at[i + 1] * (h - inset) - h * .12f, r = (i % 4 == 0 ? 4 : 3) * dp; c.drawLine(x - r, y, x + r, y, p); c.drawLine(x, y - r, x, y + r, p); }
        float x = w * .84f, y = inset + h * .14f, r = 19 * dp; p.setColor(0xFFF2A33C); c.drawCircle(x, y, r, p); p.setColor(sky); c.drawCircle(x - r * .5f, y - r * .35f, r * .86f, p);
    }

    @Override public boolean onTouchEvent(MotionEvent e) {
        float x = e.getX(), y = e.getY();
        switch (e.getActionMasked()) {
            case MotionEvent.ACTION_DOWN:
                for (Load l : loads) if (Math.abs(l.x - x) < box() * .7f && Math.abs(l.y - y) < box() * .6f) { held = l; l.held = true; l.landed = false; l.dx = l.x - x; l.dy = l.y - y; grabX = x; grabY = y; getParent().requestDisallowInterceptTouchEvent(true); stir(); return true; }
                return y > floor() - side() && Math.abs(x - getWidth() / 2f) < side() / 2;
            case MotionEvent.ACTION_MOVE: if (held != null) { held.x = x + held.dx; held.y = y + held.dy; stir(); } return true;
            case MotionEvent.ACTION_UP: case MotionEvent.ACTION_CANCEL:
                if (held == null) { if (e.getActionMasked() == MotionEvent.ACTION_UP) performClick(); return true; }
                Load l = held; held = null; l.held = false; l.speed = 0; boolean far = Math.hypot(x - grabX, y - grabY) > 70 * dp; stir();
                if (e.getActionMasked() == MotionEvent.ACTION_UP && far && pulled != null) pulled.off(l);
                return true;
        }
        return super.onTouchEvent(e);
    }
    @Override public boolean performClick() { super.performClick(); hop(); return true; }
}

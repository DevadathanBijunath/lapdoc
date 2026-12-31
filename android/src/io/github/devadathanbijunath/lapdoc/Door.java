package io.github.devadathanbijunath.lapdoc;

import android.app.Activity;
import android.content.Intent;
import android.os.Bundle;

/** An empty screen between LapDoc and the app being tested, for old Android.
 *  When an app crashes very quickly, old Android also closes the one screen under it. That should be this one, so LapDoc is what the person sees next. */
public final class Door extends Activity {
    private boolean opened;
    @Override protected void onCreate(Bundle saved) { super.onCreate(saved); opened = saved != null; }
    @SuppressWarnings("deprecation") @Override protected void onResume() {
        super.onResume();
        if (opened) { finish(); return; }       // back from the app, one way or another
        opened = true;
        try { startActivity((Intent) getIntent().getParcelableExtra("app")); } catch (Exception e) { finish(); }
    }
}

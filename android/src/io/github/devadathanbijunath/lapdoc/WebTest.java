package io.github.devadathanbijunath.lapdoc;

import android.annotation.TargetApi;
import android.app.Service;
import android.content.Intent;
import android.os.Bundle;
import android.os.IBinder;
import android.os.Process;
import android.os.ResultReceiver;
import android.webkit.RenderProcessGoneDetail;
import android.webkit.WebView;
import android.webkit.WebViewClient;

/** Shows a tiny page to nobody, to find out whether the phone's WebView really works. If it crashes, only this process goes. */
public final class WebTest extends Service {
    private ResultReceiver to; private boolean told; private WebView web;
    @Override public IBinder onBind(Intent i) { return null; }
    @Override public int onStartCommand(Intent i, int flags, int id) {
        if (i == null) { stopSelf(); return START_NOT_STICKY; }
        to = i.getParcelableExtra("to"); told = false;
        Thread.setDefaultUncaughtExceptionHandler((t, e) -> { tell(false); Process.killProcess(Process.myPid()); });
        try {
            web = new WebView(this); web.getSettings().setJavaScriptEnabled(true);
            web.setWebViewClient(new WebViewClient() {
                @Override public void onPageFinished(WebView v, String url) { v.evaluateJavascript("6*7", r -> tell("42".equals(r))); }
                @Override @TargetApi(26) public boolean onRenderProcessGone(WebView v, RenderProcessGoneDetail d) { tell(false); return true; }
            });
            web.loadDataWithBaseURL(null, "<!doctype html><p>Hello</p>", "text/html", "utf-8", null);
        } catch (Throwable broken) { tell(false); }
        return START_NOT_STICKY;
    }
    private void tell(boolean works) { if (told || to == null) return; told = true; to.send(works ? 1 : 0, Bundle.EMPTY); stopSelf(); }
    /** WebView is heavy. Give its memory back at once. */
    @Override public void onDestroy() { super.onDestroy(); Process.killProcess(Process.myPid()); }
}

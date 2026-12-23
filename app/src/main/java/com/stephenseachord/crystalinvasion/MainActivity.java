package com.stephenseachord.crystalinvasion;

import android.annotation.SuppressLint;
import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.content.pm.ApplicationInfo;
import android.graphics.Insets;
import android.graphics.Rect;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.os.VibrationEffect;
import android.os.Vibrator;
import android.util.Log;
import android.view.Display;
import android.view.DisplayCutout;
import android.view.MotionEvent;
import android.view.View;
import android.view.Window;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.view.WindowManager;
import android.webkit.ConsoleMessage;
import android.webkit.JavascriptInterface;
import android.webkit.RenderProcessGoneDetail;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceError;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.webkit.WebViewRenderProcess;
import android.webkit.WebViewRenderProcessClient;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.window.OnBackInvokedCallback;
import android.window.OnBackInvokedDispatcher;

import org.json.JSONObject;

import java.io.IOException;
import java.io.InputStream;
import java.util.Collections;
import java.util.HashMap;
import java.util.Map;

/**
 * Crystal Invasion, a game by Stephen Seachord.
 *
 * The game is a web page (assets/index.html, with its art and music beside it). This screen shows it below a banner
 * ad. The page is served from a private https address inside the app, so saved games work just as they do in Chrome.
 * The shell is Finger Walker's; the banner (BannerAds) and World scores (WorldScores) are new.
 */
public class MainActivity extends Activity {
    private static final String TAG = CrystalApp.TAG;
    private static final String HOST = "appassets.androidplatform.net";
    private static final String START = "https://" + HOST + "/index.html";
    private static final String FALLBACK = "file:///android_asset/index.html";

    // The banner is 50 high, with a gap under it so a thumb going for the game's own buttons doesn't land on the ad.
    private static final int BANNER_DP = 50, GAP_DP = 6;

    private FrameLayout root;          // the whole screen, clear of the camera cut-out
    private FrameLayout stage;         // everything below the banner: the game
    private boolean guarding = false;  // the thumb's half of the screen is kept free of Android's sideways gestures
    private BannerAds ads;
    private WorldScores scores;
    private WebView web;
    private boolean usedFallback = false;
    private long loadedAt = 0;       // when the page was last (re)started
    private int stuck = 0;           // "page not answering" reports in a row
    private int restarts = 0;        // stuck pages started again this session
    private long goneSince = 0;      // the page stopping: when the current minute of counting began
    private int goneCount = 0;       //   and how many times in that minute
    private boolean resumed = false;
    private boolean reloadOnResume = false;   // the page stopped while the game was in the background

    // The screen stays on while you play. With no touch for two minutes (the phone put down on the menu, say) the
    // phone's own screen timeout takes over again, and the next touch keeps it on once more.
    private static final long IDLE_MS = 120_000;
    private final Handler idle = new Handler(Looper.getMainLooper());
    private long lastTouch = 0;
    private boolean awake = false;
    private final Runnable sleepCheck = new Runnable() {
        @Override
        public void run() {
            long left = lastTouch + IDLE_MS - SystemClock.uptimeMillis();
            if (left > 0) { idle.postDelayed(this, left); return; }
            awake = false;
            getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
            Log.i(TAG, "no touch for two minutes: the screen may go to sleep as usual");
        }
    };

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        Window w = getWindow();
        stayAwake();
        if (Build.VERSION.SDK_INT >= 28) {
            WindowManager.LayoutParams lp = w.getAttributes();
            lp.layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES;
            w.setAttributes(lp);
        }
        if (Build.VERSION.SDK_INT >= 30) w.setDecorFitsSystemWindows(false);
        applyFrameCap();       // 60 pictures a second

        root = new FrameLayout(this);
        root.setBackgroundColor(getColor(R.color.space));
        LinearLayout column = new LinearLayout(this);
        column.setOrientation(LinearLayout.VERTICAL);
        FrameLayout strip = new FrameLayout(this);       // always this high, so the game never jumps when an ad arrives
        float dp = getResources().getDisplayMetrics().density;
        column.addView(strip, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, Math.round((BANNER_DP + GAP_DP) * dp)));
        stage = new FrameLayout(this);
        column.addView(stage, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f));
        stage.addOnLayoutChangeListener((v, l, t, r, b, ol, ot, or, ob) -> { if (guarding && (r - l != or - ol || b - t != ob - ot)) guardGestures(true); });
        root.addView(column, new FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT));
        setContentView(root);
        // The game stays clear of the camera cut-out; the strip there is the dark sky colour.
        root.setOnApplyWindowInsetsListener((v, insets) -> {
            int l = 0, t = 0, r = 0, b = 0;
            if (Build.VERSION.SDK_INT >= 30) {
                Insets c = insets.getInsets(WindowInsets.Type.displayCutout());
                l = c.left; t = c.top; r = c.right; b = c.bottom;
            } else if (Build.VERSION.SDK_INT >= 28) {
                DisplayCutout c = insets.getDisplayCutout();
                if (c != null) {
                    l = c.getSafeInsetLeft(); t = c.getSafeInsetTop(); r = c.getSafeInsetRight(); b = c.getSafeInsetBottom();
                }
            }
            v.setPadding(l, t, r, b);
            // The game is already clear of the cut-out, so the page must not make room for it a second time.
            // Newer versions of Android's web view pass these insets on to the page as well: it gets none.
            return consumed(insets);
        });

        // Test copies of the app only (never the Google Play build): lets the emulator test look inside the page.
        if ((getApplicationInfo().flags & ApplicationInfo.FLAG_DEBUGGABLE) != 0) WebView.setWebContentsDebuggingEnabled(true);

        scores = new WorldScores(this, this::toast);
        ads = new BannerAds(this, strip, this::sendPrivacy);
        makeWebView();
        load(START);
        ads.start();

        if (Build.VERSION.SDK_INT >= 33) {
            OnBackInvokedCallback back = this::handleBack;
            getOnBackInvokedDispatcher().registerOnBackInvokedCallback(OnBackInvokedDispatcher.PRIORITY_DEFAULT, back);
        }
        hideSystemBars();
    }

    @SuppressLint("SetJavaScriptEnabled")
    private void makeWebView() {
        web = new WebView(this);
        web.setBackgroundColor(getColor(R.color.space));
        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);                  // saved progress and settings
        s.setMediaPlaybackRequiresUserGesture(false);  // the music can start with the game
        s.setAllowFileAccess(false);
        s.setAllowContentAccess(false);
        s.setSupportZoom(false);
        s.setBuiltInZoomControls(false);
        s.setDisplayZoomControls(false);
        s.setTextZoom(100);                            // the game's own sizes, whatever the phone's font size
        s.setCacheMode(WebSettings.LOAD_NO_CACHE);
        web.setOverScrollMode(View.OVER_SCROLL_NEVER);
        web.setVerticalScrollBarEnabled(false);
        web.setHorizontalScrollBarEnabled(false);
        web.setHapticFeedbackEnabled(false);
        web.setLongClickable(false);
        web.setOnLongClickListener(v -> true);
        web.setWebViewClient(new GameClient());
        if (Build.VERSION.SDK_INT >= 29) web.setWebViewRenderProcessClient(getMainExecutor(), new StuckWatch());
        web.addJavascriptInterface(new AppBridge(), "CIApp");   // the game's own page only: it never loads anything else
        web.setWebChromeClient(new WebChromeClient() {
            @Override
            public boolean onConsoleMessage(ConsoleMessage m) {
                Log.i(TAG, m.messageLevel() + " " + m.message() + " (line " + m.lineNumber() + ")");
                return true;
            }
        });
        stage.addView(web, new FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT));
    }

    /** What the game's page may ask of the app (window.CIApp in index.html). */
    private final class AppBridge {
        /** A buzz: one length in thousandths of a second, or on, off, on... as "30,40,60". */
        @JavascriptInterface
        public void haptic(String pattern) {
            runOnUiThread(() -> buzz(pattern));
        }

        /** A new best on this difficulty. */
        @JavascriptInterface
        public void submitScore(String mode, double score) {
            if (score > 0 && score < 9e18) runOnUiThread(() -> scores.submit(mode, (long) score));
        }

        /** High scores, World scores button. */
        @JavascriptInterface
        public void showScores(String mode) {
            runOnUiThread(() -> scores.show(mode));
        }

        /** About: the privacy policy and the game's web page. Only pages of the game's own site, never anything else. */
        @JavascriptInterface
        public void openUrl(String address) {
            runOnUiThread(() -> openSite(address));
        }

        /** Settings, Privacy settings: how things stand comes back through window.ciPrivacy. */
        @JavascriptInterface
        public void getPrivacy() {
            runOnUiThread(MainActivity.this::sendPrivacy);
        }

        @JavascriptInterface
        public void setPersonalAds(boolean on) {
            runOnUiThread(() -> ads.setPersonal(on));
        }

        /** A level started or stopped being played (pause, menu, level cleared). */
        @JavascriptInterface
        public void setPlaying(boolean on) {
            runOnUiThread(() -> guardGestures(on));
        }

        @JavascriptInterface
        public void showConsent() {
            runOnUiThread(() -> ads.showConsent());
        }
    }

    /**
     * While a level is being played, the lower half of the screen is for the thumb:
     *   - a swipe up from the bottom edge brings back the phone's hidden buttons (or bar), right under the thumb, where
     *     the next touch would switch apps. They are hidden again at once (see barsWatch);
     *   - with gesture navigation, Android's sideways gestures there (Back, and jumping to the last app) are switched off.
     * On menus and in a pause everything is as usual, so the gear button is always the way out.
     */
    private void guardGestures(boolean playing) {
        guarding = playing;
        hideSystemBars();
        idle.removeCallbacks(barsWatch);
        if (playing) idle.postDelayed(barsWatch, BARS_LOOK_MS);
        if (Build.VERSION.SDK_INT < 29) return;
        int w = stage.getWidth(), h = stage.getHeight();
        stage.setSystemGestureExclusionRects(playing && h > 0
                ? Collections.singletonList(new Rect(0, h / 2, w, h)) : Collections.<Rect>emptyList());
    }

    // The phone's bars came back while a level is being played: away again, before a thumb can land on them. Checked over
    // and over while playing, because one request to hide can get lost while the bars are still sliding in.
    private static final long BARS_LOOK_MS = 70;
    private int barsTries = 0, barsCount = 0;
    private long barsSince = 0;
    private final Runnable barsWatch = new Runnable() {
        @Override
        public void run() {
            if (!guarding || !resumed || Build.VERSION.SDK_INT < 30) return;
            WindowInsets now = root.getRootWindowInsets();
            boolean up = now != null && (now.isVisible(WindowInsets.Type.navigationBars()) || now.isVisible(WindowInsets.Type.statusBars()));
            if (!up) {
                if (barsTries > 0) Log.i(TAG, "bars hidden again after " + barsTries);
                barsTries = 0;
            } else {
                if (barsTries++ == 0) barsCame();
                WindowInsetsController c = getWindow().getInsetsController();
                if (c != null) {
                    if (barsTries % 4 == 0) c.show(WindowInsets.Type.systemBars());      // the phone thinks they are hidden already: say it anew
                    c.hide(WindowInsets.Type.systemBars());
                }
            }
            idle.postDelayed(this, BARS_LOOK_MS);
        }
    };

    private void barsCame() {
        long t = SystemClock.elapsedRealtime();                        // again and again: perhaps someone wants to leave
        if (t - barsSince > 8000) { barsSince = t; barsCount = 0; }
        if (++barsCount == 4) toast("To leave the game, tap the gear first");
    }

    private void run(String js) {
        if (web != null) web.evaluateJavascript(js, null);
    }

    private void sendPrivacy() {
        if (ads != null) run("window.ciPrivacy&&window.ciPrivacy(" + ads.state() + ")");
    }

    /** A short message in the game's own style. */
    private void toast(String words) {
        run("window.ciToast&&window.ciToast(" + JSONObject.quote(words) + ")");
    }

    private void openSite(String address) {
        Uri u = Uri.parse(address == null ? "" : address);
        if (!"https".equals(u.getScheme()) || !"www.exodusstar.com".equals(u.getHost())) {
            Log.w(TAG, "the page asked to open something unknown");
            return;
        }
        try {
            startActivity(new Intent(Intent.ACTION_VIEW, u).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
        } catch (ActivityNotFoundException e) {
            toast("No web browser on this phone");
        }
    }

    @SuppressWarnings("deprecation")
    private void buzz(String pattern) {
        Vibrator v = (Vibrator) getSystemService(VIBRATOR_SERVICE);
        if (v == null || pattern == null || !resumed) return;
        String[] parts = pattern.split(",");
        if (parts.length > 16) return;
        long[] times = new long[parts.length + 1];         // Android wants a wait first, then on, off, on...
        try {
            for (int i = 0; i < parts.length; i++) times[i + 1] = Math.max(0, Math.min(400, Math.round(Double.parseDouble(parts[i].trim()))));
        } catch (NumberFormatException e) {
            return;
        }
        if (times[1] < 1) return;
        try {
            if (Build.VERSION.SDK_INT >= 26) v.vibrate(times.length == 2 ? VibrationEffect.createOneShot(times[1], VibrationEffect.DEFAULT_AMPLITUDE) : VibrationEffect.createWaveform(times, -1));
            else v.vibrate(times, -1);
        } catch (RuntimeException e) {
            Log.w(TAG, "no buzz: " + e);
        }
    }

    /** A touch: the screen stays on (see IDLE_MS). */
    private void stayAwake() {
        lastTouch = SystemClock.uptimeMillis();
        if (awake) return;
        awake = true;
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        idle.removeCallbacks(sleepCheck);
        idle.postDelayed(sleepCheck, IDLE_MS);
    }

    @Override
    public boolean dispatchTouchEvent(MotionEvent ev) {
        lastTouch = SystemClock.uptimeMillis();   // every touch, including a thumb sliding the cannon
        if (!awake) stayAwake();
        return super.dispatchTouchEvent(ev);
    }

    /** Many phones refresh 90 or 120 times a second. Held to 60 the game does half the work, which saves the battery. */
    @SuppressWarnings("deprecation")
    private void applyFrameCap() {
        Window w = getWindow();
        WindowManager.LayoutParams lp = w.getAttributes();
        int mode = 0;
        try {
            Display d = Build.VERSION.SDK_INT >= 30 ? getDisplay() : getWindowManager().getDefaultDisplay();
            Display.Mode cur = d.getMode();
            for (Display.Mode m : d.getSupportedModes()) {
                if (m.getPhysicalWidth() == cur.getPhysicalWidth() && m.getPhysicalHeight() == cur.getPhysicalHeight()
                        && Math.abs(m.getRefreshRate() - 60f) < 1.5f) { mode = m.getModeId(); break; }
            }
        } catch (RuntimeException e) {
            mode = 0;
        }
        lp.preferredRefreshRate = 60f;
        lp.preferredDisplayModeId = mode;
        w.setAttributes(lp);
    }

    private void load(String url) {
        loadedAt = SystemClock.elapsedRealtime();
        stuck = 0;
        web.loadUrl(url);
    }

    @SuppressWarnings("deprecation")
    private static WindowInsets consumed(WindowInsets insets) {
        if (Build.VERSION.SDK_INT >= 30) return WindowInsets.CONSUMED;
        WindowInsets w = insets;
        if (Build.VERSION.SDK_INT >= 28) w = w.consumeDisplayCutout();
        return w.consumeSystemWindowInsets().consumeStableInsets();
    }

    /**
     * If the page ever stops answering (you keep touching the screen and nothing happens for about ten seconds),
     * start it again: the game comes back on its menu, where Continue picks up the run from its last save. Never in the first half minute, while a slow phone may still be opening the game,
     * and at most three times a session.
     */
    @android.annotation.TargetApi(29)
    private final class StuckWatch extends WebViewRenderProcessClient {
        @Override
        public void onRenderProcessUnresponsive(WebView view, WebViewRenderProcess renderer) {
            stuck++;
            Log.w(TAG, "page not answering (" + stuck + ")");
            if (stuck >= 2 && renderer != null && restarts < 3 && SystemClock.elapsedRealtime() - loadedAt > 30000) {
                restarts++;
                stuck = 0;
                Log.w(TAG, "restarting the stuck page");
                renderer.terminate();      // onRenderProcessGone below starts it again
            }
        }

        @Override
        public void onRenderProcessResponsive(WebView view, WebViewRenderProcess renderer) {
            if (stuck > 0) Log.i(TAG, "page answering again");
            stuck = 0;
        }
    }

    /**
     * Back button or gesture: the game decides (pause, or step back a page). On the main menu the game steps aside
     * to the home screen, as apps do on Android 12 and newer, and stays ready to come straight back to.
     */
    private void handleBack() {
        if (web == null) { leave(); return; }
        web.evaluateJavascript("(function(){try{return (window.ciBack&&window.ciBack())?'1':'0';}catch(e){return '0';}})()",
                value -> { if (!"\"1\"".equals(value)) leave(); });
    }

    private void leave() {
        if (!moveTaskToBack(true)) finish();
    }

    // Android 12 and older, button and gesture alike. Android 13 and newer use the callback registered in onCreate.
    @SuppressLint("GestureBackNavigation")
    @SuppressWarnings("deprecation")
    @Override
    public void onBackPressed() {
        handleBack();
    }

    @SuppressWarnings("deprecation")
    private void hideSystemBars() {
        Window w = getWindow();
        if (Build.VERSION.SDK_INT >= 30) {
            WindowInsetsController c = w.getInsetsController();
            if (c != null) {
                // Playing: a swipe shows the bars the plain way, which the app can see and undo (barsWatch). Otherwise
                // they float over the game for a few seconds, as usual in full-screen apps, and the app is not told.
                c.setSystemBarsBehavior(guarding ? WindowInsetsController.BEHAVIOR_DEFAULT : WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
                c.hide(WindowInsets.Type.systemBars());
            }
        } else {
            w.getDecorView().setSystemUiVisibility(
                    View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY | View.SYSTEM_UI_FLAG_FULLSCREEN | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
                            | View.SYSTEM_UI_FLAG_LAYOUT_STABLE | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
                            | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN);
        }
    }

    @Override
    public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        if (hasFocus) hideSystemBars();
    }

    @Override
    protected void onPause() {
        resumed = false;
        ads.pause();
        idle.removeCallbacks(sleepCheck);
        idle.removeCallbacks(barsWatch);
        awake = false;
        getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        if (web != null) {
            web.evaluateJavascript("window.ciPause&&window.ciPause()", null);   // pause the game, stop the sound
            web.onPause();
        }
        super.onPause();
    }

    @Override
    protected void onResume() {
        super.onResume();
        resumed = true;
        ads.resume();
        scores.sendWaiting();
        stayAwake();
        if (reloadOnResume && web == null) restartPage();
        if (web != null) {
            web.onResume();
            web.evaluateJavascript("window.ciResume&&window.ciResume()", null);
        }
        hideSystemBars();
    }

    /** A new page in place of one that stopped. */
    private void restartPage() {
        reloadOnResume = false;
        guardGestures(false);
        makeWebView();
        load(usedFallback ? FALLBACK : START);
    }

    @Override
    protected void onDestroy() {
        idle.removeCallbacks(sleepCheck);
        ads.close();
        if (web != null) {
            stage.removeView(web);
            web.destroy();
            web = null;
        }
        super.onDestroy();
    }

    /** Serves the game from the app's own files at https://appassets.androidplatform.net/ (nothing goes online). */
    private final class GameClient extends WebViewClient {
        @Override
        public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest req) {
            if (!HOST.equals(req.getUrl().getHost())) return null;
            String path = req.getUrl().getPath();
            if (path == null || path.isEmpty() || path.equals("/")) path = "/index.html";
            String name = path.substring(1);
            Map<String, String> headers = new HashMap<>();
            headers.put("Cache-Control", "no-cache");
            try {
                InputStream in = getAssets().open(name);
                return new WebResourceResponse(mimeOf(name), "UTF-8", 200, "OK", headers, in);
            } catch (IOException e) {
                return new WebResourceResponse("text/plain", "UTF-8", 404, "Not Found", headers, null);
            }
        }

        @Override
        public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest req) {
            return !HOST.equals(req.getUrl().getHost());   // the game never leaves its page
        }

        @Override
        public void onReceivedError(WebView view, WebResourceRequest req, WebResourceError err) {
            // Should the private address ever fail to load, open the same file directly instead.
            if (req.isForMainFrame() && !usedFallback) {
                usedFallback = true;
                Log.w(TAG, "start page failed (" + err.getErrorCode() + " " + err.getDescription() + "), opening the file directly");
                view.loadUrl(FALLBACK);
            }
        }

        @Override
        public boolean onRenderProcessGone(WebView view, RenderProcessGoneDetail detail) {
            // The page stopped (the phone ran short of memory, or a crash): start it again instead of closing the app.
            // In the background, wait until the player comes back. If it stops again and again (four times in a
            // minute), close the app rather than go round in circles.
            Log.w(TAG, "page process gone, crashed=" + (Build.VERSION.SDK_INT >= 26 && detail.didCrash()));
            if (view != web) return true;
            stage.removeView(web);
            web.destroy();
            web = null;
            long now = SystemClock.elapsedRealtime();
            if (goneSince == 0 || now - goneSince > 60000) { goneSince = now; goneCount = 0; }
            if (++goneCount > 3) {
                Log.w(TAG, "the page keeps stopping: closing the app");
                finish();
                return true;
            }
            if (resumed) restartPage();
            else { reloadOnResume = true; Log.i(TAG, "the page will start again when the game is back in front"); }
            return true;
        }
    }

    private static String mimeOf(String name) {
        String n = name.toLowerCase(java.util.Locale.ROOT);
        if (n.endsWith(".html") || n.endsWith(".htm")) return "text/html";
        if (n.endsWith(".js")) return "text/javascript";
        if (n.endsWith(".css")) return "text/css";
        if (n.endsWith(".json")) return "application/json";
        if (n.endsWith(".png")) return "image/png";
        if (n.endsWith(".jpg") || n.endsWith(".jpeg")) return "image/jpeg";
        if (n.endsWith(".webp")) return "image/webp";
        if (n.endsWith(".svg")) return "image/svg+xml";
        if (n.endsWith(".woff2")) return "font/woff2";
        if (n.endsWith(".mp3")) return "audio/mpeg";
        if (n.endsWith(".ogg")) return "audio/ogg";
        if (n.endsWith(".wav")) return "audio/wav";
        return "application/octet-stream";
    }
}

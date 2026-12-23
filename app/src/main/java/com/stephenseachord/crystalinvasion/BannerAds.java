package com.stephenseachord.crystalinvasion;

import static com.stephenseachord.crystalinvasion.CrystalApp.TAG;

import android.app.Activity;
import android.content.Context;
import android.content.SharedPreferences;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import android.view.Gravity;
import android.widget.FrameLayout;

import androidx.annotation.NonNull;

import com.google.android.libraries.ads.mobile.sdk.MobileAds;
import com.google.android.libraries.ads.mobile.sdk.banner.AdSize;
import com.google.android.libraries.ads.mobile.sdk.banner.AdView;
import com.google.android.libraries.ads.mobile.sdk.banner.BannerAd;
import com.google.android.libraries.ads.mobile.sdk.banner.BannerAdRequest;
import com.google.android.libraries.ads.mobile.sdk.common.AdLoadCallback;
import com.google.android.libraries.ads.mobile.sdk.common.AgeRestrictedTreatment;
import com.google.android.libraries.ads.mobile.sdk.common.LoadAdError;
import com.google.android.libraries.ads.mobile.sdk.common.RequestConfiguration;
import com.google.android.libraries.ads.mobile.sdk.initialization.InitializationConfig;
import com.google.android.ump.ConsentInformation;
import com.google.android.ump.ConsentRequestParameters;
import com.google.android.ump.UserMessagingPlatform;

import org.json.JSONException;
import org.json.JSONObject;

/**
 * The banner at the top, and the player's choices about it. In order, at every start:
 *   1. the store's age range (StoreAge): under 18 means no personalized ads, whatever else is chosen;
 *   2. Google's consent message, which shows itself only where it is needed (Europe, the UK, Switzerland);
 *   3. the banner, and only if Google's consent check says ads may be asked for.
 * These are the promises in the game's privacy policy (exodusstar.com/crystalinvasionprivacy): keep the two together.
 */
final class BannerAds {
    private static final boolean TEST_ADS = BuildConfig.BANNER_ID.equals(BuildConfig.TEST_BANNER_ID);
    private static final long RETRY_FIRST_MS = 30_000, RETRY_MOST_MS = 300_000;

    private final Activity activity;
    private final FrameLayout strip;
    private final Runnable changed;                    // tells the game's Privacy settings screen
    private final SharedPreferences prefs;
    private final ConsentInformation consent;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final Runnable retry = this::load;

    private StoreAge.Group age = StoreAge.Group.UNKNOWN;
    private AdView view;
    private boolean starting = false, ready = false, closed = false, front = false, wantsLoad = false, retrying = false, askAgain = false;
    private long wait = RETRY_FIRST_MS;

    BannerAds(Activity activity, FrameLayout strip, Runnable changed) {
        this.activity = activity;
        this.strip = strip;
        this.changed = changed;
        prefs = activity.getSharedPreferences("ads", Context.MODE_PRIVATE);
        consent = UserMessagingPlatform.getConsentInformation(activity);
    }

    void start() {
        StoreAge.ask(activity, g -> { if (closed) return; age = g; changed.run(); askConsent(); });
    }

    private boolean under18() { return age == StoreAge.Group.CHILD || age == StoreAge.Group.TEEN; }

    private void askConsent() {
        askAgain = false;
        ConsentRequestParameters p = new ConsentRequestParameters.Builder().setTagForUnderAgeOfConsent(under18()).build();
        consent.requestConsentInfoUpdate(activity, p,
                () -> UserMessagingPlatform.loadAndShowConsentFormIfRequired(activity, e -> {
                    if (e != null) Log.w(TAG, "consent message: " + e.getMessage());
                    changed.run();
                    begin();
                }),
                e -> { Log.w(TAG, "consent check: " + e.getMessage()); changed.run(); begin(); askAgain = !starting; });
    }

    /** Starts Google's ads once, and only when they are allowed. Google's own test banner needs nobody's consent. */
    private void begin() {
        if (closed || starting || !(consent.canRequestAds() || TEST_ADS)) return;
        starting = true;
        RequestConfiguration rules = rules();
        Context app = activity.getApplicationContext();
        String id = activity.getString(R.string.admob_app_id);
        new Thread(() -> {
            try {
                MobileAds.initialize(app, new InitializationConfig.Builder(id).setRequestConfiguration(rules).build(), s -> { });
            } catch (RuntimeException e) {
                Log.w(TAG, "ads did not start: " + e);
                return;
            }
            main.post(() -> { ready = true; MobileAds.setRequestConfiguration(rules()); load(); });
        }, "ads-start").start();
    }

    private RequestConfiguration rules() {
        boolean personal = personal();
        return new RequestConfiguration.Builder()
                .setMaxAdContentRating(RequestConfiguration.MaxAdContentRating.MAX_AD_CONTENT_RATING_T)      // nothing above Teen
                .setAgeRestrictedTreatment(age == StoreAge.Group.CHILD ? AgeRestrictedTreatment.CHILD
                        : age == StoreAge.Group.TEEN ? AgeRestrictedTreatment.TEEN : AgeRestrictedTreatment.UNSPECIFIED)
                .setPublisherPrivacyPersonalizationState(personal ? RequestConfiguration.PublisherPrivacyPersonalizationState.DEFAULT
                        : RequestConfiguration.PublisherPrivacyPersonalizationState.DISABLED)
                .setCoarseLocationCollectionEnabled(false)
                .build();
    }

    private boolean personal() { return !under18() && prefs.getBoolean("personal", true); }

    private void load() {
        main.removeCallbacks(retry); retrying = false;
        if (closed || !ready || !(consent.canRequestAds() || TEST_ADS)) return;
        if (!front) { wantsLoad = true; return; }
        wantsLoad = false;
        AdView fresh = new AdView(activity);
        AdView old = view;
        view = fresh;
        strip.addView(fresh, new FrameLayout.LayoutParams(FrameLayout.LayoutParams.WRAP_CONTENT, FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.TOP | Gravity.CENTER_HORIZONTAL));
        if (old != null) { strip.removeView(old); old.destroy(); }
        fresh.loadAd(new BannerAdRequest.Builder(BuildConfig.BANNER_ID, AdSize.BANNER).build(), new AdLoadCallback<BannerAd>() {
            @Override
            public void onAdLoaded(@NonNull BannerAd ad) {
                main.post(() -> { wait = RETRY_FIRST_MS; Log.i(TAG, "banner showing" + (TEST_ADS ? " (Google's test ad)" : "") + ", personalized: " + personal()); });
            }

            @Override
            public void onAdFailedToLoad(@NonNull LoadAdError e) {
                main.post(() -> {
                    if (closed || view != fresh) return;
                    Log.i(TAG, "no banner now (" + e.getMessage() + "), trying again in " + wait / 1000 + " s");
                    main.postDelayed(retry, wait); retrying = true;
                    wait = Math.min(RETRY_MOST_MS, wait * 2);
                });
            }
        });
    }

    // ---- Privacy settings in the game -----------------------------------------------------------------------

    /** What the Privacy settings screen shows, as {personal, locked, consent}. */
    String state() {
        try {
            return new JSONObject().put("personal", personal()).put("locked", under18())
                    .put("consent", consent.getPrivacyOptionsRequirementStatus() == ConsentInformation.PrivacyOptionsRequirementStatus.REQUIRED).toString();
        } catch (JSONException e) {
            return "{}";
        }
    }

    void setPersonal(boolean on) {
        prefs.edit().putBoolean("personal", on).apply();
        Log.i(TAG, "personalized ads: " + (personal() ? "on" : "off"));
        if (ready) { MobileAds.setRequestConfiguration(rules()); load(); }     // the banner on screen is replaced at once
        changed.run();
    }

    /** Google's own screen for changing an earlier answer to the consent message. */
    void showConsent() {
        UserMessagingPlatform.showPrivacyOptionsForm(activity, e -> {
            if (e != null) Log.w(TAG, "consent choices: " + e.getMessage());
            changed.run();
            if (!ready) begin();
            else if (consent.canRequestAds() || TEST_ADS) load();
            else removeBanner();
        });
    }

    // ---- The app comes and goes -----------------------------------------------------------------------------

    void resume() {
        front = true;
        if (askAgain) askConsent();                   // there was no internet the first time
        if (wantsLoad) load();
    }

    void pause() {
        front = false;
        if (retrying) { main.removeCallbacks(retry); retrying = false; wantsLoad = true; }
    }

    private void removeBanner() {
        main.removeCallbacks(retry);
        if (view == null) return;
        strip.removeView(view);
        view.destroy();
        view = null;
    }

    void close() {
        closed = true;
        removeBanner();
    }
}

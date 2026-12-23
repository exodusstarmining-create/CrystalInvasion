package com.stephenseachord.crystalinvasion;

import android.app.Application;
import android.util.Log;

import com.google.android.gms.games.PlayGamesSdk;

/** Runs once when the app starts. Google Play Games signs a player in by itself, so it starts here. */
public class CrystalApp extends Application {
    static final String TAG = "CrystalInvasion";

    @Override
    public void onCreate() {
        super.onCreate();
        if (BuildConfig.SCORES_READY) {
            try { PlayGamesSdk.initialize(this); } catch (RuntimeException e) { Log.w(TAG, "Play Games did not start: " + e); }
        }
    }
}

package com.stephenseachord.crystalinvasion;

import static com.stephenseachord.crystalinvasion.CrystalApp.TAG;

import android.app.Activity;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;

import com.google.android.play.agesignals.AgeSignalsAccessRequest;
import com.google.android.play.agesignals.AgeSignalsManager;
import com.google.android.play.agesignals.AgeSignalsManagerFactory;
import com.google.android.play.agesignals.AgeSignalsRequest;
import com.google.android.play.agesignals.ApplicableAgeFeaturesRequest;
import com.google.android.play.agesignals.model.ApplicableAgeFeature;

import java.util.function.Consumer;

/**
 * Asks Google Play for the player's age range (0-12, 13-15, 16-17, 18 and up), used only to choose the right ads.
 * It is asked for at every start and never stored or sent anywhere. Google's own question ("share your age range?")
 * is shown only where the law makes sharing mandatory; elsewhere the game takes what the player already shares.
 */
final class StoreAge {
    /** What the ads need to know. */
    enum Group { UNKNOWN, CHILD, TEEN, ADULT }

    private static final long PATIENCE_MS = 5_000;       // no answer (offline, no Play Store): carry on without one

    private final Activity activity;
    private final Consumer<Group> done;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final Runnable giveUp = () -> finish(Group.UNKNOWN, "no answer in time");
    private boolean finished = false;

    private StoreAge(Activity activity, Consumer<Group> done) {
        this.activity = activity;
        this.done = done;
    }

    /** Answers exactly once, on the main thread. */
    static void ask(Activity activity, Consumer<Group> done) {
        new StoreAge(activity, done).start();
    }

    private void start() {
        main.postDelayed(giveUp, PATIENCE_MS);
        try {
            AgeSignalsManager m = AgeSignalsManagerFactory.create(activity.getApplicationContext());
            m.getApplicableAgeFeatures(ApplicableAgeFeaturesRequest.builder().build())
                    .addOnSuccessListener(activity, r -> {
                        if (r.features().contains(ApplicableAgeFeature.MANDATORY_SHARING)) askPlayer(m); else read(m);
                    })
                    .addOnFailureListener(activity, e -> read(m));
        } catch (RuntimeException e) {
            finish(Group.UNKNOWN, "not available: " + e.getMessage());
        }
    }

    private void askPlayer(AgeSignalsManager m) {
        main.removeCallbacks(giveUp);                    // a person may be reading Google's question: no hurry
        m.requestAgeSignalsAccess(AgeSignalsAccessRequest.builder().setActivity(activity).build())
                .addOnCompleteListener(activity, t -> { main.postDelayed(giveUp, PATIENCE_MS); read(m); });
    }

    private void read(AgeSignalsManager m) {
        m.checkAgeSignals(AgeSignalsRequest.builder().build())
                .addOnSuccessListener(activity, r -> finish(group(r.ageLower(), r.ageUpper()), "answered"))
                .addOnFailureListener(activity, e -> finish(Group.UNKNOWN, e.getMessage()));
    }

    /** A range that reaches below an age counts as below it: 13-17 is a teen, 10-14 is a child. */
    static Group group(Integer lower, Integer upper) {
        if (lower == null && upper == null) return Group.UNKNOWN;
        int low = lower == null ? 0 : lower;
        return low >= 18 ? Group.ADULT : low >= 13 ? Group.TEEN : Group.CHILD;
    }

    private void finish(Group g, String why) {
        if (finished) return;
        finished = true;
        main.removeCallbacks(giveUp);
        Log.i(TAG, "store age range: " + (g == Group.UNKNOWN ? "unknown (" + why + ")" : "known"));     // never the age itself
        done.accept(g);
    }
}

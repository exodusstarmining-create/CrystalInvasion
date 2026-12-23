package com.stephenseachord.crystalinvasion;

import static com.stephenseachord.crystalinvasion.CrystalApp.TAG;

import android.app.Activity;
import android.content.Context;
import android.content.SharedPreferences;
import android.util.Log;

import com.google.android.gms.games.PlayGames;

import java.util.function.Consumer;

/**
 * World scores: Google Play Games keeps one board per difficulty. A new best made while signed out waits on the
 * phone and is sent the next time the player is signed in.
 */
final class WorldScores {
    private static final int SHOW_BOARD = 9004;
    private static final String[] MODES = { "easy", "medium", "hard", "insane" };

    private final Activity activity;
    private final SharedPreferences prefs;
    private final Consumer<String> toast;

    WorldScores(Activity activity, Consumer<String> toast) {
        this.activity = activity;
        this.toast = toast;
        prefs = activity.getSharedPreferences("scores", Context.MODE_PRIVATE);
    }

    private static String board(String mode) {
        switch (mode == null ? "" : mode) {
            case "easy": return BuildConfig.BOARD_EASY;
            case "medium": return BuildConfig.BOARD_MEDIUM;
            case "hard": return BuildConfig.BOARD_HARD;
            case "insane": return BuildConfig.BOARD_INSANE;
            default: return "";
        }
    }

    /** The game made a new best: remember it, and send it if the player is signed in. */
    void submit(String mode, long score) {
        if (score <= 0 || !java.util.Arrays.asList(MODES).contains(mode)) return;
        if (score > prefs.getLong("best_" + mode, 0)) prefs.edit().putLong("best_" + mode, score).apply();
        Log.i(TAG, "new best on " + mode + ": " + score);
        sendWaiting();
    }

    /** Sends every best that has not been sent yet. Quietly does nothing when signed out or offline. */
    void sendWaiting() {
        if (!BuildConfig.SCORES_READY) return;
        ifSignedIn(in -> { if (in) sendNow(); });
    }

    private void sendNow() {
        for (String mode : MODES) {
            long best = prefs.getLong("best_" + mode, 0);
            String board = board(mode);
            if (board.isEmpty() || best <= prefs.getLong("sent_" + mode, 0)) continue;
            PlayGames.getLeaderboardsClient(activity).submitScoreImmediate(board, best)
                    .addOnSuccessListener(d -> prefs.edit().putLong("sent_" + mode, best).apply())
                    .addOnFailureListener(e -> Log.i(TAG, "score for " + mode + " will be sent later: " + e.getMessage()));
        }
    }

    /** The World scores button: signs in first if needed, then shows the board for the difficulty being played. */
    void show(String mode) {
        String board = board(mode);
        if (!BuildConfig.SCORES_READY || board.isEmpty()) { toast.accept("World scores are coming soon"); return; }
        ifSignedIn(in -> {
            if (in) { open(board); return; }
            PlayGames.getGamesSignInClient(activity).signIn().addOnCompleteListener(activity, t -> {
                if (t.isSuccessful() && t.getResult().isAuthenticated()) open(board);
                else toast.accept("Sign in to Google Play Games to see world scores");
            });
        });
    }

    private void open(String board) {
        sendNow();
        PlayGames.getLeaderboardsClient(activity).getLeaderboardIntent(board)
                .addOnSuccessListener(activity, i -> activity.startActivityForResult(i, SHOW_BOARD))
                .addOnFailureListener(activity, e -> { Log.w(TAG, "could not open the board: " + e); toast.accept("World scores need the internet"); });
    }

    private void ifSignedIn(Consumer<Boolean> then) {
        PlayGames.getGamesSignInClient(activity).isAuthenticated()
                .addOnCompleteListener(activity, t -> then.accept(t.isSuccessful() && t.getResult().isAuthenticated()));
    }
}

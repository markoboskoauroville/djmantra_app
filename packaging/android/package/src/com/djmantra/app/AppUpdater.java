// DJ Mantra V93: the app asks to update when it starts (Marko, 14.11.2026: "When the application
// starts, it checks for it, downloads it, and asks you, 'Do you want to update?' Then I say 'yes,'
// and it downloads and runs the update."). A Java port of MANTRA_MANIFEST kits/android-updater
// (AppUpdater.kt): this app's main activity is Qt's own QtActivity, so the native side calls
// checkAtStart() once after the start and resume() whenever the app comes back to the front.
//
//   GitHub's Latest release of markoboskoauroville/djmantra_app, tag vN (N = the V number, "V93")
//   -> N greater than this app's V number -> the APK for this phone's processor (phone-arm64, or
//   emulator-x86_64 on an x86 emulator) is downloaded into the cache (on Wi-Fi first, then the
//   question; on mobile data the question first, with the size) -> "DJ Mantra V94 is ready. You
//   have V93. Do you want to update?" UPDATE / LATER -> Android's PackageInstaller (the same test
//   key every build, so it installs over the old one and keeps the library).
// After an update the app says once "Updated to V94".
package com.djmantra.app;

import android.app.Activity;
import android.app.AlertDialog;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.SharedPreferences;
import android.content.pm.PackageInstaller;
import android.net.ConnectivityManager;
import android.net.NetworkCapabilities;
import android.net.Uri;
import android.os.Build;
import android.provider.Settings;
import android.util.Log;
import android.widget.Toast;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.util.Locale;

public final class AppUpdater {
    private AppUpdater() {}

    private static final String REPO = "markoboskoauroville/djmantra_app";
    private static final String ACTION = "com.djmantra.app.UPDATE_STATUS";
    private static final String TAG = "AppUpdater";
    private static final String APP = "DJ Mantra";
    private static volatile boolean sBusy = false;
    private static volatile boolean sChecked = false;
    private static File sPending = null; // waiting for "Allow from this source"

    /** The V number of this app ("V93" -> 93), 0 if unknown. */
    static long current(Context c) {
        try {
            final String name = c.getPackageManager().getPackageInfo(c.getPackageName(), 0).versionName;
            return digits(name);
        } catch (Exception e) {
            return 0;
        }
    }

    private static long digits(String s) {
        if (s == null) {
            return 0;
        }
        final StringBuilder b = new StringBuilder();
        for (char ch : s.toCharArray()) {
            if (Character.isDigit(ch)) {
                b.append(ch);
            }
        }
        try {
            return b.length() == 0 ? 0 : Long.parseLong(b.toString());
        } catch (NumberFormatException e) {
            return 0;
        }
    }

    /** Once per start, from the native side (QmlDJMantra), a few seconds after the window is up. */
    public static void checkAtStart(Context context) {
        if (!(context instanceof Activity)) {
            Log.i(TAG, "no activity, no update check");
            return;
        }
        final Activity a = (Activity) context;
        a.runOnUiThread(() -> sayIfUpdated(a));
        if (sBusy || sChecked) {
            return;
        }
        sBusy = true;
        sChecked = true;
        new Thread(() -> {
            try {
                check(a);
            } catch (Exception e) {
                Log.w(TAG, "check failed: " + e);
            } finally {
                sBusy = false;
            }
        }, "updater").start();
    }

    /** Back from the one-time "Allow from this source" page: the install carries on by itself. */
    public static void resume(Context context) {
        if (!(context instanceof Activity)) {
            return;
        }
        final Activity a = (Activity) context;
        final File p = sPending;
        if (p == null) {
            return;
        }
        a.runOnUiThread(() -> {
            if (sPending != null && a.getPackageManager().canRequestPackageInstalls()) {
                sPending = null;
                install(a, p);
            }
        });
    }

    private static void sayIfUpdated(Activity a) {
        final SharedPreferences p = a.getSharedPreferences("updater", Context.MODE_PRIVATE);
        final long now = current(a);
        final long last = p.getLong("lastRun", 0L);
        if (last != 0L && last < now && !a.isFinishing()) {
            new AlertDialog.Builder(a)
                    .setTitle("Updated to V" + now)
                    .setMessage(APP + " went from V" + last + " to V" + now
                            + ". Your songs, playlists and settings are still here.")
                    .setPositiveButton("OK", null)
                    .show();
        }
        p.edit().putLong("lastRun", now).apply();
        final File[] old = new File(a.getCacheDir(), "update").listFiles();
        if (old != null) {
            for (File f : old) {
                if (digits(f.getName()) <= now) {
                    f.delete();
                }
            }
        }
    }

    private static boolean x86() {
        final String[] abis = Build.SUPPORTED_ABIS;
        return abis.length > 0 && abis[0].startsWith("x86");
    }

    private static void check(Activity a) throws Exception {
        final HttpURLConnection c = (HttpURLConnection) new URL(
                "https://api.github.com/repos/" + REPO + "/releases/latest").openConnection();
        c.setConnectTimeout(8000);
        c.setReadTimeout(8000);
        c.setRequestProperty("Accept", "application/vnd.github+json");
        if (c.getResponseCode() != 200) {
            Log.i(TAG, "no release info (" + c.getResponseCode() + ")");
            return;
        }
        final JSONObject j = new JSONObject(readAll(c.getInputStream()));
        final String tag = j.optString("tag_name");
        final long v = digits(tag);
        final long now = current(a);
        if (v <= now) {
            Log.i(TAG, "V" + now + " is the newest (Latest is " + tag + ")");
            return;
        }
        final JSONArray assets = j.optJSONArray("assets");
        if (assets == null) {
            return;
        }
        final String want = x86() ? "emulator" : "phone";
        String url = "";
        long size = 0;
        for (int i = 0; i < assets.length(); i++) {
            final JSONObject o = assets.getJSONObject(i);
            final String name = o.optString("name");
            if (name.endsWith(".apk") && name.contains(want)) {
                url = o.optString("browser_download_url");
                size = o.optLong("size");
            }
        }
        if (url.isEmpty()) {
            Log.i(TAG, tag + " has no " + want + " APK");
            return;
        }
        String notes = j.optString("body").trim();
        if (notes.length() > 300) {
            notes = notes.substring(0, 300) + "...";
        }
        final File dir = new File(a.getCacheDir(), "update");
        dir.mkdirs();
        final File apk = new File(dir, "V" + v + ".apk");
        final boolean have = apk.exists() && apk.length() == size;
        final String mb = String.format(Locale.US, "%.0f MB", size / 1e6);
        final String fNotes = notes;
        final String fUrl = url;
        final long fSize = size;
        Log.i(TAG, "V" + v + " is out, this is V" + now);
        if (have || !metered(a)) {
            if (!have && !download(url, apk, size)) {
                return;
            }
            a.runOnUiThread(() -> ask(a, v, now, fNotes, "", apk, null, 0));
        } else {
            a.runOnUiThread(() -> ask(a, v, now, fNotes,
                    "\n\nOn mobile data: the download is " + mb + ".", apk, fUrl, fSize));
        }
    }

    private static String readAll(InputStream in) throws Exception {
        try (InputStream i = in; ByteArrayOutputStream o = new ByteArrayOutputStream()) {
            final byte[] buffer = new byte[16384];
            int n;
            while ((n = i.read(buffer)) > 0) {
                o.write(buffer, 0, n);
            }
            return o.toString("UTF-8");
        }
    }

    private static boolean metered(Context c) {
        final ConnectivityManager cm = c.getSystemService(ConnectivityManager.class);
        final NetworkCapabilities nc = cm == null ? null : cm.getNetworkCapabilities(cm.getActiveNetwork());
        return nc == null || !nc.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED);
    }

    private static boolean download(String url, File to, long size) {
        final File part = new File(to.getPath() + ".part");
        try {
            final HttpURLConnection c = (HttpURLConnection) new URL(url).openConnection();
            c.setInstanceFollowRedirects(true);
            c.setConnectTimeout(10000);
            c.setReadTimeout(30000);
            try (InputStream i = c.getInputStream(); OutputStream o = new FileOutputStream(part)) {
                final byte[] buffer = new byte[65536];
                int n;
                while ((n = i.read(buffer)) > 0) {
                    o.write(buffer, 0, n);
                }
            }
            if (part.length() != size) {
                part.delete();
                return false;
            }
            return part.renameTo(to);
        } catch (Exception e) {
            Log.w(TAG, "download failed: " + e);
            part.delete();
            return false;
        }
    }

    private static void ask(Activity a, long v, long now, String notes, String extra, File apk,
            String url, long size) {
        if (a.isFinishing()) {
            return;
        }
        new AlertDialog.Builder(a)
                .setTitle(APP + " V" + v + " is ready")
                .setMessage("You have V" + now + ". Do you want to update?"
                        + (notes.isEmpty() ? "" : "\n\nWhat is new: " + notes) + extra)
                .setPositiveButton("UPDATE", (d, w) -> {
                    if (url == null) {
                        install(a, apk);
                        return;
                    }
                    Toast.makeText(a, "Downloading V" + v + "...", Toast.LENGTH_SHORT).show();
                    new Thread(() -> {
                        if (download(url, apk, size)) {
                            a.runOnUiThread(() -> install(a, apk));
                        } else {
                            a.runOnUiThread(() -> Toast.makeText(a,
                                    "Download failed. Asked again at the next start.",
                                    Toast.LENGTH_LONG).show());
                        }
                    }, "updater-download").start();
                })
                .setNegativeButton("LATER", null)
                .setCancelable(false)
                .show();
    }

    private static void install(Activity a, File apk) {
        // Android asks once to allow installs from this app; after that only its own confirmation
        if (!a.getPackageManager().canRequestPackageInstalls()) {
            sPending = apk;
            Toast.makeText(a, "Allow " + APP + " to install updates, then come back.", Toast.LENGTH_LONG).show();
            a.startActivity(new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:" + a.getPackageName())));
            return;
        }
        try {
            final PackageInstaller pi = a.getPackageManager().getPackageInstaller();
            final PackageInstaller.SessionParams params =
                    new PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL);
            params.setAppPackageName(a.getPackageName());
            final int id = pi.createSession(params);
            try (PackageInstaller.Session s = pi.openSession(id)) {
                try (OutputStream o = s.openWrite("app.apk", 0, apk.length());
                        InputStream i = new java.io.FileInputStream(apk)) {
                    final byte[] buffer = new byte[65536];
                    int n;
                    while ((n = i.read(buffer)) > 0) {
                        o.write(buffer, 0, n);
                    }
                    s.fsync(o);
                }
                final Context app = a.getApplicationContext();
                final BroadcastReceiver receiver = new BroadcastReceiver() {
                    @Override
                    public void onReceive(Context c, Intent i) {
                        final int st = i.getIntExtra(PackageInstaller.EXTRA_STATUS, -999);
                        if (st == PackageInstaller.STATUS_PENDING_USER_ACTION) {
                            final Intent confirm = i.getParcelableExtra(Intent.EXTRA_INTENT);
                            if (confirm != null) {
                                confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                                c.startActivity(confirm);
                            }
                        } else if (st == PackageInstaller.STATUS_SUCCESS) {
                            Log.i(TAG, "installed");
                        } else {
                            final String m = i.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE);
                            Log.w(TAG, "install status " + st + " " + m);
                            Toast.makeText(c, "Update failed: " + m, Toast.LENGTH_LONG).show();
                            try {
                                c.unregisterReceiver(this);
                            } catch (Exception ignored) {
                                // already gone
                            }
                        }
                    }
                };
                if (Build.VERSION.SDK_INT >= 33) {
                    app.registerReceiver(receiver, new IntentFilter(ACTION), Context.RECEIVER_NOT_EXPORTED);
                } else {
                    app.registerReceiver(receiver, new IntentFilter(ACTION));
                }
                final PendingIntent sender = PendingIntent.getBroadcast(a, id,
                        new Intent(ACTION).setPackage(a.getPackageName()),
                        PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_MUTABLE);
                s.commit(sender.getIntentSender());
            }
        } catch (Exception e) {
            Log.w(TAG, "install failed: " + e);
            Toast.makeText(a, "Update failed: " + e.getMessage(), Toast.LENGTH_LONG).show();
        }
    }
}

package app.omux.android;

import android.app.Activity;
import android.app.Application;
import android.content.Context;
import android.content.Intent;
import android.net.ConnectivityManager;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.os.Bundle;
import android.os.SystemClock;

/** Optional control of the installed Tailscale app through its automation actions. */
public final class TailscaleSession implements Application.ActivityLifecycleCallbacks {
    private static final String PACKAGE = "com.tailscale.ipn";
    private static final String PREF = "follow-omnix";
    private static final long CONNECT_COOLDOWN_MS = 5_000;
    private static TailscaleSession instance;
    private final Context context;
    private long lastConnectRequest = -CONNECT_COOLDOWN_MS;

    private TailscaleSession(Context context) {
        this.context = context;
    }

    public static void install(Activity activity) {
        if (instance != null) return;
        instance = new TailscaleSession(activity.getApplicationContext());
        activity.getApplication().registerActivityLifecycleCallbacks(instance);
    }

    static boolean enabled(Context context) {
        return context.getSharedPreferences("tailscale", Context.MODE_PRIVATE).getBoolean(PREF, false);
    }

    static void setEnabled(Activity activity, boolean enabled) {
        install(activity);
        activity.getSharedPreferences("tailscale", Context.MODE_PRIVATE).edit().putBoolean(PREF, enabled).apply();
        if (enabled) instance.connect();
    }

    @Override public void onActivityStarted(Activity activity) {
        if (enabled(context)) connect();
    }

    @Override public void onActivityCreated(Activity activity, Bundle state) {}
    @Override public void onActivityResumed(Activity activity) {}
    @Override public void onActivityPaused(Activity activity) {}
    @Override public void onActivityStopped(Activity activity) {}
    @Override public void onActivitySaveInstanceState(Activity activity, Bundle state) {}
    @Override public void onActivityDestroyed(Activity activity) {}

    private void connect() {
        long now = SystemClock.elapsedRealtime();
        if (now - lastConnectRequest < CONNECT_COOLDOWN_MS || hasActiveVPN()) return;
        Intent command = new Intent(PACKAGE + ".CONNECT_VPN").setPackage(PACKAGE);
        if (context.getPackageManager().queryBroadcastReceivers(command, 0).isEmpty()) return;
        lastConnectRequest = now;
        context.sendBroadcast(command);
    }

    private boolean hasActiveVPN() {
        ConnectivityManager manager = context.getSystemService(ConnectivityManager.class);
        if (manager == null) return true;
        for (Network network : manager.getAllNetworks()) {
            NetworkCapabilities capabilities = manager.getNetworkCapabilities(network);
            if (capabilities != null && capabilities.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) return true;
        }
        // A per-app VPN can be active even when it excludes Omnix.
        try {
            var interfaces = java.net.NetworkInterface.getNetworkInterfaces();
            while (interfaces != null && interfaces.hasMoreElements()) {
                var network = interfaces.nextElement();
                if (network.isUp() && (network.getName().startsWith("tun") || network.getName().startsWith("wg"))) {
                    return true;
                }
            }
        } catch (java.net.SocketException ignored) {
            return true;
        }
        return false;
    }
}

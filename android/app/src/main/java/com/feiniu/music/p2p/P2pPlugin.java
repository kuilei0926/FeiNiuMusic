package com.feiniu.music.p2p;

import android.os.Handler;
import android.os.Looper;
import com.feiniu.music.core.mobile.Mobile;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.atomic.AtomicInteger;
import java.lang.reflect.InvocationTargetException;

/** Platform bridge for the prebuilt FeiNiuMusicP2PCore AAR. */
public final class P2pPlugin implements FlutterPlugin, MethodChannel.MethodCallHandler {
    private final Handler main = new Handler(Looper.getMainLooper());
    private final ExecutorService starts = Executors.newSingleThreadExecutor();
    private final ExecutorService controls = Executors.newSingleThreadExecutor();
    private final AtomicInteger generation = new AtomicInteger();
    private MethodChannel channel;

    @Override public void onAttachedToEngine(FlutterPluginBinding binding) {
        channel = new MethodChannel(binding.getBinaryMessenger(), "com.feiniu.music/p2p");
        channel.setMethodCallHandler(this);
    }
    @Override public void onDetachedFromEngine(FlutterPluginBinding binding) {
        channel.setMethodCallHandler(null);
        generation.incrementAndGet();
        controls.execute(Mobile::stop);
        starts.shutdown(); controls.shutdown();
    }
    private static String startProxy(String fnId, boolean allowLanAccess) throws Exception {
        if (!allowLanAccess) {
            return Mobile.start(fnId);
        }
        try {
            return (String) Mobile.class
                    .getMethod("startWithListenAddress", String.class, String.class)
                    .invoke(null, fnId, "0.0.0.0");
        } catch (NoSuchMethodException error) {
            throw new IllegalStateException(
                    "当前 P2P Core 不支持局域网监听，请更新 FeiNiuMusicP2PCore AAR",
                    error);
        } catch (InvocationTargetException error) {
            Throwable cause = error.getCause();
            if (cause instanceof Exception) throw (Exception) cause;
            if (cause instanceof Error) throw (Error) cause;
            throw error;
        }
    }

    @Override public void onMethodCall(MethodCall call, MethodChannel.Result result) {
        switch (call.method) {
            case "isSupported": result.success(true); break;
            case "start": {
                String fnId = call.argument("fnId");
                boolean allowLanAccess = Boolean.TRUE.equals(call.argument("allowLanAccess"));
                if (fnId == null) { result.error("P2P_ARGUMENT", "FNID is required", null); return; }
                int current = generation.incrementAndGet();
                starts.execute(() -> {
                    try {
                        if (current != generation.get()) throw new IllegalStateException("P2P cancelled");
                        String value = startProxy(fnId, allowLanAccess);
                        main.post(() -> {
                            if (current == generation.get()) result.success(value);
                            else result.error("P2P_CANCELLED", "P2P cancelled", null);
                        });
                    } catch (Throwable error) { main.post(() -> result.error("P2P_ERROR", error.getMessage(), null)); }
                });
                break;
            }
            case "status": controls.execute(() -> {
                try { String value = Mobile.status(); main.post(() -> result.success(value)); }
                catch (Throwable error) { main.post(() -> result.error("P2P_ERROR", error.getMessage(), null)); }
            }); break;
            case "stop":
                generation.incrementAndGet();
                controls.execute(() -> {
                    try { Mobile.stop(); main.post(() -> result.success(null)); }
                    catch (Throwable error) { main.post(() -> result.error("P2P_ERROR", error.getMessage(), null)); }
                }); break;
            default: result.notImplemented();
        }
    }
}

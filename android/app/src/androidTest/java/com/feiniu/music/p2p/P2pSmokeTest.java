package com.feiniu.music.p2p;

import android.app.Instrumentation;
import android.os.Bundle;
import com.feiniu.music.core.mobile.Mobile;
import org.json.JSONObject;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.ConnectException;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** Optional live check: adb shell am instrument -w -e fnId <id> .../P2pSmokeTest */
public final class P2pSmokeTest extends Instrumentation {
    private Bundle arguments;

    @Override public void onCreate(Bundle args) { arguments = args; start(); }

    @Override public void onStart() {
        Bundle result = new Bundle();
        ExecutorService pool = Executors.newFixedThreadPool(4);
        try {
            String fnId = arguments.getString("fnId", "");
            JSONObject started = new JSONObject(Mobile.start(fnId));
            if (started.has("error")) throw new IOException(started.getString("error"));
            String base = started.getString("url");

            Response home = request(base, "/", null);
            if (home.status != 200 || home.body.length == 0) throw new IOException("Homepage HTTP " + home.status);
            String html = new String(home.body, StandardCharsets.UTF_8);
            Matcher asset = Pattern.compile("src=\"(/assets/[^\"]+\\.js)\"").matcher(html);
            if (!asset.find()) throw new IOException("Homepage did not contain a JS asset");
            String assetPath = asset.group(1);

            List<Future<Integer>> requests = new ArrayList<>();
            for (int i = 0; i < 4; i++) {
                String path = (i & 1) == 0 ? "/" : assetPath;
                requests.add(pool.submit(() -> {
                    Response response = request(base, path, null);
                    if (response.status != 200 || response.body.length == 0) throw new IOException("HTTP " + response.status);
                    return response.body.length;
                }));
            }
            for (Future<Integer> request : requests) request.get(25, TimeUnit.SECONDS);

            Response range = request(base, assetPath, "bytes=0-127");
            if (range.status != 206 || range.body.length != 128 ||
                    range.contentRange == null || !range.contentRange.startsWith("bytes 0-127/")) {
                throw new IOException("Range HTTP " + range.status + " bytes=" + range.body.length + " content-range=" + range.contentRange);
            }
            String status = Mobile.status();
            Mobile.stop();
            try { request(base, "/", null); throw new IOException("Proxy still open after Stop"); }
            catch (ConnectException expected) { }
            result.putString("stream", "parallel_http=200x4; range=206/128bytes; stop=closed; " + status);
            finish(-1, result);
        } catch (Throwable error) {
            result.putString("stream", "P2P_FAILED: " + error);
            finish(0, result);
        } finally { pool.shutdownNow(); Mobile.stop(); }
    }

    private Response request(String base, String path, String range) throws Exception {
        HttpURLConnection connection = (HttpURLConnection) new URL(base + path).openConnection();
        connection.setConnectTimeout(5000);
        connection.setReadTimeout(20000);
        if (range != null) {
            connection.setRequestProperty("Range", range);
            connection.setRequestProperty("Accept-Encoding", "identity");
        }
        try {
            int status = connection.getResponseCode();
            InputStream stream = status >= 400 ? connection.getErrorStream() : connection.getInputStream();
            ByteArrayOutputStream body = new ByteArrayOutputStream();
            if (stream != null) {
                try (InputStream input = stream) {
                    byte[] buffer = new byte[8192];
                    int count;
                    while ((count = input.read(buffer)) != -1) body.write(buffer, 0, count);
                }
            }
            return new Response(status, body.toByteArray(), connection.getHeaderField("Content-Range"));
        } finally {
            connection.disconnect();
        }
    }

    private static final class Response {
        final int status;
        final byte[] body;
        final String contentRange;
        Response(int status, byte[] body, String contentRange) {
            this.status = status;
            this.body = body;
            this.contentRange = contentRange;
        }
    }
}

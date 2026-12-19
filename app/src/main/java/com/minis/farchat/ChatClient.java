package com.minis.farchat;

import android.os.Handler;
import android.os.Looper;

import org.json.JSONObject;

import java.io.BufferedReader;
import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.net.URLEncoder;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Iterator;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

public class ChatClient {
    public interface Listener {
        void onStatus(String status, boolean online);

        void onMessage(ChatMessage message);

        void onPeerCount(int count);

        void onRecall(String key);
    }

    public interface UploadCallback {
        void onResult(String url, String error);
    }

    private final Handler main = new Handler(Looper.getMainLooper());
    private final ExecutorService executor = Executors.newSingleThreadExecutor();
    private final Set<String> seen = new HashSet<String>();
    private final Map<String, Long> peerLastSeen = new HashMap<String, Long>();
    private final Map<String, String> peerNames = new HashMap<String, String>();

    private volatile boolean running = false;
    private volatile int generation = 0;
    private String server = "";
    private String topic = "";
    private String nickname = "";
    private String deviceId = "";
    private String since = "";
    private Listener listener;
    private Runnable presenceRunnable;

    public void setListener(Listener listener) {
        this.listener = listener;
    }

    public void start(String nextServer, String nextTopic, String nextNickname, String nextDeviceId) {
        stop();
        generation += 1;
        final int gen = generation;
        server = nextServer;
        topic = nextTopic;
        nickname = nextNickname;
        deviceId = nextDeviceId;
        since = String.valueOf(System.currentTimeMillis() / 1000L);
        synchronized (seen) {
            seen.clear();
        }
        synchronized (peerLastSeen) {
            peerLastSeen.clear();
            peerNames.clear();
        }
        running = true;
        poll(gen);
        sendPresence();
        schedulePresence(gen);
        notifyPeerCount();
    }

    public void stop() {
        running = false;
        generation += 1;
        if (presenceRunnable != null) {
            main.removeCallbacks(presenceRunnable);
            presenceRunnable = null;
        }
    }

    public boolean supportsMedia() {
        return server != null && !server.toLowerCase().contains("ntfy");
    }

    private void schedulePresence(final int gen) {
        presenceRunnable = new Runnable() {
            @Override
            public void run() {
                if (!running || gen != generation) return;
                sendPresence();
                notifyPeerCount();
                main.postDelayed(this, 20000L);
            }
        };
        main.postDelayed(presenceRunnable, 20000L);
    }

    private void sendPresence() {
        try {
            JSONObject payload = new JSONObject();
            payload.put("type", "presence");
            payload.put("u", deviceId);
            payload.put("n", nickname);
            payload.put("ts", System.currentTimeMillis() / 1000L);
            postPayload(payload.toString());
        } catch (Exception ignored) {
        }
    }

    private void touchPeer(String uid, String name) {
        if (uid == null || uid.length() == 0) return;
        if (uid.equals(deviceId)) return;
        synchronized (peerLastSeen) {
            peerLastSeen.put(uid, System.currentTimeMillis());
            if (name != null && name.length() > 0) {
                peerNames.put(uid, name);
            }
        }
        notifyPeerCount();
    }

    private int computePeerCount() {
        long cutoff = System.currentTimeMillis() - 45000L;
        synchronized (peerLastSeen) {
            Iterator<Map.Entry<String, Long>> iterator = peerLastSeen.entrySet().iterator();
            while (iterator.hasNext()) {
                if (iterator.next().getValue() < cutoff) iterator.remove();
            }
            return peerLastSeen.size();
        }
    }

    private void notifyPeerCount() {
        final int count = computePeerCount();
        main.post(new Runnable() {
            @Override
            public void run() {
                if (listener != null) listener.onPeerCount(count);
            }
        });
    }

    private void poll(final int gen) {
        if (!running || gen != generation) return;
        executor.execute(new Runnable() {
            @Override
            public void run() {
                doPoll(gen);
            }
        });
    }

    private void scheduleNext(final int gen, final long delayMillis) {
        main.postDelayed(new Runnable() {
            @Override
            public void run() {
                poll(gen);
            }
        }, delayMillis);
    }

    private void doPoll(int gen) {
        if (!running || gen != generation) return;
        String body = null;
        int code = -1;
        try {
            String url = server + "/" + topic + "/json?poll=1&since="
                    + URLEncoder.encode(since, "UTF-8");
            HttpURLConnection connection = (HttpURLConnection) new URL(url).openConnection();
            connection.setConnectTimeout(12000);
            connection.setReadTimeout(15000);
            connection.setRequestProperty("Accept", "application/x-ndjson");
            connection.setRequestMethod("GET");
            code = connection.getResponseCode();
            if (code == 200) {
                BufferedReader reader = new BufferedReader(
                        new InputStreamReader(connection.getInputStream(), "UTF-8"));
                StringBuilder builder = new StringBuilder();
                String line;
                while ((line = reader.readLine()) != null) {
                    builder.append(line).append('\n');
                }
                reader.close();
                body = builder.toString();
            }
            connection.disconnect();
        } catch (Exception error) {
            code = -1;
        }

        if (code == 200 && body != null) {
            process(body);
            reportStatus("在线", true);
            scheduleNext(gen, 3000L);
        } else {
            reportStatus("离线 · 正在重试", false);
            scheduleNext(gen, 5000L);
        }
    }

    private void process(String body) {
        long latest = 0;
        String[] lines = body.split("\n");
        for (String line : lines) {
            if (line.length() == 0) continue;
            try {
                JSONObject obj = new JSONObject(line);
                String event = obj.optString("event", "message");
                if (!"message".equals(event)) continue;

                long serverTime = obj.optLong("time", 0L);
                if (serverTime > latest) latest = serverTime;

                String raw = obj.optString("message", "");
                if (raw.length() == 0) continue;

                JSONObject payload = null;
                if (raw.startsWith("{")) {
                    try {
                        payload = new JSONObject(raw);
                    } catch (Exception ignored) {
                        payload = null;
                    }
                }

                String ptype = payload != null ? payload.optString("type", "chat") : "chat";
                if ("presence".equals(ptype)) {
                    touchPeer(payload.optString("u", ""), payload.optString("n", ""));
                    continue;
                }
                if ("recall".equals(ptype)) {
                    String key = payload.optString("k", "");
                    if (key.length() > 0) postRecall(key);
                    continue;
                }

                String sender = "对方";
                String text = raw;
                String uid = null;
                String key = null;
                double payloadTime = 0;
                String mediaURL = "";
                String mediaType = "";
                String mediaName = "";
                double mediaSize = 0;

                if (payload != null) {
                    uid = payload.optString("u", null);
                    String name = payload.optString("n", "");
                    if (name.length() > 0) sender = name;
                    text = payload.optString("t", text);
                    key = payload.optString("k", "");
                    payloadTime = payload.optDouble("ts", 0);
                    JSONObject media = payload.optJSONObject("media");
                    if (media != null) {
                        mediaURL = media.optString("url", "");
                        mediaType = media.optString("type", "");
                        mediaName = media.optString("name", "");
                        mediaSize = media.optDouble("size", 0);
                    }
                }

                touchPeer(uid, sender);

                if (uid != null && uid.equals(deviceId)) continue;
                text = text.trim();
                if (text.length() == 0 && mediaURL.length() == 0) continue;

                if (key == null || key.length() == 0) {
                    String mid = obj.optString("id", "");
                    if (mid.length() > 0) {
                        key = "srv-" + mid;
                    } else {
                        key = sender + "|" + text + "|" + serverTime;
                    }
                }

                boolean duplicate;
                synchronized (seen) {
                    duplicate = seen.contains(key);
                    if (!duplicate) {
                        seen.add(key);
                        if (seen.size() > 3000) {
                            seen.clear();
                            seen.add(key);
                        }
                    }
                }
                if (duplicate) continue;

                long millis = serverTime > 0 ? serverTime * 1000L : System.currentTimeMillis();
                if (payloadTime > 0) millis = (long) (payloadTime * 1000L);

                ChatMessage message = new ChatMessage();
                message.key = key;
                message.sender = sender;
                message.text = text;
                message.timestamp = millis;
                message.mine = false;
                message.mediaURL = mediaURL;
                message.mediaType = mediaType;
                message.mediaName = mediaName;
                message.mediaSize = mediaSize;
                postMessage(message);
            } catch (Exception ignored) {
            }
        }
        if (latest > 0) since = String.valueOf(latest);
    }

    private boolean postPayload(String body) {
        if (server.length() == 0 || topic.length() == 0) return false;
        try {
            URL url = new URL(server + "/" + topic);
            HttpURLConnection connection = (HttpURLConnection) url.openConnection();
            connection.setRequestMethod("POST");
            connection.setConnectTimeout(15000);
            connection.setReadTimeout(15000);
            connection.setDoOutput(true);
            connection.setRequestProperty("Content-Type", "text/plain; charset=utf-8");
            byte[] bytes = body.getBytes("UTF-8");
            connection.setFixedLengthStreamingMode(bytes.length);
            OutputStream stream = connection.getOutputStream();
            stream.write(bytes);
            stream.close();
            connection.getResponseCode();
            connection.disconnect();
            return true;
        } catch (Exception error) {
            return false;
        }
    }

    public String send(String text) {
        final String trimmed = text == null ? "" : text.trim();
        if (trimmed.length() == 0) return null;
        final String key = UUID.randomUUID().toString();
        try {
            JSONObject payload = new JSONObject();
            payload.put("type", "chat");
            payload.put("u", deviceId);
            payload.put("n", nickname);
            payload.put("t", trimmed);
            payload.put("ts", System.currentTimeMillis() / 1000L);
            payload.put("k", key);
            if (!postPayload(payload.toString())) return null;
            reportStatus("在线", true);
        } catch (Exception error) {
            reportStatus("发送失败 · 检查服务器", false);
            return null;
        }
        return key;
    }

    public String sendMedia(String mediaURL, String mediaType, String mediaName, double mediaSize) {
        if (mediaURL == null || mediaURL.length() == 0) return null;
        final String key = UUID.randomUUID().toString();
        try {
            JSONObject media = new JSONObject();
            media.put("url", mediaURL);
            media.put("type", mediaType);
            media.put("name", mediaName);
            media.put("size", mediaSize);

            JSONObject payload = new JSONObject();
            payload.put("type", "chat");
            payload.put("u", deviceId);
            payload.put("n", nickname);
            payload.put("t", "");
            payload.put("ts", System.currentTimeMillis() / 1000L);
            payload.put("k", key);
            payload.put("media", media);
            if (!postPayload(payload.toString())) return null;
        } catch (Exception error) {
            return null;
        }
        return key;
    }

    public void sendRecall(String key) {
        if (key == null || key.length() == 0) return;
        try {
            JSONObject payload = new JSONObject();
            payload.put("type", "recall");
            payload.put("u", deviceId);
            payload.put("k", key);
            payload.put("ts", System.currentTimeMillis() / 1000L);
            postPayload(payload.toString());
        } catch (Exception ignored) {
        }
    }

    public void upload(final byte[] data, final String name, final String mime, final UploadCallback callback) {
        executor.execute(new Runnable() {
            @Override
            public void run() {
                String resultURL = uploadToRelay(data, name, mime);
                if (resultURL == null) {
                    resultURL = uploadToPublicHost(data, name, mime);
                }
                final String finalURL = resultURL;
                final String finalError = resultURL == null ? "上传失败：自建 relay 和公共文件站都不可用，检查网络后再试" : null;
                main.post(new Runnable() {
                    @Override
                    public void run() {
                        if (callback != null) callback.onResult(finalURL, finalError);
                    }
                });
            }
        });
    }

    private String uploadToRelay(byte[] data, String name, String mime) {
        try {
            String query = server + "/upload?name=" + URLEncoder.encode(name, "UTF-8")
                    + "&type=" + URLEncoder.encode(mime, "UTF-8");
            HttpURLConnection connection = (HttpURLConnection) new URL(query).openConnection();
            connection.setRequestMethod("POST");
            connection.setConnectTimeout(20000);
            connection.setReadTimeout(60000);
            connection.setDoOutput(true);
            connection.setRequestProperty("Content-Type", mime);
            connection.setFixedLengthStreamingMode(data.length);
            OutputStream stream = connection.getOutputStream();
            stream.write(data);
            stream.close();
            int code = connection.getResponseCode();
            String result = null;
            if (code == 200) {
                InputStream input = connection.getInputStream();
                BufferedReader reader = new BufferedReader(new InputStreamReader(input, "UTF-8"));
                StringBuilder builder = new StringBuilder();
                String line;
                while ((line = reader.readLine()) != null) builder.append(line);
                reader.close();
                JSONObject obj = new JSONObject(builder.toString());
                String relative = obj.optString("url", "");
                if (relative.length() > 0) result = server + relative;
            }
            connection.disconnect();
            return result;
        } catch (Exception error) {
            return null;
        }
    }

    private String uploadToPublicHost(byte[] data, String name, String mime) {
        try {
            String boundary = "FarChatBoundary" + UUID.randomUUID().toString();
            ByteArrayOutputStream body = new ByteArrayOutputStream();
            body.write(("--" + boundary + "\r\n").getBytes("UTF-8"));
            body.write(("Content-Disposition: form-data; name=\"files[]\"; filename=\"" + name + "\"\r\n").getBytes("UTF-8"));
            body.write(("Content-Type: " + mime + "\r\n\r\n").getBytes("UTF-8"));
            body.write(data);
            body.write(("\r\n--" + boundary + "--\r\n").getBytes("UTF-8"));
            byte[] payload = body.toByteArray();

            HttpURLConnection connection = (HttpURLConnection) new URL("https://pomf.lain.la/upload.php").openConnection();
            connection.setRequestMethod("POST");
            connection.setConnectTimeout(20000);
            connection.setReadTimeout(90000);
            connection.setDoOutput(true);
            connection.setRequestProperty("Content-Type", "multipart/form-data; boundary=" + boundary);
            connection.setRequestProperty("User-Agent", "FarChat/2.1 (Android)");
            connection.setFixedLengthStreamingMode(payload.length);
            OutputStream stream = connection.getOutputStream();
            stream.write(payload);
            stream.close();

            int code = connection.getResponseCode();
            String result = null;
            if (code == 200) {
                InputStream input = connection.getInputStream();
                BufferedReader reader = new BufferedReader(new InputStreamReader(input, "UTF-8"));
                StringBuilder builder = new StringBuilder();
                String line;
                while ((line = reader.readLine()) != null) builder.append(line);
                reader.close();
                JSONObject obj = new JSONObject(builder.toString());
                org.json.JSONArray files = obj.optJSONArray("files");
                if (files != null && files.length() > 0) {
                    JSONObject first = files.optJSONObject(0);
                    if (first != null) {
                        String url = first.optString("url", "");
                        if (url.length() > 0) result = url;
                    }
                }
            }
            connection.disconnect();
            return result;
        } catch (Exception error) {
            return null;
        }
    }

    private void reportStatus(final String status, final boolean online) {
        main.post(new Runnable() {
            @Override
            public void run() {
                if (listener != null) listener.onStatus(status, online);
            }
        });
    }

    private void postMessage(final ChatMessage message) {
        main.post(new Runnable() {
            @Override
            public void run() {
                if (listener != null) listener.onMessage(message);
            }
        });
    }

    private void postRecall(final String key) {
        main.post(new Runnable() {
            @Override
            public void run() {
                if (listener != null) listener.onRecall(key);
            }
        });
    }
}
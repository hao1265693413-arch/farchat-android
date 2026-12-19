package com.minis.farchat;

import android.os.Handler;
import android.os.Looper;

import org.json.JSONObject;

import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.net.URLEncoder;
import java.util.HashSet;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

public class ChatClient {
    public interface Listener {
        void onStatus(String status, boolean online);

        void onMessage(ChatMessage message);
    }

    private final Handler main = new Handler(Looper.getMainLooper());
    private final ExecutorService executor = Executors.newSingleThreadExecutor();
    private final Set<String> seen = new HashSet<String>();

    private volatile boolean running = false;
    private volatile int generation = 0;
    private String server = "";
    private String topic = "";
    private String nickname = "";
    private String deviceId = "";
    private String since = "";
    private Listener listener;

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
        running = true;
        poll(gen);
    }

    public void stop() {
        running = false;
        generation += 1;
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

                String sender = "对方";
                String text = raw;
                String uid = null;
                String key = null;
                double payloadTime = 0;

                if (payload != null) {
                    uid = payload.optString("u", null);
                    String name = payload.optString("n", "");
                    if (name.length() > 0) sender = name;
                    text = payload.optString("t", text);
                    key = payload.optString("k", "");
                    payloadTime = payload.optDouble("ts", 0);
                }

                if (uid != null && uid.equals(deviceId)) continue;
                text = text.trim();
                if (text.length() == 0) continue;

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
                postMessage(message);
            } catch (Exception ignored) {
            }
        }
        if (latest > 0) since = String.valueOf(latest);
    }

    public String send(String text) {
        final String trimmed = text == null ? "" : text.trim();
        if (trimmed.length() == 0) return null;
        final String key = UUID.randomUUID().toString();
        final long seconds = System.currentTimeMillis() / 1000L;

        executor.execute(new Runnable() {
            @Override
            public void run() {
                try {
                    URL url = new URL(server + "/" + topic);
                    HttpURLConnection connection = (HttpURLConnection) url.openConnection();
                    connection.setRequestMethod("POST");
                    connection.setConnectTimeout(15000);
                    connection.setReadTimeout(15000);
                    connection.setDoOutput(true);
                    connection.setRequestProperty("Content-Type", "text/plain; charset=utf-8");

                    JSONObject payload = new JSONObject();
                    payload.put("u", deviceId);
                    payload.put("n", nickname);
                    payload.put("t", trimmed);
                    payload.put("ts", seconds);
                    payload.put("k", key);

                    byte[] bytes = payload.toString().getBytes("UTF-8");
                    connection.setFixedLengthStreamingMode(bytes.length);
                    OutputStream stream = connection.getOutputStream();
                    stream.write(bytes);
                    stream.close();

                    int code = connection.getResponseCode();
                    connection.disconnect();
                    if (code >= 200 && code < 300) {
                        reportStatus("在线", true);
                    } else {
                        reportStatus("发送失败 · 检查服务器", false);
                    }
                } catch (Exception error) {
                    reportStatus("发送失败 · 检查服务器", false);
                }
            }
        });
        return key;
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
}
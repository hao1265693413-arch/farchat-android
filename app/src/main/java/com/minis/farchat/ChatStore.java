package com.minis.farchat;

import android.content.Context;
import android.content.SharedPreferences;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Set;

public class ChatStore {
    private static final int MAX_MESSAGES = 600;

    private final SharedPreferences prefs;
    private final List<ChatMessage> messages = new ArrayList<ChatMessage>();

    public ChatStore(Context context) {
        prefs = context.getSharedPreferences("farchat", Context.MODE_PRIVATE);
        load();
    }

    public List<ChatMessage> messages() {
        return messages;
    }

    public synchronized boolean add(ChatMessage message) {
        if (message == null) return false;
        if (message.key != null && message.key.length() > 0) {
            for (ChatMessage existing : messages) {
                if (message.key.equals(existing.key)) return false;
            }
        }
        messages.add(message);
        while (messages.size() > MAX_MESSAGES) {
            messages.remove(0);
        }
        save();
        return true;
    }

    public synchronized void markRecalled(String key) {
        if (key == null || key.length() == 0) return;
        boolean changed = false;
        for (ChatMessage message : messages) {
            if (key.equals(message.key)) {
                message.recalled = true;
                changed = true;
            }
        }
        if (changed) save();
    }

    public synchronized void clear() {
        messages.clear();
        save();
    }

    private void load() {
        String raw = prefs.getString("messages", "");
        if (raw.length() == 0) return;
        try {
            JSONArray array = new JSONArray(raw);
            Set<String> signatures = new HashSet<String>();
            for (int i = 0; i < array.length(); i++) {
                JSONObject obj = array.optJSONObject(i);
                ChatMessage message = ChatMessage.fromJson(obj);
                if (message == null) continue;
                if (signatures.contains(message.signature())) continue;
                signatures.add(message.signature());
                messages.add(message);
            }
        } catch (Exception ignored) {
        }
    }

    private void save() {
        JSONArray array = new JSONArray();
        for (ChatMessage message : messages) {
            array.put(message.toJson());
        }
        prefs.edit().putString("messages", array.toString()).apply();
    }
}
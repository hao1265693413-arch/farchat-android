package com.minis.farchat;

import org.json.JSONException;
import org.json.JSONObject;

import java.util.UUID;

public class ChatMessage {
    public String uid = "";
    public String key = "";
    public String sender = "";
    public String text = "";
    public long timestamp = System.currentTimeMillis();
    public boolean mine = false;
    public boolean system = false;

    public ChatMessage() {
        uid = UUID.randomUUID().toString();
        timestamp = System.currentTimeMillis();
    }

    public JSONObject toJson() {
        JSONObject obj = new JSONObject();
        try {
            obj.put("id", uid);
            obj.put("k", key);
            obj.put("sender", sender);
            obj.put("text", text);
            obj.put("ts", timestamp);
            obj.put("mine", mine);
            obj.put("system", system);
        } catch (JSONException ignored) {
        }
        return obj;
    }

    public static ChatMessage fromJson(JSONObject obj) {
        if (obj == null) return null;
        String text = obj.optString("text", "");
        if (text.length() == 0) return null;
        ChatMessage message = new ChatMessage();
        message.uid = obj.optString("id", message.uid);
        message.key = obj.optString("k", "");
        message.sender = obj.optString("sender", "");
        message.text = text;
        message.timestamp = obj.optLong("ts", message.timestamp);
        message.mine = obj.optBoolean("mine", false);
        message.system = obj.optBoolean("system", false);
        return message;
    }

    public String signature() {
        return sender + "|" + text + "|" + (timestamp / 1000L);
    }
}
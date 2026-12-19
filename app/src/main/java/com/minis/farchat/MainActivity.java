package com.minis.farchat;

import android.app.Activity;
import android.app.AlertDialog;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.DialogInterface;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Color;
import android.graphics.Outline;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.text.InputType;
import android.text.TextUtils;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.View;
import android.view.ViewGroup;
import android.view.ViewOutlineProvider;
import android.view.inputmethod.EditorInfo;
import android.widget.BaseAdapter;
import android.widget.Button;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ListView;
import android.widget.TextView;
import android.widget.Toast;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Calendar;
import java.util.Date;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

public class MainActivity extends Activity implements ChatClient.Listener {
    private static final int TYPE_DATE = 0;
    private static final int TYPE_SYSTEM = 1;
    private static final int TYPE_MESSAGE = 2;

    private static final int PICK_IMAGE = 101;
    private static final int PICK_VIDEO = 102;

    private static final int COLOR_ORANGE = 0xFFFF9500;
    private static final int COLOR_GREEN = 0xFF34C759;
    private static final int COLOR_BG = 0xFFF2F2F7;
    private static final int COLOR_GRAY_TEXT = 0xFF8E8E93;

    private SharedPreferences prefs;
    private ChatStore store;
    private ChatClient client;
    private NotificationManager notificationManager;
    private final Handler mainHandler = new Handler(Looper.getMainLooper());
    private final ImageLoader imageLoader = new ImageLoader();

    private View statusDot;
    private TextView statusLabel;
    private ListView listView;
    private EditText inputField;
    private ChatAdapter adapter;

    private String statusText = "连接中…";
    private boolean online = false;
    private int peerCount = 0;

    private final List<Row> rows = new ArrayList<Row>();

    private static class Row {
        int type;
        ChatMessage message;
        String text;
    }

    private static class ImageLoader {
        private final Map<String, Bitmap> cache = new HashMap<String, Bitmap>();
        private final ExecutorService pool = Executors.newFixedThreadPool(2);
        private final Handler main = new Handler(Looper.getMainLooper());

        void load(final String url, final ImageView view) {
            if (url == null || url.length() == 0) return;
            Bitmap cached = cache.get(url);
            if (cached != null) {
                view.setImageBitmap(cached);
                return;
            }
            view.setImageBitmap(null);
            view.setTag(url);
            pool.execute(new Runnable() {
                @Override
                public void run() {
                    try {
                        HttpURLConnection connection = (HttpURLConnection) new URL(url).openConnection();
                        connection.setConnectTimeout(12000);
                        connection.setReadTimeout(20000);
                        InputStream input = connection.getInputStream();
                        ByteArrayOutputStream output = new ByteArrayOutputStream();
                        byte[] buffer = new byte[8192];
                        int read;
                        while ((read = input.read(buffer)) > 0) {
                            output.write(buffer, 0, read);
                        }
                        input.close();
                        connection.disconnect();
                        final Bitmap bitmap = BitmapFactory.decodeByteArray(output.toByteArray(), 0, output.size());
                        if (bitmap == null) return;
                        synchronized (cache) {
                            cache.put(url, bitmap);
                        }
                        main.post(new Runnable() {
                            @Override
                            public void run() {
                                if (url.equals(view.getTag())) view.setImageBitmap(bitmap);
                            }
                        });
                    } catch (Exception ignored) {
                    }
                }
            });
        }
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        prefs = getSharedPreferences("farchat", Context.MODE_PRIVATE);
        ensureDefaults();
        store = new ChatStore(this);
        client = new ChatClient();
        client.setListener(this);

        buildUi();
        setupNotifications();
        startClient();
        requestNotificationPermission();

        if (store.messages().isEmpty()) {
            addSystem("频道口令：" + prefs.getString("topic", "")
                    + "\n服务器：" + prefs.getString("server", "")
                    + "\n\n把口令发给对方，对方也填同一个口令就能跨网络聊天。\n\n图片/视频优先上传自建 relay，没有 relay 时上传到公共文件站再发链接。");
        }
        refresh();
        refreshStatus();
    }

    @Override
    protected void onResume() {
        super.onResume();
        if (adapter != null) refresh();
    }

    @Override
    protected void onDestroy() {
        if (client != null) client.stop();
        super.onDestroy();
    }

    private void ensureDefaults() {
        SharedPreferences.Editor editor = prefs.edit();
        if (TextUtils.isEmpty(prefs.getString("server", ""))) {
            editor.putString("server", "https://ntfy.sh");
        }
        if (TextUtils.isEmpty(prefs.getString("topic", ""))) {
            editor.putString("topic", randomTopic());
        }
        if (TextUtils.isEmpty(prefs.getString("nickname", ""))) {
            editor.putString("nickname", "豪");
        }
        if (TextUtils.isEmpty(prefs.getString("deviceId", ""))) {
            editor.putString("deviceId", UUID.randomUUID().toString());
        }
        editor.apply();
    }

    private String randomTopic() {
        String alphabet = "abcdefghjkmnpqrstuvwxyz23456789";
        StringBuilder builder = new StringBuilder("fc-");
        for (int i = 0; i < 8; i++) {
            int index = (int) (Math.random() * alphabet.length());
            builder.append(alphabet.charAt(index));
        }
        return builder.toString();
    }

    private void startClient() {
        client.start(prefs.getString("server", "https://ntfy.sh"),
                prefs.getString("topic", ""),
                prefs.getString("nickname", "豪"),
                prefs.getString("deviceId", ""));
    }

    private boolean ownerMode() {
        return prefs.getBoolean("ownerMode", false);
    }

    private void promptOwnerPassword() {
        final EditText passwordField = new EditText(this);
        passwordField.setInputType(InputType.TYPE_CLASS_NUMBER | InputType.TYPE_NUMBER_VARIATION_PASSWORD);
        passwordField.setHint("密码");
        LinearLayout box = new LinearLayout(this);
        box.setPadding(dp(20), dp(8), dp(20), dp(0));
        box.addView(passwordField);

        new AlertDialog.Builder(this)
                .setTitle("管理员密码")
                .setMessage("输入密码开启/关闭管理员权限")
                .setView(box)
                .setNegativeButton("取消", null)
                .setPositiveButton("确定", new DialogInterface.OnClickListener() {
                    @Override
                    public void onClick(DialogInterface dialog, int which) {
                        String password = passwordField.getText().toString();
                        if ("2580".equals(password)) {
                            toggleOwnerMode();
                        } else {
                            Toast.makeText(MainActivity.this, "密码错误", Toast.LENGTH_SHORT).show();
                        }
                    }
                })
                .show();
    }

    private void toggleOwnerMode() {
        boolean next = !ownerMode();
        prefs.edit().putBoolean("ownerMode", next).apply();
        addSystem(next ? "管理员权限已开启（可撤回任何人的消息）" : "管理员权限已关闭");
    }

    private void buildUi() {
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(COLOR_BG);
        setContentView(root);

        LinearLayout statusBar = new LinearLayout(this);
        statusBar.setOrientation(LinearLayout.HORIZONTAL);
        statusBar.setGravity(Gravity.CENTER_VERTICAL);
        statusBar.setBackgroundColor(0xFFF7F7F9);
        statusBar.setPadding(dp(16), dp(6), dp(6), dp(6));
        root.addView(statusBar, new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT));

        statusDot = new View(this);
        statusDot.setBackground(circle(COLOR_ORANGE));
        LinearLayout.LayoutParams dotParams = new LinearLayout.LayoutParams(dp(8), dp(8));
        dotParams.setMargins(0, 0, dp(8), 0);
        statusBar.addView(statusDot, dotParams);

        statusLabel = new TextView(this);
        statusLabel.setTextSize(12);
        statusLabel.setTextColor(0xFF666666);
        statusLabel.setSingleLine(true);
        statusLabel.setEllipsize(TextUtils.TruncateAt.END);
        statusBar.addView(statusLabel, new LinearLayout.LayoutParams(
                0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));

        Button copyButton = flatButton("复制");
        copyButton.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View view) {
                copyTopic();
            }
        });
        statusBar.addView(copyButton);

        Button menuButton = flatButton("设置");
        menuButton.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View view) {
                showMenu();
            }
        });
        statusBar.addView(menuButton);

        View divider = new View(this);
        divider.setBackgroundColor(0xFFE5E5EA);
        root.addView(divider, new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 1));

        listView = new ListView(this);
        listView.setDivider(null);
        listView.setDividerHeight(0);
        listView.setBackgroundColor(COLOR_BG);
        listView.setTranscriptMode(ListView.TRANSCRIPT_MODE_NORMAL);
        root.addView(listView, new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f));

        adapter = new ChatAdapter();
        listView.setAdapter(adapter);
        listView.setOnItemLongClickListener(new android.widget.AdapterView.OnItemLongClickListener() {
            @Override
            public boolean onItemLongClick(android.widget.AdapterView<?> parent, View view, int position, long id) {
                if (position < 0 || position >= rows.size()) return false;
                Row row = rows.get(position);
                if (row.type != TYPE_MESSAGE || row.message == null || row.message.system) return false;
                showMessageMenu(row.message);
                return true;
            }
        });

        LinearLayout inputBar = new LinearLayout(this);
        inputBar.setOrientation(LinearLayout.HORIZONTAL);
        inputBar.setGravity(Gravity.CENTER_VERTICAL);
        inputBar.setBackgroundColor(0xFFFFFFFF);
        inputBar.setPadding(dp(10), dp(8), dp(12), dp(8));
        root.addView(inputBar, new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT));

        Button mediaButton = flatButton("＋");
        mediaButton.setTextSize(20);
        mediaButton.setTextColor(COLOR_ORANGE);
        mediaButton.setPadding(dp(8), 0, dp(8), 0);
        mediaButton.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View view) {
                pickMediaDialog();
            }
        });
        inputBar.addView(mediaButton);

        inputField = new EditText(this);
        inputField.setHint("说点什么…");
        inputField.setTextSize(16);
        inputField.setSingleLine(true);
        inputField.setImeOptions(EditorInfo.IME_ACTION_SEND);
        inputField.setInputType(InputType.TYPE_CLASS_TEXT);
        inputField.setBackground(rounded(0xFFEDEDF0, dp(18)));
        inputField.setPadding(dp(14), dp(8), dp(14), dp(8));
        inputField.setOnEditorActionListener(new TextView.OnEditorActionListener() {
            @Override
            public boolean onEditorAction(TextView view, int actionId, KeyEvent event) {
                if (actionId == EditorInfo.IME_ACTION_SEND) {
                    sendCurrent();
                    return true;
                }
                return false;
            }
        });
        LinearLayout.LayoutParams fieldParams = new LinearLayout.LayoutParams(
                0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f);
        fieldParams.setMargins(dp(6), 0, dp(8), 0);
        inputBar.addView(inputField, fieldParams);

        Button sendButton = new Button(this);
        sendButton.setText("发送");
        sendButton.setTextColor(Color.WHITE);
        sendButton.setTextSize(15);
        sendButton.setBackground(rounded(COLOR_ORANGE, dp(18)));
        sendButton.setStateListAnimator(null);
        sendButton.setPadding(dp(18), dp(8), dp(18), dp(8));
        sendButton.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View view) {
                sendCurrent();
            }
        });
        inputBar.addView(sendButton);
    }

    private Button flatButton(String title) {
        Button button = new Button(this);
        button.setText(title);
        button.setTextSize(12);
        button.setTextColor(0xFF666666);
        button.setBackgroundColor(Color.TRANSPARENT);
        button.setMinWidth(0);
        button.setMinimumWidth(0);
        button.setMinHeight(0);
        button.setMinimumHeight(0);
        button.setPadding(dp(8), dp(2), dp(8), dp(2));
        return button;
    }

    private int dp(int value) {
        return (int) (value * getResources().getDisplayMetrics().density + 0.5f);
    }

    private GradientDrawable circle(int color) {
        GradientDrawable drawable = new GradientDrawable();
        drawable.setShape(GradientDrawable.OVAL);
        drawable.setColor(color);
        return drawable;
    }

    private GradientDrawable rounded(int color, float radius) {
        GradientDrawable drawable = new GradientDrawable();
        drawable.setShape(GradientDrawable.RECTANGLE);
        drawable.setCornerRadius(radius);
        drawable.setColor(color);
        return drawable;
    }

    private void refreshStatus() {
        if (statusLabel == null) return;
        statusDot.setBackground(circle(online ? COLOR_GREEN : COLOR_ORANGE));
        statusLabel.setText("频道 " + prefs.getString("topic", "") + " · " + statusText
                + " · " + (peerCount + 1) + " 人");
    }

    private void sendCurrent() {
        String text = inputField.getText().toString().trim();
        if (text.length() == 0) return;
        String key = client.send(text);
        if (key == null) {
            Toast.makeText(this, "发送失败，检查服务器/频道", Toast.LENGTH_SHORT).show();
            return;
        }
        ChatMessage message = new ChatMessage();
        message.key = key;
        message.sender = prefs.getString("nickname", "豪");
        message.text = text;
        message.mine = true;
        message.timestamp = System.currentTimeMillis();
        store.add(message);
        inputField.setText("");
        refresh();
    }

    private void addSystem(String text) {
        ChatMessage message = new ChatMessage();
        message.key = UUID.randomUUID().toString();
        message.text = text;
        message.system = true;
        store.add(message);
        refresh();
    }

    private void refresh() {
        rows.clear();
        SimpleDateFormat dayFormat = new SimpleDateFormat("M月d日 EEEE", Locale.CHINA);
        SimpleDateFormat keyFormat = new SimpleDateFormat("yyyy-MM-dd", Locale.US);
        SimpleDateFormat timeFormat = new SimpleDateFormat("HH:mm", Locale.getDefault());
        String lastDayKey = null;

        for (ChatMessage message : store.messages()) {
            Date date = new Date(message.timestamp);
            String dayKey = keyFormat.format(date);
            if (lastDayKey == null || !lastDayKey.equals(dayKey)) {
                Row dateRow = new Row();
                dateRow.type = TYPE_DATE;
                Calendar calendar = Calendar.getInstance();
                calendar.setTime(date);
                Calendar today = Calendar.getInstance();
                Calendar yesterday = Calendar.getInstance();
                yesterday.add(Calendar.DAY_OF_YEAR, -1);
                if (sameDay(calendar, today)) {
                    dateRow.text = "今天";
                } else if (sameDay(calendar, yesterday)) {
                    dateRow.text = "昨天";
                } else {
                    dateRow.text = dayFormat.format(date);
                }
                rows.add(dateRow);
                lastDayKey = dayKey;
            }

            Row row = new Row();
            if (message.recalled) {
                String name = message.mine ? "你" : (message.sender.length() > 0 ? message.sender : "对方");
                ChatMessage notice = new ChatMessage();
                notice.text = name + " 撤回了一条消息";
                notice.system = true;
                notice.timestamp = message.timestamp;
                row.type = TYPE_SYSTEM;
                row.message = notice;
            } else if (message.system) {
                row.type = TYPE_SYSTEM;
                row.message = message;
            } else {
                row.type = TYPE_MESSAGE;
                row.message = message;
            }
            row.text = timeFormat.format(date);
            rows.add(row);
        }

        adapter.notifyDataSetChanged();
        if (rows.size() > 0) {
            final int last = rows.size() - 1;
            listView.post(new Runnable() {
                @Override
                public void run() {
                    listView.setSelection(last);
                }
            });
        }
    }

    private boolean sameDay(Calendar a, Calendar b) {
        return a.get(Calendar.YEAR) == b.get(Calendar.YEAR)
                && a.get(Calendar.DAY_OF_YEAR) == b.get(Calendar.DAY_OF_YEAR);
    }

    private class ChatAdapter extends BaseAdapter {
        @Override
        public int getCount() {
            return rows.size();
        }

        @Override
        public Object getItem(int position) {
            return rows.get(position);
        }

        @Override
        public long getItemId(int position) {
            return position;
        }

        @Override
        public int getViewTypeCount() {
            return 3;
        }

        @Override
        public int getItemViewType(int position) {
            return rows.get(position).type;
        }

        @Override
        public View getView(int position, View convertView, ViewGroup parent) {
            Row row = rows.get(position);
            if (row.type == TYPE_DATE) {
                TextView view = convertView instanceof TextView ? (TextView) convertView : new TextView(MainActivity.this);
                view.setTextSize(11);
                view.setTextColor(COLOR_GRAY_TEXT);
                view.setGravity(Gravity.CENTER);
                view.setPadding(0, dp(10), 0, dp(4));
                view.setText(row.text);
                return view;
            }
            if (row.type == TYPE_SYSTEM) {
                TextView view = convertView instanceof TextView ? (TextView) convertView : new TextView(MainActivity.this);
                view.setTextSize(12);
                view.setTextColor(COLOR_GRAY_TEXT);
                view.setGravity(Gravity.CENTER);
                view.setPadding(dp(36), dp(6), dp(36), dp(6));
                view.setLineSpacing(dp(2), 1f);
                view.setText(row.message.text);
                return view;
            }
            return buildMessageView(row.message);
        }
    }

    private View buildMessageView(final ChatMessage message) {
        LinearLayout outer = new LinearLayout(this);
        outer.setOrientation(LinearLayout.HORIZONTAL);
        outer.setGravity(message.mine ? (Gravity.END | Gravity.TOP) : (Gravity.START | Gravity.TOP));
        outer.setPadding(dp(12), dp(5), dp(12), dp(5));

        String name = message.sender.length() > 0 ? message.sender : "对方";

        LinearLayout column = new LinearLayout(this);
        column.setOrientation(LinearLayout.VERTICAL);

        if (!message.mine) {
            TextView sender = new TextView(this);
            sender.setText(name);
            sender.setTextSize(11);
            sender.setTextColor(COLOR_GRAY_TEXT);
            sender.setPadding(dp(4), 0, dp(4), dp(2));
            column.addView(sender);
        }

        if (message.mediaURL != null && message.mediaURL.length() > 0) {
            FrameLayout mediaFrame = new FrameLayout(this);
            LinearLayout.LayoutParams mediaParams = new LinearLayout.LayoutParams(dp(200), dp(140));
            mediaParams.setMargins(0, 0, 0, dp(6));
            mediaFrame.setLayoutParams(mediaParams);
            mediaFrame.setBackground(rounded(message.mine ? 0xFF3A3A3C : 0xFFD1D1D6, dp(10)));

            ImageView image = new ImageView(this);
            image.setLayoutParams(new FrameLayout.LayoutParams(
                    FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT));
            image.setScaleType(ImageView.ScaleType.CENTER_CROP);
            mediaFrame.addView(image);

            final boolean isVideo = "video".equals(message.mediaType);
            if (isVideo) {
                TextView play = new TextView(this);
                play.setText("▶");
                play.setTextSize(32);
                play.setTextColor(Color.WHITE);
                play.setGravity(Gravity.CENTER);
                play.setLayoutParams(new FrameLayout.LayoutParams(
                        FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT));
                mediaFrame.addView(play);
            } else {
                imageLoader.load(message.mediaURL, image);
            }

            mediaFrame.setOnClickListener(new View.OnClickListener() {
                @Override
                public void onClick(View view) {
                    openMedia(message);
                }
            });
            column.addView(mediaFrame);
        }

        if (message.text != null && message.text.length() > 0) {
            TextView bubble = new TextView(this);
            bubble.setText(message.text);
            bubble.setTextSize(16);
            bubble.setTextColor(message.mine ? Color.WHITE : 0xFF111111);
            bubble.setBackground(rounded(message.mine ? COLOR_ORANGE : Color.WHITE, dp(16)));
            bubble.setPadding(dp(12), dp(9), dp(12), dp(9));
            bubble.setMaxWidth((int) (getResources().getDisplayMetrics().widthPixels * 0.68f));
            column.addView(bubble);
        }

        TextView time = new TextView(this);
        SimpleDateFormat timeFormat = new SimpleDateFormat("HH:mm", Locale.getDefault());
        time.setText(timeFormat.format(new Date(message.timestamp)));
        time.setTextSize(10);
        time.setTextColor(0xFF9A9A9E);
        time.setPadding(dp(4), dp(3), dp(4), 0);
        time.setGravity(message.mine ? Gravity.END : Gravity.START);
        column.addView(time);

        outer.addView(column, new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT));
        return outer;
    }

    private void openMedia(ChatMessage message) {
        if (message.mediaURL == null || message.mediaURL.length() == 0) return;
        if ("video".equals(message.mediaType)) {
            try {
                Intent intent = new Intent(Intent.ACTION_VIEW, Uri.parse(message.mediaURL));
                startActivity(intent);
            } catch (Exception error) {
                Toast.makeText(this, "没有可用的视频播放器", Toast.LENGTH_SHORT).show();
            }
            return;
        }
        ImageView view = new ImageView(this);
        view.setAdjustViewBounds(true);
        imageLoader.load(message.mediaURL, view);
        new AlertDialog.Builder(this)
                .setView(view)
                .setPositiveButton("关闭", null)
                .show();
    }

    private void showMessageMenu(final ChatMessage message) {
        boolean canRecall = message.mine || ownerMode();
        final List<String> items = new ArrayList<String>();
        items.add("复制");
        if (canRecall) items.add(message.mine ? "撤回" : "撤回（管理员）");
        items.add("取消");

        new AlertDialog.Builder(this)
                .setTitle(null)
                .setItems(items.toArray(new String[0]), new DialogInterface.OnClickListener() {
                    @Override
                    public void onClick(DialogInterface dialog, int which) {
                        String choice = items.get(which);
                        if ("复制".equals(choice)) {
                            ClipboardManager clipboard = (ClipboardManager) getSystemService(Context.CLIPBOARD_SERVICE);
                            clipboard.setPrimaryClip(ClipData.newPlainText("消息", message.text));
                        } else if (choice.startsWith("撤回")) {
                            client.sendRecall(message.key);
                            store.markRecalled(message.key);
                            refresh();
                        }
                    }
                })
                .show();
    }

    private void pickMediaDialog() {
        String[] items = {"发图片", "发视频"};
        new AlertDialog.Builder(this)
                .setItems(items, new DialogInterface.OnClickListener() {
                    @Override
                    public void onClick(DialogInterface dialog, int which) {
                        boolean video = which == 1;
                        Intent intent = new Intent(Intent.ACTION_GET_CONTENT);
                        intent.setType(video ? "video/*" : "image/*");
                        intent.addCategory(Intent.CATEGORY_OPENABLE);
                        try {
                            startActivityForResult(Intent.createChooser(intent, video ? "选择视频" : "选择图片"),
                                    video ? PICK_VIDEO : PICK_IMAGE);
                        } catch (Exception error) {
                            Toast.makeText(MainActivity.this, "没有可用的选择器", Toast.LENGTH_SHORT).show();
                        }
                    }
                })
                .show();
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (resultCode != RESULT_OK || data == null || data.getData() == null) return;
        if (requestCode != PICK_IMAGE && requestCode != PICK_VIDEO) return;

        final boolean video = requestCode == PICK_VIDEO;
        Uri uri = data.getData();
        try {
            InputStream input = getContentResolver().openInputStream(uri);
            if (input == null) return;
            ByteArrayOutputStream output = new ByteArrayOutputStream();
            byte[] buffer = new byte[8192];
            int read;
            long total = 0;
            while ((read = input.read(buffer)) > 0) {
                total += read;
                if (total > 20L * 1024L * 1024L) {
                    input.close();
                    Toast.makeText(this, "文件请控制在 20MB 以内", Toast.LENGTH_SHORT).show();
                    return;
                }
                output.write(buffer, 0, read);
            }
            input.close();
            final byte[] bytes = output.toByteArray();
            final String name = video ? "video.mp4" : "photo.jpg";
            final String mime = video ? "video/mp4" : "image/jpeg";
            uploadMedia(bytes, video, name, mime);
        } catch (Exception error) {
            Toast.makeText(this, "读取文件失败", Toast.LENGTH_SHORT).show();
        }
    }

    private void uploadMedia(final byte[] bytes, final boolean video, final String name, final String mime) {
        statusText = "上传中…";
        refreshStatus();
        client.upload(bytes, name, mime, new ChatClient.UploadCallback() {
            @Override
            public void onResult(String url, String error) {
                if (url == null || error != null) {
                    statusText = "在线";
                    refreshStatus();
                    new AlertDialog.Builder(MainActivity.this)
                            .setTitle("上传失败")
                            .setMessage(error == null ? "服务器没有响应" : error)
                            .setPositiveButton("好", null)
                            .show();
                    return;
                }
                String key = client.sendMedia(url, video ? "video" : "image", name, bytes.length);
                if (key == null) {
                    statusText = "在线";
                    refreshStatus();
                    Toast.makeText(MainActivity.this, "发送失败", Toast.LENGTH_SHORT).show();
                    return;
                }
                ChatMessage message = new ChatMessage();
                message.key = key;
                message.sender = prefs.getString("nickname", "豪");
                message.mine = true;
                message.mediaURL = url;
                message.mediaType = video ? "video" : "image";
                message.mediaName = name;
                message.mediaSize = bytes.length;
                message.timestamp = System.currentTimeMillis();
                store.add(message);
                statusText = "在线";
                refresh();
                refreshStatus();
            }
        });
    }

    private void showMenu() {
        String ownerTitle = "管理员权限（" + (ownerMode() ? "已开启" : "已关闭") + "）";
        final String[] items = {"连接设置", "复制频道口令", ownerTitle, "关于远聊", "清空聊天记录"};
        new AlertDialog.Builder(this)
                .setTitle("远聊")
                .setItems(items, new DialogInterface.OnClickListener() {
                    @Override
                    public void onClick(DialogInterface dialog, int which) {
                        if (which == 0) {
                            showSettings();
                        } else if (which == 1) {
                            copyTopic();
                        } else if (which == 2) {
                            promptOwnerPassword();
                        } else if (which == 3) {
                            showAbout();
                        } else {
                            confirmClear();
                        }
                    }
                })
                .show();
    }

    private ViewOutlineProvider ovalProvider() {
        return new ViewOutlineProvider() {
            @Override
            public void getOutline(View view, Outline outline) {
                outline.setOval(0, 0, view.getWidth(), view.getHeight());
            }
        };
    }

    private void showAbout() {
        LinearLayout box = new LinearLayout(this);
        box.setOrientation(LinearLayout.VERTICAL);
        box.setGravity(Gravity.CENTER_HORIZONTAL);
        box.setPadding(dp(24), dp(16), dp(24), dp(8));

        ImageView avatar = new ImageView(this);
        avatar.setImageResource(R.drawable.author);
        avatar.setScaleType(ImageView.ScaleType.CENTER_CROP);
        avatar.setClipToOutline(true);
        avatar.setOutlineProvider(ovalProvider());
        LinearLayout.LayoutParams avatarParams = new LinearLayout.LayoutParams(dp(72), dp(72));
        avatarParams.setMargins(0, 0, 0, dp(12));
        box.addView(avatar, avatarParams);

        TextView name = new TextView(this);
        name.setText("远聊");
        name.setTextSize(22);
        name.setTypeface(Typeface.DEFAULT_BOLD);
        name.setTextColor(0xFF111111);
        name.setGravity(Gravity.CENTER);
        box.addView(name);

        TextView author = new TextView(this);
        author.setText("作者 豪 hao");
        author.setTextSize(14);
        author.setTextColor(COLOR_GRAY_TEXT);
        author.setGravity(Gravity.CENTER);
        box.addView(author);

        TextView version = new TextView(this);
        version.setText("版本 2.1.0");
        version.setTextSize(11);
        version.setTextColor(0xFFAAAAAE);
        version.setGravity(Gravity.CENTER);
        box.addView(version);

        TextView body = new TextView(this);
        body.setText("跨网络文本聊天，消息经中转服务器转发，不需要双方在同一网络。\n\n"
                + "默认服务器 ntfy.sh，也可以改成自建 relay（http://IP:8080）。\n\n"
                + "频道口令相当于房间名，双方填同一个口令即可聊天。默认公共服务器不加密，知道口令的人都能看到消息。\n\n"
                + "图片/视频优先上传自建 relay；没有 relay 时会上传到公共文件站（外链公开）。\n\n管理员权限需要密码开启。");
        body.setTextSize(13);
        body.setTextColor(COLOR_GRAY_TEXT);
        body.setLineSpacing(dp(2), 1f);
        body.setPadding(0, dp(16), 0, 0);
        box.addView(body);

        new AlertDialog.Builder(this)
                .setTitle("关于远聊")
                .setView(box)
                .setPositiveButton("关闭", null)
                .show();
    }

    private void confirmClear() {
        new AlertDialog.Builder(this)
                .setTitle("确定清空聊天记录？")
                .setMessage("此操作不可撤销")
                .setNegativeButton("取消", null)
                .setPositiveButton("清空", new DialogInterface.OnClickListener() {
                    @Override
                    public void onClick(DialogInterface dialog, int which) {
                        store.clear();
                        refresh();
                    }
                })
                .show();
    }

    private void showSettings() {
        LinearLayout box = new LinearLayout(this);
        box.setOrientation(LinearLayout.VERTICAL);
        box.setPadding(dp(20), dp(4), dp(20), dp(0));

        final EditText serverField = settingsField(prefs.getString("server", ""),
                "服务器地址", InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI);
        final EditText topicField = settingsField(prefs.getString("topic", ""),
                "频道口令（双方一致）", InputType.TYPE_CLASS_TEXT);
        final EditText nicknameField = settingsField(prefs.getString("nickname", ""),
                "昵称", InputType.TYPE_CLASS_TEXT);
        box.addView(serverField);
        box.addView(topicField);
        box.addView(nicknameField);

        new AlertDialog.Builder(this)
                .setTitle("连接设置")
                .setMessage("服务器默认 ntfy.sh；图片/视频优先传自建 relay，没有则上传公共文件站")
                .setView(box)
                .setNegativeButton("取消", null)
                .setPositiveButton("应用", new DialogInterface.OnClickListener() {
                    @Override
                    public void onClick(DialogInterface dialog, int which) {
                        applySettings(serverField.getText().toString(),
                                topicField.getText().toString(),
                                nicknameField.getText().toString());
                    }
                })
                .show();
    }

    private EditText settingsField(String value, String hint, int inputType) {
        EditText field = new EditText(this);
        field.setText(value);
        field.setHint(hint);
        field.setTextSize(14);
        field.setSingleLine(true);
        field.setInputType(inputType);
        field.setPadding(0, dp(8), 0, dp(8));
        return field;
    }

    private void applySettings(String server, String topic, String nickname) {
        String cleanServer = normalizeServer(server);
        String cleanTopic = sanitizeTopic(topic);
        String cleanName = nickname == null ? "" : nickname.trim();
        if (cleanTopic.length() == 0) cleanTopic = prefs.getString("topic", "");
        if (cleanName.length() == 0) cleanName = prefs.getString("nickname", "豪");
        if (cleanName.length() > 30) cleanName = cleanName.substring(0, 30);

        prefs.edit()
                .putString("server", cleanServer)
                .putString("topic", cleanTopic)
                .putString("nickname", cleanName)
                .apply();

        startClient();
        peerCount = 0;
        addSystem("已切换频道：" + cleanTopic + "（" + cleanName + "）");
        statusText = "连接中…";
        online = false;
        refreshStatus();
    }

    private String normalizeServer(String server) {
        String text = server == null ? "" : server.trim();
        if (text.length() == 0) return "https://ntfy.sh";
        if (text.indexOf("://") < 0) text = "http://" + text;
        while (text.endsWith("/")) {
            text = text.substring(0, text.length() - 1);
        }
        return text;
    }

    private String sanitizeTopic(String topic) {
        String text = topic == null ? "" : topic.trim();
        StringBuilder builder = new StringBuilder();
        for (int i = 0; i < text.length() && builder.length() < 60; i++) {
            char c = text.charAt(i);
            if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')
                    || (c >= '0' && c <= '9') || c == '-' || c == '_') {
                builder.append(c);
            }
        }
        return builder.toString();
    }

    private void copyTopic() {
        String topic = prefs.getString("topic", "");
        ClipboardManager clipboard = (ClipboardManager) getSystemService(Context.CLIPBOARD_SERVICE);
        clipboard.setPrimaryClip(ClipData.newPlainText("远聊频道口令", topic));
        Toast.makeText(this, "已复制频道口令：" + topic, Toast.LENGTH_SHORT).show();
    }

    private void setupNotifications() {
        notificationManager = (NotificationManager) getSystemService(Context.NOTIFICATION_SERVICE);
        if (Build.VERSION.SDK_INT >= 26) {
            NotificationChannel channel = new NotificationChannel("messages", "聊天消息",
                    NotificationManager.IMPORTANCE_HIGH);
            channel.setDescription("收到新消息时弹出提醒");
            channel.enableVibration(true);
            notificationManager.createNotificationChannel(channel);
        }
    }

    private void requestNotificationPermission() {
        if (Build.VERSION.SDK_INT >= 33) {
            if (checkSelfPermission("android.permission.POST_NOTIFICATIONS")
                    != PackageManager.PERMISSION_GRANTED) {
                requestPermissions(new String[]{"android.permission.POST_NOTIFICATIONS"}, 7);
            }
        }
    }

    private void notifyMessage(ChatMessage message) {
        if (message == null || message.system) return;
        Intent intent = new Intent(this, MainActivity.class);
        intent.addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP | Intent.FLAG_ACTIVITY_CLEAR_TOP);
        int flags = PendingIntent.FLAG_UPDATE_CURRENT;
        if (Build.VERSION.SDK_INT >= 23) flags |= PendingIntent.FLAG_IMMUTABLE;
        PendingIntent pending = PendingIntent.getActivity(this, 0, intent, flags);

        Notification.Builder builder;
        if (Build.VERSION.SDK_INT >= 26) {
            builder = new Notification.Builder(this, "messages");
        } else {
            builder = new Notification.Builder(this);
        }
        builder.setSmallIcon(android.R.drawable.ic_dialog_email)
                .setContentTitle(message.sender.length() > 0 ? message.sender : "新消息")
                .setContentText(message.text != null && message.text.length() > 0 ? message.text : "发来一条图片/视频")
                .setAutoCancel(true)
                .setContentIntent(pending)
                .setDefaults(Notification.DEFAULT_ALL);

        notificationManager.notify((int) (System.currentTimeMillis() & 0x7fffffff), builder.build());
    }

    @Override
    public void onStatus(String status, boolean online) {
        this.statusText = status;
        this.online = online;
        refreshStatus();
    }

    @Override
    public void onMessage(ChatMessage message) {
        store.add(message);
        refresh();
        notifyMessage(message);
    }

    @Override
    public void onPeerCount(int count) {
        this.peerCount = count;
        refreshStatus();
    }

    @Override
    public void onRecall(String key) {
        store.markRecalled(key);
        refresh();
    }
}
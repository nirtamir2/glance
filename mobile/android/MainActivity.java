package com.nirtamir.glance.mobile;

import android.Manifest;
import android.app.Activity;
import android.content.pm.PackageManager;
import android.media.AudioFormat;
import android.media.AudioRecord;
import android.media.MediaRecorder;
import android.os.Bundle;
import android.os.Handler;
import android.widget.FrameLayout;
import android.widget.Toast;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import org.bloodlang.ui.BloodView;

public final class MainActivity extends Activity {
    static {
        System.loadLibrary("voice");
        System.loadLibrary("glance");
    }
    private static native void configure(String path);
    private static native long microphone();
    private static native void connected(long token);
    private static native void failed(long token, boolean denied);
    private static native void audio(long token, short[] pcm, int n);
    private static native void stop();

    private final Handler handler = new Handler();
    private long requested;
    private boolean foreground;
    private final Runnable sync = new Runnable() {
        @Override public void run() {
            long token = microphone();
            if (requested != token) {
                requested = token;
                if (token != 0) {
                    if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED)
                        listen(token);
                    else requestPermissions(new String[]{Manifest.permission.RECORD_AUDIO}, 1);
                }
            }
            if (foreground) handler.postDelayed(this, 100);
        }
    };

    // CT2 loads by path. Extract into private, non-backed-up storage once.
    private void extract(File root, String path) throws IOException {
        String[] children = getAssets().list(path);
        File file = new File(root, path);
        if (children != null && children.length > 0) {
            if (!file.isDirectory() && !file.mkdirs()) throw new IOException("Models folder");
            for (String child : children) extract(root, path + "/" + child);
        } else {
            try (InputStream in = getAssets().open(path); FileOutputStream out = new FileOutputStream(file)) {
                byte[] b = new byte[65536];
                int n;
                while ((n = in.read(b)) > 0) out.write(b, 0, n);
            }
        }
    }

    @Override public void onCreate(Bundle saved) {
        super.onCreate(saved);
        FrameLayout frame = new FrameLayout(this);
        frame.setBackgroundColor(0xff101418);
        frame.setOnApplyWindowInsetsListener((v, insets) -> {
            v.setPadding(insets.getSystemWindowInsetLeft(), insets.getSystemWindowInsetTop(),
                         insets.getSystemWindowInsetRight(), insets.getSystemWindowInsetBottom());
            return insets;
        });
        setContentView(frame);
        new Thread(() -> {
            try {
                File root = getNoBackupFilesDir();
                File flag = new File(root, "packs-" + getPackageManager().getPackageInfo(getPackageName(), 0).lastUpdateTime);
                if (!flag.exists()) {
                    extract(root, "Models");
                    flag.createNewFile();
                }
                configure(new File(root, "Models").getPath());
                runOnUiThread(() -> {
                    if (isFinishing() || isDestroyed()) return;
                    BloodView view = new BloodView(this);
                    view.setBoostAnimations(false);
                    view.setDarkStatusBarIcons(false);
                    frame.addView(view);
                });
            } catch (Exception e) {
                runOnUiThread(() -> Toast.makeText(this, "Cannot prepare offline models. Check free space.", Toast.LENGTH_LONG).show());
            }
        }, "Glance models").start();
    }

    @Override public void onStart() {
        super.onStart();
        foreground = true;
        handler.post(sync);
    }
    @Override public void onStop() {
        foreground = false;
        handler.removeCallbacks(sync);
        stop();
        requested = 0;
        super.onStop();
    }
    @Override public void onRequestPermissionsResult(int code, String[] permissions, int[] grants) {
        super.onRequestPermissionsResult(code, permissions, grants);
        if (code != 1 || requested == 0 || requested != microphone()) return;
        if (grants.length == 1 && grants[0] == PackageManager.PERMISSION_GRANTED) listen(requested);
        else failed(requested, true);
    }
    private void listen(long token) {
        new Thread(() -> {
            AudioRecord input = null;
            try {
                int mono = AudioFormat.CHANNEL_IN_MONO, fmt = AudioFormat.ENCODING_PCM_16BIT;
                int min = AudioRecord.getMinBufferSize(16000, mono, fmt);
                input = new AudioRecord(MediaRecorder.AudioSource.VOICE_RECOGNITION, 16000, mono, fmt, Math.max(6400, min));
                if (microphone() != token) return;
                input.startRecording();
                if (input.getRecordingState() != AudioRecord.RECORDSTATE_RECORDING)
                    throw new IllegalStateException();
                connected(token);
                short[] block = new short[1600];
                while (microphone() == token) {
                    int count = input.read(block, 0, block.length);
                    if (count <= 0) throw new IllegalStateException();
                    audio(token, block, count);
                }
            } catch (RuntimeException e) {
                failed(token, false);
            } finally {
                if (input != null) input.release();
            }
        }, "Glance microphone").start();
    }
}

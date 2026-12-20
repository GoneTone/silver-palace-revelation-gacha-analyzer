package tw.reh.silverpalace.gacha.reader;

import android.app.UiAutomation;
import android.os.HandlerThread;
import android.os.Looper;
import android.os.SystemClock;
import android.util.Log;
import android.view.accessibility.AccessibilityEvent;
import android.view.accessibility.AccessibilityNodeInfo;
import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.lang.reflect.Constructor;
import java.lang.reflect.Method;
import java.net.Socket;
import java.net.SocketTimeoutException;
import java.nio.charset.StandardCharsets;
import java.util.ArrayDeque;
import java.util.HashSet;
import java.util.Locale;
import java.util.Set;
import org.json.JSONObject;

/**
 * 常駐讀取程式的 app_process 入口：自己開一條 UiAutomation 連線，把遊戲視窗內含抽卡網域的節點文字
 * 經回送 socket 逐行傳給 App。參數為 {@code <port> <token> <appToken> <gamePackagePrefix>}。
 *
 * <p>連上後先送 {@code hello <token>}，收到 App 回的 {@code ack <appToken>} 才繼續，之後送 {@code ready} 或
 * {@code error <code>}（{@code reflect}、{@code connect}、{@code fatal}）與畫面文字。App 的連接埠被別的 App
 * 搶走時對方給不出 appToken，讀取程式就直接結束，不送任何畫面文字。
 */
public final class ScreenReader {
    /** logcat 標籤，只記狀態與錯誤碼，不記任何畫面文字。 */
    private static final String TAG = "SpReader";
    /** 節點文字轉小寫後含此字串才回報（網域不分大小寫，與 App 端的判斷一致）。 */
    private static final String HOST_MARK = "-gacha.silverpalacegame.com";
    /** UiAutomation.FLAG_DONT_SUPPRESS_ACCESSIBILITY_SERVICES，不關掉玩家的無障礙服務。 */
    private static final int FLAG_DONT_SUPPRESS_ACCESSIBILITY_SERVICES = 1;
    /** 沒有事件時重讀視窗的間隔。 */
    private static final long IDLE_REREAD_MS = 500;
    /** 兩次重讀之間至少間隔的時間，畫面持續變動時才不會一直走訪節點樹。 */
    private static final long MIN_REREAD_MS = 50;
    /** 等 App 回 {@code ack} 的上限，與 App 端等 {@code ready} 的時間相同。 */
    private static final int ACK_TIMEOUT_MS = 3000;

    /** 保護 {@link #dirty}、{@link #running} 並用來喚醒主迴圈。 */
    private static final Object LOCK = new Object();
    /** 遊戲視窗有新事件、需要重讀。 */
    private static boolean dirty;
    /** 迴圈是否繼續；收到 stop、EOF 或寫入失敗時變 false。 */
    private static boolean running = true;
    /** 連回 App 的 socket 輸出端。 */
    private static OutputStream out;

    /** 只有靜態入口，不建立實例。 */
    private ScreenReader() {}

    /** app_process 入口。 */
    public static void main(String[] args) {
        if (args.length < 4) {
            Log.w(TAG, "bad args");
            System.exit(2);
            return;
        }
        final String prefix = args[3];
        Socket socket = null;
        HandlerThread thread = null;
        Object ua = null;
        boolean acked = false;
        boolean ready = false;
        try {
            socket = new Socket("127.0.0.1", Integer.parseInt(args[0]));
            out = socket.getOutputStream();
            send("hello " + args[1]);
            BufferedReader in = new BufferedReader(
                    new InputStreamReader(socket.getInputStream(), StandardCharsets.UTF_8));
            if (!awaitAck(socket, in, args[2])) return;
            acked = true;
            startStopListener(in);

            Looper.prepareMainLooper();
            thread = new HandlerThread("sp-reader-ua");
            thread.start();
            final Method connect;
            try {
                ua = newUiAutomation(thread.getLooper());
                connect = UiAutomation.class.getDeclaredMethod("connect", int.class);
                connect.setAccessible(true);
            } catch (ReflectiveOperationException | LinkageError | RuntimeException e) {
                Log.w(TAG, "reflect failed " + e.getClass().getSimpleName());
                send("error reflect");
                ua = null;
                return;
            }
            try {
                connect.invoke(ua, FLAG_DONT_SUPPRESS_ACCESSIBILITY_SERVICES);
            } catch (ReflectiveOperationException | RuntimeException e) {
                Log.w(TAG, "connect failed " + e.getClass().getSimpleName());
                send("error connect");
                ua = null;
                return;
            }
            send("ready");
            ready = true;
            Log.i(TAG, "ready");
            loop((UiAutomation) ua, prefix);
        } catch (Throwable t) {
            Log.w(TAG, "fatal " + t.getClass().getSimpleName());
            // 還沒 ready 就出錯時要告訴 App，否則 App 要等到逾時才退回備援。
            if (acked && !ready) send("error fatal");
        } finally {
            if (ua != null) {
                try {
                    invoke(ua, "disconnect", new Class<?>[0]);
                } catch (Throwable ignored) {
                    // 結束中，斷線失敗無從處理。
                }
            }
            if (thread != null) thread.quitSafely();
            try {
                if (socket != null) socket.close();
            } catch (IOException ignored) {
                // 同上。
            }
            Log.i(TAG, "exit");
            System.exit(0);
        }
    }

    /**
     * 等 App 回 {@code ack <appToken>}；逾時、連線結束或內容不符回 false（不記內容）。等到後取消讀取逾時。
     */
    private static boolean awaitAck(Socket socket, BufferedReader in, String appToken) throws IOException {
        socket.setSoTimeout(ACK_TIMEOUT_MS);
        String line;
        try {
            line = in.readLine();
        } catch (SocketTimeoutException e) {
            Log.w(TAG, "ack timed out");
            return false;
        }
        if (line == null || !line.equals("ack " + appToken)) {
            Log.w(TAG, "ack mismatch");
            return false;
        }
        socket.setSoTimeout(0);
        return true;
    }

    /** 反射建立 UiAutomation（隱藏建構子）。 */
    private static Object newUiAutomation(Looper looper) throws ReflectiveOperationException {
        Object conn = Class.forName("android.app.UiAutomationConnection").getDeclaredConstructor().newInstance();
        Class<?> iConn = Class.forName("android.app.IUiAutomationConnection");
        Constructor<UiAutomation> ctor = UiAutomation.class.getDeclaredConstructor(Looper.class, iConn);
        ctor.setAccessible(true);
        return ctor.newInstance(looper, conn);
    }

    /** 反射呼叫 UiAutomation 的非公開方法。 */
    private static void invoke(Object ua, String name, Class<?>[] types, Object... args)
            throws ReflectiveOperationException {
        Method m = UiAutomation.class.getDeclaredMethod(name, types);
        m.setAccessible(true);
        m.invoke(ua, args);
    }

    /** 主迴圈：事件或逾時就重讀視窗，把沒送過的抽卡網址文字送回 App。 */
    private static void loop(UiAutomation ua, final String prefix) throws InterruptedException {
        ua.setOnAccessibilityEventListener(new UiAutomation.OnAccessibilityEventListener() {
            @Override
            public void onAccessibilityEvent(AccessibilityEvent e) {
                CharSequence p = e.getPackageName();
                if (p != null && p.toString().startsWith(prefix)) {
                    synchronized (LOCK) {
                        dirty = true;
                        LOCK.notifyAll();
                    }
                }
            }
        });
        Set<String> sent = new HashSet<>();
        long lastRead = 0;
        while (true) {
            synchronized (LOCK) {
                if (!running) return;
                if (!dirty) LOCK.wait(IDLE_REREAD_MS);
                if (!running) return;
                dirty = false;
            }
            long wait = lastRead + MIN_REREAD_MS - SystemClock.uptimeMillis();
            if (wait > 0) Thread.sleep(wait);
            lastRead = SystemClock.uptimeMillis();
            AccessibilityNodeInfo root = ua.getRootInActiveWindow();
            if (root == null || root.getPackageName() == null || !root.getPackageName().toString().startsWith(prefix)) {
                continue;
            }
            for (String text : collect(root)) {
                if (sent.add(text)) send("text " + JSONObject.quote(text));
            }
        }
    }

    /** 廣度優先走訪節點樹，收集含抽卡網域的 text／contentDescription。 */
    private static Set<String> collect(AccessibilityNodeInfo root) {
        Set<String> found = new HashSet<>();
        ArrayDeque<AccessibilityNodeInfo> queue = new ArrayDeque<>();
        queue.add(root);
        while (!queue.isEmpty()) {
            AccessibilityNodeInfo node = queue.poll();
            for (CharSequence c : new CharSequence[] {node.getText(), node.getContentDescription()}) {
                if (c != null && c.toString().toLowerCase(Locale.ROOT).contains(HOST_MARK)) found.add(c.toString());
            }
            for (int i = 0; i < node.getChildCount(); i++) {
                AccessibilityNodeInfo child = node.getChild(i);
                if (child != null) queue.add(child);
            }
        }
        return found;
    }

    /** 背景執行緒讀 socket（沿用 {@link #awaitAck} 的同一個 reader）；收到 stop 或連線結束就讓主迴圈收工。 */
    private static void startStopListener(final BufferedReader in) {
        Thread t = new Thread(new Runnable() {
            @Override
            public void run() {
                try {
                    String line;
                    while ((line = in.readLine()) != null) {
                        if (line.equals("stop")) break;
                    }
                } catch (IOException ignored) {
                    // 連線中斷視同 EOF
                }
                stopLoop();
            }
        }, "sp-reader-stop");
        t.setDaemon(true);
        t.start();
    }

    /** 通知主迴圈結束。 */
    private static void stopLoop() {
        synchronized (LOCK) {
            running = false;
            LOCK.notifyAll();
        }
    }

    /** 送出一行（UTF-8、以 \n 結尾）；寫入失敗就結束迴圈。 */
    private static synchronized void send(String line) {
        try {
            out.write((line + "\n").getBytes(StandardCharsets.UTF_8));
            out.flush();
        } catch (IOException e) {
            Log.w(TAG, "write failed");
            stopLoop();
        }
    }
}

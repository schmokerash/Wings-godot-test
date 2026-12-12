package com.pedalpower.cadenceble;

import android.Manifest;
import android.annotation.SuppressLint;
import android.app.Activity;
import android.bluetooth.BluetoothAdapter;
import android.bluetooth.BluetoothDevice;
import android.bluetooth.BluetoothGatt;
import android.bluetooth.BluetoothGattCallback;
import android.bluetooth.BluetoothGattCharacteristic;
import android.bluetooth.BluetoothGattDescriptor;
import android.bluetooth.BluetoothGattService;
import android.bluetooth.BluetoothManager;
import android.bluetooth.BluetoothProfile;
import android.bluetooth.le.BluetoothLeScanner;
import android.bluetooth.le.ScanCallback;
import android.bluetooth.le.ScanRecord;
import android.bluetooth.le.ScanResult;
import android.bluetooth.le.ScanSettings;
import android.content.Context;
import android.content.pm.PackageManager;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.os.ParcelUuid;
import android.os.SystemClock;
import android.util.Log;

import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.SignalInfo;
import org.godotengine.godot.plugin.UsedByGodot;

import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.UUID;

/**
 * Reads a Bluetooth LE cycling cadence sensor (Cycling Speed and Cadence service, 0x1816)
 * and hands the game a cadence in RPM, the same way the HD edition's onCSC() does.
 *
 * Signals: device_found(name, address, is_csc), connected(name), disconnected(),
 *          cadence(rpm), status(text), permissions(granted)
 */
@SuppressLint("MissingPermission")
public class CadenceBLE extends GodotPlugin {
    private static final String TAG = "CadenceBLE";
    private static final UUID CSC_SERVICE = UUID.fromString("00001816-0000-1000-8000-00805f9b34fb");
    private static final UUID CSC_MEASUREMENT = UUID.fromString("00002a5b-0000-1000-8000-00805f9b34fb");
    private static final UUID CCCD = UUID.fromString("00002902-0000-1000-8000-00805f9b34fb");
    private static final int PERM_REQUEST = 4711;
    private static final long SCAN_MS = 15000;

    private final Handler main = new Handler(Looper.getMainLooper());
    private BluetoothLeScanner scanner;
    private boolean scanning = false;
    private boolean scanAfterPermission = false;
    private final Set<String> seen = new HashSet<>();

    private BluetoothGatt gatt;
    private String wantAddress = null;     // the device we want to stay connected to
    private boolean isConnected = false;
    private String deviceName = "";

    // CSC parsing state
    private boolean haveLast = false;
    private long lastRevs = 0;
    private int lastTime = 0;
    private float rpm = 0f;
    private long lastChange = 0;

    public CadenceBLE(Godot godot) {
        super(godot);
    }

    @Override
    public String getPluginName() {
        return "CadenceBLE";
    }

    @Override
    public Set<SignalInfo> getPluginSignals() {
        Set<SignalInfo> s = new HashSet<>();
        s.add(new SignalInfo("device_found", String.class, String.class, Boolean.class));
        s.add(new SignalInfo("connected", String.class));
        s.add(new SignalInfo("disconnected"));
        s.add(new SignalInfo("cadence", Float.class));
        s.add(new SignalInfo("status", String.class));
        s.add(new SignalInfo("permissions", Boolean.class));
        return s;
    }

    // ------------------------------------------------------------------ helpers
    private void emit(final String name, final Object... args) {
        runOnRenderThread(() -> emitSignal(name, args));
    }

    private void status(String text) {
        Log.d(TAG, text);
        emit("status", text);
    }

    private BluetoothAdapter adapter() {
        Context c = getContext();
        if (c == null) return null;
        BluetoothManager bm = (BluetoothManager) c.getSystemService(Context.BLUETOOTH_SERVICE);
        return bm == null ? null : bm.getAdapter();
    }

    private String[] neededPermissions() {
        if (Build.VERSION.SDK_INT >= 31) {
            return new String[]{Manifest.permission.BLUETOOTH_SCAN, Manifest.permission.BLUETOOTH_CONNECT};
        }
        return new String[]{Manifest.permission.ACCESS_FINE_LOCATION};
    }

    // ------------------------------------------------------------------ API for GDScript
    @UsedByGodot
    public boolean hasPermissions() {
        Context c = getContext();
        if (c == null) return false;
        for (String p : neededPermissions()) {
            if (c.checkSelfPermission(p) != PackageManager.PERMISSION_GRANTED) return false;
        }
        return true;
    }

    @UsedByGodot
    public void requestPermissions() {
        Activity a = getActivity();
        if (a == null) return;
        if (hasPermissions()) {
            emit("permissions", true);
            return;
        }
        a.runOnUiThread(() -> a.requestPermissions(neededPermissions(), PERM_REQUEST));
    }

    @Override
    public void onMainRequestPermissionsResult(int requestCode, String[] permissions, int[] grantResults) {
        if (requestCode != PERM_REQUEST) return;
        boolean ok = hasPermissions();
        emit("permissions", ok);
        if (ok && scanAfterPermission) {
            scanAfterPermission = false;
            startScan();
        } else if (ok && wantAddress != null && !isConnected) {
            connectDevice(wantAddress);
        } else if (!ok) {
            status("Bluetooth permission was not granted");
        }
    }

    @UsedByGodot
    public boolean isBluetoothOn() {
        BluetoothAdapter a = adapter();
        return a != null && a.isEnabled();
    }

    @UsedByGodot
    public void startScan() {
        if (!hasPermissions()) {
            scanAfterPermission = true;
            requestPermissions();
            return;
        }
        BluetoothAdapter a = adapter();
        if (a == null || !a.isEnabled()) {
            status("Bluetooth is off - turn it on and try again");
            return;
        }
        main.post(() -> {
            if (scanning) stopScanInternal();
            scanner = a.getBluetoothLeScanner();
            if (scanner == null) {
                status("Bluetooth scanner unavailable");
                return;
            }
            seen.clear();
            ScanSettings settings = new ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build();
            // no filter: some sensors only put the CSC service in the scan response
            scanner.startScan(null, settings, scanCallback);
            scanning = true;
            status("Scanning... spin the cranks to wake the sensor");
            main.postDelayed(stopScanRunnable, SCAN_MS);
        });
    }

    private final Runnable stopScanRunnable = () -> {
        if (scanning) {
            stopScanInternal();
            status("Scan finished");
        }
    };

    @UsedByGodot
    public void stopScan() {
        main.post(this::stopScanInternal);
    }

    private void stopScanInternal() {
        main.removeCallbacks(stopScanRunnable);
        if (scanning && scanner != null) {
            try {
                scanner.stopScan(scanCallback);
            } catch (Exception e) {
                Log.w(TAG, "stopScan", e);
            }
        }
        scanning = false;
    }

    private final ScanCallback scanCallback = new ScanCallback() {
        @Override
        public void onScanResult(int callbackType, ScanResult result) {
            handle(result);
        }

        @Override
        public void onBatchScanResults(List<ScanResult> results) {
            for (ScanResult r : results) handle(r);
        }

        @Override
        public void onScanFailed(int errorCode) {
            scanning = false;
            status("Scan failed (" + errorCode + ")");
        }

        private void handle(ScanResult r) {
            BluetoothDevice d = r.getDevice();
            if (d == null) return;
            String addr = d.getAddress();
            boolean csc = false;
            ScanRecord rec = r.getScanRecord();
            String name = d.getName();
            if (rec != null) {
                List<ParcelUuid> uu = rec.getServiceUuids();
                if (uu != null) for (ParcelUuid u : uu) if (CSC_SERVICE.equals(u.getUuid())) csc = true;
                if (name == null) name = rec.getDeviceName();
            }
            if (name == null && !csc) return;          // nameless, non-cadence devices are noise
            String key = addr + (csc ? "+" : "");
            if (seen.contains(key)) return;
            seen.add(key);
            emit("device_found", name == null ? "Sensor" : name, addr, csc);
        }
    };

    @UsedByGodot
    public void connectDevice(String address) {
        wantAddress = address;
        if (!hasPermissions()) {
            requestPermissions();
            return;
        }
        BluetoothAdapter a = adapter();
        if (a == null || !a.isEnabled()) {
            status("Bluetooth is off");
            return;
        }
        main.post(() -> {
            stopScanInternal();
            closeGatt();
            BluetoothDevice d;
            try {
                d = a.getRemoteDevice(address);
            } catch (IllegalArgumentException e) {
                status("Bad sensor address");
                return;
            }
            deviceName = d.getName() == null ? "Sensor" : d.getName();
            status("Connecting to " + deviceName + "...");
            haveLast = false;
            gatt = d.connectGatt(getContext(), false, gattCallback, BluetoothDevice.TRANSPORT_LE);
        });
    }

    @UsedByGodot
    public void disconnectDevice() {
        wantAddress = null;
        main.post(() -> {
            closeGatt();
            if (isConnected) {
                isConnected = false;
                emit("disconnected");
            }
        });
    }

    @UsedByGodot
    public boolean isConnected() {
        return isConnected;
    }

    @UsedByGodot
    public float getRpm() {
        if (isConnected && SystemClock.elapsedRealtime() - lastChange > 3000) rpm = 0f;
        return rpm;
    }

    private void closeGatt() {
        if (gatt != null) {
            try {
                gatt.disconnect();
                gatt.close();
            } catch (Exception e) {
                Log.w(TAG, "close", e);
            }
            gatt = null;
        }
    }

    private final BluetoothGattCallback gattCallback = new BluetoothGattCallback() {
        @Override
        public void onConnectionStateChange(BluetoothGatt g, int st, int newState) {
            if (newState == BluetoothProfile.STATE_CONNECTED) {
                status("Connected - reading sensor...");
                main.post(g::discoverServices);
            } else if (newState == BluetoothProfile.STATE_DISCONNECTED) {
                boolean was = isConnected;
                isConnected = false;
                rpm = 0f;
                if (was) emit("disconnected");
                g.close();
                if (g == gatt) gatt = null;
                // keep trying, like the HD game does, until the player picks another sensor
                if (wantAddress != null) {
                    final String addr = wantAddress;
                    status("Sensor lost - reconnecting...");
                    main.postDelayed(() -> {
                        if (!isConnected && addr.equals(wantAddress)) connectDevice(addr);
                    }, 1500);
                }
            }
        }

        @Override
        public void onServicesDiscovered(BluetoothGatt g, int st) {
            BluetoothGattService s = g.getService(CSC_SERVICE);
            if (s == null) {
                status("That device has no cadence service");
                return;
            }
            BluetoothGattCharacteristic ch = s.getCharacteristic(CSC_MEASUREMENT);
            if (ch == null) {
                status("No CSC measurement characteristic");
                return;
            }
            g.setCharacteristicNotification(ch, true);
            BluetoothGattDescriptor desc = ch.getDescriptor(CCCD);
            if (desc != null) {
                if (Build.VERSION.SDK_INT >= 33) {
                    g.writeDescriptor(desc, BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE);
                } else {
                    desc.setValue(BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE);
                    g.writeDescriptor(desc);
                }
            }
            isConnected = true;
            lastChange = SystemClock.elapsedRealtime();
            emit("connected", deviceName);
            status("Connected to " + deviceName);
            main.postDelayed(staleCheck, 1000);
        }

        @Override
        public void onCharacteristicChanged(BluetoothGatt g, BluetoothGattCharacteristic ch, byte[] value) {
            if (CSC_MEASUREMENT.equals(ch.getUuid())) parse(value);
        }

        @Override
        @SuppressWarnings("deprecation")
        public void onCharacteristicChanged(BluetoothGatt g, BluetoothGattCharacteristic ch) {
            if (Build.VERSION.SDK_INT < 33 && CSC_MEASUREMENT.equals(ch.getUuid())) parse(ch.getValue());
        }
    };

    // when the cranks stop the sensor stops changing: drop to zero after 2.5 s
    private final Runnable staleCheck = new Runnable() {
        @Override
        public void run() {
            if (!isConnected) return;
            if (rpm > 0 && SystemClock.elapsedRealtime() - lastChange > 2500) {
                rpm = 0f;
                emit("cadence", 0f);
            }
            main.postDelayed(this, 1000);
        }
    };

    private static int u16(byte[] v, int o) {
        return (v[o] & 0xff) | ((v[o + 1] & 0xff) << 8);
    }

    private static long u32(byte[] v, int o) {
        return (v[o] & 0xffL) | ((v[o + 1] & 0xffL) << 8) | ((v[o + 2] & 0xffL) << 16) | ((v[o + 3] & 0xffL) << 24);
    }

    // Same rules as the HD game's onCSC(): crank data if present, otherwise wheel data (speed/cadence combos)
    private void parse(byte[] v) {
        if (v == null || v.length < 1) return;
        int f = v[0] & 0xff;
        int o = 1;
        Long revs = null;
        int time = 0;
        boolean wheel = false;
        if ((f & 1) != 0) {
            if ((f & 2) == 0 && v.length >= 7) {
                revs = u32(v, 1);
                time = u16(v, 5);
                wheel = true;
            }
            o += 6;
        }
        if ((f & 2) != 0 && v.length >= o + 4) {
            revs = (long) u16(v, o);
            time = u16(v, o + 2);
            wheel = false;
        }
        if (revs == null) return;
        long now = SystemClock.elapsedRealtime();
        if (haveLast) {
            long mod = wheel ? 4294967296L : 65536L;
            long dr = ((revs - lastRevs) % mod + mod) % mod;
            double dt = (((time - lastTime) % 65536 + 65536) % 65536) / 1024.0;
            if (dr > 0 && dt > 0 && dr < 50) {
                double r = dr / dt * 60.0;
                if (r < 250) {
                    rpm = (float) r;
                    lastChange = now;
                    emit("cadence", rpm);
                }
            } else if (dr == 0 && now - lastChange > 2500) {
                rpm = 0f;
                emit("cadence", 0f);
            }
        }
        lastRevs = revs;
        lastTime = time;
        haveLast = true;
    }

    @Override
    public void onMainDestroy() {
        stopScanInternal();
        closeGatt();
    }
}

package local.miniisland.phone

import android.Manifest
import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.BluetoothStatusCodes
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.ParcelUuid
import android.provider.ContactsContract
import android.telecom.TelecomManager
import android.telephony.TelephonyManager
import android.util.Log
import local.miniisland.phone.BridgeState.Link

/**
 * Mac과 BLE 연결을 유지하고, 전화 상태를 Mac에 보내고, Mac에서 온 거절·무음을 처리한다.
 *
 * - 연결이 없으면 저전력으로 MiniIsland 서비스를 스캔하고, 페어링한 Mac에만 붙는다.
 *   (페어링하지 않은 기기에는 건 사람 정보를 보내지 않는다.)
 * - 페어링은 Mac의 시스템 설정 → Bluetooth에서 폰을 연결해 맺는다. 폰이 BLE로 거는 페어링은
 *   macOS가 거절한다(SMP pairing failed). Mac 쪽 페어링이면 BLE 키도 같이 생겨 링크가 암호화된다.
 */
@SuppressLint("MissingPermission") // 권한은 MainActivity에서 받고, 없으면 시작하지 않는다.
class BridgeService : Service() {

    companion object {
        private const val TAG = "MiniIsland"
        const val ACTION_TEST = "local.miniisland.phone.TEST"
        const val ACTION_STOP = "local.miniisland.phone.STOP"
        private const val CHANNEL = "bridge"
        private const val NOTIFICATION_ID = 1
        private const val PREFS = "bridge"

        fun start(context: Context, action: String? = null) {
            context.getSharedPreferences(PREFS, MODE_PRIVATE).edit().putBoolean("enabled", true).apply()
            context.startForegroundService(Intent(context, BridgeService::class.java).setAction(action))
        }

        fun stop(context: Context) {
            context.getSharedPreferences(PREFS, MODE_PRIVATE).edit().putBoolean("enabled", false).apply()
            context.startService(Intent(context, BridgeService::class.java).setAction(ACTION_STOP))
        }

        fun isEnabled(context: Context) =
            context.getSharedPreferences(PREFS, MODE_PRIVATE).getBoolean("enabled", false)
    }

    private val main = Handler(Looper.getMainLooper())
    private lateinit var adapter: BluetoothAdapter

    private var gatt: BluetoothGatt? = null
    private var eventCharacteristic: BluetoothGattCharacteristic? = null
    private var commandCharacteristic: BluetoothGattCharacteristic? = null
    /** notify까지 켜져 Mac과 주고받을 수 있는 상태. */
    private var ready = false
    private var scanning = false

    /** 아직 Mac에 못 보낸 마지막 상태. 연결되면 보낸다. */
    private var pending: ByteArray? = null
    private var writing = false

    private var callState = Protocol.State.IDLE
    private var callNumber: String? = null
    private var callOutgoing = false
    /** Mac에서 무음을 눌러 벨소리 음량을 내린 상태. 전화가 끝나면 되돌린다. */
    private var mutedRinger = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        adapter = getSystemService(BluetoothManager::class.java).adapter
        createChannel()
        startForeground(NOTIFICATION_ID, notification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
        registerReceiver(phoneReceiver, IntentFilter(TelephonyManager.ACTION_PHONE_STATE_CHANGED))
        registerReceiver(bluetoothReceiver, IntentFilter().apply {
            addAction(BluetoothAdapter.ACTION_STATE_CHANGED)
            addAction(BluetoothDevice.ACTION_BOND_STATE_CHANGED)
        })
        setLink(Link.SEARCHING)
        startScan()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_TEST -> {
                send(Protocol.State.RINGING, "010-0000-0000", "MiniIsland 테스트")
                main.postDelayed({ send(Protocol.State.IDLE, null, null) }, 8_000)
            }
        }
        return START_STICKY
    }

    override fun onDestroy() {
        unregisterReceiver(phoneReceiver)
        unregisterReceiver(bluetoothReceiver)
        stopScan()
        gatt?.close()
        gatt = null
        main.removeCallbacksAndMessages(null)
        setLink(Link.OFF)
        super.onDestroy()
    }

    // MARK: 스캔·연결

    private fun startScan() {
        if (scanning || gatt != null || !adapter.isEnabled) return
        val scanner = adapter.bluetoothLeScanner ?: return
        val filter = ScanFilter.Builder().setServiceUuid(ParcelUuid(Protocol.SERVICE)).build()
        val settings = ScanSettings.Builder()
            .setScanMode(ScanSettings.SCAN_MODE_LOW_POWER)
            .build()
        scanner.startScan(listOf(filter), settings, scanCallback)
        scanning = true
    }

    private fun stopScan() {
        if (!scanning) return
        adapter.bluetoothLeScanner?.stopScan(scanCallback)
        scanning = false
    }

    private val scanCallback = object : ScanCallback() {
        override fun onScanResult(callbackType: Int, result: ScanResult) {
            val device = result.device
            // 페어링한 Mac만.
            if (device.bondState != BluetoothDevice.BOND_BONDED) {
                if (BridgeState.link == Link.SEARCHING) setLink(Link.NEED_PAIRING)
                return
            }
            if (gatt != null) return
            stopScan()
            setLink(Link.CONNECTING)
            val attempt = device.connectGatt(this@BridgeService, false, gattCallback, BluetoothDevice.TRANSPORT_LE)
            gatt = attempt
            // 연결이나 페어링이 중간에 끊기면 콜백이 오지 않을 때가 있어, 30초 안에 준비되지 않으면 다시 찾는다.
            main.postDelayed({ if (gatt === attempt && !ready) reset() }, 30_000)
        }

        override fun onScanFailed(errorCode: Int) {
            scanning = false
            Log.w(TAG, "scan failed $errorCode")
            main.postDelayed({ startScan() }, 10_000)
        }
    }

    /** 끊기면 정리하고 다시 찾는다. */
    private fun reset(link: Link = Link.SEARCHING) {
        dropConnection()
        setLink(link)
        main.postDelayed({ startScan() }, 8_000)
    }

    private fun dropConnection() {
        gatt?.close()
        gatt = null
        eventCharacteristic = null
        commandCharacteristic = null
        ready = false
        writing = false
    }

    private val gattCallback = object : BluetoothGattCallback() {
        override fun onConnectionStateChange(g: BluetoothGatt, status: Int, newState: Int) {
            main.post {
                if (g != gatt) return@post
                if (newState == BluetoothProfile.STATE_CONNECTED && status == BluetoothGatt.GATT_SUCCESS) {
                    // 한글 이름이 한 번에 들어가도록 MTU를 키운 뒤 서비스를 찾는다.
                    g.requestMtu(247)
                } else {
                    reset()
                }
            }
        }

        override fun onMtuChanged(g: BluetoothGatt, mtu: Int, status: Int) {
            main.post {
                if (g == gatt) g.discoverServices()
            }
        }

        override fun onServicesDiscovered(g: BluetoothGatt, status: Int) {
            main.post {
                if (g != gatt) return@post
                val service = g.getService(Protocol.SERVICE)
                eventCharacteristic = service?.getCharacteristic(Protocol.EVENT)
                commandCharacteristic = service?.getCharacteristic(Protocol.COMMAND)
                if (eventCharacteristic == null || commandCharacteristic == null) {
                    g.disconnect()
                    return@post
                }
                enableNotify(g)
            }
        }

        override fun onDescriptorWrite(g: BluetoothGatt, descriptor: BluetoothGattDescriptor, status: Int) {
            main.post {
                if (g != gatt) return@post
                if (status == BluetoothGatt.GATT_SUCCESS) {
                    ready = true
                    setLink(Link.CONNECTED, g.device.name)
                    flush()
                } else {
                    Log.w(TAG, "CCCD write failed $status")
                    g.disconnect()
                }
            }
        }

        override fun onCharacteristicWrite(g: BluetoothGatt, characteristic: BluetoothGattCharacteristic, status: Int) {
            main.post {
                writing = false
                if (status != BluetoothGatt.GATT_SUCCESS) Log.w(TAG, "event write failed $status")
                flush()
            }
        }

        override fun onCharacteristicChanged(g: BluetoothGatt, characteristic: BluetoothGattCharacteristic, value: ByteArray) {
            val command = value.toString(Charsets.UTF_8)
            main.post { handleCommand(command) }
        }

        // Android 12에서는 이쪽만 불린다.
        @Deprecated("Android 13부터는 위의 value 버전이 불린다")
        override fun onCharacteristicChanged(g: BluetoothGatt, characteristic: BluetoothGattCharacteristic) {
            if (Build.VERSION.SDK_INT >= 33) return
            @Suppress("DEPRECATION")
            val command = characteristic.value?.toString(Charsets.UTF_8) ?: return
            main.post { handleCommand(command) }
        }
    }

    private fun enableNotify(g: BluetoothGatt) {
        val characteristic = commandCharacteristic ?: return
        g.setCharacteristicNotification(characteristic, true)
        val descriptor = characteristic.getDescriptor(Protocol.CCCD) ?: return
        val value = BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
        if (Build.VERSION.SDK_INT >= 33) {
            g.writeDescriptor(descriptor, value)
        } else {
            @Suppress("DEPRECATION")
            descriptor.value = value
            @Suppress("DEPRECATION")
            g.writeDescriptor(descriptor)
        }
    }

    private val bluetoothReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            when (intent.action) {
                BluetoothAdapter.ACTION_STATE_CHANGED -> {
                    val state = intent.getIntExtra(BluetoothAdapter.EXTRA_STATE, BluetoothAdapter.ERROR)
                    if (state == BluetoothAdapter.STATE_ON) startScan()
                    if (state == BluetoothAdapter.STATE_OFF) {
                        scanning = false
                        reset(Link.BLUETOOTH_OFF)
                    }
                }
                BluetoothDevice.ACTION_BOND_STATE_CHANGED -> {
                    val device = if (Build.VERSION.SDK_INT >= 33) {
                        intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE, BluetoothDevice::class.java)
                    } else {
                        @Suppress("DEPRECATION")
                        intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE)
                    }
                    // 연결된 Mac과 페어링을 지우면 끊는다. 새로 페어링한 Mac은 스캔이 찾아 붙는다.
                    val g = gatt ?: return
                    if (device?.address != g.device.address) return
                    if (intent.getIntExtra(BluetoothDevice.EXTRA_BOND_STATE, BluetoothDevice.ERROR) == BluetoothDevice.BOND_NONE) {
                        reset(Link.NEED_PAIRING)
                    }
                }
            }
        }
    }

    // MARK: 보내기

    private fun send(state: Protocol.State, number: String?, name: String?, outgoing: Boolean = false) {
        pending = Protocol.event(state, number, name, outgoing)
        flush()
    }

    private fun flush() {
        val g = gatt ?: return
        val characteristic = eventCharacteristic ?: return
        val data = pending ?: return
        if (!ready || writing) return
        val accepted = if (Build.VERSION.SDK_INT >= 33) {
            g.writeCharacteristic(characteristic, data, BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT) ==
                BluetoothStatusCodes.SUCCESS
        } else {
            @Suppress("DEPRECATION")
            characteristic.value = data
            characteristic.writeType = BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
            @Suppress("DEPRECATION")
            g.writeCharacteristic(characteristic)
        }
        if (accepted) {
            pending = null
            writing = true
        } else {
            main.postDelayed({ flush() }, 300)
        }
    }

    // MARK: 전화

    private val phoneReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            @Suppress("DEPRECATION")
            val number = intent.getStringExtra(TelephonyManager.EXTRA_INCOMING_NUMBER)
            when (intent.getStringExtra(TelephonyManager.EXTRA_STATE)) {
                TelephonyManager.EXTRA_STATE_RINGING -> {
                    // 번호 없이 한 번, 번호와 함께 한 번 더 온다(READ_CALL_LOG가 있을 때).
                    if (number != null) callNumber = number
                    callState = Protocol.State.RINGING
                    send(Protocol.State.RINGING, callNumber, callNumber?.let(::contactName))
                }
                TelephonyManager.EXTRA_STATE_OFFHOOK -> {
                    // 벨 없이 바로 통화 중이 되면 내가 건 전화다.
                    // 이때도 번호 없이 한 번, 번호와 함께 한 번 더 온다(READ_CALL_LOG가 있을 때).
                    if (callState == Protocol.State.IDLE) callOutgoing = true
                    if (callState == Protocol.State.OFFHOOK && (number == null || number == callNumber)) return
                    if (number != null) callNumber = number
                    callState = Protocol.State.OFFHOOK
                    send(Protocol.State.OFFHOOK, callNumber, callNumber?.let(::contactName), callOutgoing)
                }
                TelephonyManager.EXTRA_STATE_IDLE -> {
                    if (callState == Protocol.State.IDLE) return
                    callState = Protocol.State.IDLE
                    callNumber = null
                    callOutgoing = false
                    restoreRinger()
                    send(Protocol.State.IDLE, null, null)
                }
            }
        }
    }

    private fun contactName(number: String): String? {
        if (checkSelfPermission(Manifest.permission.READ_CONTACTS) != PackageManager.PERMISSION_GRANTED) return null
        val uri = Uri.withAppendedPath(ContactsContract.PhoneLookup.CONTENT_FILTER_URI, Uri.encode(number))
        return contentResolver.query(uri, arrayOf(ContactsContract.PhoneLookup.DISPLAY_NAME), null, null, null)
            ?.use { if (it.moveToFirst()) it.getString(0) else null }
    }

    private fun handleCommand(command: String) {
        when (command) {
            "reject" -> {
                if (checkSelfPermission(Manifest.permission.ANSWER_PHONE_CALLS) != PackageManager.PERMISSION_GRANTED) return
                @Suppress("DEPRECATION")
                getSystemService(TelecomManager::class.java).endCall()
            }
            "mute" -> muteRinger()
        }
    }

    /** 벨소리만 끈다. 기본 전화 앱이 아니면 silenceRinger가 막히므로, 방해 금지 접근이 있으면 벨소리 음량을 끈다. */
    private fun muteRinger() {
        try {
            getSystemService(TelecomManager::class.java).silenceRinger()
            return
        } catch (e: SecurityException) {
            Log.i(TAG, "silenceRinger not allowed, falling back")
        }
        val nm = getSystemService(NotificationManager::class.java)
        if (!nm.isNotificationPolicyAccessGranted) return
        getSystemService(AudioManager::class.java)
            .adjustStreamVolume(AudioManager.STREAM_RING, AudioManager.ADJUST_MUTE, 0)
        mutedRinger = true
    }

    private fun restoreRinger() {
        if (!mutedRinger) return
        mutedRinger = false
        getSystemService(AudioManager::class.java)
            .adjustStreamVolume(AudioManager.STREAM_RING, AudioManager.ADJUST_UNMUTE, 0)
    }

    // MARK: 상태·알림

    private fun setLink(link: Link, macName: String? = BridgeState.macName) {
        main.post {
            BridgeState.update(link, macName)
            if (link != Link.OFF) getSystemService(NotificationManager::class.java).notify(NOTIFICATION_ID, notification())
        }
    }

    private fun createChannel() {
        val channel = NotificationChannel(CHANNEL, "Mac 연결", NotificationManager.IMPORTANCE_LOW)
        channel.description = "MiniIsland가 Mac과 연결을 유지하는 동안 표시됩니다."
        getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
    }

    private fun notification(): Notification {
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE
        )
        return Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_island)
            .setContentTitle("MiniIsland")
            .setContentText(BridgeState.summary)
            .setContentIntent(open)
            .setOngoing(true)
            .build()
    }
}

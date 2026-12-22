package local.miniisland.phone

import android.Manifest
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings

/** 처음 설정에 필요한 권한·시스템 설정을 확인하고 여는 곳. */
object Setup {
    /** 화면에 한 줄로 보일 권한 묶음과 그 이유. */
    data class Permission(val names: List<String>, val title: String, val reason: String)

    val permissions: List<Permission> = listOfNotNull(
        Permission(
            listOf(Manifest.permission.BLUETOOTH_SCAN, Manifest.permission.BLUETOOTH_CONNECT),
            "근처 기기", "Mac을 찾고 연결해요. 위치는 쓰지 않아요.",
        ),
        Permission(
            listOf(Manifest.permission.READ_PHONE_STATE, Manifest.permission.ANSWER_PHONE_CALLS),
            "전화", "전화가 오는지 알아채고, Mac에서 누른 거절을 처리해요.",
        ),
        Permission(listOf(Manifest.permission.READ_CALL_LOG), "통화 기록", "건 사람의 번호를 읽어요."),
        Permission(listOf(Manifest.permission.READ_CONTACTS), "연락처", "번호 대신 이름을 보여 줘요."),
        // Android 12에는 알림 권한이 따로 없다.
        if (Build.VERSION.SDK_INT >= 33)
            Permission(listOf(Manifest.permission.POST_NOTIFICATIONS), "알림", "연결을 유지하는 동안 알림을 하나 띄워요.")
        else null,
    )

    val permissionNames: Array<String> get() = permissions.flatMap { it.names }.toTypedArray()

    fun isGranted(context: Context, permission: Permission) =
        permission.names.all { context.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }

    fun permissionsGranted(context: Context) = permissions.all { isGranted(context, it) }

    fun batteryExempt(context: Context) =
        context.getSystemService(PowerManager::class.java).isIgnoringBatteryOptimizations(context.packageName)

    fun dndGranted(context: Context) =
        context.getSystemService(NotificationManager::class.java).isNotificationPolicyAccessGranted

    fun batteryIntent(context: Context) =
        Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:${context.packageName}"))

    val dndIntent get() = Intent(Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS)

    /** 이 화면이 열려 있는 동안 폰이 Mac에 보인다. */
    val bluetoothIntent get() = Intent(Settings.ACTION_BLUETOOTH_SETTINGS)

    private fun prefs(context: Context) = context.getSharedPreferences("setup", Context.MODE_PRIVATE)

    fun isOnboarded(context: Context) = prefs(context).getBoolean("onboarded", false)

    fun setOnboarded(context: Context, done: Boolean) =
        prefs(context).edit().putBoolean("onboarded", done).apply()
}

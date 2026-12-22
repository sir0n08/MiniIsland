package local.miniisland.phone

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** 폰을 켜거나 앱을 업데이트한 뒤, 켜 두었던 연결을 다시 시작한다. */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (BridgeService.isEnabled(context)) BridgeService.start(context)
    }
}

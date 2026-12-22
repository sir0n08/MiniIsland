package local.miniisland.phone.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.BatteryChargingFull
import androidx.compose.material.icons.rounded.DoNotDisturbOn
import androidx.compose.material.icons.rounded.Info
import androidx.compose.material.icons.rounded.LaptopMac
import androidx.compose.material.icons.rounded.LinkOff
import androidx.compose.material.icons.rounded.PhoneInTalk
import androidx.compose.material.icons.rounded.Shield
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import local.miniisland.phone.BridgeService
import local.miniisland.phone.BridgeState
import local.miniisland.phone.BridgeState.Link
import local.miniisland.phone.Setup

/** 연결 상태 카드와 설정 목록. */
@Composable
fun HomeScreen(tick: Int, requestPermissions: () -> Unit, onRepair: () -> Unit) {
    val context = LocalContext.current
    val granted = remember(tick) { Setup.permissionsGranted(context) }
    val battery = remember(tick) { Setup.batteryExempt(context) }
    val dnd = remember(tick) { Setup.dndGranted(context) }
    var enabled by remember(tick) { mutableStateOf(BridgeService.isEnabled(context)) }
    var showUnpair by remember { mutableStateOf(false) }
    val version = remember {
        context.packageManager.getPackageInfo(context.packageName, 0).versionName ?: ""
    }

    Column(
        Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .statusBarsPadding()
            .navigationBarsPadding()
            .padding(horizontal = 16.dp),
        verticalArrangement = Arrangement.spacedBy(24.dp),
    ) {
        Text(
            "MiniIsland",
            style = MaterialTheme.typography.headlineSmall,
            modifier = Modifier.padding(start = 4.dp, top = 20.dp),
        )

        if (!granted) {
            SettingGroup {
                SettingRow(
                    icon = Icons.Rounded.Info,
                    title = "권한이 꺼져 있어요",
                    subtitle = "권한이 없으면 전화를 Mac에 전할 수 없어요",
                    onClick = requestPermissions,
                    trailing = { StatusText("허용", ok = false) },
                )
            }
        }

        StatusCard(
            enabled = enabled,
            onTurnOn = {
                if (granted) {
                    BridgeService.start(context)
                    enabled = true
                } else requestPermissions()
            },
            onRepair = onRepair,
            onTest = { BridgeService.start(context, BridgeService.ACTION_TEST) },
        )

        SettingGroup("기능") {
            SettingRow(
                icon = Icons.Rounded.PhoneInTalk,
                title = "전화 표시",
                subtitle = "걸려 온 전화를 Mac 노치에 띄워요",
                onClick = null,
                trailing = {
                    Switch(checked = enabled, onCheckedChange = { on ->
                        if (on && !granted) {
                            requestPermissions()
                            return@Switch
                        }
                        if (on) BridgeService.start(context) else BridgeService.stop(context)
                        enabled = on
                    })
                },
            )
            SettingRow(
                icon = Icons.Rounded.DoNotDisturbOn,
                title = "Mac에서 무음",
                subtitle = if (dnd) "Mac에서 벨소리를 끌 수 있어요" else "방해 금지 접근을 허용하면 쓸 수 있어요",
                onClick = { context.startActivity(Setup.dndIntent) },
                trailing = { StatusText(if (dnd) "사용 중" else "꺼짐", ok = true) },
            )
        }

        SettingGroup("안정성") {
            SettingRow(
                icon = Icons.Rounded.BatteryChargingFull,
                title = "배터리 최적화 예외",
                subtitle = "앱이 잠들어 전화를 놓치지 않게 해요",
                onClick = if (battery) null else ({ context.startActivity(Setup.batteryIntent(context)) }),
                trailing = { StatusText(if (battery) "허용됨" else "필요", battery) },
            )
        }

        SettingGroup("연결") {
            SettingRow(
                icon = Icons.Rounded.LaptopMac,
                title = "다른 Mac과 페어링",
                subtitle = "새 Mac을 연결하는 방법",
                onClick = onRepair,
            )
            SettingRow(
                icon = Icons.Rounded.LinkOff,
                title = "연결 해제",
                subtitle = "이 Mac과 페어링을 지우는 방법",
                onClick = { showUnpair = true },
            )
            SettingRow(
                icon = Icons.Rounded.Shield,
                title = "개인정보",
                subtitle = "전화 정보는 블루투스로 Mac에만 가고, 인터넷으로 나가지 않아요",
                trailing = null,
            )
        }

        Text(
            "MiniIsland for Android $version",
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            textAlign = TextAlign.Center,
            modifier = Modifier.fillMaxWidth().padding(bottom = 24.dp),
        )
    }

    if (showUnpair) {
        AlertDialog(
            onDismissRequest = { showUnpair = false },
            icon = { androidx.compose.material3.Icon(Icons.Rounded.Info, null) },
            title = { Text("연결 해제") },
            text = {
                Text("폰: 설정 → 연결 → 블루투스에서 Mac을 눌러 \"연결 해제\"를 고르세요.\nMac: 시스템 설정 → Bluetooth에서 폰의 ⓘ → \"이 기기 지우기\"를 누르세요.")
            },
            confirmButton = {
                TextButton(onClick = {
                    showUnpair = false
                    context.startActivity(Setup.bluetoothIntent)
                }) { Text("블루투스 설정 열기") }
            },
            dismissButton = { TextButton(onClick = { showUnpair = false }) { Text("닫기") } },
        )
    }
}

@Composable
private fun StatusCard(enabled: Boolean, onTurnOn: () -> Unit, onRepair: () -> Unit, onTest: () -> Unit) {
    val context = LocalContext.current
    val link = if (enabled) BridgeState.link else Link.OFF
    val dot = when (link) {
        Link.CONNECTED -> Brand.green
        Link.NEED_PAIRING, Link.BLUETOOTH_OFF -> Brand.red
        else -> Brand.gray
    }

    Surface(shape = RoundedCornerShape(16.dp), color = MaterialTheme.colorScheme.surfaceContainer, modifier = Modifier.fillMaxWidth()) {
        Column(Modifier.padding(20.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                StatusDot(dot)
                Spacer(Modifier.width(8.dp))
                Text(link.title, style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            Spacer(Modifier.height(10.dp))
            Text(
                if (link == Link.CONNECTED) BridgeState.macName ?: "Mac" else "Mac",
                style = MaterialTheme.typography.titleLarge,
            )
            Spacer(Modifier.height(2.dp))
            Text(
                when (link) {
                    Link.CONNECTED -> "전화가 오면 Mac 노치에 표시돼요"
                    Link.OFF -> "전화 표시가 꺼져 있어요"
                    Link.NEED_PAIRING -> "Mac에서 이 폰을 페어링해 주세요"
                    Link.BLUETOOTH_OFF -> "블루투스를 켜면 다시 연결돼요"
                    Link.CONNECTING -> "잠시만 기다려 주세요"
                    Link.SEARCHING -> "Mac의 MiniIsland가 켜져 있고 가까이 있는지 확인하세요"
                },
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            val action: Pair<String, () -> Unit>? = when (link) {
                Link.CONNECTED -> "테스트 알림 보내기" to onTest
                Link.OFF -> "켜기" to onTurnOn
                Link.NEED_PAIRING -> "페어링 방법 보기" to onRepair
                Link.BLUETOOTH_OFF -> "블루투스 설정" to { context.startActivity(Setup.bluetoothIntent) }
                else -> null
            }
            if (action != null) {
                Spacer(Modifier.height(16.dp))
                OutlinedButton(onClick = action.second) { Text(action.first) }
            }
        }
    }
}

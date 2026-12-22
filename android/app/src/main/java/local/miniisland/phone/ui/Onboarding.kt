package local.miniisland.phone.ui

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.BatteryChargingFull
import androidx.compose.material.icons.rounded.Bluetooth
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.Contacts
import androidx.compose.material.icons.rounded.History
import androidx.compose.material.icons.rounded.Lock
import androidx.compose.material.icons.rounded.Notifications
import androidx.compose.material.icons.rounded.Phone
import androidx.compose.material.icons.rounded.WifiOff
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import local.miniisland.phone.BridgeService
import local.miniisland.phone.BridgeState
import local.miniisland.phone.Setup

enum class Step { WELCOME, PERMISSIONS, BATTERY, PAIR }

/**
 * 처음 설정: 소개 → 권한 → 배터리 → Mac과 페어링.
 * 페어링만 다시 할 때는 startAt = PAIR로 연다.
 */
@Composable
fun OnboardingScreen(
    tick: Int,
    requestPermissions: () -> Unit,
    onDone: () -> Unit,
    startAt: Step = Step.WELCOME,
    onClose: (() -> Unit)? = null,
) {
    val context = LocalContext.current
    var step by rememberSaveable { mutableStateOf(startAt) }
    val granted = remember(tick) { Setup.permissionsGranted(context) }
    val battery = remember(tick) { Setup.batteryExempt(context) }

    fun next() {
        step = when (step) {
            Step.WELCOME -> if (granted) Step.BATTERY else Step.PERMISSIONS
            Step.PERMISSIONS -> Step.BATTERY
            Step.BATTERY, Step.PAIR -> Step.PAIR
        }
    }

    BackHandler(enabled = step != startAt || onClose != null) {
        if (step == startAt) onClose?.invoke() else step = Step.entries[step.ordinal - 1]
    }

    // 페어링 단계에 오면 연결 서비스를 켜 둔다. 페어링이 끝나면 스캔이 찾아 붙는다.
    LaunchedEffect(step, granted) {
        if (step == Step.PAIR && granted) BridgeService.start(context)
    }

    Column(Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding()) {
        val progress by animateFloatAsState((step.ordinal + 1) / Step.entries.size.toFloat(), label = "progress")
        Row(Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
            if (startAt == Step.WELCOME) {
                LinearProgressIndicator(
                    progress = { progress },
                    modifier = Modifier.weight(1f).height(3.dp),
                    trackColor = MaterialTheme.colorScheme.surfaceContainerHighest,
                    strokeCap = androidx.compose.ui.graphics.StrokeCap.Round,
                    drawStopIndicator = {},
                )
            } else {
                Spacer(Modifier.weight(1f))
            }
            if (onClose != null) {
                TextButton(onClick = onClose) { Text("닫기") }
            }
        }

        AnimatedContent(
            targetState = step,
            transitionSpec = {
                val forward = targetState.ordinal > initialState.ordinal
                (slideInHorizontally { if (forward) it / 4 else -it / 4 } + fadeIn()) togetherWith
                    (slideOutHorizontally { if (forward) -it / 4 else it / 4 } + fadeOut())
            },
            modifier = Modifier.weight(1f),
            label = "step",
        ) { current ->
            Column(
                Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 24.dp),
            ) {
                when (current) {
                    Step.WELCOME -> Welcome()
                    Step.PERMISSIONS -> Permissions(tick)
                    Step.BATTERY -> Battery(battery)
                    Step.PAIR -> Pair()
                }
            }
        }

        // 아래 고정 버튼
        Column(Modifier.fillMaxWidth().padding(24.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            when (step) {
                Step.WELCOME -> PrimaryButton("시작하기") { next() }
                Step.PERMISSIONS ->
                    if (granted) PrimaryButton("계속") { next() }
                    else PrimaryButton("권한 허용") { requestPermissions() }
                Step.BATTERY -> {
                    if (battery) PrimaryButton("계속") { next() }
                    else {
                        PrimaryButton("허용하기") { context.startActivity(Setup.batteryIntent(context)) }
                        TextButton(onClick = { next() }) { Text("나중에 할게요") }
                    }
                }
                Step.PAIR -> {
                    if (BridgeState.link == BridgeState.Link.CONNECTED) {
                        PrimaryButton("완료") { onDone() }
                    } else {
                        PrimaryButton("블루투스 설정 열기") { context.startActivity(Setup.bluetoothIntent) }
                        TextButton(onClick = onDone) { Text(if (onClose != null) "닫기" else "나중에 할게요") }
                    }
                }
            }
        }
    }
}

@Composable
private fun PrimaryButton(text: String, onClick: () -> Unit) {
    Button(onClick = onClick, modifier = Modifier.fillMaxWidth().height(52.dp), shape = RoundedCornerShape(14.dp)) {
        Text(text, style = MaterialTheme.typography.titleMedium)
    }
}

@Composable
private fun StepHeader(title: String, body: String) {
    Spacer(Modifier.height(24.dp))
    Text(title, style = MaterialTheme.typography.headlineSmall)
    Spacer(Modifier.height(8.dp))
    Text(body, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
    Spacer(Modifier.height(24.dp))
}

@Composable
private fun Welcome() {
    Spacer(Modifier.height(48.dp))
    Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
        IslandGlyph(label = "엄마")
    }
    Spacer(Modifier.height(48.dp))
    Text("전화가 오면 Mac 노치에", style = MaterialTheme.typography.headlineSmall)
    Spacer(Modifier.height(8.dp))
    Text(
        "폰을 꺼내지 않아도 누가 전화했는지 보고, Mac에서 바로 무음이나 거절을 할 수 있어요.",
        style = MaterialTheme.typography.bodyMedium,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
    )
    Spacer(Modifier.height(28.dp))
    Feature(Icons.Rounded.Bluetooth, "블루투스로 직접 연결", "같은 Wi-Fi나 서버가 필요 없어요.")
    Feature(Icons.Rounded.Lock, "암호화된 연결", "페어링한 Mac하고만 주고받아요.")
    Feature(Icons.Rounded.WifiOff, "인터넷을 거치지 않음", "전화 정보가 폰과 Mac 밖으로 나가지 않아요.")
}

@Composable
private fun Feature(icon: ImageVector, title: String, body: String) {
    Row(Modifier.fillMaxWidth().padding(vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(22.dp))
        Spacer(Modifier.width(16.dp))
        Column {
            Text(title, style = MaterialTheme.typography.bodyLarge)
            Text(body, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

@Composable
private fun Permissions(tick: Int) {
    val context = LocalContext.current
    StepHeader("권한이 필요해요", "전화가 왔는지 알고 Mac에 전하려면 아래 권한이 있어야 해요. 다른 용도로는 쓰지 않아요.")
    val icons = listOf(Icons.Rounded.Bluetooth, Icons.Rounded.Phone, Icons.Rounded.History, Icons.Rounded.Contacts, Icons.Rounded.Notifications)
    SettingGroup {
        Setup.permissions.forEachIndexed { i, permission ->
            val ok = remember(tick) { Setup.isGranted(context, permission) }
            SettingRow(
                icon = icons.getOrElse(i) { Icons.Rounded.Lock },
                title = permission.title,
                subtitle = permission.reason,
                trailing = {
                    if (ok) Icon(Icons.Rounded.CheckCircle, "허용됨", tint = Brand.green, modifier = Modifier.size(20.dp))
                },
            )
        }
    }
}

@Composable
private fun Battery(exempt: Boolean) {
    StepHeader(
        "백그라운드에서도 연결 유지",
        "배터리 최적화가 켜져 있으면 폰이 앱을 잠재워 전화를 놓칠 수 있어요. 예외로 두어도 배터리는 하루 1~2% 정도만 써요.",
    )
    SettingGroup {
        SettingRow(
            icon = Icons.Rounded.BatteryChargingFull,
            title = "배터리 최적화 예외",
            subtitle = if (exempt) "허용됨" else "아직 허용하지 않았어요",
            trailing = { StatusText(if (exempt) "허용됨" else "필요", exempt) },
        )
    }
}

@Composable
private fun Pair() {
    val connected = BridgeState.link == BridgeState.Link.CONNECTED
    StepHeader(
        if (connected) "연결됐어요" else "Mac과 페어링",
        if (connected) "이제 전화가 오면 Mac 노치에 표시돼요. 앱을 닫아도 계속 연결돼 있어요."
        else "처음 한 번만 하면 돼요. 페어링은 Mac에서 시작해야 해요.",
    )
    if (connected) {
        Box(Modifier.fillMaxWidth().padding(vertical = 24.dp), contentAlignment = Alignment.Center) {
            Icon(Icons.Rounded.CheckCircle, contentDescription = null, tint = Brand.green, modifier = Modifier.size(56.dp))
        }
        Text(
            BridgeState.macName ?: "Mac",
            style = MaterialTheme.typography.titleLarge,
            textAlign = TextAlign.Center,
            modifier = Modifier.fillMaxWidth(),
        )
        return
    }
    Surface(shape = RoundedCornerShape(16.dp), color = MaterialTheme.colorScheme.surfaceContainer) {
        Column(Modifier.padding(vertical = 8.dp)) {
            Instruction(1, "Mac에서 MiniIsland를 열고", "설정 → 전화 → \"Android 폰 전화 표시\"를 켜요.")
            Instruction(2, "아래 버튼으로 폰의 블루투스 설정을 열어 두세요", "이 화면이 열려 있어야 Mac에서 폰이 보여요.")
            Instruction(3, "Mac의 시스템 설정 → Bluetooth", "이 폰 옆의 \"연결\"을 눌러요.")
            Instruction(4, "양쪽에 뜬 숫자가 같으면 둘 다 수락", "폰에서 Mac을 눌러 페어링하면 macOS가 거절해요.")
        }
    }
    Spacer(Modifier.height(20.dp))
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.Center,
    ) {
        CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
        Spacer(Modifier.width(12.dp))
        Text(
            when (BridgeState.link) {
                BridgeState.Link.CONNECTING -> "Mac에 연결하는 중…"
                BridgeState.Link.BLUETOOTH_OFF -> "블루투스를 켜 주세요"
                else -> "페어링한 Mac을 기다리는 중…"
            },
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}

@Composable
private fun Instruction(number: Int, title: String, body: String) {
    Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp)) {
        Box(
            Modifier.size(22.dp).clip(CircleShape).background(MaterialTheme.colorScheme.surfaceContainerHighest),
            contentAlignment = Alignment.Center,
        ) {
            Text("$number", style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Medium)
        }
        Spacer(Modifier.width(14.dp))
        Column {
            Text(title, style = MaterialTheme.typography.bodyLarge)
            Text(body, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

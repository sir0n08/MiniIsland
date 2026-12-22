package local.miniisland.phone

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import local.miniisland.phone.ui.HomeScreen
import local.miniisland.phone.ui.MiniIslandTheme
import local.miniisland.phone.ui.OnboardingScreen
import local.miniisland.phone.ui.Step

/** 처음엔 설정 안내(온보딩), 그 뒤로는 연결 상태 화면. */
class MainActivity : ComponentActivity() {

    /** 권한·시스템 설정은 앱 밖에서 바뀌므로, 돌아올 때마다 올려 화면이 다시 읽게 한다. */
    private var tick by mutableIntStateOf(0)

    private val permissionLauncher =
        registerForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { tick++ }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val requestPermissions = { permissionLauncher.launch(Setup.permissionNames) }
        setContent {
            MiniIslandTheme {
                Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
                    var onboarded by rememberSaveable { mutableStateOf(Setup.isOnboarded(this)) }
                    var repairing by rememberSaveable { mutableStateOf(false) }
                    when {
                        !onboarded -> OnboardingScreen(
                            tick = tick,
                            requestPermissions = requestPermissions,
                            onDone = {
                                Setup.setOnboarded(this, true)
                                onboarded = true
                            },
                        )
                        repairing -> OnboardingScreen(
                            tick = tick,
                            requestPermissions = requestPermissions,
                            onDone = { repairing = false },
                            startAt = Step.PAIR,
                            onClose = { repairing = false },
                        )
                        else -> HomeScreen(
                            tick = tick,
                            requestPermissions = requestPermissions,
                            onRepair = { repairing = true },
                        )
                    }
                }
            }
        }
    }

    override fun onResume() {
        super.onResume()
        tick++
        // 권한이 다 있고 켜 둔 상태면 서비스를 띄워 둔다(앱을 업데이트한 뒤 등).
        if (Setup.permissionsGranted(this) && BridgeService.isEnabled(this)) BridgeService.start(this)
    }
}

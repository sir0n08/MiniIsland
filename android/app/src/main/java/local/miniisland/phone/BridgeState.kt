package local.miniisland.phone

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

/** BridgeService가 쓰고 화면이 읽는 연결 상태. 메인 스레드에서만 바꾼다. */
object BridgeState {
    enum class Link(val title: String) {
        OFF("꺼짐"),
        BLUETOOTH_OFF("블루투스 꺼짐"),
        NEED_PAIRING("Mac과 페어링이 필요해요"),
        SEARCHING("Mac 찾는 중"),
        CONNECTING("Mac에 연결 중"),
        CONNECTED("연결됨"),
    }

    var link by mutableStateOf(Link.OFF)
        private set

    /** 연결된(또는 마지막으로 연결된) Mac 이름. */
    var macName by mutableStateOf<String?>(null)
        private set

    fun update(link: Link, macName: String? = this.macName) {
        this.link = link
        this.macName = macName
    }

    /** 상주 알림에 보일 한 줄. */
    val summary: String
        get() = if (link == Link.CONNECTED) "${macName ?: "Mac"}에 연결됨" else link.title
}

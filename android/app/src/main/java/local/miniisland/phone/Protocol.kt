package local.miniisland.phone

import org.json.JSONObject
import java.util.UUID

/**
 * Mac의 MiniIsland(Sources/MiniIsland/Services/PhoneBridge.swift)와 맞춘 BLE 약속.
 * UUID나 메시지 형식을 바꾸면 양쪽을 같이 고친다.
 */
object Protocol {
    val SERVICE: UUID = UUID.fromString("8F46D0AF-B342-401F-9856-CC0527AAF9EB")

    /** 폰 → Mac write. 암호화된 링크에서만 받는다. */
    val EVENT: UUID = UUID.fromString("DDD8A74C-EC2E-4FBC-8162-29E2B1B5E913")

    /** Mac → 폰 notify. "reject" 또는 "mute". */
    val COMMAND: UUID = UUID.fromString("64ED49FF-7332-4C17-88B1-ECEC7BFFB812")

    /** notify를 켜는 표준 descriptor. */
    val CCCD: UUID = UUID.fromString("00002902-0000-1000-8000-00805f9b34fb")

    enum class State(val wire: String) { RINGING("ringing"), OFFHOOK("offhook"), IDLE("idle") }

    /** outgoing: 내가 건 전화. Mac은 "발신"으로 보인다. */
    fun event(state: State, number: String?, name: String?, outgoing: Boolean = false): ByteArray =
        JSONObject().apply {
            put("state", state.wire)
            if (outgoing) put("outgoing", true)
            if (!number.isNullOrEmpty()) put("number", number)
            if (!name.isNullOrEmpty()) put("name", name)
        }.toString().toByteArray(Charsets.UTF_8)
}

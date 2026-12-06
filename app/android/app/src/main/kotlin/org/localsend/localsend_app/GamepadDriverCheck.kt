package org.localsend.localsend_app

import java.io.IOException
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.net.SocketTimeoutException
import java.security.SecureRandom

object GamepadDriverCheck {
    fun query(peer: InetAddress): String {
        val request = ByteArray(21).also { SecureRandom().nextBytes(it) }
        "YGD1".toByteArray(Charsets.US_ASCII).copyInto(request)
        request[4] = 0
        try {
            DatagramSocket().use { socket ->
                socket.connect(peer, 39277)
                socket.soTimeout = 2500
                repeat(2) {
                    socket.send(DatagramPacket(request, request.size))
                    val data = ByteArray(22)
                    val reply = DatagramPacket(data, data.size)
                    try {
                        socket.receive(reply)
                    } catch (_: SocketTimeoutException) { return@repeat }
                    if (reply.length != request.size || request.indices.any { i -> i != 4 && data[i] != request[i] }) return@repeat
                    return when (data[4].toInt()) {
                        1 -> "电脑的 USB/IP 虚拟总线驱动运行正常"
                        2 -> "电脑未安装 USB/IP 虚拟总线驱动"
                        3 -> "电脑已注册驱动，但虚拟总线尚未就绪"
                        4 -> "电脑的虚拟总线设备异常，请在电脑端查看错误码"
                        else -> "电脑暂时无法读取驱动状态"
                    }
                }
            }
        } catch (_: IOException) { }
        catch (_: SecurityException) { return "无法访问局域网，请检查言易的网络权限" }
        return "电脑未回复。请确认电脑已打开新版「手柄模式2」，也可在电脑端直接检测。"
    }
}

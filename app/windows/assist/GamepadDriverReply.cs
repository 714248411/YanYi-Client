using System;
using System.Diagnostics;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Threading;

// The phone asks its current GKME Wi-Fi peer. Reply only during gamepad mode,
// to a local subnet, with a status byte and the caller's random challenge.
internal sealed class GamepadDriverReply : IDisposable {
    const int Port = 39277;
    readonly UdpClient socket;

    public GamepadDriverReply() {
        try {
            socket = new UdpClient(AddressFamily.InterNetwork);
            socket.ExclusiveAddressUse = true;
            socket.Client.Bind(new IPEndPoint(IPAddress.Any, Port));
            new Thread(Receive) { IsBackground=true }.Start();
        } catch (SocketException) { Dispose(); }
    }

    static bool OnLocalLink(IPAddress peer) {
        if (IPAddress.IsLoopback(peer)) return true;
        byte[] address = peer.GetAddressBytes();
        if (address.Length != 4 || address[0] >= 224 || address[0] == 0) return false;
        foreach (var adapter in NetworkInterface.GetAllNetworkInterfaces()) {
            if (adapter.OperationalStatus != OperationalStatus.Up) continue;
            foreach (var ip in adapter.GetIPProperties().UnicastAddresses) {
                if (ip.Address.AddressFamily != AddressFamily.InterNetwork || ip.IPv4Mask == null) continue;
                byte[] local = ip.Address.GetAddressBytes(), mask = ip.IPv4Mask.GetAddressBytes();
                if (mask[0] == 0) continue;
                bool matches = true;
                for (int i=0; i<4; i++) if (((address[i]^local[i]) & mask[i]) != 0) matches=false;
                if (matches) return true;
            }
        }
        return false;
    }

    void Receive() {
        var peer = new IPEndPoint(IPAddress.Any, 0);
        var age = new Stopwatch();
        GamepadConnections.Health status = GamepadConnections.Health.Unknown;
        try {
            while (true) {
                byte[] query;
                try { query = socket.Receive(ref peer); }
                catch (SocketException error) {
                    if (error.SocketErrorCode == SocketError.ConnectionReset) continue;
                    throw;
                }
                if (query.Length != 21 || query[0]!='Y' || query[1]!='G' || query[2]!='D' || query[3]!='1' || query[4]!=0 || !OnLocalLink(peer.Address)) continue;
                if (!age.IsRunning || age.ElapsedMilliseconds >= 5000) {
                    string detail;
                    status = GamepadConnections.Inspect(out detail);
                    age.Restart();
                }
                query[4]=(byte)status;
                socket.Send(query,query.Length,peer);
            }
        } catch (ObjectDisposedException) { }
          catch (SocketException) { }
          catch (NetworkInformationException) { }
    }

    public void Dispose() { if (socket != null) socket.Close(); }
}

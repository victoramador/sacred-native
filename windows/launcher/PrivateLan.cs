using System;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;

namespace SacredWindows
{
    public static class PrivateLan
    {
        private const int DiscoveryPort = 2005;
        private const int IntervalMilliseconds = 1500;
        private const int AnnouncementSize = 0xae;
        private const int NameOffset = 14;
        private const int NameCapacity = (AnnouncementSize - NameOffset) / 2 - 1;
        private const ushort LanVersion = 56504;
        private const int Campaign = 0x18;
        private static readonly int[] DifficultyFlags = { 0, 0x100, 0x200, 0x400, 0x800 };
        private static readonly Encoding NameEncoding = new UnicodeEncoding(false, false, true);
        private static readonly Regex ServerPattern = new Regex(
            @"\A[A-Za-z0-9][A-Za-z0-9.-]{0,252}\z", RegexOptions.CultureInvariant);

        public static IPAddress VpnAddress()
        {
            try
            {
                foreach (var adapter in NetworkInterface.GetAllNetworkInterfaces())
                {
                    if (adapter.OperationalStatus != OperationalStatus.Up ||
                        !(adapter.Name.StartsWith("Tailscale", StringComparison.OrdinalIgnoreCase) ||
                          adapter.Description.StartsWith("Tailscale", StringComparison.OrdinalIgnoreCase))) continue;
                    foreach (var entry in adapter.GetIPProperties().UnicastAddresses)
                    {
                        var address = entry.Address;
                        if (address.AddressFamily != AddressFamily.InterNetwork) continue;
                        var octets = address.GetAddressBytes();
                        if (octets[0] == 100 && octets[1] >= 64 && octets[1] <= 127) return address;
                    }
                }
            }
            catch (NetworkInformationException) { }
            return null;
        }

        public static IPAddress Resolve(string server)
        {
            if (server == null) throw new ArgumentNullException("server");
            server = server.Trim();
            if (!ServerPattern.IsMatch(server))
                throw new ArgumentException("Enter an IPv4 address or host name.", "server");

            IPAddress literal;
            if (IPAddress.TryParse(server, out literal))
            {
                if (!IsUnicastV4(literal) || !string.Equals(literal.ToString(), server, StringComparison.Ordinal))
                    throw new ArgumentException("Enter a unicast IPv4 address in dotted decimal.", "server");
                return literal;
            }

            IPAddress[] candidates;
            try { candidates = Dns.GetHostAddresses(server); }
            catch (SocketException error) { throw new IOException("Could not resolve the private game host.", error); }
            foreach (var address in candidates)
            {
                if (IsUnicastV4(address)) return address;
            }
            throw new IOException("The private game host has no unicast IPv4 address.");
        }

        // The returned task completes when the game exits, or faults if a local send fails.
        // The caller can release its Process after this method returns.
        public static Task Start(Process game, IPAddress address, int port, int difficulty, string name,
            int localPort = DiscoveryPort)
        {
            if (game == null) throw new ArgumentNullException("game");
            if (address == null) throw new ArgumentNullException("address");
            if (!IsUnicastV4(address)) throw new ArgumentException("A unicast IPv4 address is required.", "address");
            if (port < 1 || port > ushort.MaxValue) throw new ArgumentOutOfRangeException("port");
            if (difficulty < 0 || difficulty >= DifficultyFlags.Length) throw new ArgumentOutOfRangeException("difficulty");
            if (localPort < 1 || localPort > ushort.MaxValue) throw new ArgumentOutOfRangeException("localPort");
            if (name == null) throw new ArgumentNullException("name");
            if (string.IsNullOrWhiteSpace(name) || name.Length > NameCapacity || name.IndexOf('\0') >= 0)
                throw new ArgumentException("The private game name must fit in the LAN announcement.", "name");

            var packet = BuildPacket(address, port, difficulty, name);
            var startTime = game.StartTime;
            var tracked = Process.GetProcessById(game.Id);
            var target = new IPEndPoint(IPAddress.Loopback, localPort);
            Socket sender = null;
            try
            {
                // Keep a handle to this exact instance so a reused process ID cannot continue announcements.
                if (tracked.Handle == IntPtr.Zero || tracked.HasExited || tracked.StartTime != startTime)
                    throw new InvalidOperationException("The game process has exited.");
                sender = new Socket(AddressFamily.InterNetwork, SocketType.Dgram, ProtocolType.Udp);
                sender.Bind(new IPEndPoint(IPAddress.Loopback, 0));
                return Task.Factory.StartNew(() => Announce(tracked, sender, target, packet),
                    CancellationToken.None, TaskCreationOptions.LongRunning, TaskScheduler.Default);
            }
            catch
            {
                if (sender != null) sender.Dispose();
                tracked.Dispose();
                throw;
            }
        }

        private static bool IsUnicastV4(IPAddress address)
        {
            if (address.AddressFamily != AddressFamily.InterNetwork) return false;
            byte first = address.GetAddressBytes()[0];
            return first != 0 && first < 224;
        }

        private static void Announce(Process game, Socket sender, IPEndPoint target, byte[] packet)
        {
            using (game)
            using (sender)
            {
                if (game.HasExited) return;
                do
                {
                    // This updates the local LAN menu. Sacred subsequently connects to the advertised host.
                    sender.SendTo(packet, target);
                } while (!game.WaitForExit(IntervalMilliseconds));
            }
        }

        private static byte[] BuildPacket(IPAddress address, int port, int difficulty, string name)
        {
            byte[] announcement;
            using (var payload = new MemoryStream(AnnouncementSize))
            using (var writer = new BinaryWriter(payload))
            {
                writer.Write(LanVersion);
                writer.Write((ushort)port);
                // The LAN message contains IPv4 as a host-order integer, serialized little-endian.
                byte[] octets = address.GetAddressBytes();
                for (int index = octets.Length - 1; index >= 0; index--) writer.Write(octets[index]);
                writer.Write(Campaign | DifficultyFlags[difficulty]);
                writer.Write((byte)0);
                writer.Write((byte)4);
                writer.Write(NameEncoding.GetBytes(name));
                writer.Flush();
                payload.SetLength(AnnouncementSize);
                announcement = payload.ToArray();
            }

            using (var wire = new MemoryStream())
            using (var writer = new BinaryWriter(wire))
            {
                writer.Write(AnnouncementSize);
                // Framework DeflateStream produces raw DEFLATE. Add the RFC 1950 header and checksum.
                writer.Write((byte)0x78);
                writer.Write((byte)0x9c);
                writer.Flush();
                using (var deflate = new DeflateStream(wire, CompressionLevel.Optimal, true))
                    deflate.Write(announcement, 0, announcement.Length);

                uint checksum = Adler32(announcement);
                for (int shift = 24; shift >= 0; shift -= 8) writer.Write((byte)(checksum >> shift));
                writer.Flush();
                return wire.ToArray();
            }
        }

        private static uint Adler32(byte[] data)
        {
            const uint modulus = 65521;
            uint first = 1, second = 0;
            foreach (byte value in data)
            {
                first = (first + value) % modulus;
                second = (second + first) % modulus;
            }
            return (second << 16) | first;
        }
    }
}

using System;
using System.Globalization;
using System.Net;
using System.Net.Sockets;
using System.Security.Cryptography;

namespace SacredVoice
{
    internal sealed class GamePosition
    {
        internal int Slot, X, Y, Layer, Sector;

        internal byte[] Payload()
        {
            byte[] result = new byte[20];
            VoiceProtocol.Put32(result, 0, unchecked((uint)Slot));
            VoiceProtocol.Put32(result, 4, unchecked((uint)X));
            VoiceProtocol.Put32(result, 8, unchecked((uint)Y));
            VoiceProtocol.Put32(result, 12, unchecked((uint)Layer));
            VoiceProtocol.Put32(result, 16, unchecked((uint)Sector));
            return result;
        }
    }

    internal static class VoiceProtocol
    {
        internal const int Port = 24606;
        internal const int DefaultGamePort = 2006;
        internal const int HeaderSize = 20;
        internal const int TagSize = 16;
        internal const int Samples = 160;
        internal const int RelayPrefix = 13;
        internal const byte Position = 1, Audio = 2, Bye = 3, Relay = 4, Ready = 5;

        internal static bool TryAddress(string text, out IPAddress address, out int gamePort)
        {
            address = null;
            gamePort = 0;
            string[] endpoint = (text ?? "").Trim().Split(':');
            int port = DefaultGamePort;
            if (endpoint.Length > 2 || (endpoint.Length == 2 &&
                (endpoint[1].Length > 5 || !int.TryParse(endpoint[1], NumberStyles.None, CultureInfo.InvariantCulture, out port) ||
                 port < 1 || port > ushort.MaxValue))) return false;
            string[] parts = endpoint[0].Split('.');
            if (parts.Length != 4) return false;
            byte[] bytes = new byte[4];
            for (int i = 0; i < bytes.Length; i++)
            {
                if (!byte.TryParse(parts[i], NumberStyles.None, CultureInfo.InvariantCulture, out bytes[i])) return false;
            }
            if (bytes[0] != 100 || bytes[1] < 64 || bytes[1] > 127) return false;
            address = new IPAddress(bytes);
            gamePort = port;
            return true;
        }

        private static int HexDigit(char value)
        {
            if (value >= '0' && value <= '9') return value - '0';
            if (value >= 'a' && value <= 'f') return value - 'a' + 10;
            if (value >= 'A' && value <= 'F') return value - 'A' + 10;
            return -1;
        }

        internal static byte[] KeyFromHex(string text)
        {
            text = text.Trim();
            if (text.Length != 32) return null;
            byte[] result = new byte[16];
            for (int i = 0; i < result.Length; i++)
            {
                int high = HexDigit(text[2 * i]);
                int low = HexDigit(text[2 * i + 1]);
                if (high < 0 || low < 0) return null;
                result[i] = (byte)((high << 4) | low);
            }
            return result;
        }

        internal static uint Read32(byte[] bytes, int offset)
        {
            return ((uint)bytes[offset] << 24) | ((uint)bytes[offset + 1] << 16)
                   | ((uint)bytes[offset + 2] << 8) | bytes[offset + 3];
        }

        internal static void Put32(byte[] bytes, int offset, uint value)
        {
            for (int i = 0; i < 4; i++) bytes[offset + i] = (byte)(value >> (24 - 8 * i));
        }

        internal static ulong Read64(byte[] bytes, int offset)
        {
            return ((ulong)Read32(bytes, offset) << 32) | Read32(bytes, offset + 4);
        }

        internal static void Put64(byte[] bytes, int offset, ulong number)
        {
            Put32(bytes, offset, (uint)(number >> 32));
            Put32(bytes, offset + 4, (uint)number);
        }

        internal static ulong NewNonce()
        {
            using (RandomNumberGenerator random = RandomNumberGenerator.Create())
            {
                byte[] bytes = new byte[8];
                ulong result;
                do
                {
                    random.GetBytes(bytes);
                    result = Read64(bytes, 0);
                } while (result == 0);
                return result;
            }
        }

        internal static byte[] Encode(HMACSHA256 hmac, byte kind, ulong nonce, uint sequence, byte[] payload)
        {
            int taggedSize = HeaderSize + payload.Length;
            byte[] result = new byte[taggedSize + TagSize];
            result[0] = (byte)'S';
            result[1] = (byte)'G';
            result[2] = (byte)'V';
            result[3] = (byte)'1';
            result[4] = kind;
            Put64(result, 8, nonce);
            Put32(result, 16, sequence);
            Buffer.BlockCopy(payload, 0, result, HeaderSize, payload.Length);
            Buffer.BlockCopy(hmac.ComputeHash(result, 0, taggedSize), 0, result, taggedSize, TagSize);
            return result;
        }

        internal static bool ValidHostPacket(HMACSHA256 hmac, byte[] bytes)
        {
            if (bytes.Length < HeaderSize + TagSize || bytes[0] != 'S' || bytes[1] != 'G' ||
                bytes[2] != 'V' || bytes[3] != '1' || (bytes[5] | bytes[6] | bytes[7]) != 0 ||
                Read64(bytes, 8) == 0 || Read32(bytes, 16) == 0) return false;
            int payloadLength;
            switch (bytes[4])
            {
                case Ready: payloadLength = 8; break;
                case Relay: payloadLength = RelayPrefix + Samples; break;
                default: return false;
            }
            int taggedSize = HeaderSize + payloadLength;
            if (bytes.Length != taggedSize + TagSize) return false;
            byte[] hash = hmac.ComputeHash(bytes, 0, taggedSize);
            int difference = 0;
            for (int i = 0; i < TagSize; i++) difference |= bytes[taggedSize + i] ^ hash[i];
            return difference == 0;
        }
    }

    internal sealed class ReplayWindow
    {
        private uint high;
        private ulong seen;

        internal bool Accept(uint sequence)
        {
            if (seen == 0 || sequence > high)
            {
                uint delta = sequence - high;
                seen = seen == 0 || delta >= 64 ? 1UL : (seen << (int)delta) | 1UL;
                high = sequence;
                return true;
            }
            uint offset = high - sequence;
            if (offset >= 64 || (seen & (1UL << (int)offset)) != 0) return false;
            seen |= 1UL << (int)offset;
            return true;
        }
    }

    internal sealed class VoiceRoom : IDisposable
    {
        private static readonly byte[] Empty = new byte[0];
        private readonly UdpClient socket;
        private readonly IPEndPoint host;
        private readonly HMACSHA256 hmac;
        private ulong nonce;
        private uint sequence;
        private ulong hostNonce;
        private ReplayWindow hostReplay;
        private long readyAt;
        private uint readySequence;
        private bool joined;

        internal VoiceRoom(IPAddress address, byte[] key)
        {
            host = new IPEndPoint(address, VoiceProtocol.Port);
            hmac = new HMACSHA256(key);
            try
            {
                socket = new UdpClient(AddressFamily.InterNetwork);
                socket.Connect(host);
                socket.Client.Blocking = false;
            }
            catch
            {
                if (socket != null) socket.Close();
                hmac.Dispose();
                throw;
            }
        }

        internal bool IsReady(long now)
        {
            return joined && hostNonce != 0 && now - readyAt <= 1500;
        }

        internal void SendPosition(GamePosition position)
        {
            if (!joined || sequence == uint.MaxValue)
            {
                Leave();
                nonce = VoiceProtocol.NewNonce();
                sequence = 0;
                joined = true;
            }
            Send(VoiceProtocol.Position, position.Payload());
        }

        internal void SendAudio(byte[] samples, long now)
        {
            if (IsReady(now)) Send(VoiceProtocol.Audio, samples);
        }

        private void Send(byte kind, byte[] payload)
        {
            if (sequence == uint.MaxValue) return;
            byte[] datagram = VoiceProtocol.Encode(hmac, kind, nonce, ++sequence, payload);
            try { socket.Send(datagram, datagram.Length); }
            catch (SocketException) { }
        }

        internal void Receive(long now, Action<ulong, uint, byte, byte[], int, long> play)
        {
            try
            {
                // Bound work per tick and discard everything while the client is out of the game.
                for (int count = 0; count < 48 && socket.Client.Poll(0, SelectMode.SelectRead); count++)
                {
                    IPEndPoint sender = null;
                    byte[] data = socket.Receive(ref sender);
                    if (!joined || !host.Equals(sender) || !VoiceProtocol.ValidHostPacket(hmac, data)) continue;
                    ulong senderNonce = VoiceProtocol.Read64(data, 8);
                    uint senderSequence = VoiceProtocol.Read32(data, 16);
                    if (data[4] == VoiceProtocol.Ready)
                    {
                        if (VoiceProtocol.Read64(data, VoiceProtocol.HeaderSize) != nonce) continue;
                        if (senderNonce != hostNonce)
                        {
                            if (IsReady(now)) continue;
                            hostNonce = senderNonce;
                            hostReplay = new ReplayWindow();
                            readySequence = senderSequence;
                            readyAt = now;
                            hostReplay.Accept(senderSequence);
                        }
                        else if (senderSequence > readySequence && hostReplay.Accept(senderSequence))
                        {
                            readySequence = senderSequence;
                            readyAt = now;
                        }
                        continue;
                    }
                    if (!IsReady(now) || hostNonce != senderNonce || !hostReplay.Accept(senderSequence)) continue;
                    int relay = VoiceProtocol.HeaderSize;
                    ulong talker = VoiceProtocol.Read64(data, relay);
                    if (talker == 0 || talker == nonce) continue;
                    play(talker, VoiceProtocol.Read32(data, relay + 8), data[relay + 12], data,
                         relay + VoiceProtocol.RelayPrefix, now);
                }
            }
            catch (SocketException) { }
        }

        internal void Leave()
        {
            if (joined) Send(VoiceProtocol.Bye, Empty);
            joined = false;
            hostNonce = 0;
            hostReplay = null;
        }

        public void Dispose()
        {
            Leave();
            socket.Close();
            hmac.Dispose();
        }
    }
}

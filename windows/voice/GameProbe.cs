using System;
using System.IO;
using System.Net;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;

namespace SacredVoice
{
    internal sealed class GameProbe : IDisposable
    {
        private const string SacredHash = "DB9B86A44C8C1CC8C5ED9E3F427121AB8B4ED62760861E58995F10AF9D971E74";
        private const uint NetworkCell = 0x0182ebe8;
        private const uint NetworkFlag = 0x0182ebec;
        private const uint ObjectManager = 0x00ad5c40;
        private const uint RenderFlags = 0x00ad6ef4;
        private const uint UiManager = 0x017eebbc;
        private const uint VmReadAndQuery = 0x0010 | 0x1000;
        private const uint InsufficientBuffer = 122;
        private const int TcpRowSize = 24;
        private readonly byte[] remoteAddress;
        private readonly int remotePort;
        private readonly byte[] word = new byte[4];
        private readonly byte[] avatar = new byte[28];
        private IntPtr process;
        private uint pid;
        private uint refusedPid;
        private long nextLookup;

        internal GameProbe(IPAddress remoteAddress, int remotePort)
        {
            this.remoteAddress = remoteAddress.GetAddressBytes();
            this.remotePort = remotePort;
        }

        internal uint ProcessId { get { return pid; } }
        internal bool VersionRejected { get { return refusedPid != 0; } }

        internal bool IsForeground()
        {
            uint owner;
            GetWindowThreadProcessId(GetForegroundWindow(), out owner);
            return pid != 0 && pid == owner;
        }

        private uint FindGame()
        {
            const int afInet = 2, ownerPidAll = 5, established = 5;
            int size = 0;
            GetExtendedTcpTable(IntPtr.Zero, ref size, false, afInet, ownerPidAll, 0);
            for (int attempt = 0; attempt < 3 && size >= 4; attempt++)
            {
                IntPtr buffer = Marshal.AllocHGlobal(size);
                try
                {
                    int allocated = size;
                    uint status = GetExtendedTcpTable(buffer, ref size, false, afInet, ownerPidAll, 0);
                    if (status == InsufficientBuffer) continue;
                    if (status != 0) return 0;
                    uint result = 0;
                    int rows = Marshal.ReadInt32(buffer);
                    if (rows < 0 || rows > (allocated - 4) / TcpRowSize) return 0;
                    int address = BitConverter.ToInt32(remoteAddress, 0);
                    for (int index = 0; index < rows; index++)
                    {
                        int row = 4 + index * TcpRowSize;
                        int port = 256 * Marshal.ReadByte(buffer, row + 16) + Marshal.ReadByte(buffer, row + 17);
                        if (Marshal.ReadInt32(buffer, row) != established ||
                            Marshal.ReadInt32(buffer, row + 12) != address || port != remotePort) continue;
                        uint candidate = unchecked((uint)Marshal.ReadInt32(buffer, row + 20));
                        if (result != 0 && result != candidate) return 0;
                        result = candidate;
                    }
                    return result;
                }
                finally { Marshal.FreeHGlobal(buffer); }
            }
            return 0;
        }

        private bool MatchesGame(IntPtr handle)
        {
            StringBuilder name = new StringBuilder(32768);
            int length = name.Capacity;
            if (!QueryFullProcessImageName(handle, 0, name, ref length)) return false;
            string path = name.ToString();
            if (!Path.GetFileName(path).Equals("Sacred.exe", StringComparison.OrdinalIgnoreCase)) return false;
            try
            {
                using (FileStream binary = File.OpenRead(path))
                using (SHA256 sha = SHA256.Create())
                    return BitConverter.ToString(sha.ComputeHash(binary)).Replace("-", "") == SacredHash;
            }
            catch (IOException) { return false; }
            catch (UnauthorizedAccessException) { return false; }
        }

        private void UpdateProcess(long now)
        {
            if (now < nextLookup) return;
            nextLookup = now + 250;
            uint connected = FindGame();
            if (connected != refusedPid) refusedPid = 0;
            if (connected == pid || (refusedPid != 0 && connected == refusedPid)) return;
            CloseProcess();
            if (connected == 0) return;
            IntPtr handle = OpenProcess(VmReadAndQuery, false, connected);
            if (handle == IntPtr.Zero) return;
            if (MatchesGame(handle))
            {
                process = handle;
                pid = connected;
            }
            else
            {
                CloseHandle(handle);
                refusedPid = connected;
            }
        }

        private bool ReadBytes(uint address, byte[] destination)
        {
            if (address < 0x10000 || address > 0x80000000u - destination.Length) return false;
            uint size = (uint)destination.Length;
            UIntPtr read;
            return ReadProcessMemory(process, new IntPtr((int)address), destination, new UIntPtr(size), out read) &&
                read.ToUInt32() == size;
        }

        private bool Read(uint address, out uint value)
        {
            bool success = ReadBytes(address, word);
            value = success ? BitConverter.ToUInt32(word, 0) : 0;
            return success;
        }

        private static bool Pointer(uint address)
        {
            return address >= 0x10000 && address <= 0x7ffff000 && (address & 3) == 0;
        }

        internal GamePosition Sample(long now)
        {
            UpdateProcess(now);
            if (process == IntPtr.Zero) return null;

            uint network, net, manager, ui, render, uiFlags, map, slot, begin, end, hero;
            if (!Read(NetworkFlag, out network) || (network & 0xff) == 0 ||
                !Read(RenderFlags, out render) || (render & 1) == 0 ||
                !Read(UiManager, out ui) || !Pointer(ui) || !Read(ui + 8, out uiFlags) ||
                (uiFlags & 0x0c) != 0x0c || (uiFlags & 0x11) != 0 ||
                !Read(NetworkCell, out net) || !Pointer(net) || !Read(net + 0x14, out slot) || slot < 1 || slot > 16 ||
                !Read(ObjectManager, out manager) || !Pointer(manager) || !Read(manager, out map) || !Pointer(map) ||
                !Read(manager + 4, out begin) || !Read(manager + 8, out end) || !Pointer(begin) || !Pointer(end) ||
                end < begin || slot >= (end - begin) / 4 || !Read(begin + 4 * slot, out hero) || !Pointer(hero) ||
                !ReadBytes(hero + 0x0c, avatar)) return null;

            uint id = BitConverter.ToUInt32(avatar, 0);
            uint flags = BitConverter.ToUInt32(avatar, 8);
            uint sector = BitConverter.ToUInt16(avatar, 12);
            uint layer = avatar[24];
            if (id != slot || (flags & 0x10) != 0 || sector == 0) return null;

            // Slots and object pointers can change while the menu and game threads are switching worlds.
            uint currentSlot, currentHero, currentSector, currentLayer, currentNetwork, currentNet, currentMap;
            if (!Read(NetworkFlag, out currentNetwork) || (currentNetwork & 0xff) == 0 ||
                !Read(NetworkCell, out currentNet) || currentNet != net ||
                !Read(manager, out currentMap) || currentMap != map ||
                !Read(net + 0x14, out currentSlot) || currentSlot != slot ||
                !Read(begin + 4 * slot, out currentHero) || currentHero != hero ||
                !Read(hero + 0x18, out currentSector) || ((currentSector ^ sector) & 0xffff) != 0 ||
                !Read(hero + 0x24, out currentLayer) || ((currentLayer ^ layer) & 0xff) != 0) return null;

            return new GamePosition { Slot = (int)slot, X = BitConverter.ToInt32(avatar, 16),
                                      Y = BitConverter.ToInt32(avatar, 20), Layer = (int)layer, Sector = (int)sector };
        }

        private void CloseProcess()
        {
            if (process != IntPtr.Zero) CloseHandle(process);
            process = IntPtr.Zero;
            pid = 0;
        }

        public void Dispose() { CloseProcess(); }

        [DllImport("iphlpapi.dll")]
        private static extern uint GetExtendedTcpTable(IntPtr table, ref int size, bool order, int version,
                                                        int tableClass, uint reserved);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern IntPtr OpenProcess(uint access, bool inherit, uint id);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool CloseHandle(IntPtr handle);
        [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        private static extern bool QueryFullProcessImageName(IntPtr process, uint flags, StringBuilder name, ref int length);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool ReadProcessMemory(IntPtr process, IntPtr address, [Out] byte[] data, UIntPtr length,
                                                      out UIntPtr read);
        [DllImport("user32.dll")]
        private static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")]
        private static extern uint GetWindowThreadProcessId(IntPtr window, out uint id);
    }
}

using System;
using System.Runtime.InteropServices;

namespace SacredWindows
{
    internal static class GameAudio
    {
        // Sacred creates a Windows audio session for the game process. Apply volume to
        // that session only, leaving the endpoint and the voice companion untouched.
        internal static bool SetVolume(int processId, int percent)
        {
            object enumerator = new MMDeviceEnumerator();
            IMMDeviceCollection devices = null;
            try
            {
                ((IMMDeviceEnumerator)enumerator).EnumAudioEndpoints(0, 1, out devices);
                uint deviceCount;
                devices.GetCount(out deviceCount);
                bool applied = false;
                for (uint index = 0; index < deviceCount; index++)
                {
                    IMMDevice device;
                    devices.Item(index, out device);
                    try { applied |= SetDeviceVolume(device, (uint)processId, percent / 100f); }
                    finally { Release(device); }
                }
                return applied;
            }
            finally { Release(devices); Release(enumerator); }
        }

        private static bool SetDeviceVolume(IMMDevice device, uint processId, float volume)
        {
            object manager;
            var interfaceId = typeof(IAudioSessionManager2).GUID;
            device.Activate(ref interfaceId, 23, IntPtr.Zero, out manager);
            IAudioSessionEnumerator sessions = null;
            try
            {
                ((IAudioSessionManager2)manager).GetSessionEnumerator(out sessions);
                int count;
                sessions.GetCount(out count);
                bool applied = false;
                for (int index = 0; index < count; index++)
                {
                    object session;
                    sessions.GetSession(index, out session);
                    try
                    {
                        uint owner;
                        ((IAudioSessionControl2)session).GetProcessId(out owner);
                        if (owner != processId) continue;
                        Guid change = Guid.Empty;
                        ((ISimpleAudioVolume)session).SetMasterVolume(volume, ref change);
                        applied = true;
                    }
                    finally { Release(session); }
                }
                return applied;
            }
            finally { Release(sessions); Release(manager); }
        }

        private static void Release(object value)
        {
            if (value != null) Marshal.ReleaseComObject(value);
        }

        [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")]
        private class MMDeviceEnumerator { }

        [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        private interface IMMDeviceEnumerator
        {
            void EnumAudioEndpoints(int flow, uint state, out IMMDeviceCollection devices);
        }

        [ComImport, Guid("0BD7A1BE-7A1A-44DB-8397-CC5392387B5E"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        private interface IMMDeviceCollection
        {
            void GetCount(out uint count);
            void Item(uint index, out IMMDevice device);
        }

        [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        private interface IMMDevice
        {
            void Activate(ref Guid interfaceId, uint context, IntPtr activation,
                [MarshalAs(UnmanagedType.IUnknown)] out object service);
        }

        [ComImport, Guid("77AA99A0-1BD6-484F-8BC7-2C654C9A9B6F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        private interface IAudioSessionManager2
        {
            void GetAudioSessionControl(ref Guid sessionId, uint flags, out IntPtr control);
            void GetSimpleAudioVolume(ref Guid sessionId, uint flags, out IntPtr volume);
            void GetSessionEnumerator(out IAudioSessionEnumerator sessions);
        }

        [ComImport, Guid("E2F5BB11-0570-40CA-ACDD-3AA01277DEE8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        private interface IAudioSessionEnumerator
        {
            void GetCount(out int count);
            void GetSession(int index, [MarshalAs(UnmanagedType.IUnknown)] out object session);
        }

        [ComImport, Guid("BFB7FF88-7239-4FC9-8FA2-07C950BE9C6D"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        private interface IAudioSessionControl2
        {
            void GetState(out int state);
            void GetDisplayName(out IntPtr name);
            void SetDisplayName(IntPtr name, ref Guid context);
            void GetIconPath(out IntPtr path);
            void SetIconPath(IntPtr path, ref Guid context);
            void GetGroupingParam(out Guid grouping);
            void SetGroupingParam(ref Guid grouping, ref Guid context);
            void RegisterAudioSessionNotification(IntPtr notification);
            void UnregisterAudioSessionNotification(IntPtr notification);
            void GetSessionIdentifier(out IntPtr identifier);
            void GetSessionInstanceIdentifier(out IntPtr identifier);
            void GetProcessId(out uint processId);
        }

        [ComImport, Guid("87CE5498-68D6-44E5-9215-6DA47EF883D8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        private interface ISimpleAudioVolume
        {
            void SetMasterVolume(float level, ref Guid context);
        }
    }
}

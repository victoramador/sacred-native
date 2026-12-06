using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

namespace SacredVoice
{
    internal static class VoiceLevels
    {
        internal static short Scale(int value, int percent)
        {
            int scaled = value * percent / 100;
            return (short)Math.Min(short.MaxValue, Math.Max(short.MinValue, scaled));
        }

        internal static bool ShouldTransmit(VoicePreferences settings, bool foreground, bool keyHeld)
        {
            return settings.MicrophoneGain > 0 && foreground &&
                (settings.Mode == VoiceMode.Always || (settings.Mode == VoiceMode.PushToTalk && keyHeld));
        }
    }

    internal static class MuLaw
    {
        // G.711 μ-law maps a 14-bit PCM magnitude plus bias 33 into eight segments.
        internal static byte Encode(short sample)
        {
            int sign = sample < 0 ? 0 : 0x80;
            int magnitude = (sample < 0 ? ~sample : sample) >> 2;
            int biased = Math.Min(0x1fff, magnitude + 33);
            int segment = 0;
            for (int threshold = 0x40; biased >= threshold; threshold <<= 1) segment++;
            int fraction = (biased >> (segment + 1)) & 0xf;
            return (byte)(sign | (~((segment << 4) | fraction) & 0x7f));
        }

        internal static short Decode(byte sample)
        {
            int code = (~sample) & 0xff;
            int amplitude = (((code & 0xf) << 3) + 132) << ((code >> 4) & 7);
            return (short)((code & 0x80) != 0 ? 132 - amplitude : amplitude - 132);
        }
    }

    internal sealed class VoiceMixer
    {
        private sealed class Frame
        {
            internal byte[] Data;
            internal int Offset, Gain;
            internal long Arrival;
        }

        private sealed class Speaker
        {
            internal readonly Queue<Frame> Frames = new Queue<Frame>();
            internal uint Sequence;
            internal long LastHeard;
        }

        private readonly Dictionary<ulong, Speaker> speakers = new Dictionary<ulong, Speaker>();
        private readonly List<ulong> expired = new List<ulong>();
        private readonly int[] sum = new int[VoiceProtocol.Samples];
        private readonly short[] pcm = new short[VoiceProtocol.Samples];
        private long nextFrame;

        internal void Accept(ulong sender, uint sequence, byte gain, byte[] data, int offset, long now)
        {
            Speaker speaker;
            if (!speakers.TryGetValue(sender, out speaker))
            {
                RemoveExpired(now);
                if (speakers.Count >= 8) return;
                speaker = new Speaker();
                speakers.Add(sender, speaker);
            }
            else if (sequence <= speaker.Sequence) return;

            speaker.Sequence = sequence;
            speaker.LastHeard = now;
            if (gain == 0)
            {
                speaker.Frames.Clear();
                return;
            }
            if (speaker.Frames.Count == 4) speaker.Frames.Dequeue();
            speaker.Frames.Enqueue(new Frame { Data = data, Offset = offset, Gain = gain, Arrival = now });
            if (nextFrame == 0) nextFrame = now + 35;
        }

        internal short[] Take(long now, int volume = 100)
        {
            if (nextFrame == 0 || now < nextFrame) return null;
            nextFrame = Math.Max(nextFrame + 20, now);
            bool mixed = false;
            Array.Clear(sum, 0, sum.Length);
            RemoveExpired(now);
            foreach (Speaker speaker in speakers.Values)
            {
                while (speaker.Frames.Count != 0 && now - speaker.Frames.Peek().Arrival > 140)
                    speaker.Frames.Dequeue();
                if (speaker.Frames.Count == 0) continue;

                Frame frame = speaker.Frames.Dequeue();
                for (int i = 0; i < sum.Length; i++)
                    sum[i] += MuLaw.Decode(frame.Data[frame.Offset + i]) * frame.Gain / 255;
                mixed = true;
            }
            if (!mixed)
            {
                nextFrame = 0;
                return null;
            }
            for (int i = 0; i < pcm.Length; i++)
                pcm[i] = VoiceLevels.Scale(sum[i], volume);
            return pcm;
        }

        private void RemoveExpired(long now)
        {
            foreach (KeyValuePair<ulong, Speaker> pair in speakers)
            {
                if (now - pair.Value.LastHeard > 5000) expired.Add(pair.Key);
            }
            foreach (ulong sender in expired) speakers.Remove(sender);
            expired.Clear();
        }

        internal void Clear()
        {
            speakers.Clear();
            nextFrame = 0;
        }
    }

    internal sealed class VoiceAudio : IDisposable
    {
        private const uint DefaultDevice = uint.MaxValue;
        private const int FrameBytes = 2 * VoiceProtocol.Samples;
        private const int HeaderDone = 1;

        [StructLayout(LayoutKind.Sequential, Pack = 2)]
        private struct WaveFormat
        {
            internal ushort FormatTag, Channels;
            internal uint SamplesPerSecond, AverageBytesPerSecond;
            internal ushort BlockAlign, BitsPerSample, ExtraSize;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct WaveHeader
        {
            internal IntPtr Data;
            internal uint BufferLength, BytesRecorded;
            internal IntPtr User;
            internal uint Flags, Loops;
            internal IntPtr Next, Reserved;
        }

        private static readonly uint HeaderSize = (uint)Marshal.SizeOf(typeof(WaveHeader));
        private static readonly int FlagOffset = Marshal.OffsetOf(typeof(WaveHeader), "Flags").ToInt32();
        private static readonly int RecordedOffset = Marshal.OffsetOf(typeof(WaveHeader), "BytesRecorded").ToInt32();

        private sealed class AudioBuffer
        {
            internal readonly IntPtr Data;
            internal readonly IntPtr Header;
            internal bool Prepared;
            internal bool Queued;

            internal AudioBuffer()
            {
                Data = Marshal.AllocHGlobal(FrameBytes);
                try
                {
                    Header = Marshal.AllocHGlobal((int)HeaderSize);
                    Marshal.StructureToPtr(new WaveHeader { Data = Data, BufferLength = FrameBytes }, Header, false);
                }
                catch
                {
                    if (Header != IntPtr.Zero) Marshal.FreeHGlobal(Header);
                    Marshal.FreeHGlobal(Data);
                    throw;
                }
            }

            internal bool Done { get { return (Marshal.ReadInt32(Header, FlagOffset) & HeaderDone) != 0; } }
            internal int Recorded { get { return Marshal.ReadInt32(Header, RecordedOffset); } }

            internal void Free()
            {
                Marshal.FreeHGlobal(Header);
                Marshal.FreeHGlobal(Data);
            }
        }

        private readonly short[] recorded = new short[VoiceProtocol.Samples];
        private readonly byte[] encoded = new byte[VoiceProtocol.Samples];
        private IntPtr input, output;
        private AudioBuffer[] capture, playback;
        private int captureIndex;

        private static WaveFormat Format()
        {
            return new WaveFormat { FormatTag = 1, Channels = 1, SamplesPerSecond = 8000,
                                    AverageBytesPerSecond = 16000, BlockAlign = 2, BitsPerSample = 16 };
        }

        private static void Check(uint status, string message)
        {
            if (status != 0) throw new InvalidOperationException(message + " (" + status + ").");
        }

        private void StartInput()
        {
            WaveFormat format = Format();
            Check(waveInOpen(out input, DefaultDevice, ref format, IntPtr.Zero, IntPtr.Zero, 0), "No se pudo abrir el micrófono");
            capture = new AudioBuffer[5];
            try
            {
                for (int i = 0; i < capture.Length; i++)
                {
                    AudioBuffer buffer = capture[i] = new AudioBuffer();
                    Check(waveInPrepareHeader(input, buffer.Header, HeaderSize), "No se pudo preparar el micrófono");
                    buffer.Prepared = true;
                    Check(waveInAddBuffer(input, buffer.Header, HeaderSize), "No se pudo encolar el micrófono");
                }
                captureIndex = 0;
                Check(waveInStart(input), "No se pudo activar el micrófono");
            }
            catch
            {
                StopInput();
                throw;
            }
        }

        internal void Capture(int gain, Action<byte[]> send)
        {
            if (input == IntPtr.Zero) StartInput();
            for (int i = 0; i < capture.Length; i++)
            {
                AudioBuffer buffer = capture[captureIndex];
                if (!buffer.Done) break;
                if (buffer.Recorded == FrameBytes)
                {
                    Marshal.Copy(buffer.Data, recorded, 0, recorded.Length);
                    for (int sample = 0; sample < recorded.Length; sample++)
                        encoded[sample] = MuLaw.Encode(VoiceLevels.Scale(recorded[sample], gain));
                    send(encoded);
                }
                Check(waveInAddBuffer(input, buffer.Header, HeaderSize), "No se pudo continuar la captura");
                captureIndex = (captureIndex + 1) % capture.Length;
            }
        }

        private void StartOutput()
        {
            WaveFormat format = Format();
            Check(waveOutOpen(out output, DefaultDevice, ref format, IntPtr.Zero, IntPtr.Zero, 0), "No se pudo abrir la salida de sonido");
            playback = new AudioBuffer[4];
            try
            {
                for (int i = 0; i < playback.Length; i++)
                {
                    AudioBuffer buffer = playback[i] = new AudioBuffer();
                    Check(waveOutPrepareHeader(output, buffer.Header, HeaderSize), "No se pudo preparar la salida de sonido");
                    buffer.Prepared = true;
                }
            }
            catch
            {
                StopOutput();
                throw;
            }
        }

        internal void Play(short[] pcm)
        {
            if (output == IntPtr.Zero) StartOutput();
            foreach (AudioBuffer buffer in playback)
            {
                if (buffer.Queued && !buffer.Done) continue;
                Marshal.Copy(pcm, 0, buffer.Data, pcm.Length);
                Check(waveOutWrite(output, buffer.Header, HeaderSize), "No se pudo reproducir la voz");
                buffer.Queued = true;
                return;
            }
        }

        internal void StopInput()
        {
            if (input == IntPtr.Zero) return;
            waveInReset(input);
            if (capture != null)
            {
                foreach (AudioBuffer buffer in capture)
                {
                    if (buffer == null) continue;
                    if (!buffer.Prepared || waveInUnprepareHeader(input, buffer.Header, HeaderSize) == 0) buffer.Free();
                }
            }
            waveInClose(input);
            input = IntPtr.Zero;
            capture = null;
            Array.Clear(recorded, 0, recorded.Length);
            Array.Clear(encoded, 0, encoded.Length);
        }

        internal void StopOutput()
        {
            if (output == IntPtr.Zero) return;
            waveOutReset(output);
            if (playback != null)
            {
                foreach (AudioBuffer buffer in playback)
                {
                    if (buffer == null) continue;
                    if (!buffer.Prepared || waveOutUnprepareHeader(output, buffer.Header, HeaderSize) == 0) buffer.Free();
                }
            }
            waveOutClose(output);
            output = IntPtr.Zero;
            playback = null;
        }

        public void Dispose()
        {
            StopInput();
            StopOutput();
        }

        [DllImport("winmm.dll")]
        private static extern uint waveInOpen(out IntPtr device, uint id, ref WaveFormat format, IntPtr callback, IntPtr user, uint flags);
        [DllImport("winmm.dll")]
        private static extern uint waveInPrepareHeader(IntPtr device, IntPtr header, uint size);
        [DllImport("winmm.dll")]
        private static extern uint waveInAddBuffer(IntPtr device, IntPtr header, uint size);
        [DllImport("winmm.dll")]
        private static extern uint waveInStart(IntPtr device);
        [DllImport("winmm.dll")]
        private static extern uint waveInReset(IntPtr device);
        [DllImport("winmm.dll")]
        private static extern uint waveInUnprepareHeader(IntPtr device, IntPtr header, uint size);
        [DllImport("winmm.dll")]
        private static extern uint waveInClose(IntPtr device);
        [DllImport("winmm.dll")]
        private static extern uint waveOutOpen(out IntPtr device, uint id, ref WaveFormat format, IntPtr callback, IntPtr user, uint flags);
        [DllImport("winmm.dll")]
        private static extern uint waveOutPrepareHeader(IntPtr device, IntPtr header, uint size);
        [DllImport("winmm.dll")]
        private static extern uint waveOutWrite(IntPtr device, IntPtr header, uint size);
        [DllImport("winmm.dll")]
        private static extern uint waveOutReset(IntPtr device);
        [DllImport("winmm.dll")]
        private static extern uint waveOutUnprepareHeader(IntPtr device, IntPtr header, uint size);
        [DllImport("winmm.dll")]
        private static extern uint waveOutClose(IntPtr device);
    }
}

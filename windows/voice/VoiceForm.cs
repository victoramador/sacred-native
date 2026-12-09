using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace SacredVoice
{
    internal sealed class VoiceForm : Form
    {
        private readonly TextBox hostEntry = new TextBox();
        private readonly TextBox inviteEntry = new TextBox();
        private readonly ComboBox how = new ComboBox();
        private readonly ComboBox key = new ComboBox();
        private readonly NumericUpDown microphone = new NumericUpDown { Maximum = 200, Increment = 5 };
        private readonly NumericUpDown receive = new NumericUpDown { Maximum = 100, Increment = 5 };
        private readonly Button toggle = new Button();
        private readonly Label status = new Label();
        private readonly Stopwatch clock = Stopwatch.StartNew();
        private readonly Timer timer = new Timer();
        private readonly Timer preferencesTimer = new Timer { Interval = 1000 };
        private readonly VoiceAudio audio = new VoiceAudio();
        private readonly VoiceMixer mixer = new VoiceMixer();
        private VoiceRoom room;
        private GameProbe game;
        private long nextPosition, nextMicAttempt, nextSpeakerAttempt;
        private uint activePid;
        private int activeSlot;
        private string micError, speakerError;
        private VoicePreferences preferences = new VoicePreferences();
        private bool updatingPreferences;

        internal VoiceForm()
        {
            Text = "Sacred Gold · Voz de proximidad";
            StartPosition = FormStartPosition.CenterScreen;
            MinimumSize = new Size(470, 375);
            ClientSize = new Size(490, 325);
            AutoScaleMode = AutoScaleMode.Font;
            Font = SystemFonts.MessageBoxFont;

            TableLayoutPanel fields = new TableLayoutPanel
            {
                Dock = DockStyle.Fill,
                Padding = new Padding(12),
                ColumnCount = 2,
                RowCount = 9
            };
            fields.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
            fields.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
            for (int i = 0; i < 8; i++) fields.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            fields.RowStyles.Add(new RowStyle(SizeType.Percent, 100));

            Label help = new Label
            {
                Text = "Usa la dirección Tailscale del anfitrión y el código de voz de la partida.",
                AutoSize = true,
                Margin = new Padding(3, 5, 3, 10)
            };
            fields.Controls.Add(help, 0, 0);
            fields.SetColumnSpan(help, 2);
            hostEntry.MaxLength = 21;
            inviteEntry.MaxLength = 32;
            inviteEntry.UseSystemPasswordChar = true;
            var invitation = GameInvitation.Parse(Environment.GetEnvironmentVariable(GameInvitation.EnvironmentKey));
            if (invitation != null)
            {
                hostEntry.Text = invitation.Host + ":" + invitation.Port;
                inviteEntry.Text = invitation.VoiceKey;
            }
            how.DropDownStyle = ComboBoxStyle.DropDownList;
            how.Items.AddRange(new object[] { "Apagado", "Pulsar para hablar", "Micrófono siempre activo" });
            key.DropDownStyle = ComboBoxStyle.DropDownList;
            key.Items.AddRange(new object[] { Keys.F8, Keys.F9, Keys.F10, Keys.F12 });
            key.SelectedItem = Keys.F10;
            how.SelectedIndexChanged += delegate
            {
                if (updatingPreferences) return;
                var mode = (VoiceMode)how.SelectedIndex;
                if (mode == VoiceMode.Off && room != null) Disconnect();
                Store(values => values.Mode = mode);
            };
            microphone.ValueChanged += delegate { Store(values => values.MicrophoneGain = (int)microphone.Value); };
            receive.ValueChanged += delegate { Store(values => values.ReceiveVolume = (int)receive.Value); };
            AddField(fields, 1, "IP o IP:puerto TCP", hostEntry);
            AddField(fields, 2, "Código de voz", inviteEntry);
            AddField(fields, 3, "Micrófono", how);
            AddField(fields, 4, "Tecla", key);
            AddField(fields, 5, "Ganancia del micrófono (%)", microphone);
            AddField(fields, 6, "Volumen recibido (%)", receive);

            toggle.AutoSize = true;
            toggle.Text = "Activar voz";
            toggle.Click += delegate { if (room == null) Join(); else Disconnect(); };
            fields.Controls.Add(toggle, 1, 7);
            AcceptButton = toggle;

            status.Dock = DockStyle.Fill;
            status.AutoEllipsis = true;
            status.Margin = new Padding(3, 8, 3, 0);
            fields.Controls.Add(status, 0, 8);
            fields.SetColumnSpan(status, 2);
            Controls.Add(fields);
            timer.Interval = 10;
            timer.Tick += delegate { Tick(); };
            SetStatus("Voz desactivada.");
            ApplyPreferences(preferences);
            ReadPreferences(true);
            preferencesTimer.Tick += delegate { ReadPreferences(false); };
            preferencesTimer.Start();
        }

        private static void AddField(TableLayoutPanel panel, int row, string label, Control field)
        {
            panel.Controls.Add(new Label { Text = label, AutoSize = true, Anchor = AnchorStyles.Left }, 0, row);
            field.Dock = DockStyle.Fill;
            panel.Controls.Add(field, 1, row);
        }

        private void ReadPreferences(bool reportError)
        {
            try
            {
                var updated = VoicePreferences.Load();
                if (updated.Mode != preferences.Mode || updated.MicrophoneGain != preferences.MicrophoneGain ||
                    updated.ReceiveVolume != preferences.ReceiveVolume)
                    ApplyPreferences(updated);
            }
            catch (IOException) { if (reportError) SetStatus("No se pudieron leer los ajustes de voz."); }
            catch (UnauthorizedAccessException) { if (reportError) SetStatus("No se pudieron leer los ajustes de voz."); }
        }

        private void Store(Action<VoicePreferences> edit)
        {
            if (updatingPreferences) return;
            try { ApplyPreferences(VoicePreferences.Update(null, edit)); }
            catch (IOException) { RestorePreferences(); }
            catch (UnauthorizedAccessException) { RestorePreferences(); }
        }

        private void RestorePreferences()
        {
            ApplyPreferences(preferences);
            SetStatus("No se pudieron guardar los ajustes de voz.");
        }

        private void ApplyPreferences(VoicePreferences updated)
        {
            int previousVolume = preferences.ReceiveVolume;
            preferences = updated;
            updatingPreferences = true;
            try
            {
                how.SelectedIndex = (int)preferences.Mode;
                microphone.Value = preferences.MicrophoneGain;
                receive.Value = preferences.ReceiveVolume;
                key.Enabled = preferences.Mode == VoiceMode.PushToTalk;
                toggle.Enabled = preferences.Mode != VoiceMode.Off;
            }
            finally { updatingPreferences = false; }

            if (preferences.Mode == VoiceMode.Off && room != null) Disconnect();
            if (preferences.MicrophoneGain == 0) audio.StopInput();
            if (preferences.ReceiveVolume != previousVolume) audio.StopOutput();
        }

        private void Join()
        {
            if (preferences.Mode == VoiceMode.Off) return;
            IPAddress host;
            int gamePort;
            if (!VoiceProtocol.TryAddress(hostEntry.Text, out host, out gamePort))
            {
                SetStatus("Introduce una IPv4 de Tailscale, con puerto TCP si es distinto de 2006.");
                hostEntry.Focus();
                return;
            }
            byte[] secret = VoiceProtocol.KeyFromHex(inviteEntry.Text);
            if (secret == null)
            {
                SetStatus("El código de voz debe tener 32 caracteres hexadecimales.");
                inviteEntry.Focus();
                return;
            }
            try
            {
                room = new VoiceRoom(host, secret);
                game = new GameProbe(host, gamePort);
            }
            catch (SocketException)
            {
                Disconnect();
                SetStatus("No se pudo iniciar la conexión de voz.");
                return;
            }
            finally { Array.Clear(secret, 0, secret.Length); }

            hostEntry.Enabled = false;
            inviteEntry.Enabled = false;
            toggle.Text = "Desactivar voz";
            nextPosition = nextMicAttempt = nextSpeakerAttempt = 0;
            SetStatus("Esperando a Sacred Gold en la partida del anfitrión.");
            timer.Start();
        }

        private void Disconnect()
        {
            timer.Stop();
            if (room != null) room.Dispose();
            if (game != null) game.Dispose();
            room = null;
            game = null;
            activePid = 0;
            activeSlot = 0;
            Silence();
            hostEntry.Enabled = true;
            inviteEntry.Enabled = true;
            toggle.Text = "Activar voz";
            SetStatus("Voz desactivada.");
        }

        private void Silence()
        {
            mixer.Clear();
            audio.StopInput();
            audio.StopOutput();
            micError = null;
            speakerError = null;
        }

        private void Tick()
        {
            long now = clock.ElapsedMilliseconds;
            if (now >= nextPosition)
            {
                nextPosition = now + 100;
                GamePosition position = game.Sample(now);
                if (position == null)
                {
                    activePid = 0;
                    activeSlot = 0;
                    room.Leave();
                    Silence();
                }
                else
                {
                    if (activePid != game.ProcessId || activeSlot != position.Slot)
                    {
                        room.Leave();
                        Silence();
                        activePid = game.ProcessId;
                        activeSlot = position.Slot;
                    }
                    room.SendPosition(position);
                }
            }

            room.Receive(now, mixer.Accept);
            if (activePid == 0)
            {
                SetStatus(game.VersionRejected ? "Se necesita Sacred Gold 2.28 de GOG en inglés."
                    : "Esperando a que tu personaje entre a la partida del anfitrión.");
                return;
            }
            if (!room.IsReady(now))
            {
                Silence();
                SetStatus("Partida detectada. Esperando la confirmación de voz del anfitrión.");
                return;
            }

            short[] pcm = mixer.Take(now, preferences.ReceiveVolume);
            if (pcm != null && preferences.ReceiveVolume != 0 && now >= nextSpeakerAttempt)
            {
                try
                {
                    audio.Play(pcm);
                    speakerError = null;
                }
                catch (InvalidOperationException failure)
                {
                    audio.StopOutput();
                    speakerError = failure.Message;
                    nextSpeakerAttempt = now + 1000;
                }
            }

            Keys ptt = (Keys)key.SelectedItem;
            bool foreground = game.IsForeground();
            bool keyHeld = foreground && preferences.Mode == VoiceMode.PushToTalk &&
                (GetAsyncKeyState((int)ptt) & 0x8000) != 0;
            bool transmitting = VoiceLevels.ShouldTransmit(preferences, foreground, keyHeld);
            if (transmitting && now >= nextMicAttempt)
            {
                try
                {
                    audio.Capture(preferences.MicrophoneGain, samples => room.SendAudio(samples, now));
                    micError = null;
                }
                catch (InvalidOperationException failure)
                {
                    audio.StopInput();
                    micError = failure.Message;
                    nextMicAttempt = now + 1000;
                }
            }
            else if (!transmitting) audio.StopInput();

            string listening = preferences.MicrophoneGain == 0 ? "Micrófono desactivado por la ganancia al 0 %."
                : preferences.Mode == VoiceMode.PushToTalk ? "Mantén " + ptt + " dentro del juego para hablar."
                    : "Abre la ventana del juego para hablar.";
            SetStatus(micError ?? speakerError ?? (transmitting ? "Micrófono activo." : "Voz conectada. " + listening));
        }

        private void SetStatus(string value)
        {
            if (status.Text != value) status.Text = value;
        }

        protected override void OnFormClosed(FormClosedEventArgs e)
        {
            Disconnect();
            preferencesTimer.Dispose();
            timer.Dispose();
            audio.Dispose();
            base.OnFormClosed(e);
        }

        [DllImport("user32.dll")]
        private static extern short GetAsyncKeyState(int key);
    }

    internal static class Program
    {
        [STAThread]
        private static int Main(string[] args)
        {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new VoiceForm());
            return 0;
        }
    }
}

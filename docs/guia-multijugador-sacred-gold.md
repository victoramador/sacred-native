# Play Sacred Gold over a network

## What each player needs

- On Android, import the original files that match the **English GOG Sacred Gold 2.28** translation recipe. On Windows, select your original Sacred Gold 2.28 installation in the launcher. Choose the folder that contains `Sacred.exe` and the game data.
- To host on Android, use **Host a game** and provide the original `GameServer.exe` from the compatible installation. The released APK prepares the server on the phone. For a development APK that uses manual modules, generate the ZIP with `--host`. On Windows, you can host a LAN game from Sacred's original menu. [Build guide and manual modules](compilar-android.md)
- The host shares the address for the network you are using and the chosen difficulty. The Android server uses **TCP 2006** and supports up to four players in total.

## Host a game

### Host on Android

1. Tap **Host a game** in the main menu. Select your original `GameServer.exe` if prompted. Wait for the app to prepare the server, choose the difficulty, and confirm.
2. Once the server is ready, choose **Share invitation** and select WhatsApp. The message includes the address, port and difficulty. It uses the host's Tailscale address when available and the local address otherwise. To include a voice code, choose a voice mode under **Settings → Sound** before hosting. You can share or copy the invitation again from **Settings → Online** while the server is running.
3. Enter the game. In Sacred, go to **Multiplayer → Local Network**, choose your character, and select **Private game**. The server stays open until you stop it from **Host a game → Stop server** or from the game's notification.

### Host on Windows on the same network

Click **Play**. In Sacred, go to **Multiplayer → Local Network**, choose a character, and continue to the LAN list. Create a game, choose its type and difficulty, and set a password if you want one. Confirm and keep the game open. Guests on the same network can join from the LAN list if the game appears. The Windows launcher's **Online** page also lets guests join by address. [Sacred Gold manual, multiplayer section](https://steamcdn-a.akamaihd.net/steam/apps/12320/manuals/manual.pdf?t=1572372627#page=10)

To join a Windows-hosted game by address, check which TCP port the host PC is listening on. With the game open and a single Sacred instance running, use `Get-NetTCPConnection -OwningProcess (Get-Process Sacred).Id -State Listen` in PowerShell. Use the `LocalPort` of the game's network-accessible listener. For the remote invite flow below, host on Android. The Windows launcher and voice companion can connect to that Android-hosted game.

## Join on the same local network

1. Connect the host and guest to the same local network. The PC can use Ethernet and the phone can use Wi-Fi. Tap the WhatsApp invitation to open the Android launcher. If the card opens in your browser, select **Open in Sacred Native**. On Windows, enable invitation links once in **Online** before using that button. You can also copy the link and choose **Paste invitation** in either launcher.
2. On **Android**, tap **Join by address**, enter the host's IPv4 address and TCP port, choose the difficulty, and open the game. Leave the voice code blank if you only want to play over LAN.
3. On **Windows**, open **Online**, fill in the address, port, and difficulty, and click **Join by address**. Keep the launcher open while the game appears in Sacred.
4. In Sacred, open **Multiplayer → Local Network**, choose a character eligible for the selected difficulty, and select the game. Games reached by address appear as **Private game** or the equivalent in your launcher language.

## Join from another network or over mobile data

1. Install and connect Tailscale on the host and guest devices. They can use the same private Tailscale network, or the owner can share the host device with the guest. Check that the guest can reach the host. [Android setup](https://tailscale.com/docs/install/android) · [Windows setup](https://tailscale.com/docs/install/windows) · [Inviting users and sharing devices](https://tailscale.com/docs/reference/inviting-vs-sharing)
2. On mobile data, check that Tailscale stays connected. The host can share the invitation with their Tailscale IPv4 address from **Settings → Online**. Copy the message and choose **Paste invitation** in your launcher, or enter the connection details in the next step. [Tailscale IP addresses](https://tailscale.com/docs/concepts/tailscale-ip-addresses)
3. Use **Join by address** with the host's Tailscale IPv4 address, port `2006` for an Android-hosted game, and the selected difficulty. In Sacred, join through **Multiplayer → Local Network**. Tailscale lets you connect without forwarding the game port on your router. [Connect to a device](https://tailscale.com/docs/how-to/connect-to-devices) · [Tailscale and firewalls](https://tailscale.com/docs/integrations/firewalls)

## Enable proximity voice chat

1. The Android host chooses **Push to talk** or **Microphone always on** under **Settings → Sound**, starts the private game, and shares its 32-character voice code. Tailscale access is set up separately.
2. On the **Android guest device**, enable a voice mode under **Settings → Sound**. Paste the code in **Join by address** and use the host's Tailscale IPv4 address. Grant microphone permission. In push-to-talk mode, hold **Talk** while speaking.
3. On **Windows**, voice chat requires the verified English Sacred Gold 2.28 executable. Open **Sound → Open proximity voice**. If you pasted an invitation with a voice code in **Online**, the voice window opens with the address and code filled in. You can also enter them manually using `IPv4:port` for any port other than `2006`. Choose a mode and click **Activar voz** (Enable voice). In push-to-talk mode, hold **F10** or your chosen key.
4. Join the same game and move your characters close together to test the audio. Each player needs to keep the game in the foreground. The Android host needs to stay in the game for voice to work. Voice uses **UDP 24606** inside Tailscale.

## Troubleshooting

- **The game does not appear.** Check that the host is online, the game versions match, and everyone selected the same difficulty. After opening the game with **Join by address**, go to **Multiplayer → Local Network**. Guest Wi-Fi networks may prevent devices from reaching each other.
- **The game appears, but you cannot join.** Check the host's IP and game TCP port. With Tailscale, check that the host is visible and accessible. On Windows, run `tailscale ping HOST_IP`. With the Android server running, use `Test-NetConnection -ComputerName HOST_IP -Port 2006`. Replace `HOST_IP` with the host's IPv4 address. `TcpTestSucceeded = True` confirms that you can reach the game port. [Tailscale connection troubleshooting](https://tailscale.com/docs/reference/troubleshooting/connectivity/connect-device-failure)
- **You can play, but voice is silent.** Check that both devices are connected through Tailscale, voice is enabled, the active game's code is correct, and microphone permission is granted. Move your characters closer and keep Sacred in the foreground on the host. Network access rules must also allow **UDP 24606** to the host.

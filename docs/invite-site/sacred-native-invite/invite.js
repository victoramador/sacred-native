"use strict";

const code = /^#v1\/([0-9]{1,3}(?:\.[0-9]{1,3}){3})\/([0-9]{1,5})\/([0-4])(?:\/([a-fA-F0-9]{32}))?$/;
const difficulties = ["Bronce", "Plata", "Oro", "Platino", "Niobio"];
const info = document.getElementById("status");
const details = document.getElementById("details");
const open = document.getElementById("open");
const copy = document.getElementById("copy");

function renderInvitation() {
    const match = code.exec(location.hash);
    const parts = match ? match[1].split(".") : [];
    const valid = match && Number(match[2]) > 0 && Number(match[2]) <= 65535
        && Number(parts[0]) > 0 && Number(parts[0]) !== 127 && Number(parts[0]) < 224
        && parts.every(part => String(Number(part)) === part && Number(part) <= 255);
    details.hidden = open.hidden = copy.hidden = !valid;
    open.removeAttribute("href");
    if (!valid) {
        info.textContent = "Abre un enlace de invitación completo para cargar la partida.";
        return;
    }

    const tailscale = parts[0] === "100" && Number(parts[1]) >= 64 && Number(parts[1]) <= 127;
    details.textContent = `${difficulties[Number(match[3])]}${match[4] ? " · Voz disponible" : ""}`;
    info.textContent = tailscale ? "Conéctate a la red Tailscale compartida por el anfitrión."
        : "Conéctate a la misma red local que el anfitrión.";
    open.href = `sacrednative://join/${location.hash.slice(1)}`;
}

copy.addEventListener("click", async () => {
    try {
        await navigator.clipboard.writeText(location.href);
        info.textContent = "Invitación copiada. Pégala en el launcher de Sacred Native.";
    } catch (error) {
        info.textContent = "Copia el enlace de la barra de direcciones y pégalo en el launcher.";
    }
});

window.addEventListener("hashchange", renderInvitation);
renderInvitation();

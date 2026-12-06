#include "android_server_window.h"
#include <algorithm>
#include <android/log.h>

namespace sacred {
namespace {
constexpr uint32_t wm_create = 0x01, wm_destroy = 0x02, wm_quit = 0x12, wm_nccreate = 0x81,
                   wm_initdialog = 0x110, wm_timer = 0x113;
const Signature window_proc{Convention::Stdcall, ReturnChannel::Eax, {{4}, {4}, {4}, {4}}, ""};
}

void ServerWindow::bind(const char* dll, const char* symbol, size_t arguments, HostFunction implementation) {
    const auto& slots = loader_.hle_slots();
    const auto entry = std::find_if(slots.begin(), slots.end(), [&](const HleSlot& slot) {
        return slot.dll == dll && slot.symbol == symbol;
    });
    if (entry != slots.end()) {
        control_.host(entry->token, {Convention::Stdcall, ReturnChannel::Eax, std::vector<Argument>(arguments), ""},
                      std::move(implementation), std::string(dll) + '!' + symbol);
    }
}

void ServerWindow::post(uint32_t window, uint32_t message, uint32_t wparam, uint32_t lparam) {
    const auto ms = std::chrono::duration_cast<std::chrono::milliseconds>(Clock::now().time_since_epoch());
    messages_.push_back({window, message, wparam, lparam, uint32_t(ms.count()), 0, 0});
    control_.scheduler().changed();
}

void ServerWindow::collect_timers() {
    const auto now = Clock::now();
    for (auto& [key, timer] : timers_) {
        if (now >= timer.next) {
            timer.next = now + timer.period;
            post(key.first, wm_timer, key.second, timer.callback);
        }
    }
}

void ServerWindow::wait_message() {
    collect_timers();
    while (messages_.empty()) {
        auto deadline = Clock::time_point::max();
        for (const auto& timer : timers_) {
            deadline = std::min(deadline, timer.second.next);
        }
        control_.scheduler().wait([&] {
            collect_timers();
            return !messages_.empty();
        }, deadline == Clock::time_point::max(), deadline);
    }
}

uint32_t ServerWindow::new_window(uint32_t procedure) {
    const auto handle = next_window_++;
    windows_.emplace(handle, procedure);
    return handle;
}

Result ServerWindow::dispatch(Control& guest, const Message& msg) {
    if (msg[1] == wm_timer && msg[3]) {
        return guest.invoke(msg[3], window_proc, {msg[0], msg[1], msg[2], msg[4]});
    }
    const auto window = windows_.find(msg[0]);
    if (window == windows_.end() || !window->second) {
        return {};
    }
    return guest.invoke(window->second, window_proc, {msg[0], msg[1], msg[2], msg[3]});
}

void ServerWindow::bind() {
    auto user = [this](const char* name, size_t arguments, HostFunction implementation) {
        bind("user32.dll", name, arguments, std::move(implementation));
    };
    user("RegisterClassExA", 1, [this](Control& guest, const auto& args) {
        window_proc_ = guest.memory.load32(uint32_t(args[0]) + 8);
        return Result{1, {}};
    });
    user("CreateWindowExA", 12, [this](Control& guest, const auto& args) {
        const auto handle = new_window(window_proc_);
        const auto creation = guest.heap.allocate(48);
        for (unsigned index = 0; index < 12; ++index) {
            guest.memory.store32(creation + 4 * index, uint32_t(args[11 - index]));
        }
        const auto accepted = dispatch(guest, {handle, wm_nccreate, 0, creation}).integer;
        if (accepted) {
            dispatch(guest, {handle, wm_create, 0, creation});
        } else {
            windows_.erase(handle);
        }
        guest.heap.free(creation);
        return Result{accepted ? handle : 0u, {}};
    });
    user("CreateDialogParamA", 5, [this](Control& guest, const auto& args) {
        const auto handle = new_window(uint32_t(args[3]));
        dispatch(guest, {handle, wm_initdialog, 0, uint32_t(args[4])});
        return Result{handle, {}};
    });
    user("DestroyWindow", 1, [this](Control& guest, const auto& args) {
        const auto handle = uint32_t(args[0]);
        if (!windows_.count(handle)) {
            return Result{};
        }
        dispatch(guest, {handle, wm_destroy});
        windows_.erase(handle);
        return Result{1, {}};
    });
    user("DefWindowProcA", 4, [](Control&, const auto& args) { return Result{args[1] == wm_nccreate, {}}; });
    user("PostMessageA", 4, [this](Control&, const auto& args) {
        post(args[0], args[1], args[2], args[3]);
        return Result{1, {}};
    });
    user("PostQuitMessage", 1, [this](Control&, const auto& args) {
        post(0, wm_quit, args[0], 0);
        return Result{};
    });
    user("SendMessageA", 4, [this](Control& guest, const auto& args) {
        return dispatch(guest, {uint32_t(args[0]), uint32_t(args[1]), uint32_t(args[2]), uint32_t(args[3])});
    });
    user("SetTimer", 4, [this](Control&, const auto& args) {
        const auto period = std::chrono::milliseconds(std::max<uint32_t>(10, args[2]));
        timers_[{uint32_t(args[0]), uint32_t(args[1])}] = {uint32_t(args[3]), period, Clock::now() + period};
        control_.scheduler().changed();
        return Result{args[1], {}};
    });
    user("KillTimer", 2, [this](Control&, const auto& args) {
        return Result{timers_.erase({uint32_t(args[0]), uint32_t(args[1])}), {}};
    });
    user("GetQueueStatus", 1, [this](Control& guest, const auto& args) {
        // The quiet-mode message loop is entered after server initialization and loading the world tables.
        if (guest.source_pc == 0x004c3327 && on_ready) {
            auto ready = std::move(on_ready);
            on_ready = {};
            ready();
        }
        collect_timers();
        return Result{messages_.empty() ? 0u : (args[0] << 16) | args[0], {}};
    });
    user("WaitMessage", 0, [this](Control&, const auto&) {
        wait_message();
        return Result{1, {}};
    });
    user("GetMessageA", 4, [this](Control& guest, const auto& args) {
        if (args[1] || args[2] || args[3]) {
            throw GuestFault("Unqualified filtered server message queue");
        }
        wait_message();
        const auto message = messages_.front();
        messages_.pop_front();
        guest.memory.write(uint32_t(args[0]), message.data(), sizeof message);
        return Result{message[1] != wm_quit, {}};
    });
    user("DispatchMessageA", 1, [this](Control& guest, const auto& args) {
        Message message;
        guest.memory.read(uint32_t(args[0]), message.data(), sizeof message);
        return dispatch(guest, message);
    });
    user("MessageBoxA", 4, [](Control& guest, const auto& args) {
        std::string message;
        for (unsigned index = 0; args[1] && index < 512; ++index) {
            char byte;
            guest.memory.read(uint32_t(args[1]) + index, &byte, 1);
            if (!byte) {
                break;
            }
            message += byte;
        }
        __android_log_print(ANDROID_LOG_WARN, "SacredServer", "Server dialog: %s", message.c_str());
        return Result{2, {}};
    });

    // The Windows status window has no Android drawing surface. Only its messages and timers drive gameplay.
    const auto invisible = [](Control&, const auto&) { return Result{}; };
    const auto ack = [](Control&, const auto&) { return Result{1, {}}; };
    user("FindWindowA", 2, invisible);
    user("LoadCursorA", 2, invisible);
    user("LoadIconA", 2, invisible);
    user("LoadMenuA", 2, invisible);
    user("TranslateMessage", 1, invisible);
    user("SetCursor", 1, invisible);
    user("GetAsyncKeyState", 1, invisible);
    user("SetFocus", 1, invisible);
    user("ShowWindow", 2, invisible);
    user("AnimateWindow", 3, ack);
    user("ModifyMenuA", 5, ack);
    user("DestroyMenu", 1, ack);
    user("InvalidateRect", 3, ack);
    user("UpdateWindow", 1, ack);
    user("CloseWindow", 1, ack);
    user("UnregisterClassA", 2, ack);
    user("EnableMenuItem", 3, invisible);
    user("CheckMenuItem", 3, invisible);
    user("SetWindowTextA", 2, ack);
    user("SetDlgItemTextA", 3, ack);
    user("SendDlgItemMessageA", 5, invisible);
    user("GetDlgItem", 2, invisible);
    bind("gdi32.dll", "CreateFontA", 14, invisible);
    bind("gdi32.dll", "DeleteObject", 1, invisible);
    bind("comctl32.dll", "#17", 0, invisible);
    bind("shell32.dll", "Shell_NotifyIconA", 2, invisible);
    // The guest requests Windows scheduling priorities as hints. Android schedules the service process.
    bind("kernel32.dll", "SetPriorityClass", 2, ack);
    bind("kernel32.dll", "SetThreadPriority", 2, ack);
}
}

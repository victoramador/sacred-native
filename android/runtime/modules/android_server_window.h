#pragma once
#include "../process/control.h"
#include <chrono>
#include <deque>

namespace sacred {
class ServerWindow {
public:
    ServerWindow(Control& control, const Loader& loader) : control_(control), loader_(loader) {}
    void bind();
    std::function<void()> on_ready;

private:
    using Clock = std::chrono::steady_clock;
    using Message = std::array<uint32_t, 7>;
    struct Timer {
        uint32_t callback;
        std::chrono::milliseconds period;
        Clock::time_point next;
    };

    void bind(const char* dll, const char* symbol, size_t arguments, HostFunction implementation);
    void post(uint32_t window, uint32_t message, uint32_t wparam, uint32_t lparam);
    void collect_timers();
    void wait_message();
    uint32_t new_window(uint32_t procedure);
    Result dispatch(Control& guest, const Message& message);

    Control& control_;
    const Loader& loader_;
    std::map<uint32_t, uint32_t> windows_;
    std::map<std::pair<uint32_t, uint32_t>, Timer> timers_;
    std::deque<Message> messages_;
    uint32_t window_proc_ = 0;
    uint32_t next_window_ = 0xe1000001;
};
}

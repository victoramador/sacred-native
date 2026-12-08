#pragma once

#include <SDL_events.h>
#include <cstdint>
#include <deque>

namespace sacred {
class AndroidInventoryTouch {
public:
    bool capture(const SDL_Event& event, bool inventory_open) {
        if (event.type == SDL_MOUSEMOTION) {
            if (event.motion.which != SDL_TOUCH_MOUSEID || (!finger_down_ && events_.empty())) return false;
            if (!events_.empty() && events_.back().type == SDL_MOUSEMOTION) {
                events_.back() = event;
                return true;
            }
        } else {
            if ((event.type != SDL_MOUSEBUTTONDOWN && event.type != SDL_MOUSEBUTTONUP) ||
                event.button.which != SDL_TOUCH_MOUSEID || event.button.button != SDL_BUTTON_LEFT) {
                return false;
            }
            if (event.type == SDL_MOUSEBUTTONDOWN) {
                if (!inventory_open && events_.empty()) return false;
                finger_down_ = true;
            } else {
                if (!finger_down_) return false;
                finger_down_ = false;
            }
        }
        events_.push_back(event);
        return true;
    }

    bool take(uint64_t frame, SDL_Event& event) {
        if (events_.empty() || frame < ready_frame_) return false;

        event = events_.front();
        if (event.type == SDL_MOUSEBUTTONDOWN && !pointed_) {
            // Inventory controls can cache the hovered item before handling a click. Give Sacred a full frame
            // at the touch position, even if the tap happened just before the current frame finished.
            const auto press = event.button;
            event = {};
            event.motion = {SDL_MOUSEMOTION, press.timestamp, press.windowID, SDL_TOUCH_MOUSEID, 0,
                            press.x, press.y, 0, 0};
            pointed_ = true;
            ready_frame_ = frame + 2;
            return true;
        }
        events_.pop_front();
        if (event.type == SDL_MOUSEBUTTONDOWN) {
            pointed_ = false;
            pressed_ = true;
            // A quick tap must also be visible to the game's button poll before it is released.
            ready_frame_ = frame + 2;
        } else if (event.type == SDL_MOUSEBUTTONUP) {
            pressed_ = false;
        }
        return true;
    }

    bool reset() {
        events_.clear();
        ready_frame_ = 0;
        finger_down_ = pointed_ = false;
        const bool pressed = pressed_;
        pressed_ = false;
        return pressed;
    }

private:
    std::deque<SDL_Event> events_;
    uint64_t ready_frame_ = 0;
    bool finger_down_ = false, pointed_ = false, pressed_ = false;
};
}

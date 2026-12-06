#include "android_input.h"

#include <SDL.h>
#include <jni.h>

extern "C" JNIEXPORT jboolean JNICALL
Java_dev_sacredgold_android_GameActivity_sendControl(JNIEnv*, jclass, jint action) {
    if (action < int(sacred::AndroidControl::Inventory) || action > int(sacred::AndroidControl::ZoomOut) ||
        !(SDL_WasInit(SDL_INIT_EVENTS) & SDL_INIT_EVENTS)) {
        return JNI_FALSE;
    }

    SDL_Event event{};
    event.type = SDL_USEREVENT;
    event.user.code = sacred::android_control_event;
    event.user.windowID = Uint32(action);
    return SDL_PushEvent(&event) == 1 ? JNI_TRUE : JNI_FALSE;
}
